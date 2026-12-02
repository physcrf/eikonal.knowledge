;;;; eikonal.wiki — package definition.
;;;;
;;;; The core is headless: it scans `.eikon` pages (and, for the OCR corpus,
;;;; Markdown pages), builds a link graph, and answers navigation queries without
;;;; loading the editor or CLIM.  This is the corpus layer described in the
;;;; knowledge-base roadmap; rendering and commands belong to optional UI systems.
(cl:defpackage #:eikonal.wiki
  (:use #:common-lisp)
  (:export
   ;; --- conditions ---------------------------------------------------------
   #:wiki-error
   #:wiki-error-message
   #:wiki-page-error
   #:wiki-page-error-path
   #:wiki-link-error
   #:wiki-link-error-target

   ;; --- data ---------------------------------------------------------------
   #:wiki-anchor
   #:make-wiki-anchor
   #:wiki-anchor-id
   #:wiki-anchor-title
   #:wiki-anchor-level
   #:wiki-anchor-kind

   #:wiki-link
   #:make-wiki-link
   #:wiki-link-raw
   #:wiki-link-target
   #:wiki-link-anchor
   #:wiki-link-label
   #:wiki-link-start
   #:wiki-link-end

   #:wiki-page
   #:make-wiki-page
   #:wiki-page-id
   #:wiki-page-path
   #:wiki-page-title
   #:wiki-page-aliases
   #:wiki-page-anchors
   #:wiki-page-links
   #:wiki-page-fields
   #:wiki-page-text
   #:wiki-page-format
   #:wiki-page-anchor

   #:wiki-corpus
   #:make-wiki-corpus
   #:wiki-corpus-root
   #:wiki-corpus-pages
   #:wiki-corpus-index
   #:wiki-corpus-formats

   #:wiki-index
   #:make-wiki-index
   #:wiki-index-pages
   #:wiki-index-by-id
   #:wiki-index-by-alias

   ;; --- scanning -----------------------------------------------------------
   #:scan-corpus
   #:scan-page
   #:parse-eikon-page
   #:parse-markdown-page
   #:read-page-header
   #:wiki-relative-path

   ;; --- identity and links -------------------------------------------------
   #:wiki-slug
   #:wiki-path-id
   #:wiki-index-page
   #:wiki-index-add-page
   #:make-index-from-pages
   #:wiki-resolve-link
   #:wiki-extract-links

   ;; --- graph queries ------------------------------------------------------
   #:wiki-backlinks
   #:wiki-orphans
   #:wiki-broken-links
   #:wiki-search-pages
   #:wiki-page-plain-text

   ;; --- snapshots ----------------------------------------------------------
   #:wiki-write-index
   #:wiki-read-index
   #:wiki-index-sexp))
