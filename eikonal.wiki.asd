;;;; eikonal.wiki — system definition.
;;;;
;;;; The core is headless: `uiop` is the only dependency.  A UI/editor system can
;;;; be added later without changing the corpus layer.
(defsystem "eikonal.wiki"
  :license "BSD"
  :version "0.1.0"
  :description "Corpus, page identity, and link graph for the eikonal wiki"
  :depends-on ("uiop")
  :serial t
  :components ((:file "packages")
               (:file "model")
               (:file "parse")
               (:file "index")
               (:file "scan")
               (:file "store"))
  :in-order-to ((test-op (test-op "eikonal.wiki/tests"))))

(defsystem "eikonal.wiki/tests"
  :description "Headless tests for eikonal.wiki"
  :depends-on ("eikonal.wiki")
  :components ((:file "tests/check-wiki"))
  :perform (test-op (operation component)
             (declare (ignore operation component))
             (unless (uiop:symbol-call :eikonal.wiki.tests :run-tests)
               (error "eikonal.wiki test suite failed"))))
