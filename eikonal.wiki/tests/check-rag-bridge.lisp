;;;; eikonal.wiki — wiki → RAG bridge tests.
(cl:in-package #:eikonal.wiki.tests)

(let* ((directory (temporary-directory))
       (path (write-file
              (merge-pathnames "bridge.eikon" directory)
              (format nil ";;; eikonal-version: 1~%;;; eikonal-requires: ~%;;; eikonal-title: Bridge~%(eikonal.base:document~%  ~a~%  ~s~%  ~a~%  ~s~%)~%"
                      "(eikonal.base:block-page :heading (list \"p. 1\") :attributes (list :heading-level 6 :id \"p-1\"))"
                      "Alpha text."
                      "(eikonal.base:block-page :heading (list \"p. 2\") :attributes (list :heading-level 6 :id \"p-2\"))"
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

;;; N2: the saved-index precondition must say *why* a query cannot run.

(let* ((directory (temporary-directory))
       (nav-path (merge-pathnames "rag-index-nav.sexp" directory))
       (source-path (merge-pathnames "rag-index-sources.sexp" directory))
       (missing-path (merge-pathnames "rag-index-missing.sexp" directory))
       (nav-index (eikonal.rag:rag-build-index
                   (eikonal.rag:rag-chunk-document
                    "navigation text" :source "topics/math/algebra"
                    :title "algebra" :anchor "algebra")))
       (source-index (eikonal.rag:rag-build-index
                      (eikonal.rag:rag-chunk-document
                       "evidence text" :source "sources/math/alpha"
                       :title "alpha" :anchor "p-1"))))
  (eikonal.rag:rag-save-index nav-index nav-path)
  (eikonal.rag:rag-save-index source-index source-path)
  (with-test ("saved navigation index reports its scope and size")
    (let ((status (eikonal.wiki.rag:rag-index-status :path nav-path :load-p t)))
      (check-true (getf status :exists-p))
      (check-equal 1 (getf status :chunks))
      (check-equal 0 (getf status :source-chunks))
      (check-equal :navigation (getf status :scope))
      (check-true (plusp (getf status :size)))
      (check-true (not (null (getf status :index))))))
  (with-test ("saved evidence index reports the sources/ scope")
    (let ((status (eikonal.wiki.rag:rag-index-status :path source-path)))
      (check-equal 1 (getf status :source-chunks))
      (check-equal :sources (getf status :scope))))
  (with-test ("a missing index is reported as missing, not as empty hits")
    (let ((status (eikonal.wiki.rag:rag-index-status :path missing-path)))
      (check-true (not (getf status :exists-p)))
      (check-true (null (getf status :chunks)))
      (check-true (null (getf status :scope)))
      (check-equal missing-path (getf status :path)))))
