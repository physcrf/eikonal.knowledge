;;;; eikonal.rag — inverted index for the full corpus.
;;;;
;;;; The per-chunk TF table used by RAG-INDEX is convenient for small indexes but
;;;; does not scale to hundreds of thousands of chunks.  This index stores one
;;;; postings list per token instead, so query cost is proportional to the query
;;;; terms' postings rather than the whole corpus.
(cl:in-package #:eikonal.rag)

(defstruct (rag-inverted-index (:constructor make-rag-inverted-index
                                             (&key chunks postings lengths
                                                   avgdl total vectors)))
  "Token -> ((chunk-index . tf) ...) postings over CHUNKS."
  chunks postings lengths avgdl total vectors)

(defun rag-build-inverted-index (chunks &key embedder)
  "Build a RAG-INVERTED-INDEX from CHUNKS."
  (let* ((chunks (coerce chunks 'vector))
         (total (length chunks))
         (postings (make-hash-table :test #'equal))
         (lengths (make-array total :initial-element 0))
         (vectors (and embedder (make-hash-table :test #'equal)))
         (sum 0))
    (loop for index from 0 below total
          for chunk = (aref chunks index)
          for tf = (%chunk-token-frequencies chunk)
          do (let ((length 0))
               (loop for token being the hash-keys of tf
                     using (hash-value count)
                     do (incf length count)
                        (push (cons index count) (gethash token postings)))
               (setf (aref lengths index) length)
               (incf sum length))
             (when vectors
               (setf (gethash (rag-chunk-id chunk) vectors)
                     (rag-embed embedder (rag-chunk-text chunk)))))
    (make-rag-inverted-index :chunks chunks
                             :postings postings
                             :lengths lengths
                             :avgdl (if (zerop total) 0.0 (/ (float sum) total))
                             :total total
                             :vectors vectors)))

(defun rag-search-inverted (index query &key (limit 10))
  "BM25 over the postings lists of INDEX."
  (let ((tokens (remove-duplicates (rag-tokenize query) :test #'equal))
        (scores (make-hash-table :test #'eql))
        (total (rag-inverted-index-total index))
        (avgdl (rag-inverted-index-avgdl index))
        (lengths (rag-inverted-index-lengths index))
        (chunks (rag-inverted-index-chunks index)))
    (when (and (plusp total) tokens (plusp avgdl))
      (dolist (token tokens)
        (let* ((postings (gethash token (rag-inverted-index-postings index)))
               (df (length postings))
               (idf (%idf df total)))
          (dolist (posting postings)
            (let* ((position (car posting))
                   (tf (cdr posting))
                   (length (aref lengths position))
                   (denominator (+ tf (* *bm25-k1*
                                        (- 1 *bm25-b*
                                           (* *bm25-b* (/ length avgdl)))))))
              (incf (gethash position scores 0)
                    (* idf (/ (* tf (1+ *bm25-k1*)) denominator)))))))
      (let ((hits '()))
        (loop for position being the hash-keys of scores
              using (hash-value score)
              for chunk = (aref chunks position)
              do (push (make-rag-hit
                        :chunk chunk
                        :score score
                        :source (rag-chunk-source chunk)
                        :anchor (rag-chunk-anchor chunk)
                        :title (rag-chunk-title chunk)
                        :snippet (%snippet (rag-chunk-text chunk) tokens))
                       hits))
        (subseq (sort hits #'> :key #'rag-hit-score)
                0 (min limit (length hits)))))))


(defun rag-index-count (index)
  "Number of chunks in either index kind."
  (if (rag-inverted-index-p index)
      (rag-inverted-index-total index)
      (rag-index-total index)))

;;; ---------------------------------------------------------------------------
;;; Snapshots
;;; ---------------------------------------------------------------------------

(defun %sorted-postings (postings)
  (let ((entries '()))
    (maphash (lambda (token list)
               (push (cons token (nreverse list)) entries))
             postings)
    (sort entries #'string< :key #'car)))

(defun rag-inverted-index-sexp (index &key (generated (get-universal-time)))
  "Serialize an inverted INDEX; chunks are the truth, postings are a cache."
  (list :format 1
        :kind :inverted
        :generated generated
        :total (rag-inverted-index-total index)
        :avgdl (rag-inverted-index-avgdl index)
        :lengths (rag-inverted-index-lengths index)
        :chunks (map 'list #'rag-chunk-sexp (rag-inverted-index-chunks index))
        :postings (%sorted-postings (rag-inverted-index-postings index))))

(defun rag-save-inverted-index (index path)
  "Write an inverted INDEX to PATH."
  (ensure-directories-exist path)
  (with-open-file (stream path :direction :output
                               :if-exists :supersede
                               :if-does-not-exist :create
                               :external-format :utf-8)
    (let ((*print-pretty* t)
          (*print-case* :downcase))
      (prin1 (rag-inverted-index-sexp index) stream)
      (terpri stream)))
  path)

(defun rag-load-inverted-index (path)
  "Read a snapshot written by `rag-save-inverted-index`."
  (with-open-file (stream path :direction :input :external-format :utf-8)
    (let* ((sexp (read stream nil nil))
           (format (getf sexp :format)))
      (unless (and (eql format 1) (eq (getf sexp :kind) :inverted))
        (error 'rag-error :message "not an inverted-index snapshot"))
      (let ((postings (make-hash-table :test #'equal)))
        (dolist (entry (getf sexp :postings))
          (setf (gethash (car entry) postings) (cdr entry)))
        (make-rag-inverted-index
         :chunks (coerce (mapcar #'rag-chunk-from-sexp (getf sexp :chunks))
                         'vector)
         :postings postings
         :lengths (getf sexp :lengths)
         :avgdl (getf sexp :avgdl)
         :total (getf sexp :total))))))
