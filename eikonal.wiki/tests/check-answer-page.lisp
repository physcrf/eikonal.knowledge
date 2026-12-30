;;;; eikonal.wiki — P6 virtual answer page tests.
(cl:in-package #:eikonal.wiki.tests)

(let* ((chunks (list (eikonal.rag:make-rag-chunk
                      :id "a#0" :source "a" :anchor "p-1"
                      :title "A" :text "alpha beta" :ordinal 0)
                     (eikonal.rag:make-rag-chunk
                      :id "b#0" :source "b" :anchor "p-2"
                      :title "B" :text "gamma delta" :ordinal 0)))
       (index (eikonal.rag:rag-build-index chunks))
       (answer (eikonal.rag:rag-ask index "alpha" :limit 2))
       (directory (temporary-directory))
       (path (write-file (merge-pathnames "answer.eikon" directory)
                         (eikonal.wiki.rag:rag-answer-eikon-string answer)))
       (text (uiop:read-file-string path))
       (page (parse-eikon-page path)))
  (with-test ("answer page is a parseable eikon page")
    (check-true (search "(preamble :version 1" text)
                "answer page has a v1 preamble")
    (check-true (not (search ";;; eikonal-version" text))
                "answer page has no legacy ;;; header")
    (check-equal "RAG answer" (wiki-page-title page))
    (check-true (search "alpha" (wiki-page-text page)) "query present")
    (check-true (search "Source" (wiki-page-text page)) "citation label present")
    (check-true (not (search "[[a#p-1" (wiki-page-text page)))
                "citation is not a text link")
    (let ((link (first (wiki-page-links page))))
      (check-true (not (null link)) "citation is a link object")
      (check-equal "a" (wiki-link-target link))
      (check-equal "p-1" (wiki-link-anchor link)))
    (check-equal '("answer" "hit-1")
                 (mapcar #'wiki-anchor-id (wiki-page-anchors page))))

  (with-test ("answer metrics count hits and sources")
    (let ((metrics (eikonal.wiki.rag:rag-answer-metrics answer)))
      (check-equal "alpha" (getf metrics :query))
      (check-true (plusp (getf metrics :hits)) "hits")
      (check-true (plusp (getf metrics :citations)) "citations")
      (check-true (plusp (getf metrics :sources)) "sources"))))
