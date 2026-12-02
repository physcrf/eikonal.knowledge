;;;; eikonal.rag — optional TEI/OpenAI-compatible embedder and reranker.
;;;;
;;;; This system is separate from the headless core because it needs an HTTP
;;;; client.  The model stack (see ~/.local-models) exposes an OpenAI-compatible
;;;; embedding endpoint and a score/rerank endpoint; the transport is injectable
;;;; so tests can exercise JSON handling without a GPU.
(cl:defpackage #:eikonal.rag.tei
  (:use #:common-lisp #:eikonal.rag)
  (:export #:make-tei-embedder
           #:tei-embed
           #:make-tei-reranker
           #:tei-rerank
           #:rag-rerank-hits))

(cl:in-package #:eikonal.rag.tei)

(defun %post-json (url body)
  "Default transport: POST BODY to URL with curl and return the response.

Using the system curl keeps the optional system free of an HTTP-client
dependency; the transport is injectable for tests and other clients."
  (uiop:with-temporary-file (:pathname path :type "json")
    (with-open-file (out path :direction :output
                              :if-exists :supersede
                              :if-does-not-exist :create
                              :external-format :utf-8)
      (write-string body out))
    (uiop:run-program
     (list "curl" "-sS" "--max-time" "120"
           "-X" "POST"
           "-H" "Content-Type: application/json"
           "--data-binary" (format nil "@~a" (namestring path))
           url)
     :output :string
     :error-output :string)))

(defun %json-object (&rest pairs)
  (let ((table (make-hash-table :test #'equal)))
    (loop for (key value) on pairs by #'cddr
          do (setf (gethash key table) value))
    table))

(defun %json-escape (string)
  (with-output-to-string (out)
    (loop for character across string
          do (case character
               (#\" (write-string "\\\"" out))
               (#\\ (write-string "\\\\" out))
               (#\Newline (write-string "\\n" out))
               (#\Return (write-string "\\r" out))
               (#\Tab (write-string "\\t" out))
               (t (write-char character out))))))

(defun %json-encode (object)
  (cond ((stringp object)
         (format nil "\"~a\"" (%json-escape object)))
        ((hash-table-p object)
         (format nil "{~{~a~^,~}}"
                 (loop for key being the hash-keys of object
                       using (hash-value value)
                       collect (format nil "~a:~a"
                                       (%json-encode key)
                                       (%json-encode value)))))
        ((listp object)
         (format nil "[~{~a~^,~}]" (mapcar #'%json-encode object)))
        ((numberp object) (princ-to-string object))
        (t (error 'rag-error :message (format nil "cannot encode ~s" object)))))

(defun %encode-json (object)
  (%json-encode object))

(defun %json-parse (string)
  "A small JSON reader for the fixed TEI responses (objects/arrays/strings/numbers)."
  (let ((index 0)
        (length (length string)))
    (labels ((skip ()
               (loop while (and (< index length)
                                (member (char string index)
                                        '(#\Space #\Tab #\Newline #\Return)
                                        :test #'char=))
                     do (incf index)))
             (expect (character)
               (skip)
               (unless (and (< index length)
                            (char= (char string index) character))
                 (error 'rag-error :message (format nil "JSON: expected ~s at ~d"
                                                     character index)))
               (incf index))
             (read-string ()
               (expect #\")
               (let ((out (make-string-output-stream)))
                 (loop while (< index length)
                       for character = (char string index)
                       do (incf index)
                          (cond ((char= character #\") (return))
                                ((char= character #\\)
                                 (let ((escaped (char string index)))
                                   (incf index)
                                   (write-char
                                    (case escaped
                                      (#\n #\Newline)
                                      (#\r #\Return)
                                      (#\t #\Tab)
                                      (t escaped))
                                    out)))
                                (t (write-char character out))))
                 (get-output-stream-string out)))
             (read-number ()
               (skip)
               (let ((start index))
                 (when (and (< index length)
                            (member (char string index) '(#\- #\+)
                                    :test #'char=))
                   (incf index))
                 (loop while (and (< index length)
                                  (digit-char-p (char string index)))
                       do (incf index))
                 (when (and (< index length) (char= (char string index) #\.))
                   (incf index)
                   (loop while (and (< index length)
                                    (digit-char-p (char string index)))
                         do (incf index)))
                 (when (and (< index length)
                            (member (char string index) '(#\e #\E)
                                    :test #'char=))
                   (incf index)
                   (when (and (< index length)
                              (member (char string index) '(#\- #\+)
                                      :test #'char=))
                     (incf index))
                   (loop while (and (< index length)
                                    (digit-char-p (char string index)))
                         do (incf index)))
                 (read-from-string (subseq string start index))))
             (read-array ()
               (expect #\[)
               (skip)
               (if (and (< index length) (char= (char string index) #\]))
                   (progn (incf index) '())
                   (let ((items '()))
                     (loop
                       (push (read-value) items)
                       (skip)
                       (cond ((and (< index length) (char= (char string index) #\,))
                              (incf index))
                             ((and (< index length) (char= (char string index) #\]))
                              (incf index) (return))
                             (t (error 'rag-error :message "JSON: bad array"))))
                     (nreverse items))))
             (read-object ()
               (expect #\{)
               (skip)
               (if (and (< index length) (char= (char string index) #\}))
                   (progn (incf index) (make-hash-table :test #'equal))
                   (let ((table (make-hash-table :test #'equal)))
                     (loop
                       (let ((key (read-string)))
                         (expect #\:)
                         (setf (gethash key table) (read-value)))
                       (skip)
                       (cond ((and (< index length) (char= (char string index) #\,))
                              (incf index))
                             ((and (< index length) (char= (char string index) #\}))
                              (incf index) (return))
                             (t (error 'rag-error :message "JSON: bad object"))))
                     table)))
             (read-value ()
               (skip)
               (when (>= index length)
                 (error 'rag-error :message "JSON: unexpected end"))
               (let ((character (char string index)))
                 (cond ((char= character #\{) (read-object))
                       ((char= character #\[) (read-array))
                       ((char= character #\") (read-string))
                       ((or (digit-char-p character)
                            (member character '(#\- #\+) :test #'char=))
                        (read-number))
                       ((char= character #\t) (incf index 4) t)
                       ((char= character #\f) (incf index 5) nil)
                       ((char= character #\n) (incf index 4) nil)
                       (t (error 'rag-error :message (format nil "JSON: bad value at ~d" index)))))))
      (read-value))))

(defun %decode-json (string)
  (%json-parse string))

(defun %vector (sequence)
  (coerce (map 'list (lambda (value) (coerce value 'double-float)) sequence)
          'vector))

(defun tei-embed (url text &key (model "bge-m3") (transport #'%post-json))
  "Embed TEXT through a TEI/OpenAI-compatible `/v1/embeddings` endpoint."
  (let* ((payload (%encode-json
                   (%json-object "model" model
                                 "input" (list text))))
         (response (%decode-json (funcall transport
                                          (format nil "~a/v1/embeddings" url)
                                          payload)))
         (data (gethash "data" response))
         (head (first data))
         (embedding (and head (gethash "embedding" head))))
    (unless embedding
      (error 'rag-error :message "embedding response has no data[0].embedding"))
    (%vector embedding)))

(defun make-tei-embedder (url &key (model "bge-m3") (transport #'%post-json))
  "Return a RAG-EMBEDDER backed by TEI HTTP."
  (make-rag-embedder (lambda (text)
                       (tei-embed url text :model model
                                           :transport transport))))

(defun tei-rerank (url query texts &key (model "bge-reranker")
                                        (transport #'%post-json))
  "Score TEXTS against QUERY; return a list of (values index score)."
  (let* ((payload (%encode-json
                   (%json-object "model" model
                                 "query" query
                                 "documents" (coerce texts 'list))))
         (response (%decode-json (funcall transport
                                          (format nil "~a/rerank" url)
                                          payload)))
         (results (gethash "results" response))
         (scores '()))
    (unless results
      (error 'rag-error :message "rerank response has no results"))
    (loop for result in results
          do (push (cons (gethash "index" result)
                         (gethash "relevance_score" result))
                   scores))
    (nreverse scores)))

(defun make-tei-reranker (url &key (model "bge-reranker")
                                     (transport #'%post-json))
  "Return a function (QUERY TEXTS) -> ((INDEX . SCORE) ...)."
  (lambda (query texts)
    (tei-rerank url query texts :model model :transport transport)))

(defun rag-rerank-hits (hits query reranker &key (limit 10))
  "Re-score HITS with RERANKER and return a new hit list.

RERANKER is a function (QUERY TEXTS) -> ((INDEX . SCORE) ...).  The original
chunk stays on the hit; only SCORE/order change."
  (let* ((vector (coerce hits 'vector))
         (scores (funcall reranker
                          query
                          (map 'list (lambda (hit)
                                       (rag-chunk-text (rag-hit-chunk hit)))
                               vector)))
         (ranked (sort (copy-list scores) #'> :key #'cdr)))
    (loop for (index . score) in ranked
          for hit = (and (integerp index) (aref vector index))
          when hit
            collect (make-rag-hit
                     :chunk (rag-hit-chunk hit)
                     :score score
                     :source (rag-hit-source hit)
                     :anchor (rag-hit-anchor hit)
                     :title (rag-hit-title hit)
                     :snippet (rag-hit-snippet hit))
          into result
          finally (return (subseq result 0 (min limit (length result)))))))
