;;;; eikonal.ebib.ui — UI system: database list, entry editor, commands.
;;;;
;;;; This system is intentionally separate from EIKONAL.EBIB.  eikonal.latex
;;;; depends on the core only; loading the UI is an editor decision.
(defsystem "eikonal.ebib.ui"
  :license "BSD"
  :description "Ebib UI (database list, entry editor, citation insertion)"
  :version "1.0.0"
  :depends-on ("eikonal.ebib"
               ;; NL1.4：UI 读取原生库；.bib 打开走可选导入器。
               "eikonal.ebib.bib"
               "eikonal.ebib.page"
               "eikonal.api"
               "eikonal.editor.api"
               ;; UI 直接使用 CLIM/editor 包；eikonal.base 由 eikonal.api
               ;; 的传递依赖带出（EC1 §2.3）。
               "eikonal.clim"
               "eikonal.editor")
  :serial t
  :components ((:file "ui/packages")
               (:file "ui/ebib-mode")
               (:file "ui/entry-mode")
               (:file "ui/commands")
               (:file "ui/bibtex-mode")))
