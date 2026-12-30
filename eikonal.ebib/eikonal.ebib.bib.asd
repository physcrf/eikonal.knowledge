;;;; eikonal.ebib.bib — optional BibTeX import/export/migration system (NL1.3).
;;;;
;;;; Depends on the native core (eikonal.ebib) and on the core's existing
;;;; bib reader for now: NL1.6 moves that reader here and removes it from the
;;;; core.  The public EBIB.BIB API below does not change when that happens.
(defsystem "eikonal.ebib.bib"
  :license "BSD"
  :description "BibTeX import/export and migration for eikonal.ebib (optional)"
  :version "1.0.0"
  :depends-on ("eikonal.ebib")
  :serial t
  :components ((:file "bib/packages")
               (:file "bib/read")
               (:file "bib/import")
               (:file "bib/export")
               (:file "bib/migrate"))
  :in-order-to ((test-op (test-op "eikonal.ebib.bib/tests"))))

(defsystem "eikonal.ebib.bib/tests"
  :description "Headless tests for eikonal.ebib.bib"
  :depends-on ("eikonal.ebib.bib")
  :components ((:file "tests/check-migrate"))
  :perform (test-op (operation component)
             (declare (ignore operation component))
             (unless (uiop:symbol-call :ebib.bib.tests :run-migrate-tests)
               (error "eikonal.ebib.bib test suite failed"))))
