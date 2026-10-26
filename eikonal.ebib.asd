;;;; eikonal.ebib — core system: parser, database, entries, citation protocol.
;;;;
;;;; The core has no editor dependency, by design: eikonal.latex can consume it
;;;; headlessly, and the parser tests run in a plain SBCL image.
(defsystem "eikonal.ebib"
  :license "BSD"
  :description "BibTeX/BibLaTeX database manager for eikonal (core)"
  :version "0.1.0"
  :depends-on ("uiop")
  :serial t
  :components ((:file "packages")
               (:file "bib-ast")
               (:file "bib-reader")
               (:file "bib-writer")
               (:file "bib-key")
               (:file "bib-entry")
               (:file "bib-database")
               (:file "citation"))
  :in-order-to ((test-op (test-op "eikonal.ebib/tests"))))

(defsystem "eikonal.ebib/tests"
  :description "Headless tests for eikonal.ebib"
  :depends-on ("eikonal.ebib")
  :components ((:file "tests/check-ebib"))
  :perform (test-op (operation component)
             (declare (ignore operation component))
             (unless (uiop:symbol-call :ebib.tests :run-tests)
               (error "eikonal.ebib test suite failed"))))
