;;;; eikonal.wiki — Markdown → `.eikon` conversion.
;;;;
;;;; The OCR layer stays the evidence: each source page becomes a `#p-N` anchor
;;;; in one `.eikon` page, headings keep their hierarchy, and OCR sentence
;;;; artifacts are removed.  Structure/inline conversion is delegated to
;;;; `eikonal.markdown:markdown->eikon` (Q1/Q2); formulas become math objects
;;;; through `eikonal.math:latex-string->node` (Q-D2/Q-D8).
(cl:in-package #:eikonal.wiki)

(defstruct (conversion-result (:constructor make-conversion-result
                                            (&key source destination pages bytes
                                                  status message)))
  source destination pages bytes status message)

(defparameter *catalog-sentence-artifact* "<｜end▁of▁sentence｜>"
  "DeepSeek-OCR sentence separator; it is noise in a page.")

(defun %eikon-heading (title level id)
  (format nil "(eikonal.base:block-page :heading (list ~s) :attributes (list :heading-level ~d :id ~s))"
          title level id))

(defun %write-eikon-header (out title source pages trust &optional id)
  (format out ";;; eikonal-version: 1~%")
  (format out ";;; eikonal-requires: ~%")
  ;; N3：生成页写稳定 `eikonal-id`；文件改名/移动后 id 不变，反链不断。
  (when id
    (format out ";;; eikonal-id: ~a~%" id))
  (format out ";;; eikonal-title: ~a~%" title)
  (format out ";;; eikonal-style: generic~%")
  (format out ";;; eikonal-wiki-source: ~a~%" source)
  (format out ";;; eikonal-wiki-pages: ~d~%" pages)
  (format out ";;; eikonal-wiki-trust: ~a~%" trust)
  (format out ";;; eikonal-wiki-links: none~%"))

(defun %clean-line (line)
  (string-replace-all *catalog-sentence-artifact* "" line))

(defun %unique-heading-id (base used)
  (if (null (gethash base used))
      (progn (setf (gethash base used) t) base)
      (loop for index from 2
            for candidate = (format nil "~a-~d" base index)
            unless (gethash candidate used)
              do (setf (gethash candidate used) t)
                 (return candidate))))

(defun %count-pages (text)
  (1+ (loop with start = 0
            for found = (search "<--- Page Split --->" text :start2 start)
            while found
            count 1
            do (setf start (+ found 18)))))

(defun convert-markdown-page (source destination
                              &key title trust (source-label nil) id)
  "Convert one OCR Markdown file to a `.eikon` page at DESTINATION.

Returns a CONVERSION-RESULT.  The source file is read as UTF-8; the destination
is written atomically through a temporary file in the same directory.  ID, when
given, is written as the stable `eikonal-id` header (N3), so moving the file
later does not change page identity."
  (let* ((text (uiop:read-file-string source :external-format :utf-8))
         (page-count (%count-pages text))
         (title (or title (file-namestring source)))
         (source-label (or source-label (file-namestring source)))
         (temporary (merge-pathnames
                     (format nil ".~a.tmp" (file-namestring destination))
                     (uiop:pathname-directory-pathname destination)))
         (bytes 0))
    (ensure-directories-exist destination)
    (with-open-file (out temporary :direction :output
                                   :if-exists :supersede
                                   :if-does-not-exist :create
                                   :external-format :utf-8)
      (%write-eikon-header out title source-label page-count trust id)
      (write-string "(eikonal.base:document" out)
      (terpri out)
      (let ((page 1)
            (used (make-hash-table :test #'equal))
            (chunks '())
            (current '()))
        ;; 先按 Page Split 切块；每块过一遍 OCR artifact 清洗，再交给 markdown 转换器。
        (dolist (line (uiop:split-string text :separator '(#\Newline)))
          (if (search "<--- Page Split --->" line)
              (progn (push (format nil "~{~a~^~%~}" (nreverse current)) chunks)
                     (setf current '()))
              (push (%clean-line line) current)))
        (push (format nil "~{~a~^~%~}" (nreverse current)) chunks)
        (dolist (chunk (nreverse chunks))
          (format out "  ~a~%" (%eikon-heading (format nil "p. ~d" page)
                                               6 (format nil "p-~d" page)))
          (incf page)
          (write-string
           (eikonal.markdown:markdown->eikon
            chunk
            :math-formatter #'eikonal.math:latex-string->node
            :slug-function (lambda (heading)
                             (%unique-heading-id (wiki-slug heading) used)))
           out))
        (format out ")~%"))
      (setf bytes (with-open-file (in temporary :element-type '(unsigned-byte 8))
                    (file-length in))))
    (uiop:rename-file-overwriting-target temporary destination)
    (make-conversion-result :source source
                            :destination destination
                            :pages page-count
                            :bytes bytes
                            :status :ok)))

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
