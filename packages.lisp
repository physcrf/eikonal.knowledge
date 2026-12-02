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
   #:wiki-strip-extension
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


   ;; --- OCR catalog --------------------------------------------------------
   #:ocr-book
   #:make-ocr-book
   #:ocr-book-id
   #:ocr-book-title
   #:ocr-book-path
   #:ocr-book-topic
   #:ocr-book-pages
   #:ocr-book-size
   #:ocr-book-language
   #:ocr-book-level
   #:ocr-book-lines
   #:ocr-book-toc
   #:ocr-book-preview
   #:ocr-book-publisher
   #:ocr-book-metadata
   #:ocr-book-kind

   #:ocr-author
   #:make-ocr-author
   #:ocr-author-name
   #:ocr-author-count
   #:ocr-author-paths

   #:ocr-topic
   #:make-ocr-topic
   #:ocr-topic-name
   #:ocr-topic-count
   #:ocr-topic-description

   #:ocr-group
   #:make-ocr-group
   #:ocr-group-name
   #:ocr-group-paths

   #:ocr-index
   #:make-ocr-index
   #:ocr-index-format
   #:ocr-index-readme
   #:ocr-index-root
   #:ocr-index-books
   #:ocr-index-authors
   #:ocr-index-topics
   #:ocr-index-groups
   #:ocr-index-metadata

   #:parse-ocr-readme
   #:conversion-result
   #:make-conversion-result
   #:conversion-result-source
   #:conversion-result-destination
   #:conversion-result-pages
   #:conversion-result-bytes
   #:conversion-result-status
   #:conversion-result-message
   #:convert-markdown-page
   #:convert-book
   #:convert-ocr-index
   #:conversion-summary
   #:generate-navigation

   ;; --- quality ------------------------------------------------------------
   #:quality-report
   #:make-quality-report
   #:quality-report-source
   #:quality-report-title
   #:quality-report-pages
   #:quality-report-expected-pages
   #:quality-report-min-chars
   #:quality-report-max-chars
   #:quality-report-mean-chars
   #:quality-report-empty-pages
   #:quality-report-duplicate-line-ratio
   #:quality-report-latex-balanced-p
   #:quality-report-brace-balanced-p
   #:quality-report-issues
   #:quality-report-trust
   #:check-markdown-quality
   #:check-book-quality
   #:check-ocr-index
   #:quality-summary
   #:quality-report-sexp
   #:write-quality-report

   ;; --- deduplication ------------------------------------------------------
   #:dedupe-group
   #:make-dedupe-group
   #:dedupe-group-name
   #:dedupe-group-primary
   #:dedupe-group-aliases
   #:dedupe-map
   #:make-dedupe-map
   #:dedupe-map-groups
   #:dedupe-map-by-path
   #:dedupe-index
   #:dedupe-primary-path
   #:dedupe-alias-p
   #:dedupe-map-sexp
   #:write-dedupe-map
   #:read-dedupe-map
   #:ocr-index-sexp
   #:ocr-index-write
   #:ocr-index-read
   #:ocr-index-from-sexp
   #:ocr-library-sexp
   #:ocr-library-write
   #:ocr-library-read

   ;; --- snapshots ----------------------------------------------------------
   #:wiki-write-index
   #:wiki-read-index
   #:wiki-index-sexp))
