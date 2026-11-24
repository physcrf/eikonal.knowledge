;;;; eikonal.ebib.ui — package definition.
;;;;
;;;; The UI is deliberately a separate system from EIKONAL.EBIB: the LaTeX
;;;; package depends on the core only, never on buffers, modes or commands.
(cl:defpackage #:eikonal.ebib.ui
  (:use #:common-lisp #:eikonal.editor.api)
  (:local-nicknames
   (#:core #:ebib)
   (#:clim #:eikonal.clim)
   (#:editor #:eikonal.editor.base)
   (#:edit #:eikonal.text.editing)
   (#:base #:eikonal.base)
   (#:frame #:eikonal.esclados.frame)
   (#:mini #:eikonal.esclados.minibuffer)
   (#:utils #:eikonal.esclados.utils))
  (:export
   #:ebib
   #:ebib-open
   #:ebib-mode
   #:ebib-entry-mode
   #:bibtex-mode
   #:ebib-refresh-buffer
   #:refresh-ebib-buffer
   #:current-ebib-entry))
