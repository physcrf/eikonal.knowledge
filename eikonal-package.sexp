(:name "ebib"
 :version "0.8.0"
 :api-version 13
 :kind :runtime
 :description "BibTeX/BibLaTeX database manager for eikonal"
 :systems ("eikonal.ebib" "eikonal.ebib.page" "eikonal.ebib.ui")
 :entry-system "eikonal.ebib.ui"
 :requires ()
 :provides (:modes ("ebib-mode" "ebib-entry-mode" "bibtex-mode")
            :file-types ("bib")))
