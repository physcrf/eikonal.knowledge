;;;; eikonal.ebib.ui — UI system: database list, entry editor, commands.
;;;;
;;;; This system is intentionally separate from EIKONAL.EBIB.  eikonal.latex
;;;; depends on the core only; loading the UI is an editor decision.
(defsystem "eikonal.ebib.ui"
  :license "BSD"
  :description "Ebib UI (database list, entry editor, citation insertion)"
  :version "0.2.0"
  :depends-on ("eikonal.ebib"
               "eikonal.api"
               ;; UI 直接使用 base/CLIM/editor 包。
               "eikonal.base"
               "eikonal.clim"
               "eikonal.editor")
  :serial t
  :components ((:file "ui/packages")
               (:file "ui/ebib-mode")
               (:file "ui/entry-mode")
               (:file "ui/commands")
               (:file "ui/bibtex-mode")))
