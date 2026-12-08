;;;; eikonal.ebib — headless test suite.
;;;;
;;;; Run standalone with:
;;;;   sbcl --non-interactive --load tests/run-tests.lisp
;;;; or through ASDF:
;;;;   (asdf:test-system "eikonal.ebib")
(cl:defpackage #:ebib.tests
  (:use #:common-lisp #:ebib)
  (:export #:run-tests))

(cl:in-package #:ebib.tests)

(defvar *checks* 0)
(defvar *failures* 0)
(defvar *current-test* nil)

(defun tests-directory ()
  (merge-pathnames "tests/"
                   (asdf:system-source-directory "eikonal.ebib")))

(defun fixture (name)
  (merge-pathnames (format nil "fixtures/~a" name) (tests-directory)))

(defun temporary-directory ()
  (let ((directory (merge-pathnames "_test-tmp/" (tests-directory))))
    (ensure-directories-exist directory)
    directory))

(defun check-true (value control &rest arguments)
  (incf *checks*)
  (unless value
    (incf *failures*)
    (format t "~&FAIL [~a] " *current-test*)
    (apply #'format t control arguments)
    (terpri))
  value)

(defun check-equal (expected actual control &rest arguments)
  (incf *checks*)
  (unless (equal expected actual)
    (incf *failures*)
    (format t "~&FAIL [~a] " *current-test*)
    (apply #'format t control arguments)
    (format t "~%  expected: ~s~%  actual:   ~s~%" expected actual))
  (equal expected actual))

(defmacro with-test ((name) &body body)
  `(let ((*current-test* ,name))
     (handler-case (progn ,@body)
       (error (condition)
         (incf *failures*)
         (format t "~&ERROR [~a] ~a~%" ,name condition)))))

(defun file-octets (path)
  (with-open-file (in path :element-type '(unsigned-byte 8))
    (let ((result (make-array (file-length in)
                              :element-type '(unsigned-byte 8))))
      (read-sequence result in)
      result)))

(defun copy-fixture (name)
  (let* ((source (fixture name))
         (target (merge-pathnames name (temporary-directory))))
    (uiop:copy-file source target)
    target))

(defun fresh-database (&rest names)
  (let ((database (make-bib-database)))
    (dolist (name names)
      (load-file database (copy-fixture name)))
    database))

(defun field-of (entry name &key database)
  (entry-field entry name :database database))

;;; ---------------------------------------------------------------------------
;;; Tests
;;; ---------------------------------------------------------------------------

(defun test-parse-simple ()
  (with-test ("parse simple.bib")
    (let* ((file (read-bib-file (fixture "simple.bib")))
           (entries (bib-file-entries file)))
      (check-equal 3 (length entries) "three entries")
      (check-equal "knuth1984" (bib-entry-key (first entries)) "first key")
      (check-equal "book" (bib-entry-type (second entries)) "second type")
      (check-equal "Knuth, Donald E."
                   (entry-field (first entries) "author") "author")
      (check-equal "1984" (entry-field (first entries) "year") "year")
      (check-equal 0 (length (bib-file-diagnostics file)) "no diagnostics")
      (check-true (string= (uiop:read-file-string (fixture "simple.bib"))
                           (bib-file-text file))
                  "in-memory round-trip"))))

(defun test-round-trip ()
  (with-test ("byte-exact round-trip")
    (dolist (name '("simple.bib" "strings.bib" "crossref.bib" "comments.bib"
                    "biblatex.bib" "empty.bib" "malformed.bib"))
      (let* ((database (make-bib-database))
             (target (copy-fixture name))
             (before (file-octets target)))
        (load-file database target)
        (save-file database target)
        (check-true (equalp before (file-octets target))
                    "~a survives load/save" name)
        (close-database database)))))

(defun test-strings ()
  (with-test ("@string expansion")
    (let* ((file (read-bib-file (fixture "strings.bib")))
           (entry (first (bib-file-entries file))))
      (check-equal "Association for Computing Machinery"
                   (bib-file-string-value file "acm") "acm")
      (check-equal "Communications of the Association for Computing Machinery"
                   (bib-file-string-value file "cacm") "cacm")
      (check-equal "Communications of the Association for Computing Machinery"
                   (entry-field entry "journal") "field expansion")
      (check-equal "Published by Association for Computing Machinery"
                   (entry-field entry "note") "concatenated value")
      (check-equal 1 (length (bib-file-preamble file)) "preamble retained"))))

(defun test-undefined-string ()
  (with-test ("undefined @string")
    (let* ((file (parse-bib-text "@article{k, journal = missing}"))
           (entry (first (bib-file-entries file))))
      (check-equal "missing" (entry-field entry "journal") "macro name kept")
      (check-true (find :undefined-string (bib-file-diagnostics file)
                        :key #'bib-diagnostic-code)
                  "undefined-string diagnostic"))))

(defun test-crossref ()
  (with-test ("crossref")
    (let* ((database (load-database (list (fixture "crossref.bib"))))
           (child (find-entry database "child2020"))
           (parent (find-entry database "parent2020")))
      (check-equal "A Child Paper"
                   (entry-field child "title" :database database)
                   "local title wins")
      (check-equal "Example Press"
                   (entry-field child "publisher" :database database)
                   "inherited publisher")
      (check-equal "2020" (entry-field child "year" :database database)
                   "inherited year")
      (check-equal "1--10" (entry-field child "pages" :database database)
                   "local field wins")
      (check-true (eq parent (entry-crossref child)) "direct parent")
      (let ((orphan (find-entry database "orphan"))
            (cycle-a (find-entry database "cycle-a")))
        (entry-field orphan "year" :database database)
        (entry-field cycle-a "year" :database database))
      (check-true (find :missing-crossref (database-diagnostics database)
                        :key #'bib-diagnostic-code)
                  "missing parent diagnostic")
      (check-true (find :crossref-cycle (database-diagnostics database)
                        :key #'bib-diagnostic-code)
                  "cycle diagnostic")
      (close-database database))))

(defun test-comments ()
  (with-test ("comments")
    (let* ((file (read-bib-file (fixture "comments.bib")))
           (comments (bib-file-comments file)))
      (check-equal 2 (length (bib-file-entries file)) "two entries")
      (check-true (plusp (length comments)) "comment/text items retained")
      (check-true (search "Leading comment" (bib-file-text file))
                  "leading comment in output")
      (check-true (search "Trailing comment" (bib-file-text file))
                  "trailing comment in output"))))

(defun test-biblatex ()
  (with-test ("biblatex fields")
    (let* ((database (load-database (list (fixture "biblatex.bib"))))
           (entry (find-entry database "biblatex-example")))
      (check-equal "Journal of Examples"
                   (entry-field entry "journaltitle" :database database)
                   "journaltitle")
      (check-equal "2021" (entry-year entry :database database)
                   "year from date")
      (check-equal 2 (length (entry-authors entry :database database))
                   "two authors")
      (close-database database))))

(defun test-duplicates ()
  (with-test ("duplicate keys")
    (let* ((database (fresh-database "duplicates-a.bib"
                                     "duplicates-b.bib"))
           (all (find-entry database "shared-key" :all t)))
      (check-equal 2 (length all) "both entries retained")
      (check-equal "duplicates-a.bib"
                   (file-namestring
                    (bib-file-path (bib-entry-file (first all))))
                   "load order decides the default")
      (check-true (find :duplicate-key (database-diagnostics database)
                        :key #'bib-diagnostic-code)
                  "duplicate-key diagnostic")
      (close-database database))))

(defun test-malformed ()
  (with-test ("malformed recovery")
    (let* ((file (read-bib-file (fixture "malformed.bib")))
           (entries (bib-file-entries file)))
      (check-true (plusp (length (bib-file-diagnostics file)))
                  "diagnostics reported")
      (check-true (plusp (length entries)) "entries recovered")
      (check-true (find "good" entries :key #'bib-entry-key :test #'string=)
                  "good entry recovered"))))

(defun test-editing ()
  (with-test ("edit one field")
    (let* ((database (make-bib-database))
           (target (copy-fixture "simple.bib"))
           (file (load-file database target))
           (entry (find-entry database "knuth1984")))
      (set-entry-field entry "title" "Literate Programming (2nd printing)"
                       :database database)
      (check-true (file-dirty-p file) "file dirty after edit")
      (save-file database file)
      (check-true (not (file-dirty-p file)) "file clean after save")
      (let* ((reloaded (read-bib-file target))
             (reloaded-entry (find "knuth1984" (bib-file-entries reloaded)
                                   :key #'bib-entry-key :test #'string=)))
        (check-equal "Literate Programming (2nd printing)"
                     (entry-field reloaded-entry "title") "saved title")
        (check-equal "Lamport, Leslie"
                     (entry-field (second (bib-file-entries reloaded)) "author")
                     "other entry untouched")
        (check-true (search "Addison-Wesley" (uiop:read-file-string target))
                    "other entry bytes survive"))
      (close-database database))))

(defun test-add-and-delete ()
  (with-test ("add and delete entries")
    (let* ((database (make-bib-database))
           (target (copy-fixture "simple.bib"))
           (file (load-file database target)))
      (let ((entry (add-entry database file
                              :type "article"
                              :fields '(("author" . "Doe, Jane")
                                        ("title" . "New Work")
                                        ("year" . "2025")))))
        (check-true (plusp (length (bib-entry-key entry))) "generated key")
        (check-equal "doe2025new" (bib-entry-key entry) "key shape")
        (save-file database file)
        (save-file database file)       ; saving twice must not duplicate
        (let ((reloaded (read-bib-file target)))
          (check-equal 1
                       (count "doe2025new" (bib-file-entries reloaded)
                              :key #'bib-entry-key :test #'string=)
                       "new entry appears once")))
      (let ((lamport (find-entry database "lamport1994")))
        (delete-entry lamport :database database)
        (save-file database file)
        (let ((reloaded (read-bib-file target)))
          (check-true (null (find "lamport1994" (bib-file-entries reloaded)
                                  :key #'bib-entry-key :test #'string=))
                      "deleted entry gone")))
      (close-database database))))

(defun test-key-generation ()
  (with-test ("key generation")
    (let* ((database (load-database (list (fixture "simple.bib"))))
           (knuth (find-entry database "knuth1984")))
      (check-equal "knuth1984literate"
                   (generate-key knuth :database database)
                   "default template")
      (check-equal "knuth1984a"
                   (unique-key database "knuth1984")
                   "suffix")
      (close-database database)))
  (with-test ("key from biblatex")
    (let* ((entry (first (bib-file-entries
                          (read-bib-file (fixture "biblatex.bib")))))
           (database (make-bib-database)))
      (check-equal "muller2021a" (generate-key entry :database database)
                   "accent stripped; date year")
      (close-database database))))

(defun test-rename ()
  (with-test ("rename key")
    (let* ((database (fresh-database "simple.bib"))
           (entry (find-entry database "knuth1984")))
      (check-true
       (handler-case (progn (rename-entry-key entry "lamport1994"
                                             :database database)
                            nil)
         (bib-duplicate-key-error () t))
       "collision signals")
      (rename-entry-key entry "knuth1984b" :database database)
      (check-equal "knuth1984b" (bib-entry-key entry) "renamed")
      (check-true (find-entry database "knuth1984b") "index updated")
      (close-database database))))

(defun test-citations ()
  (with-test ("citation backends")
    (let ((request (make-citation-request :keys '("a" "b"))))
      (check-equal "a,b" (citation-string request :backend :plain)
                   "plain backend"))
    (register-citation-backend
     :test-latex
     :commands '(("cite" . "\\cite")
                 ("citep" . "\\citep")
                 ("nocite" . "\\nocite"))
     :default-command "cite")
    (check-equal "\\cite{a,b}"
                 (citation-string (make-citation-request :keys '("a" "b"))
                                  :backend :test-latex)
                 "command backend")
    (check-equal "\\citep[see][p.~1]{a}"
                 (citation-string (make-citation-request
                                   :keys '("a") :command "citep"
                                   :pre "see" :post "p.~1")
                                  :backend :test-latex)
                 "optional arguments")))

(defun test-diagnostic-locations ()
  (with-test ("diagnostic positions")
    (let* ((file (parse-bib-text (format nil "~%  @article{k, title = {x}~%")))
           (diagnostic (first (bib-file-diagnostics file))))
      (check-true diagnostic "diagnostic exists")
      (check-equal 2 (bib-diagnostic-line diagnostic) "line")
      (check-true (plusp (bib-diagnostic-column diagnostic)) "column"))))

(defun test-save-two-files ()
  (with-test ("save-all")
    (let* ((database (fresh-database "duplicates-a.bib"
                                     "duplicates-b.bib")))
      (check-true (not (database-dirty-p database)) "clean after load")
      (set-entry-field (find-entry database "shared-key") "title" "Changed")
      (check-true (database-dirty-p database) "dirty after edit")
      (save-all database)
      (check-true (not (database-dirty-p database)) "clean after save-all")
      (close-database database))))

;;; ---------------------------------------------------------------------------
;;; Entry point
;;; ---------------------------------------------------------------------------

(defun run-tests ()
  (let ((*checks* 0)
        (*failures* 0)
        (*current-test* nil))
    (format t "~&eikonal.ebib tests~%")
    (test-parse-simple)
    (test-round-trip)
    (test-strings)
    (test-undefined-string)
    (test-crossref)
    (test-comments)
    (test-biblatex)
    (test-duplicates)
    (test-malformed)
    (test-editing)
    (test-add-and-delete)
    (test-key-generation)
    (test-rename)
    (test-citations)
    (test-diagnostic-locations)
    (test-save-two-files)
    ;; NL1.1 native codec/model/save suite (separate counters).
    (unless (ebib.native.tests:run-native-tests)
      (incf *failures*))
    (unless (ebib.native.query-tests:run-query-tests)
      (incf *failures*))
    (unless (ebib.bib.tests:run-migrate-tests)
      (incf *failures*))
    (unless (ebib.compat-tests:run-compat-tests)
      (incf *failures*))
    (unless (ebib.recovery-tests:run-recovery-tests)
      (incf *failures*))
    (format t "~&~d checks, ~d failure~:p~%" *checks* *failures*)
    (zerop *failures*)))
