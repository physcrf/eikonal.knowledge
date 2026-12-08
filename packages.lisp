;;;; eikonal.ebib — package definition.
;;;;
;;;; The core is deliberately independent of the editor and of CLIM: it can be
;;;; loaded and tested in a plain SBCL image.  EBIB owns the bibliography
;;;; database ("what is in the .bib file?"), not reference formatting.
(cl:defpackage #:ebib
  (:use #:common-lisp)
  (:export
   ;; --- conditions ---------------------------------------------------------
   #:bib-error
   #:bib-error-message
   #:bib-parse-error
   #:bib-parse-error-position
   #:bib-duplicate-key-error
   #:bib-duplicate-key-error-key
   #:bib-undefined-file-error
   #:bib-undefined-file-error-path

   ;; --- diagnostics --------------------------------------------------------
   #:bib-diagnostic
   #:make-bib-diagnostic
   #:bib-diagnostic-severity
   #:bib-diagnostic-code
   #:bib-diagnostic-message
   #:bib-diagnostic-file
   #:bib-diagnostic-entry-key
   #:bib-diagnostic-start
   #:bib-diagnostic-end
   #:bib-diagnostic-line
   #:bib-diagnostic-column
   #:add-diagnostic
   #:file-diagnostics
   #:database-diagnostics

   ;; --- source items -------------------------------------------------------
   #:bib-source-item
   #:make-bib-source-item
   #:bib-source-item-kind
   #:bib-source-item-raw
   #:bib-source-item-start
   #:bib-source-item-end
   #:bib-source-item-object

   ;; --- file ---------------------------------------------------------------
   #:bib-file
   #:make-bib-file
   #:bib-file-path
   #:bib-file-source
   #:bib-file-entries
   #:bib-file-native-library
   #:bib-file-strings
   #:bib-file-preamble
   #:bib-file-comments
   #:bib-file-diagnostics
   #:bib-file-dirty-p
   #:bib-file-items
   #:bib-file-database
   #:bib-file-string-value
   #:file-dirty-p

   ;; --- entry --------------------------------------------------------------
   #:bib-entry
   #:make-bib-entry
   #:bib-entry-key
   #:bib-entry-type
   #:bib-entry-fields
   #:bib-entry-raw
   #:bib-entry-start
   #:bib-entry-end
   #:bib-entry-dirty-p
   #:bib-entry-crossref
   #:bib-entry-file
   #:bib-entry-deleted-p
   #:entry-field-object
   #:entry-field
   #:entry-fields
   #:entry-has-field-p
   #:set-entry-field
   #:set-entry-fields
   #:remove-entry-field
   #:set-entry-type
   #:rename-entry-key
   #:add-entry
   #:delete-entry
   #:entry-summary
   #:entry-authors
   #:entry-author
   #:entry-year
   #:entry-title
   #:entry-crossref
   #:entry-crossref-key
   #:entry-key

   ;; --- field --------------------------------------------------------------
   #:bib-field
   #:make-bib-field
   #:bib-field-name
   #:bib-field-value
   #:bib-field-raw
   #:bib-field-style
   #:bib-field-start
   #:bib-field-end
   #:bib-field-dirty-p

   ;; --- string -------------------------------------------------------------
   #:bib-string
   #:make-bib-string
   #:bib-string-name
   #:bib-string-value
   #:bib-string-raw
   #:bib-string-start
   #:bib-string-end

   ;; --- reader / writer ----------------------------------------------------
   #:parse-bib-text
   #:read-bib-file
   #:bib-file-text
   #:write-bib-file

   ;; --- database -----------------------------------------------------------
   #:bib-database
   #:make-bib-database
   #:*default-database*
   #:*default-bib-file*
   #:default-bib-file-pathname
   #:current-database
   #:ensure-database
   #:database-files
   #:database-index
   #:database-file-index
   #:database-dirty-p
   #:load-database
   #:load-file
   #:load-files
   #:find-file
   #:reload-file
   #:save-file
   #:save-all
   #:close-file
   #:close-database
   #:all-entries
   #:find-entry
   #:find-entries
   #:entry-keys
   #:reindex-database

   ;; --- citation keys ------------------------------------------------------
   #:generate-key
   #:unique-key
   #:*bib-key-template*

   ;; --- citations ----------------------------------------------------------
   #:citation-request
   #:make-citation-request
   #:citation-request-keys
   #:citation-request-command
   #:citation-request-pre
   #:citation-request-post
   #:citation-backend
   #:make-citation-backend
   #:citation-backend-name
   #:citation-backend-commands
   #:citation-backend-formatter
   #:citation-backend-default-command
   #:register-citation-backend
   #:find-citation-backend
   #:list-citation-backends
   #:remove-citation-backend
   #:format-citation
   #:citation-string
   #:make-command-citation-formatter
   #:*plain-citation-backend-name*))
