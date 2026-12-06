;;;; eikonal.ingest — catalog → .eikon conversion (Q3 step 2).
;;;;
;;;; Moved from eikonal.wiki/convert.lisp; the generic page writer
;;;; CONVERT-MARKDOWN-PAGE stays in wiki and is called here.
(cl:in-package #:eikonal.ingest)

(defun convert-book (book readme-root output-root &key trust library)
  "Convert one OCR-BOOK from README-ROOT into OUTPUT-ROOT.

The destination mirrors the source path with an `.eikon` extension.  LIBRARY
(`"math"` / `"physics"`) is prefixed to the generated stable id because the OCR
book path usually omits it."
  (let* ((source (merge-pathnames (catalog-book-path book) readme-root))
         (relative (wiki-strip-extension (catalog-book-path book)))
         (destination (merge-pathnames (format nil "~a.eikon" relative)
                                       output-root)))
    (if (probe-file source)
        (handler-case
            (convert-markdown-page source destination
                                   :title (catalog-book-title book)
                                   :trust (or trust "single-source")
                                   :source-label (catalog-book-path book)
                                   ;; id 与「在 corpus/sources/<library>/ 下的
                                   ;; path id」一致（OCR 的 book-path 通常不带
                                   ;; library 段，必须自己补）；之后移动文件仍按
                                   ;; 这个 id 解析旧链接。
                                   :id (if library
                                           (format nil "sources/~a/~a"
                                                   library
                                                   (wiki-path-id relative))
                                           (format nil "sources/~a"
                                                   (wiki-path-id relative))))
          (error (condition)
            (make-conversion-result :source source
                                    :destination destination
                                    :status :error
                                    :message (princ-to-string condition))))
        (make-conversion-result :source source
                                :destination destination
                                :status :missing
                                :message "source file is not present"))))

(defun convert-catalog-index (index output-root &key (limit nil) (trust nil))
  "Convert every book in INDEX; return the list of results.

LIMIT is useful for a sample run; NIL means all books."
  (let ((books (catalog-index-books index))
        (library (string-downcase (symbol-name (catalog-index-format index))))
        (results '()))
    (when limit (setf books (subseq books 0 (min limit (length books)))))
    (dolist (book books)
      (push (convert-book book (catalog-index-root index) output-root
                          :trust trust :library library)
            results))
    (nreverse results)))

(defun conversion-summary (results)
  "Count results by status."
  (let ((summary (make-hash-table :test #'equal)))
    (dolist (result results)
      (incf (gethash (conversion-result-status result) summary 0)))
    summary))
