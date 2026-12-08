;;;; eikonal.ebib.bib — optional BibTeX import/export/migration system (NL1.3).
;;;;
;;;; The native core (eikonal.ebib) never depends on this system: it reads and
;;;; writes .ebib only.  This shell exists from NL1.0 so the dependency
;;;; direction is fixed (bib -> core, never the reverse) and eikonal.latex can
;;;; depend on it during the transition.
;;;;
;;;; NL1.3 fills in the components:
;;;;   (:file "bib/packages") (:file "bib/import") (:file "bib/export")
;;;;   (:file "bib/migrate")
(defsystem "eikonal.ebib.bib"
  :license "BSD"
  :description "BibTeX import/export and migration for eikonal.ebib (optional)"
  :version "2.0.0"
  :depends-on ("eikonal.ebib")
  :components ())
