;;;; eikonal.rag — index snapshots.
;;;;
;;;; The snapshot is a cache/exchange format; the chunk list is the truth and the
;;;; BM25 tables are rebuilt on load.  Token frequencies are in-process only.
(cl:in-package #:eikonal.rag)

(defun rag-chunk-sexp (chunk)
  (list :id (rag-chunk-id chunk)
        :source (rag-chunk-source chunk)
        :title (rag-chunk-title chunk)
        :anchor (rag-chunk-anchor chunk)
        :text (rag-chunk-text chunk)
        :ordinal (rag-chunk-ordinal chunk)
        :metadata (rag-chunk-metadata chunk)))

(defun rag-chunk-from-sexp (sexp)
  (make-rag-chunk :id (getf sexp :id)
                  :source (getf sexp :source)
                  :title (getf sexp :title)
                  :anchor (getf sexp :anchor)
                  :text (getf sexp :text)
                  :ordinal (getf sexp :ordinal)
                  :metadata (getf sexp :metadata)))

(defun %sorted-df (df)
  (let ((entries '()))
    (maphash (lambda (token count)
               (push (cons token count) entries))
             df)
    (sort entries #'string< :key #'car)))

(defun %sorted-vectors (vectors)
  (when vectors
    (let ((entries '()))
      (maphash (lambda (id vector)
                 (push (cons id vector) entries))
               vectors)
      (sort entries #'string< :key #'car))))

(defun rag-index-sexp (index &key (generated (get-universal-time)))
  "Serialize INDEX to a `read`-able plist tree."
  (list :format 1
        :generated generated
        :total (rag-index-total index)
        :avgdl (rag-index-avgdl index)
        :df (%sorted-df (rag-index-df index))
        :lengths (rag-index-lengths index)
        :chunks (map 'list #'rag-chunk-sexp (rag-index-chunks index))
        :vectors (%sorted-vectors (rag-index-vectors index))))

(defun rag-save-index (index path)
  "Write INDEX to PATH as a format-1 snapshot."
  (ensure-directories-exist path)
  (with-open-file (stream path :direction :output
                               :if-exists :supersede
                               :if-does-not-exist :create
                               :external-format :utf-8)
    (let ((*print-pretty* t)
          (*print-case* :downcase))
      (prin1 (rag-index-sexp index) stream)
      (terpri stream)))
  path)

(defun rag-load-index (path)
  "Read a format-1 snapshot from PATH and rebuild a RAG-INDEX."
  (with-open-file (stream path :direction :input :external-format :utf-8)
    (let* ((sexp (read stream nil nil))
           (format (getf sexp :format)))
      (unless (eql format 1)
        (error 'rag-error :message (format nil "unknown index format ~s"
                                           format)))
      (let* ((chunks (mapcar #'rag-chunk-from-sexp (getf sexp :chunks)))
             (index (rag-build-index chunks)))
        (let ((vectors (getf sexp :vectors)))
          (when vectors
            (let ((table (make-hash-table :test #'equal)))
              (dolist (entry vectors)
                (setf (gethash (car entry) table) (cdr entry)))
              (setf (rag-index-vectors index) table))))
        index))))
