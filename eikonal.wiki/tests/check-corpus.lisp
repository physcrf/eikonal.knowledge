;;;; eikonal.wiki — OCR catalog tests.
;;;;
;;;; These fixtures mirror the two hand-maintained README shapes: the Math index
;;;; (author/topic/group tables plus nested file lists) and the Physics index
;;;; (metadata lines plus content preview blocks).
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

(let* ((directory (temporary-directory))
       (math-path (write-math-readme directory))
       (physics-path (write-physics-readme directory))
       (math (parse-catalog-readme math-path))
       (physics (parse-catalog-readme physics-path)))
  (with-test ("math README yields books, authors, topics, and groups")
    (check-equal 2 (length (catalog-index-books math)))
    (let ((book (find "dir/a.md" (catalog-index-books math)
                      :key #'catalog-book-path :test #'string=)))
      (check-true book "first book parsed")
      (check-equal "A" (catalog-book-title book))
      (check-equal "EN" (catalog-book-language book))
      (check-equal "入门" (catalog-book-level book))
      (check-equal 100 (catalog-book-lines book))
      (check-equal 10240 (catalog-book-size book))
      (check-equal 50 (catalog-book-pages book))
      (check-equal "Pub" (catalog-book-publisher book))
      (check-true (search "Chapter 1" (catalog-book-toc book))
                  "TOC captured")
      (check-true (search "Preview A" (catalog-book-preview book))
                  "preview captured"))
    (check-equal 1 (length (catalog-index-authors math)))
    (check-equal "Alice" (catalog-author-name (first (catalog-index-authors math))))
    (check-equal 1 (length (catalog-index-topics math)))
    (check-equal "algebra" (catalog-topic-name (first (catalog-index-topics math))))
    (check-equal 1 (length (catalog-index-groups math)))
    (check-equal '("dir/a.md" "dir/b.md")
                 (catalog-group-paths (first (catalog-index-groups math)))))

  (with-test ("physics README yields metadata and preview")
    (check-equal 1 (length (catalog-index-books physics)))
    (let ((book (first (catalog-index-books physics))))
      (check-equal "computation" (catalog-book-topic book))
      (check-equal 10 (catalog-book-pages book))
      (check-equal 12345 (catalog-book-size book))
      (check-true (search "Preview text" (catalog-book-preview book))
                  "preview block captured"))
    (check-equal 1 (length (catalog-index-topics physics)))
    (check-equal "computation" (catalog-topic-name (first (catalog-index-topics physics)))))

  (with-test ("OCR snapshot round-trips")
    (let* ((path (merge-pathnames "catalog-index.sexp" directory))
           (written (catalog-index-write math path))
           (loaded (catalog-index-read path)))
      (check-true (probe-file written) "snapshot file exists")
      (check-equal (length (catalog-index-books math))
                   (length (catalog-index-books loaded)))
      (check-equal "A" (catalog-book-title (first (catalog-index-books loaded))))))
)
