;;;; eikonal.rag — system definition.
;;;;
;;;; Headless core: tokenizer, chunker, BM25 index, optional vector search, and
;;;; context assembly.  No dependency on the editor, CLIM, or the wiki.
(defsystem "eikonal.rag"
  :license "BSD"
  :version "0.1.0"
  :description "Retrieval, ranking, and context assembly for the eikonal corpus"
  :depends-on ("uiop")
  :serial t
  :components ((:file "packages")
               (:file "tokenize")
               (:file "chunk")
               (:file "index")
               (:file "inverted")
               (:file "store")
               (:file "context"))
  :in-order-to ((test-op (test-op "eikonal.rag/tests"))))

(defsystem "eikonal.rag/tests"
  :description "Headless tests for eikonal.rag"
  :depends-on ("eikonal.rag")
  :components ((:file "tests/check-rag")
               (:file "tests/check-inverted"))
  :perform (test-op (operation component)
             (declare (ignore operation component))
             (unless (uiop:symbol-call :eikonal.rag.tests :run-tests)
               (error "eikonal.rag test suite failed"))))
