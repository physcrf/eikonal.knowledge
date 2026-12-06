(defpackage #:eikonal.ingest
  (:use #:common-lisp #:eikonal.wiki)
  (:export
   ;; catalog README + snapshots (moved from eikonal.wiki/corpus.lisp)
   #:parse-catalog-readme
   #:catalog-index-sexp
   #:catalog-index-write
   #:catalog-index-from-sexp
   #:catalog-index-read
   #:catalog-book-from-sexp
   #:catalog-library-sexp
   #:catalog-library-write
   #:catalog-library-read
   ;; catalog -> .eikon (moved from eikonal.wiki/convert.lisp)
   #:convert-book
   #:convert-catalog-index
   #:conversion-summary))
