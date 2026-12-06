;;;; eikonal.wiki — OCR catalog reader.
;;;;
;;;; The two OCR trees (Math and Physics) ship a hand-maintained README that is
;;;; already the navigation skeleton: title, path, language, level, line/page
;;;; counts, TOC, preview, authors, topics, and related-file groups.  This file
;;;; turns that README into records; it never opens the book files.
(cl:in-package #:eikonal.wiki)

(defstruct (catalog-book (:constructor make-catalog-book
                                   (&key id title path topic pages size language
                                         level lines toc preview publisher
                                         metadata kind)))
  "One book entry from an OCR README."
  id title path topic pages size language level lines toc preview publisher
  metadata kind)

(defstruct (catalog-author (:constructor make-catalog-author
                                     (&key name count paths)))
  name count paths)

(defstruct (catalog-topic (:constructor make-catalog-topic
                                    (&key name count description)))
  name count description)

(defstruct (catalog-group (:constructor make-catalog-group
                                    (&key name paths)))
  name paths)

(defstruct (catalog-index (:constructor make-catalog-index
                                    (&key format readme root books authors
                                          topics groups metadata)))
  "A parsed OCR catalog."
  format readme root books authors topics groups metadata)

(defun %trim (string)
  (string-trim '(#\Space #\Tab #\Newline #\Return) string))
