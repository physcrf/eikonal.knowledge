;;;; eikonal.rag — context assembly with citations.
;;;;
;;;; Retrieval returns chunks; the answer layer needs a bounded prompt block and
;;;; a citation list that can be rendered as links.  Both are deterministic and
;;;; do not call a model.
(cl:in-package #:eikonal.rag)

(defun rag-citations (hits)
  "Return one citation plist per hit.

Keys: :index (1-based), :source, :anchor, :title, :score.  The index matches the
`[n]` marker in `rag-context`."
  (loop for hit in hits
        for index from 1
        for chunk = (rag-hit-chunk hit)
        collect (list :index index
                      :source (rag-hit-source hit)
                      :anchor (rag-hit-anchor hit)
                      :title (rag-hit-title hit)
                      :path (getf (rag-chunk-metadata chunk) :path)
                      :score (rag-hit-score hit))))

(defun %citation-line (hit index)
  (format nil "[~d] ~a#~a — ~a"
          index
          (rag-hit-source hit)
          (or (rag-hit-anchor hit) "body")
          (or (rag-hit-title hit) (rag-hit-source hit))))

(defun rag-context (hits &key (max-chars 6000))
  "Assemble HITS into a bounded context block with `[n]` citation markers."
  (let ((out (make-string-output-stream))
        (used 0))
    (loop for hit in hits
          for index from 1
          for header = (%citation-line hit index)
          for body = (rag-hit-snippet hit)
          for block = (format nil "~a~%~a~%~%" header body)
          while (< used max-chars)
          do (let* ((remaining (- max-chars used))
                    (piece (if (<= (length block) remaining)
                               block
                               (subseq block 0 (max 0 remaining)))))
               (when (plusp (length piece))
                 (write-string piece out)
                 (incf used (length piece)))))
    (get-output-stream-string out)))


(defun rag-ask (index query &key (limit 8) (max-chars 6000) embedder)
  "Assemble everything an answer layer needs for QUERY.

This is not an answer generator: it returns the ranked hits, a bounded context
block, and stable citations.  A harness/UI system can hand the context to a
model and render the citations as links."
  (let ((hits (rag-search index query :limit limit :embedder embedder)))
    (list :query query
          :hits hits
          :context (rag-context hits :max-chars max-chars)
          :citations (rag-citations hits))))


(defun rag-answer-set-metrics (answers)
  "Aggregate P6 metrics over a list of `rag-ask` results.

Coverage here means the fraction of answers with at least one citation, and
UNIQUE-SOURCES is the number of distinct source ids across the set."
  (let ((total (length answers))
        (with-citations 0)
        (sources (make-hash-table :test #'equal))
        (hits 0)
        (context-chars 0))
    (dolist (answer answers)
      (let ((citations (getf answer :citations)))
        (when citations (incf with-citations))
        (dolist (citation citations)
          (setf (gethash (getf citation :source) sources) t))
        (incf hits (length (getf answer :hits)))
        (incf context-chars (length (or (getf answer :context) "")))))
    (list :answers total
          :with-citations with-citations
          :citation-coverage (if (zerop total) 0.0 (/ (float with-citations) total))
          :unique-sources (hash-table-count sources)
          :hits hits
          :context-chars context-chars)))
