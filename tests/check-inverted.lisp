;;;; eikonal.rag — inverted index tests.
(cl:in-package #:eikonal.rag.tests)

(let* ((chunks (list (chunk "a" "alpha beta alpha")
                     (chunk "b" "beta gamma")
                     (chunk "c" "delta epsilon")))
       (flat (rag-build-index chunks))
       (inverted (rag-build-inverted-index chunks)))
  (with-test ("inverted index agrees with the flat index")
    (dolist (query '("alpha" "gamma" "delta"))
      (check-equal (rag-chunk-id (rag-hit-chunk
                                  (first (rag-search-bm25 flat query))))
                   (rag-chunk-id (rag-hit-chunk
                                  (first (rag-search inverted query))))
                   "query ~a" query)))

  (with-test ("inverted index exposes the total")
    (check-equal 3 (rag-inverted-index-total inverted))))

(with-test ("inverted search handles CJK bigrams")
  (let* ((chunks (list (chunk "cn" "量子力学与统计物理")
                       (chunk "other" "经典力学")))
         (index (rag-build-inverted-index chunks))
         (hits (rag-search index "量子力学")))
    (check-true hits "CJK query has hits")
    (check-equal "cn" (rag-chunk-id (rag-hit-chunk (first hits))))))
