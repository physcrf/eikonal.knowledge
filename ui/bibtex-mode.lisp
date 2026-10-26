;;;; eikonal.ebib.ui — plain .bib file editing.
;;;;
;;;; The entry list is a database view, not a replacement for editing the source
;;;; file.  A .bib file opens in bibtex-mode with ordinary text editing.
(cl:in-package #:eikonal.ebib.ui)

(define-mode bibtex-mode
    (:description "BibTeX"
     :lighter "BibTeX"
     :command-table 'fundamental-table
     :comment-syntax "% ")
  nil)

(define-file-type ("bib") bibtex-mode)
