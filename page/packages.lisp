;;;; eikonal.ebib.page — package definition.
;;;;
;;;; The object layer only needs the ebib core (database lookup) and the editor
;;;; document-object protocol.  It never depends on eikonal.ebib.ui: the entry
;;;; list and entry editor are UI concerns, wired through *CITATION-OPENER*.
(cl:defpackage #:eikonal.ebib.page
  (:use #:common-lisp)
  (:local-nicknames
   (#:api #:eikonal.editor.api)
   (#:base #:eikonal.base)
   (#:core #:ebib)
   (#:doc #:eikonal.document)
   (#:clim #:eikonal.clim))
  (:export
   ;; 数据
   #:citation-object
   #:citation-object-p
   #:make-citation
   #:citation
   #:citation-keys
   #:citation-pre
   #:citation-post
   #:citation-form
   #:citation-database
   #:citation-set-database
   #:*citation-database-provider*
   #:citation-object-node
   ;; 显示/解析
   #:citation-display-text
   #:citation-display-body
   #:citation-display-numeric-p
   #:citation-reset-display-body
   #:*citation-text-provider*
   #:*citation-entry-resolver*
   #:citation-plain-text
   #:citation-entry-label
   #:citation-missing-keys
   #:citation-resolved-p
   ;; 打开
   #:*citation-opener*
   #:open-citation
   ;; 插入/编辑
   #:insert-citation-into-session
   #:insert-citation-into-buffer
   #:citation-insert
   #:citation-edit
   #:citations-in-document
   #:citation-key-completions))
