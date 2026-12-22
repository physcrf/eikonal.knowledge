;;;; ebib.bib — BibTeX/BibLaTeX import/export/migration (NL1.3).
;;;; Optional system: the native core (eikonal.ebib) never depends on it.
(cl:defpackage #:ebib.bib
  (:use #:common-lisp #:ebib.native)
  (:export
   ;; parser (exposed for tests/diagnostics)
   #:parse-bibtex #:bibtex-document #:bibtex-document-entries
   #:bibtex-document-strings #:bibtex-document-preamble
   #:bibtex-document-diagnostics #:bibtex-document-comments
   #:bibtex-entry #:bibtex-entry-type #:bibtex-entry-key #:bibtex-entry-fields
   #:bibtex-diagnostic #:bibtex-diagnostic-severity #:bibtex-diagnostic-code
   #:bibtex-diagnostic-message #:bibtex-diagnostic-entry-key

   ;; import / export / migrate
   #:import-bibtex #:import-bibtex-files #:export-bibtex
   #:migrate-bib-files
   #:import-report-added #:import-report-updated #:import-report-skipped
   #:import-report-duplicates #:import-report-diagnostics
   #:import-report-comments-dropped #:import-report-library
   #:import-report-dry-run-p))
