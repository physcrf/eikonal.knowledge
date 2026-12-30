(:name "wiki"
 :version "1.0.0"
 :api-version 15
 :kind :runtime
 :summary "Wiki corpus and navigation layer for eikonal"
 :description "页面身份、链接图、反链、断链与索引快照；不引入新文档格式。"
 :systems ("eikonal.wiki")
 :entry-system "eikonal.wiki"
 :requires ()
 :provides (:link-schemes ("wiki")
            :file-types ("eikon" "md" "markdown")))
