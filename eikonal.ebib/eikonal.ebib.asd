;;;; eikonal.ebib — core system: parser, database, entries, citation protocol.
;;;;
;;;; The core has no editor dependency, by design: eikonal.latex can consume it
;;;; headlessly, and the parser tests run in a plain SBCL image.
(defsystem "eikonal.ebib"
  :license "BSD"
  :description "BibTeX/BibLaTeX database manager for eikonal (core)"
  :version "1.0.0"
  :depends-on ("uiop")
  :serial t
  :components ((:file "packages")
               ;; NL1: native .ebib library (model/codec/atomic save).  It lives
               ;; in its own package until NL1.6 flips the public EBIB API.
               (:file "native-packages")
               (:file "sexp")
               (:file "library")
               (:file "index")
               (:file "entry")
               (:file "database")
               (:file "query")
               (:file "store")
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
  ;; Tests may use the optional .bib system; the core itself still does not.
  :depends-on ("eikonal.ebib" "eikonal.ebib.bib/tests")
  :components ((:file "tests/check-native")
               (:file "tests/check-query")
               (:file "tests/check-compat")
               (:file "tests/check-recovery")
               (:file "tests/check-ebib"))
  :perform (test-op (operation component)
             (declare (ignore operation component))
             (unless (uiop:symbol-call :ebib.tests :run-tests)
               (error "eikonal.ebib test suite failed"))))
