;;;; check-migrate.lisp — NL1.3 .bib import/export/migrate tests.
(cl:defpackage #:ebib.bib.tests
  (:use #:common-lisp)
  (:export #:run-migrate-tests))

(cl:in-package #:ebib.bib.tests)

(defvar *checks* 0)
(defvar *failures* 0)

(defun check-true (value control &rest arguments)
  (incf *checks*)
  (unless value
    (incf *failures*)
    (format t "~&FAIL [bib] ")
    (apply #'format t control arguments)
    (terpri))
  value)

(defun check-equal (expected actual control &rest arguments)
  (check-true (equal expected actual) control arguments))

(defun root ()
  (asdf:system-source-directory "eikonal.ebib"))

(defun fixture (name)
  (merge-pathnames (format nil "tests/fixtures/~a" name) (root)))

(defun tmp-dir ()
  (let ((dir (merge-pathnames "tests/_test-tmp/bib/" (root))))
    (ensure-directories-exist dir)
    dir))

(defun fresh-library (&optional (name "Imported"))
  (ebib.native:make-library :name name))

(defun keys (library)
  (sort (mapcar #'ebib.native:entry-key (ebib.native:library-entries library))
        #'string<))

(defun test-parse ()
  (let* ((text (uiop:read-file-string (fixture "strings.bib")))
         (document (ebib.bib:parse-bibtex text)))
    (check-equal 1 (length (ebib.bib:bibtex-document-entries document))
                 "strings.bib has one entry")
    (let ((entry (first (ebib.bib:bibtex-document-entries document))))
      (check-equal "Communications of the Association for Computing Machinery"
                   (cdr (assoc "journal" (ebib.bib:bibtex-entry-fields entry)
                               :test #'string=))
                   "journal @string concatenation expanded"))
    (check-true (> (ebib.bib:bibtex-document-comments document) 0)
                "comments are counted")
    (check-true (ebib.bib:bibtex-document-preamble document)
                "preamble is kept")))

(defun test-import-crossref ()
  (let* ((library (fresh-library))
         (report (ebib.bib:import-bibtex nil (fixture "crossref.bib") :into library)))
    (check-equal 5 (ebib.bib:import-report-added report) "all five entries imported")
    (check-equal '("child2020" "cycle-a" "cycle-b" "orphan" "parent2020")
                 (keys library) "imported keys")
    (let* ((child (ebib.native:find-entry library "child2020"))
           (relation (find "crossref" (ebib.native:entry-relations child)
                           :key (lambda (relation)
                                  (ebib.native:relation-type relation))
                           :test #'string=)))
      (check-true relation "crossref becomes a relation")
      (check-equal "parent2020"
                   (ebib.native:entry-key
                    (ebib.native:find-entry-by-id library
                                                  (ebib.native:relation-target relation)))
                   "crossref relation points at the parent id"))
    (let ((orphan (ebib.native:find-entry library "orphan")))
      (check-equal "does-not-exist"
                   (ebib.native:entry-field-value orphan "crossref")
                   "missing crossref target keeps the field")
      (check-true (find :missing-crossref-target
                        (ebib.bib:import-report-diagnostics report)
                        :key (lambda (diagnostic)
                               (ebib.bib:bibtex-diagnostic-code diagnostic)))
                  "missing crossref target is diagnosed"))))

(defun test-import-mapping ()
  (let* ((path (merge-pathnames "mapping.bib" (tmp-dir)))
         (library (fresh-library)))
    (with-open-file (out path :direction :output :if-exists :supersede
                              :external-format :utf-8)
      (write-string "@article{k1,
  author = {Doe, Jane},
  title = {Mapping},
  keywords = {nlp, reading; classic},
  annote = {short note},
  file = {paper:files/k1.pdf:pdf},
  custom-field = {kept},
  year = {2020}
}
@misc{k2, title = {Second}}
" out))
    (let ((report (ebib.bib:import-bibtex nil path :into library)))
      (check-equal 2 (ebib.bib:import-report-added report) "two entries imported")
      (let ((entry (ebib.native:find-entry library "k1")))
        (check-equal '("nlp" "reading" "classic") (ebib.native:entry-tags entry)
                     "keywords become tags")
        (check-equal "short note" (ebib.native:entry-notes entry)
                     "annote becomes notes")
        (check-equal 1 (length (ebib.native:entry-attachments entry))
                     "file becomes an attachment")
        (check-equal "files/k1.pdf"
                     (ebib.native:attachment-path
                      (first (ebib.native:entry-attachments entry)))
                     "attachment path")
        (check-equal "kept" (ebib.native:entry-field-value entry "custom-field")
                     "unknown field preserved")
        (check-equal "mapping.bib"
                     (getf (ebib.native:entry-provenance entry) :source)
                     "provenance source")
        (check-equal "k1"
                     (getf (ebib.native:entry-provenance entry) :source-key)
                     "provenance source-key")))))

(defun test-merge-policies ()
  (let ((path (fixture "simple.bib")))
    (dolist (policy '(:suffix :skip :replace))
      (let* ((library (fresh-library))
             (first (ebib.bib:import-bibtex nil path :into library))
             (second (ebib.bib:import-bibtex nil path :into library
                                              :merge-policy policy)))
        (check-equal 3 (ebib.bib:import-report-added first)
                     "first import adds three")
        (ecase policy
          (:suffix
           (check-equal 3 (ebib.bib:import-report-added second)
                        "suffix adds three more")
           (check-equal 6 (length (ebib.native:library-entries library))
                        "suffix keeps both copies"))
          (:skip
           (check-equal 0 (ebib.bib:import-report-added second)
                        "skip adds nothing")
           (check-equal 3 (ebib.bib:import-report-skipped second)
                        "skip counts three"))
          (:replace
           (check-equal 3 (ebib.bib:import-report-updated second)
                        "replace updates three")
           (check-equal 3 (length (ebib.native:library-entries library))
                        "replace keeps three")))))))

(defun test-export-roundtrip ()
  (let* ((library (fresh-library))
         (report (ebib.bib:import-bibtex nil (fixture "simple.bib")
                                         :into library))
         (path (merge-pathnames "roundtrip.bib" (tmp-dir))))
    (check-equal 3 (ebib.bib:import-report-added report) "imported simple.bib")
    (ebib.bib:export-bibtex library path)
    (check-true (probe-file path) "export writes a file")
    (let* ((document (ebib.bib:parse-bibtex (uiop:read-file-string path)))
           (entries (ebib.bib:bibtex-document-entries document)))
      (check-equal 3 (length entries) "re-parsed three entries")
      (let* ((knuth (find "knuth1984" entries :key #'ebib.bib:bibtex-entry-key
                          :test #'string=))
             (fields (ebib.bib:bibtex-entry-fields knuth)))
        (check-equal "Knuth, Donald E." (cdr (assoc "author" fields :test #'string=))
                     "author roundtrips")
        (check-equal "1984" (cdr (assoc "year" fields :test #'string=))
                     "year roundtrips")))
    (let ((second (fresh-library)))
      (ebib.bib:import-bibtex nil path :into second)
      (check-equal (keys library) (keys second)
                   "re-import has the same keys"))))

(defun test-migrate ()
  (let* ((source (merge-pathnames "source/" (tmp-dir)))
         (target (merge-pathnames "migrated.ebib" (tmp-dir)))
         (dry (merge-pathnames "dry.ebib" (tmp-dir))))
    (ensure-directories-exist source)
    (dolist (entry (list (cons "one.bib" (fixture "simple.bib"))
                         (cons "two.bib" (fixture "strings.bib"))))
      (uiop:copy-file (cdr entry) (merge-pathnames (car entry) source)))
    (ignore-errors (delete-file target))
    (ignore-errors (delete-file dry))
    (let ((before (mapcar (lambda (path)
                            (uiop:read-file-string path))
                          (list (merge-pathnames "one.bib" source)
                                (merge-pathnames "two.bib" source)))))
      ;; dry-run：不写目标
      (let ((report (ebib.bib:migrate-bib-files source dry :dry-run t)))
        (check-true (ebib.bib:import-report-dry-run-p
                     (list :dry-run (getf report :dry-run-p)))
                    "dry-run flag")
        (check-true (not (probe-file dry)) "dry-run does not write the target")
        (check-equal 4 (getf report :added) "dry-run reports four entries"))
      ;; 真迁移
      (let ((report (ebib.bib:migrate-bib-files source target :dry-run nil)))
        (check-equal 4 (getf report :added) "migrate adds four entries")
        (check-true (probe-file target) "migrate writes the target")
        (let ((library (ebib.native:load-library target)))
          (check-equal 4 (length (ebib.native:library-entries library))
                       "target has four entries")))
      ;; 幂等：再跑一次全部 skip
      (let ((report (ebib.bib:migrate-bib-files source target :dry-run nil)))
        (check-equal 0 (getf report :added) "second migrate adds nothing")
        (check-equal 4 (getf report :skipped) "second migrate skips four"))
      ;; 源文件不变
      (check-equal before
                   (mapcar (lambda (path) (uiop:read-file-string path))
                           (list (merge-pathnames "one.bib" source)
                                 (merge-pathnames "two.bib" source)))
                   "source .bib files are untouched"))))

(defun run-migrate-tests ()
  (let ((*checks* 0) (*failures* 0))
    (format t "~&eikonal.ebib.bib tests~%")
    (test-parse)
    (test-import-crossref)
    (test-import-mapping)
    (test-merge-policies)
    (test-export-roundtrip)
    (test-migrate)
    (format t "~&~d checks, ~d failure~:p~%" *checks* *failures*)
    (zerop *failures*)))
