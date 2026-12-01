(:name "ebib"
 :version "1.0.0"
 :api-version 13
 :kind :runtime
 :description "BibTeX/BibLaTeX database manager for eikonal"
 :systems ("eikonal.ebib" "eikonal.ebib.page" "eikonal.ebib.ui")
 :entry-system "eikonal.ebib.ui"
 :requires ()
 :provides (:modes ("ebib-mode" "ebib-entry-mode" "bibtex-mode")
            :file-types ("bib"))
 :commands (citation-edit
            citation-insert
            com-ebib-add
            com-ebib-cite
            com-ebib-delete
            com-ebib-edit
            com-ebib-entry-cancel
            com-ebib-entry-commit
            com-ebib-filter
            com-ebib-next
            com-ebib-previous
            com-ebib-quit
            com-ebib-reload
            com-ebib-save
            com-ebib-save-all
            com-ebib-sort
            ebib
            ebib-insert-citation
            ebib-open)
)
