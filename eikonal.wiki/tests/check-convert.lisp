;;;; eikonal.wiki — Markdown → `.eikon` conversion tests.
(cl:in-package #:eikonal.wiki.tests)

(let* ((directory (temporary-directory))
       (source (write-file
                (merge-pathnames "book.md" directory)
                (format nil "~a~%Alpha text.~%<--- Page Split --->~%## Section~%Beta text.~%<--- Page Split --->~%Gamma text.~%"
                        "# Chapter One")))
       (destination (merge-pathnames "book.eikon" directory))
       (result (convert-markdown-page source destination
                                      :title "Book"
                                      :trust "single-source"
                                      :source-label "book.md"
                                      :id "sources/math/book")))
  (with-test ("conversion writes a valid-looking page")
    (check-equal :ok (conversion-result-status result))
    (check-true (probe-file destination) "destination exists")
    (check-equal 3 (conversion-result-pages result))
    (let ((text (uiop:read-file-string destination)))
      (check-true (search "(preamble :version 1" text) "preamble version")
      (check-true (search ":wiki-pages \"3\"" text) "page count")
      (check-true (search ":wiki-source \"book.md\"" text) "source label")
      (check-true (search ":wiki-links \"none\"" text) "link extraction opt-out")
      (check-true (search ":id \"sources/math/book\"" text)
                  "generator writes a stable :id (N3)")))

  (with-test ("converted page exposes page and section anchors")
    (let* ((page (parse-eikon-page destination))
           (anchors (mapcar #'wiki-anchor-id (wiki-page-anchors page))))
      (check-equal "Chapter One" (wiki-page-title page))
      (check-equal "sources/math/book" (wiki-page-id page)
                   "explicit id wins over the path id")
      (check-true (member "p-1" anchors :test #'string=) "first page anchor")
      (check-true (member "p-2" anchors :test #'string=) "second page anchor")
      (check-true (member "p-3" anchors :test #'string=) "third page anchor")
      (check-true (member "section" anchors :test #'string=) "heading anchor")
      (check-true (search "Alpha text." (wiki-page-text page)) "text kept")
      (check-true (search "Gamma text." (wiki-page-text page)) "last page kept"))))
