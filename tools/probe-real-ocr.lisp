;;;; Manual probe: parse the two real OCR READMEs. Not part of make test.
(cl:in-package #:cl-user)
(require :asdf)
(let* ((root (merge-pathnames "../" (or *load-truename* *default-pathname-defaults*)))
       (fasl (merge-pathnames "_fasl/" root)))
  (ensure-directories-exist fasl)
  (asdf:initialize-output-translations
   `(:output-translations (t (,(merge-pathnames "**/*.*" fasl))) :ignore-inherited-configuration))
  (asdf:load-asd (merge-pathnames "eikonal.wiki.asd" root))
  (asdf:load-system "eikonal.wiki"))
(dolist (path '("/home/crf/Nutstore/Math/OCR/README.md"
                "/home/crf/Nutstore/Physics/OCR/README.md"))
  (let ((index (eikonal.wiki:parse-ocr-readme path)))
    (format t "~&== ~a~%format ~a books ~d authors ~d topics ~d groups ~d metadata ~s~%"
            path
            (eikonal.wiki:ocr-index-format index)
            (length (eikonal.wiki:ocr-index-books index))
            (length (eikonal.wiki:ocr-index-authors index))
            (length (eikonal.wiki:ocr-index-topics index))
            (length (eikonal.wiki:ocr-index-groups index))
            (eikonal.wiki:ocr-index-metadata index))
    (dolist (book (subseq (eikonal.wiki:ocr-index-books index) 0 (min 3 (length (eikonal.wiki:ocr-index-books index)))))
      (format t "  book ~a | ~a | ~a | pages ~s | size ~s | lang ~s | level ~s~%"
              (eikonal.wiki:ocr-book-id book)
              (eikonal.wiki:ocr-book-title book)
              (eikonal.wiki:ocr-book-topic book)
              (eikonal.wiki:ocr-book-pages book)
              (eikonal.wiki:ocr-book-size book)
              (eikonal.wiki:ocr-book-language book)
              (eikonal.wiki:ocr-book-level book)))))
