;;;; eikonal.wiki — page identity: rename/move keeps links, collisions report (N3).
(cl:in-package #:eikonal.wiki.tests)

;;; ---------------------------------------------------------------------------
;;; rename keeps the stable id and the old path slug as an alias
;;; ---------------------------------------------------------------------------

(let* ((directory (temporary-directory))
       (a-path (write-eikon
                directory "a.eikon" "A"
                (format nil "(document~%  ~a~%  ~s~%  :line)"
                        (heading-form "A")
                        "See [[b]].")))
       (b-path (write-eikon
                directory "b.eikon" "B"
                (format nil "(document~%  ~a~%  ~s)"
                        (heading-form "B")
                        "B body.")))
       (result (wiki-rename-page b-path (merge-pathnames "c.eikon" directory)
                                 :root directory)))
  (with-test ("rename moves the file and keeps the old id")
    (check-true (probe-file (merge-pathnames "c.eikon" directory))
                "new path exists")
    (check-true (not (probe-file b-path)) "old path is gone")
    (check-equal "b" (getf result :id) "stable id is the old id")
    (check-equal "b" (getf result :old-path-id))
    (check-equal "c" (getf result :new-path-id))
    (check-true (member "c" (getf result :aliases) :test #'string=)
                "new path slug is an alias")
    (let ((text (uiop:read-file-string (merge-pathnames "c.eikon" directory))))
      (check-true (search "(preamble " text) "rename keeps a preamble")
      (check-true (search ":id \"b\"" text) "preamble keeps :id")))

  (with-test ("old links still resolve after rename")
    (let* ((corpus (scan-corpus directory))
           (index (wiki-corpus-index corpus))
           (b (wiki-index-page index "b"))
           (by-alias (wiki-index-page index "c")))
      (check-true b "page is indexed by its stable id")
      (check-equal "c.eikon" (wiki-page-path b) "path moved")
      (check-true (eq b by-alias) "new path slug aliases the same page")
      (check-equal 0 (length (wiki-broken-links index))
                   "no link broke")
      (check-equal 1 (length (wiki-backlink-entries index b))
                   "incoming link still points at the page"))))

;;; ---------------------------------------------------------------------------
;;; slug collisions are reported instead of silently renumbering
;;; ---------------------------------------------------------------------------

(let* ((directory (temporary-directory))
       (first-path (write-eikon directory "A Book.eikon" "First"
                                (format nil "(document~%  ~a~%  ~s)"
                                        (heading-form "First")
                                        "first body")))
       (second-path (write-eikon directory "a-book.eikon" "Second"
                                 (format nil "(document~%  ~a~%  ~s)"
                                         (heading-form "Second")
                                         "second body")))
       (index (wiki-corpus-index (scan-corpus directory))))
  (with-test ("a slug collision gets a -2 id and an issue record")
    (check-true (probe-file first-path))
    (check-true (probe-file second-path))
    (let ((issues (wiki-index-issues index)))
      (check-equal 1 (length issues) "one collision reported")
      (check-equal :slug-collision (getf (first issues) :kind))
      (check-equal "a-book" (getf (first issues) :requested))
      (check-equal "a-book-2" (getf (first issues) :assigned))
      (check-true (search "a-book.eikon" (getf (first issues) :path))))
    (check-true (wiki-index-page index "a-book") "first page keeps the id")
    (check-true (wiki-index-page index "a-book-2") "second page is renumbered")
    (check-equal "a-book-2"
                 (wiki-page-id (wiki-index-page index "a-book-2")))
    ;; The old id stays an alias, so a click never lands on "no page".
    (check-true (wiki-resolve-reference index "a-book-2"))))

;;; ---------------------------------------------------------------------------
;;; an ambiguous non-id alias still reports candidates
;;; ---------------------------------------------------------------------------

(let* ((directory (temporary-directory))
       (index (progn
                (write-eikon directory "one.eikon" "Same"
                             (format nil "(document~%  ~a~%  ~s)"
                                     (heading-form "Same") "one"))
                (write-eikon directory "two.eikon" "Same"
                             (format nil "(document~%  ~a~%  ~s)"
                                     (heading-form "Same") "two"))
                (wiki-corpus-index (scan-corpus directory)))))
  (with-test ("a shared title alias reports :ambiguous with candidates")
    (multiple-value-bind (page status candidates)
        (wiki-resolve-reference index "same")
      (declare (ignore page))
      (check-equal :ambiguous status)
      (check-equal 2 (length candidates) "both pages are offered"))))

;;; ---------------------------------------------------------------------------
;;; a legacy ;;; header is converted when the page is renamed
;;; ---------------------------------------------------------------------------

(let* ((directory (temporary-directory))
       (path (write-file
              (merge-pathnames "legacy.eikon" directory)
              (format nil ";;; eikonal-version: 1~%;;; eikonal-requires: ~%;;; eikonal-id: legacy~%;;; eikonal-title: Legacy~%(document~%  ~s)~%"
                      "Legacy body.")))
       (result (wiki-rename-page path
                                 (merge-pathnames "legacy-moved.eikon" directory)
                                 :root directory)))
  (with-test ("legacy ;;; header is converted on rename")
    (check-equal "legacy" (getf result :id) "old id is kept")
    (let ((text (uiop:read-file-string
                 (merge-pathnames "legacy-moved.eikon" directory))))
      (check-true (search "(preamble " text)
                  "legacy header becomes a preamble")
      (check-true (search ":id \"legacy\"" text)
                  "id is written into the preamble"))))
