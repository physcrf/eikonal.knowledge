;;;; Shared OCR README fixtures for wiki tests that still exercise navigation
;;;; over an ingested catalog (the parser itself lives in eikonal.ingest).
(cl:in-package #:eikonal.wiki.tests)

(defun lines->string (lines)
  (format nil "~{~a~%~}" lines))

(defun write-math-readme (directory)
  (write-file
   (merge-pathnames "Math/OCR/README.md" directory)
   (lines->string
    '("# OCR test"
      "## METADATA"
      "- total_files: 2"
      "- total_pages: 10"
      "## 作者名索引 (Author Index)"
      "| 作者 | 文件数 | 主要路径 |"
      "|------|--------|----------|"
      "| Alice | 2 | a.md; b.md |"
      "## 主题关键词索引 (Topic Index from TOC)"
      "| 主题 | 文件数 | 示例 |"
      "|------|--------|------|"
      "| algebra | 2 | a.md |"
      "## 关联文件组"
      "### group one"
      "- [A](dir/a.md)"
      "- [B](dir/b.md)"
      "## 完整文件列表"
      "### algebra/  代数"
      "- [A](dir/a.md)"
      "  `[EN] | 入门 | 100L | 10.0KB | ~50p | Pub`"
      "  > TOC: Chapter 1 ..... 1"
      "  > 内容: Preview A"
      "- [B](dir/b.md)"
      "  `[CN] | 中级 | 200L | 20.0KB | ~100p`"))))

(defun write-physics-readme (directory)
  (write-file
   (merge-pathnames "Physics/OCR/README.md" directory)
   (lines->string
    '("# OCR test"
      "## METADATA"
      "- total_files: 1"
      "- total_pages: 10"
      "- base_path: /tmp/OCR"
      "## TOPIC KEYWORDS MAP"
      "- `computation/`: Computational physics (2 files, 752 pages)"
      "## FILE INDEX"
      "### computation/Book.md"
      "- topic: computation"
      "- pages: 10"
      "- size_bytes: 12345"
      "- path: /tmp/OCR/computation/Book.md"
      "- content_preview: |"
      "    Preview text"))))
