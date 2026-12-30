(:name "ebib"
 :version "1.0.0"
 :api-version 14
 :kind :runtime
 :description "BibTeX/BibLaTeX database manager for eikonal"
 :systems ("eikonal.ebib" "eikonal.ebib.bib" "eikonal.ebib.page" "eikonal.ebib.ui")
 :entry-system "eikonal.ebib.ui"
 :requires ()
 :provides (:modes ("ebib-mode" "ebib-entry-mode" "bibtex-mode")
            :file-types ("ebib" "bib"))
 :commands (citation-edit
            citation-insert
            com-ebib-add
            com-ebib-cite
            com-ebib-delete
            com-ebib-edit
            com-ebib-entry-cancel
            com-ebib-entry-commit
            com-ebib-add-tag
            com-ebib-apply-search
            com-ebib-attach
            com-ebib-columns
            com-ebib-filter
            com-ebib-mark
            com-ebib-notes
            com-ebib-remove-tag
            com-ebib-save-search
            com-ebib-set-rating
            com-ebib-set-status
            com-ebib-unmark-all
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
