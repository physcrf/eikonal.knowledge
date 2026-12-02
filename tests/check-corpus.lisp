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
       (math (parse-ocr-readme math-path))
       (physics (parse-ocr-readme physics-path)))
  (with-test ("math README yields books, authors, topics, and groups")
    (check-equal 2 (length (ocr-index-books math)))
    (let ((book (find "dir/a.md" (ocr-index-books math)
                      :key #'ocr-book-path :test #'string=)))
      (check-true book "first book parsed")
      (check-equal "A" (ocr-book-title book))
      (check-equal "EN" (ocr-book-language book))
      (check-equal "入门" (ocr-book-level book))
      (check-equal 100 (ocr-book-lines book))
      (check-equal 10240 (ocr-book-size book))
      (check-equal 50 (ocr-book-pages book))
      (check-equal "Pub" (ocr-book-publisher book))
      (check-true (search "Chapter 1" (ocr-book-toc book))
                  "TOC captured")
      (check-true (search "Preview A" (ocr-book-preview book))
                  "preview captured"))
    (check-equal 1 (length (ocr-index-authors math)))
    (check-equal "Alice" (ocr-author-name (first (ocr-index-authors math))))
    (check-equal 1 (length (ocr-index-topics math)))
    (check-equal "algebra" (ocr-topic-name (first (ocr-index-topics math))))
    (check-equal 1 (length (ocr-index-groups math)))
    (check-equal '("dir/a.md" "dir/b.md")
                 (ocr-group-paths (first (ocr-index-groups math)))))

  (with-test ("physics README yields metadata and preview")
    (check-equal 1 (length (ocr-index-books physics)))
    (let ((book (first (ocr-index-books physics))))
      (check-equal "computation" (ocr-book-topic book))
      (check-equal 10 (ocr-book-pages book))
      (check-equal 12345 (ocr-book-size book))
      (check-true (search "Preview text" (ocr-book-preview book))
                  "preview block captured"))
    (check-equal 1 (length (ocr-index-topics physics)))
    (check-equal "computation" (ocr-topic-name (first (ocr-index-topics physics)))))

  (with-test ("OCR snapshot round-trips")
    (let* ((path (merge-pathnames "ocr-index.sexp" directory))
           (written (ocr-index-write math path))
           (loaded (ocr-index-read path)))
      (check-true (probe-file written) "snapshot file exists")
      (check-equal (length (ocr-index-books math))
                   (length (ocr-index-books loaded)))
      (check-equal "A" (ocr-book-title (first (ocr-index-books loaded))))))
)
