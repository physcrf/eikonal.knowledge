;;;; eikonal.rag — package definition.
;;;;
;;;; The core is a headless retrieval layer: tokenize, chunk, index, search, and
;;;; assemble context with citations.  It does not depend on the wiki or the
;;;; editor; a document source is anything that yields text and chunk metadata.
(cl:defpackage #:eikonal.rag
  (:use #:common-lisp)
  (:export
   ;; --- conditions ---------------------------------------------------------
   #:rag-error
   #:rag-error-message

   ;; --- chunks -------------------------------------------------------------
   #:rag-chunk
   #:make-rag-chunk
   #:rag-chunk-id
   #:rag-chunk-source
   #:rag-chunk-title
   #:rag-chunk-anchor
   #:rag-chunk-text
   #:rag-chunk-ordinal
   #:rag-chunk-metadata

   ;; --- index --------------------------------------------------------------
   #:rag-index
   #:make-rag-index
   #:rag-index-chunks
   #:rag-index-df
   #:rag-index-lengths
   #:rag-index-avgdl
   #:rag-index-total
   #:rag-index-vectors

   #:rag-hit
   #:make-rag-hit
   #:rag-hit-chunk
   #:rag-hit-score
   #:rag-hit-source
   #:rag-hit-anchor
   #:rag-hit-title
   #:rag-hit-snippet

   #:rag-inverted-index
   #:make-rag-inverted-index
   #:rag-inverted-index-p
   #:rag-index-count
   #:rag-inverted-index-chunks
   #:rag-inverted-index-postings
   #:rag-inverted-index-lengths
   #:rag-inverted-index-avgdl
   #:rag-inverted-index-total
   #:rag-inverted-index-vectors
   #:rag-build-inverted-index
   #:rag-search-inverted
   #:rag-inverted-index-sexp
   #:rag-save-inverted-index
   #:rag-load-inverted-index

   ;; --- tokenizing and chunking -------------------------------------------
   #:rag-tokenize
   #:rag-chunk-document

   ;; --- indexing and search ------------------------------------------------
   #:rag-build-index
   #:rag-search
   #:rag-search-bm25
   #:rag-search-vector
   #:rag-rrf
   #:rag-cosine

   ;; --- embedders ----------------------------------------------------------
   #:rag-embedder
   #:make-rag-embedder
   #:rag-embedder-function
   #:rag-embed

   ;; --- snapshots ----------------------------------------------------------
   #:rag-index-sexp
   #:rag-save-index
   #:rag-load-index

   ;; --- context ------------------------------------------------------------
   #:rag-context
   #:rag-citations
   #:rag-ask
   #:rag-answer-set-metrics))
