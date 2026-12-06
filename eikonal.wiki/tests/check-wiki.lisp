;;;; eikonal.wiki — headless test suite.
;;;;
;;;; Run standalone with:
;;;;   sbcl --non-interactive --load tests/run-tests.lisp
;;;; or through ASDF:
;;;;   (asdf:test-system "eikonal.wiki")
(cl:defpackage #:eikonal.wiki.tests
  (:use #:common-lisp #:eikonal.wiki #:eikonal.ingest)
  (:export #:run-tests))

(cl:in-package #:eikonal.wiki.tests)

(defvar *checks* 0)
(defvar *failures* 0)
(defvar *current-test* nil)

(defun tests-directory ()
  (merge-pathnames "tests/"
                   (asdf:system-source-directory "eikonal.wiki")))

(defun temporary-directory ()
  (let ((directory (merge-pathnames "_test-tmp/" (tests-directory))))
    (when (probe-file directory)
      (uiop:delete-directory-tree directory :validate t
                                  :if-does-not-exist :ignore))
    (ensure-directories-exist directory)
    directory))

(defun check-true (value &optional (control "") &rest arguments)
  (incf *checks*)
  (unless value
    (incf *failures*)
    (format t "~&FAIL [~a] " *current-test*)
    (apply #'format t control arguments)
    (terpri))
  value)

(defun check-equal (expected actual &optional (control "") &rest arguments)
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

(defun write-file (path text)
  (ensure-directories-exist path)
  (with-open-file (out path :direction :output :if-exists :supersede
                            :if-does-not-exist :create
                            :external-format :utf-8)
    (write-string text out))
  path)

(defun write-eikon (directory name title body)
  (write-file
   (merge-pathnames name directory)
   (format nil ";;; eikonal-version: 1~%;;; eikonal-requires: ~%;;; eikonal-title: ~a~%~a~%"
           title body)))

(defun heading-form (title &key (level 1) id)
  (format nil "(eikonal.base:block-page :heading (list ~s) :attributes (list :heading-level ~d~@[ :id ~s~]))"
          title level id))

(defun make-corpus-fixture ()
  (let ((directory (temporary-directory)))
    (write-eikon directory "index.eikon" "Index"
                 (format nil "(eikonal.base:document~%  ~a~%  ~s~%  :line~%  ~s)"
                         (heading-form "Index")
                         "See [[Alpha]] and [[Beta#p-2|Beta page]]."
                         "Broken wiki:Missing."))
    (write-eikon directory "alpha.eikon" "Alpha"
                 (format nil "(eikonal.base:document~%  ~a~%  ~s~%  :line~%  ~s)"
                         (heading-form "Alpha")
                         "Alpha body links to [[Beta]]."
                         "wiki:Beta#p-2"))
    (write-eikon directory "beta.eikon" "Beta"
                 (format nil "(eikonal.base:document~%  ~a~%  ~s)"
                         (heading-form "Beta")
                         "Beta body."))
    (write-eikon directory "gamma.eikon" "Gamma"
                 (format nil "(eikonal.base:document~%  ~a~%  ~s~%  :line~%  ~s)"
                         (heading-form "Gamma")
                         "Gamma body links to [[Alpha]]."
                         "wiki:Alpha#p-1"))
    (write-eikon directory "orphan.eikon" "Orphan"
                 (format nil "(eikonal.base:document~%  ~a~%  ~s)"
                         (heading-form "Orphan")
                         "Nobody links here."))
    directory))

(defun find-page (corpus id)
  (wiki-index-page (wiki-corpus-index corpus) id))

;;; ---------------------------------------------------------------------------
;;; Tests
;;; ---------------------------------------------------------------------------

(with-test ("slug keeps CJK and collapses punctuation")
  (check-equal "mathematical-analysis-ii-zorich"
               (wiki-slug "Mathematical Analysis II（Zorich）"))
  (check-equal "不等式-哈代"
               (wiki-slug "不等式（哈代）"))
  (check-equal "page" (wiki-slug "---")))

(with-test ("path id strips extension and keeps directories")
  (check-equal "math/mathematical-analysis-ii"
               (wiki-path-id "math/Mathematical Analysis II.eikon"))
  (check-equal "algebra/group/visual-group-theory"
               (wiki-path-id "algebra/group/Visual Group Theory.md")))

(let* ((directory (make-corpus-fixture))
       (corpus (scan-corpus directory))
       (index (wiki-corpus-index corpus)))
  (with-test ("scan finds every page")
    (check-equal 5 (length (wiki-corpus-pages corpus))))

  (with-test ("titles and anchors come from headings")
    (let ((alpha (find-page corpus "alpha")))
      (check-true alpha "alpha page exists")
      (check-equal "Alpha" (wiki-page-title alpha))
      (check-equal "alpha" (wiki-anchor-id (first (wiki-page-anchors alpha))))
      (check-equal "Alpha" (wiki-anchor-title (first (wiki-page-anchors alpha)))))
    (let ((index-page (find-page corpus "index")))
      (check-equal "Index" (wiki-page-title index-page))))

  (with-test ("link extraction keeps bracket and URI targets")
    (let* ((index-page (find-page corpus "index"))
           (targets (mapcar #'wiki-link-target (wiki-page-links index-page))))
      (check-equal '("Alpha" "Beta" "Missing") targets)
      (let ((beta-link (second (wiki-page-links index-page))))
        (check-equal "p-2" (wiki-link-anchor beta-link))
        (check-equal "Beta page" (wiki-link-label beta-link)))))

  (with-test ("exact, case-insensitive, and fuzzy resolution")
    (multiple-value-bind (page status)
        (wiki-resolve-link index "Alpha")
      (check-true (eq status :ok) "exact id resolves")
      (check-equal "alpha" (wiki-page-id page)))
    (multiple-value-bind (page status)
        (wiki-resolve-link index "alpha")
      (check-true (eq status :ok) "case-insensitive alias resolves")
      (check-equal "alpha" (wiki-page-id page)))
    (multiple-value-bind (page status)
        (wiki-resolve-reference index "Alph" :fuzzy t)
      (check-true (eq status :fuzzy) "unique prefix is a fuzzy match")
      (check-equal "alpha" (wiki-page-id page)))
    (multiple-value-bind (page status)
        (wiki-resolve-link index "Alph")
      (check-true (null page) "exact-only resolution does not fuzzy-match")
      (check-true (eq status :missing) "typo reports :missing"))
    (multiple-value-bind (page status)
        (wiki-resolve-link index "Missing")
      (check-true (null page) "missing target has no page")
      (check-true (eq status :missing) "missing target reports :missing")))

  (with-test ("backlinks include every resolved source")
    (let* ((alpha (find-page corpus "alpha"))
           (sources (mapcar (lambda (entry)
                              (wiki-page-id (car entry)))
                            (wiki-backlinks index alpha))))
      (check-equal '("gamma" "index") (sort (copy-list sources) #'string<))))

  (with-test ("broken links report target and source")
    (let* ((broken (wiki-broken-links index))
           (targets (mapcar (lambda (entry) (wiki-link-target (cdr entry)))
                            broken)))
      (check-true (member "Missing" targets :test #'string=)
                  "Missing is reported as broken")))

  (with-test ("orphans have no incoming links")
    (let ((ids (mapcar #'wiki-page-id (wiki-orphans index))))
      (check-true (member "orphan" ids :test #'string=)
                  "orphan page is listed")
      (check-true (not (member "alpha" ids :test #'string=))
                  "alpha is linked from index and gamma")))

  (with-test ("search ranks title matches first")
    (let ((pages (wiki-search-pages index "Beta")))
      (check-true pages "search returns hits")
      (check-equal "beta" (wiki-page-id (first pages)))))

  (with-test ("snapshot round-trips pages and links")
    (let* ((path (merge-pathnames "snapshot.sexp" directory))
           (written (wiki-write-index index path))
           (loaded (wiki-read-index path)))
      (check-true (probe-file written) "snapshot file exists")
      (check-equal (length (wiki-index-pages index))
                   (length (wiki-index-pages loaded)))
      (let ((alpha (wiki-index-page loaded "alpha")))
        (check-equal "Alpha" (wiki-page-title alpha))
        (check-equal 2 (length (wiki-page-links alpha))))))

  (with-test ("wiki and rag slug rules agree")
    (dolist (text '("Intro" "第一章，绪论" "a  b" "A/B"))
      (check-equal (eikonal.wiki:wiki-slug text)
                   (eikonal.rag::%slug text))))

  (with-test ("ATX headings stop at six hashes")
    (check-equal 2 (eikonal.wiki::%markdown-heading "## two"))
    (check-equal nil (eikonal.wiki::%markdown-heading "####### seven")))

  (with-test ("markdown pages expose headings and page anchors")
    (let* ((path (write-file (merge-pathnames "note.md" directory)
                             (format nil "# Note~%Body [[Alpha]].~%<--- Page Split --->~%second page~%")))
           (page (parse-markdown-page path :root directory)))
      (check-equal "Note" (wiki-page-title page))
      (check-equal '("note" "p-1")
                   (mapcar #'wiki-anchor-id (wiki-page-anchors page)))
      (check-equal "Alpha" (wiki-link-target (first (wiki-page-links page)))))))

(let ((directory (temporary-directory)))
  (write-eikon directory "same1.eikon" "Same"
               (format nil "(eikonal.base:document ~a)"
                       (heading-form "Same")))
  (write-eikon directory "same2.eikon" "Same"
               (format nil "(eikonal.base:document ~a)"
                       (heading-form "Same")))
  (let* ((corpus (scan-corpus directory))
         (index (wiki-corpus-index corpus)))
    (with-test ("ambiguous aliases report candidates")
      (multiple-value-bind (page status candidates)
          (wiki-resolve-link index "Same")
        (declare (ignore page))
        (check-true (eq status :ambiguous) "same title is ambiguous")
        (check-equal 2 (length candidates)
                     "both pages are candidates")))))

(let ((directory (temporary-directory)))
  (write-eikon directory "alpha.eikon" "Alpha"
               (heading-form "Alpha"))
  (write-eikon directory "object.eikon" "Object"
               (format nil "(eikonal.base:document ~a \"See \" (eikonal.hyperlink:hyperlink \"Alpha\" \"wiki:alpha#alpha\") \" now\")"
                       (heading-form "Object")))
  (let* ((corpus (scan-corpus directory))
         (index (wiki-corpus-index corpus))
         (page (wiki-index-page index "object"))
         (link (first (wiki-page-links page))))
    (with-test ("eikon hyperlink objects become link records, not page text")
      (check-true (not (null link)) "object link is extracted")
      (check-equal "alpha" (wiki-link-target link))
      (check-equal "alpha" (wiki-link-anchor link))
      (check-equal "Alpha" (wiki-link-label link))
      (check-equal "alpha#alpha"
                   (format nil "~a#~a"
                           (wiki-link-target link)
                           (wiki-link-anchor link)))
      (check-true (search "See Alpha now" (wiki-page-text page))
                  "link label stays in plain text")
      (check-true (not (search "wiki:" (wiki-page-text page)))
                  "the URL is not appended to page text")
      (check-equal (search "Alpha" (wiki-page-text page) :start2 6)
                   (wiki-link-start link))
      (check-equal (+ (wiki-link-start link) (length "Alpha"))
                   (wiki-link-end link))
      (check-true (null (wiki-broken-links index))
                  "the object link resolves"))))

(defun run-tests ()
  (format t "~&eikonal.wiki: ~d checks" *checks*)
  (if (zerop *failures*)
      (progn (format t ", all passed.~%") t)
      (progn (format t ", ~d failed.~%" *failures*) nil)))
