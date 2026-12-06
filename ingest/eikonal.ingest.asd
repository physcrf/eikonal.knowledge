(defsystem "eikonal.ingest"
  :license "BSD"
  :description "OCR corpus ingestion: README catalogs and .eikon conversion"
  :depends-on ("eikonal.wiki" "eikonal.markdown" "eikonal.math")
  :serial t
  :components ((:file "packages")
               (:file "read")
               (:file "convert"))
  :in-order-to ((test-op (test-op "eikonal.ingest"))))
