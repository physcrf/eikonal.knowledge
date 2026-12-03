;;;; eikonal.wiki — wiki → RAG bridge tests.
(cl:in-package #:eikonal.wiki.tests)

(let* ((directory (temporary-directory))
       (path (write-file
              (merge-pathnames "bridge.eikon" directory)
              (format nil ";;; eikonal-version: 1~%;;; eikonal-requires: ~%;;; eikonal-title: Bridge~%(eikonal.base:document~%  ~a~%  ~s~%  ~a~%  ~s~%)~%"
                      "(eikonal.base:make-block-page :heading (list \"p. 1\") :attributes (list :heading-level 6 :id \"p-1\"))"
                      "Alpha text."
                      "(eikonal.base:make-block-page :heading (list \"p. 2\") :attributes (list :heading-level 6 :id \"p-2\"))"
                      "Beta text.")))
       (corpus (scan-corpus directory))
       (page (first (wiki-corpus-pages corpus)))
       (sections (eikonal.wiki.rag:wiki-page-sections page))
       (chunks (eikonal.wiki.rag:wiki-page->rag-chunks page))
       (index (eikonal.rag:rag-build-index chunks)))
  (with-test ("page sections split at p anchors")
    (check-equal 2 (length sections))
    (check-equal '("p-1" "p-2")
                 (mapcar (lambda (section)
                           (eikonal.wiki:wiki-anchor-id (car section)))
                         sections)))

  (with-test ("RAG chunks keep page anchors")
    (check-equal 2 (length chunks))
    (check-equal '("p-1" "p-2")
                 (mapcar #'eikonal.rag:rag-chunk-anchor chunks)))

  (with-test ("search returns the cited page anchor")
    (let ((hits (eikonal.rag:rag-search index "Alpha")))
      (check-true hits "alpha has a hit")
      (check-equal "p-1" (eikonal.rag:rag-hit-anchor (first hits))))
    (let ((hits (eikonal.rag:rag-search index "Beta")))
      (check-equal "p-2" (eikonal.rag:rag-hit-anchor (first hits))))))
