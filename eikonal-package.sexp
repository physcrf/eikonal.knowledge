(:name "ebib"
 :version "0.2.1"
 :api-version 12
 :kind :runtime
 :description "BibTeX/BibLaTeX database manager for eikonal"
 :systems ("eikonal.ebib" "eikonal.ebib.ui")
 :entry-system "eikonal.ebib.ui"
 :requires ()
 :provides (:modes ("ebib-mode" "ebib-entry-mode" "bibtex-mode")
            :file-types ("bib")))
