;;;; eikonal.rag — BM25 index, vector search, and fusion.
;;;;
;;;; BM25 is the default retrieval path: it needs no model, handles the mixed
;;;; Chinese/English corpus, and its scores are stable enough to inspect.  Vectors
;;;; are optional; when an embedder is supplied the two rankings are fused with
;;;; reciprocal rank fusion instead of adding incomparable scores.
(cl:in-package #:eikonal.rag)

(defstruct (rag-index (:constructor make-rag-index
                                    (&key chunks df lengths avgdl total
                                          vectors tfs)))
  "A retrieval index over RAG-CHUNKs.

DF maps token -> number of chunks containing it; LENGTHS is a vector of chunk
token counts; TFS is a vector of per-chunk token-frequency hash tables (an
in-process cache, not part of the snapshot)."
  chunks df lengths avgdl total vectors tfs)

(defstruct (rag-hit (:constructor make-rag-hit
                                  (&key chunk score source anchor title snippet)))
  chunk score source anchor title snippet)

;;; ---------------------------------------------------------------------------
;;; Embedders
;;; ---------------------------------------------------------------------------

(defclass rag-embedder ()
  ((function :initarg :function :reader rag-embedder-function))
  (:documentation "A function-backed embedder; TEI/HTTP clients supply a function."))

(defun make-rag-embedder (function)
  (make-instance 'rag-embedder :function function))

(defgeneric rag-embed (embedder text)
  (:documentation "Return a numeric vector for TEXT."))

(defmethod rag-embed ((embedder rag-embedder) text)
  (funcall (rag-embedder-function embedder) text))

;;; ---------------------------------------------------------------------------
;;; Index construction
;;; ---------------------------------------------------------------------------

(defun %chunk-token-frequencies (chunk)
  (let ((table (make-hash-table :test #'equal)))
    (dolist (token (rag-tokenize (rag-chunk-text chunk)))
      (incf (gethash token table 0)))
    table))

(defun rag-build-index (chunks &key embedder)
  "Build a RAG-INDEX from CHUNKS.

CHUNKS may be a list or a vector.  When EMBEDDER is supplied, each chunk text is
embedded and stored in the index; this is optional because the BM25 path must
work without any model."
  (let* ((chunks (coerce chunks 'vector))
         (total (length chunks))
         (df (make-hash-table :test #'equal))
         (lengths (make-array total :initial-element 0))
         (tfs (make-array total))
         (vectors (and embedder (make-hash-table :test #'equal)))
         (sum 0))
    (loop for index from 0 below total
          for chunk = (aref chunks index)
          for tf = (%chunk-token-frequencies chunk)
          do (setf (aref tfs index) tf)
             (let ((length (loop for count being the hash-values of tf
                                 sum count)))
               (setf (aref lengths index) length)
               (incf sum length))
             (loop for token being the hash-keys of tf
                   do (incf (gethash token df 0)))
             (when vectors
               (setf (gethash (rag-chunk-id chunk) vectors)
                     (rag-embed embedder (rag-chunk-text chunk)))))
    (make-rag-index :chunks chunks
                    :df df
                    :lengths lengths
                    :avgdl (if (zerop total) 0.0 (/ (float sum) total))
                    :total total
                    :vectors vectors
                    :tfs tfs)))

;;; ---------------------------------------------------------------------------
;;; BM25
;;; ---------------------------------------------------------------------------

(defparameter *bm25-k1* 1.2)
(defparameter *bm25-b* 0.75)

(defun %idf (df total)
  (log (1+ (/ (- total df 0.5) (+ df 0.5)))))

(defun %snippet (text tokens &key (width 180))
  "A short window around the first query token occurrence."
  (let* ((lower (%lowercase text))
         (position (loop for token in tokens
                         for found = (search (%lowercase token) lower)
                         when found minimize found)))
    (if (null position)
        (subseq text 0 (min (length text) width))
        (let* ((start (max 0 (- position 60)))
               (end (min (length text) (+ start width)))
               (body (subseq text start end)))
          (concatenate 'string
                       (if (plusp start) "…" "")
                       body
                       (if (< end (length text)) "…" ""))))))

(defun %lowercase (string)
  (string-downcase (string string)))

(defun rag-search-bm25 (index query &key (limit 10))
  "Return the top LIMIT chunks for QUERY by BM25."
  (let ((tokens (remove-duplicates (rag-tokenize query) :test #'equal))
        (hits '())
        (total (rag-index-total index))
        (avgdl (rag-index-avgdl index))
        (df (rag-index-df index))
        (lengths (rag-index-lengths index))
        (tfs (rag-index-tfs index))
        (chunks (rag-index-chunks index)))
    (when (and (plusp total) tokens (plusp avgdl))
      (loop for position from 0 below total
            for tf-table = (aref tfs position)
            for length = (aref lengths position)
            do (let ((score 0.0))
                 (dolist (token tokens)
                   (let ((tf (gethash token tf-table 0)))
                     (when (plusp tf)
                       (let* ((token-df (gethash token df 0))
                              (idf (%idf token-df total))
                              (denominator (+ tf (* *bm25-k1*
                                                    (- 1 *bm25-b*
                                                       (* *bm25-b*
                                                          (/ length avgdl)))))))
                         (incf score (* idf
                                        (/ (* tf (1+ *bm25-k1*))
                                           denominator)))))))
                 (when (plusp score)
                   (let ((chunk (aref chunks position)))
                     (push (make-rag-hit
                            :chunk chunk
                            :score score
                            :source (rag-chunk-source chunk)
                            :anchor (rag-chunk-anchor chunk)
                            :title (rag-chunk-title chunk)
                            :snippet (%snippet (rag-chunk-text chunk) tokens))
                           hits)))))
      (subseq (sort hits #'> :key #'rag-hit-score) 0 (min limit (length hits))))))

;;; ---------------------------------------------------------------------------
;;; Vectors and fusion
;;; ---------------------------------------------------------------------------

(defun rag-cosine (left right)
  "Cosine similarity between two numeric vectors; 0 when either is zero."
  (let ((length (min (length left) (length right)))
        (dot 0.0)
        (left-norm 0.0)
        (right-norm 0.0))
    (loop for index from 0 below length
          for a = (coerce (aref left index) 'double-float)
          for b = (coerce (aref right index) 'double-float)
          do (incf dot (* a b))
             (incf left-norm (* a a))
             (incf right-norm (* b b)))
    (if (or (zerop left-norm) (zerop right-norm))
        0.0
        (/ dot (sqrt (* left-norm right-norm))))))

(defun rag-search-vector (index embedder query &key (limit 10))
  "Return chunks ranked by cosine similarity, or NIL without vectors."
  (let ((vectors (rag-index-vectors index)))
    (when (and vectors embedder)
      (let* ((query-vector (rag-embed embedder query))
             (hits '())
             (chunks (rag-index-chunks index)))
        (loop for chunk across chunks
              for vector = (gethash (rag-chunk-id chunk) vectors)
              do (when vector
                   (let ((score (rag-cosine query-vector vector)))
                     (when (plusp score)
                       (push (make-rag-hit
                              :chunk chunk
                              :score score
                              :source (rag-chunk-source chunk)
                              :anchor (rag-chunk-anchor chunk)
                              :title (rag-chunk-title chunk)
                              :snippet (%snippet (rag-chunk-text chunk)
                                                 (rag-tokenize query)))
                             hits)))))
        (subseq (sort hits #'> :key #'rag-hit-score)
                0 (min limit (length hits)))))))

(defun rag-rrf (result-lists &key (k 60) (limit 10))
  "Reciprocal rank fusion of RESULT-LISTS.

Each list is a ranked list of RAG-HITs.  A chunk's fused score is the sum of
1/(K + rank) over the lists it appears in."
  (let ((scores (make-hash-table :test #'equal))
        (representatives (make-hash-table :test #'equal)))
    (dolist (results result-lists)
      (loop for hit in results
            for rank from 1
            for id = (rag-chunk-id (rag-hit-chunk hit))
            do (incf (gethash id scores 0) (/ 1.0 (+ k rank)))
               (unless (gethash id representatives)
                 (setf (gethash id representatives) hit))))
    (let ((fused '()))
      (loop for id being the hash-keys of scores
            using (hash-value score)
            do (let ((hit (gethash id representatives)))
                 (push (make-rag-hit
                        :chunk (rag-hit-chunk hit)
                        :score score
                        :source (rag-hit-source hit)
                        :anchor (rag-hit-anchor hit)
                        :title (rag-hit-title hit)
                        :snippet (rag-hit-snippet hit))
                       fused)))
      (subseq (sort fused #'> :key #'rag-hit-score)
              0 (min limit (length fused))))))

(defun rag-search (index query &key (limit 10) embedder)
  "Search INDEX for QUERY.

BM25 is always used.  With EMBEDDER and stored vectors, vector hits are fused
with BM25 via RRF; without them the BM25 ranking is returned unchanged."
  (when (rag-inverted-index-p index)
    (return-from rag-search
      (rag-search-inverted index query :limit limit)))
  (let* ((bm25 (rag-search-bm25 index query :limit limit))
         (vector (and embedder (rag-search-vector index embedder query
                                                   :limit limit))))
    (cond ((and vector bm25) (rag-rrf (list bm25 vector) :limit limit))
          (vector vector)
          (t bm25))))
