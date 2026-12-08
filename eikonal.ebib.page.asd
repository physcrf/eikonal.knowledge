;;;; eikonal.ebib.page — citations as document objects (`.eikon` inline objects).
;;;;
;;;; This is the object-plugin system for `eikonal.eikon` pages: it turns a
;;;; citation request (keys + pre/post/form) into an inline object with the same
;;;; protocol the link/image/math packages use.  It depends on the ebib core for
;;;; the database and on the editor runtime for the document object protocol.
;;;; The ebib UI depends on this system, never the other way around: the list
;;;; commands that need the UI live in eikonal.ebib.ui.
(defsystem "eikonal.ebib.page"
  :license "BSD"
  :description "Citations as inline document objects for .eikon pages"
  :version "2.0.0"
  :depends-on ("eikonal.ebib"
               "eikonal.api"
               "eikonal.editor.api"
               "eikonal.clim"
               ;; 源码直接引用 document/CLIM 包；eikonal.base 由 eikonal.api
               ;; 的传递依赖带出（EC1 §2.3）。
               "eikonal.document"
               "eikonal.editor")
  :serial t
  :components ((:file "page/packages")
               (:file "page/objects")
               (:file "page/render")
               (:file "page/commands")))
