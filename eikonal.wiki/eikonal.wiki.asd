;;;; eikonal.wiki — system definition.
;;;;
;;;; Q-D3: wiki now depends on eikonal.markdown + eikonal.math for the common
;;;; Markdown→.eikon conversion (and formula objects); it is no longer UIOP-only.
(defsystem "eikonal.wiki"
  :license "BSD"
  :version "1.0.0"
  :description "Corpus, page identity, and link graph for the eikonal wiki"
  :depends-on ("uiop" "eikonal.markdown" "eikonal.math" "eikonal.page")
  :serial t
  :components ((:file "packages")
               (:file "model")
               (:file "parse")
               (:file "corpus")
               (:file "convert")
               (:file "rename")
               (:file "quality")
               (:file "dedup")
               (:file "pages")
               (:file "index")
               (:file "scan")
               (:file "store"))
  :in-order-to ((test-op (test-op "eikonal.wiki/tests"))))

(defsystem "eikonal.wiki/tests"
  :description "Tests for eikonal.wiki (via eikonal bootstrap; not UIOP-only)"
  :depends-on ("eikonal.wiki" "eikonal.wiki/rag" "eikonal.ingest")
  :components ((:file "tests/check-wiki")
               (:file "tests/check-convert")
               (:file "tests/fixture-readme")
               (:file "tests/check-pages")
               (:file "tests/check-quality")
               (:file "tests/check-dedup")
               (:file "tests/check-rag-bridge")
               (:file "tests/check-answer-page")
               (:file "tests/check-citations")
               (:file "tests/check-backlinks")
               (:file "tests/check-corpus-real")
               (:file "tests/check-rename"))
  :perform (test-op (operation component)
             (declare (ignore operation component))
             (unless (uiop:symbol-call :eikonal.wiki.tests :run-tests)
               (error "eikonal.wiki test suite failed"))))

(defsystem "eikonal.wiki/rag"
  :description "Bridge from wiki pages to eikonal.rag chunks (optional)"
  :depends-on ("eikonal.wiki" "eikonal.rag")
  :components ((:file "rag-bridge")))

(defsystem "eikonal.wiki/ui"
  :description "Editor commands for the wiki/RAG corpus (optional)"
  :depends-on ("eikonal.wiki" "eikonal.wiki/rag"
               "eikonal.api" "eikonal.editor.api" "eikonal.eikon"
               "eikonal.clim")
  :components ((:file "ui")))
