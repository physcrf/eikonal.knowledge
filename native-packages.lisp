;;;; ebib.native — 原生 .ebib 文献库（NL1）。
;;;;
;;;; v1 的 EBIB 包/系统仍按 .bib 工作；原生模型先在自己的包里落地，NL1.6 再把
;;;; 公开 API/兼容别名切到 EBIB。这样 NL1.1–NL1.2 可以在不破坏 v1 UI/测试的
;;;; 情况下把 codec、模型、索引和查询做完。
(cl:defpackage #:ebib.native
  (:use #:common-lisp)
  (:export
   ;; conditions
   #:native-error #:native-error-message
   #:native-format-error #:native-format-error-path
   #:native-format-error-line #:native-format-error-column
   #:native-format-error-detail #:native-format-error-limit
   #:native-validation-error #:native-validation-error-path
   #:native-validation-error-problems
   #:native-unknown-format-error #:native-unknown-format-error-found
   #:native-unknown-format-error-supported
   #:native-duplicate-id-error #:native-duplicate-id-error-id
   #:native-duplicate-key-error #:native-duplicate-key-error-key
   #:native-read-only-error #:native-read-only-error-library
   #:native-write-error #:native-write-error-path #:native-write-error-detail
   #:native-external-modification-error
   #:native-external-modification-error-path
   #:native-external-modification-error-expected
   #:native-external-modification-error-actual

   ;; codec
   #:+format-version+ #:+max-file-size+ #:+max-depth+ #:+max-string-length+
   #:read-library-data #:validate-library-form #:write-library-data
   #:library-plist

   ;; library
   #:library #:library-p
   #:library-path #:library-name #:library-id #:library-format-version
   #:library-revision #:library-created #:library-modified
   #:library-settings #:library-strings #:library-preamble
   #:library-collections #:library-saved-searches #:library-entries
   #:library-diagnostics #:library-dirty-p #:library-read-only-p
   #:library-transient-p #:library-extra #:library-disk-revision
   #:library-disk-mtime #:library-database
   #:register-library
   #:make-library #:load-library #:create-library #:save-library
   #:reload-library #:validate-library #:recover-library

   ;; database
   #:database #:database-p #:make-database #:open-library #:close-library
   #:save-all #:database-libraries #:database-find-library
   #:database-default-library #:default-library #:database-diagnostics
   #:library-entry-index #:library-key-index #:library-alias-index
   #:library-type-index #:library-year-index #:library-tag-index
   #:library-collection-index #:library-status-index #:library-text-cache
   #:rebuild-indexes

   ;; entry
   #:entry #:entry-p
   #:entry-id #:entry-key #:entry-type #:entry-fields #:entry-tags
   #:entry-collections #:entry-status #:entry-rating #:entry-added
   #:entry-modified #:entry-read-at #:entry-attachments #:entry-notes
   #:entry-note-file #:entry-relations #:entry-aliases #:entry-provenance
   #:entry-extra #:entry-library #:entry-deleted-p
   #:make-entry #:entry-field #:entry-fields-alist
   #:entry-author #:entry-authors #:entry-year #:entry-title
   #:set-entry-field #:set-entry-fields #:remove-entry-field
   #:set-entry-type #:set-entry-status #:set-entry-rating
   #:set-entry-notes #:add-entry-tag #:remove-entry-tag
   #:add-attachment #:add-relation #:find-entry #:find-entry-by-id
   #:all-entries #:add-entry #:delete-entry #:rename-entry-key

   ;; query / sort
   #:find-entries #:parse-query #:run-query #:sort-entries
   #:saved-searches #:save-search #:delete-search

   ;; collection / attachment / relation / field
   #:collection #:collection-p
   #:collection-id #:collection-name #:collection-parent #:collection-order
   #:attachment #:attachment-p
   #:attachment-id #:attachment-kind #:attachment-path #:attachment-label
   #:attachment-sha256 #:attachment-added
   #:relation #:relation-p #:relation-type #:relation-target
   #:field #:field-p #:field-name #:field-value

   ;; store
   #:store-load #:store-save-library #:store-save-entry #:store-delete-entry
   #:sexp-file-store #:*default-store* #:library-store

   ;; helpers
   #:normalize-key #:valid-entry-key-p #:generate-entry-id
   #:entry-field-value #:diagnostic-message))
