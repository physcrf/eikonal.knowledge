;;;; eikonal.rag — system definition.
;;;;
;;;; Headless core: tokenizer, chunker, BM25 index, optional vector search, and
;;;; context assembly.  No dependency on the editor, CLIM, or the wiki.
(defsystem "eikonal.rag"
  :license "BSD"
  :version "1.0.0"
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

(defsystem "eikonal.rag/tei"
  :description "TEI/OpenAI-compatible embedder and reranker (optional)"
  :depends-on ("eikonal.rag")
  :components ((:file "tei")))

(defsystem "eikonal.rag/tei-tests"
  :description "Mock-transport tests for the TEI client"
  :depends-on ("eikonal.rag/tei")
  :components ((:file "tests/check-tei"))
  :perform (test-op (operation component)
             (declare (ignore operation component))
             (unless (uiop:symbol-call :eikonal.rag.tei.tests :run-tests)
               (error "eikonal.rag TEI test suite failed"))))
