;;;; read.lisp — BibTeX parser adapter for import (NL1.3).
;;;;
;;;; Reuses the core's tested `EBIB:PARSE-BIB-TEXT` reader for now: NL1.6 moves
;;;; that reader into this system (bib/reader.lisp) and removes it from the
;;;; core; the EBIB.BIB API below stays the same.  Import only needs the
;;;; expanded (type, key, ordered fields) view, which this adapter exposes.
(cl:in-package #:ebib.bib)

(defstruct (bibtex-entry (:constructor make-bibtex-entry (type key fields)))
  type key fields)

(defstruct (bibtex-document (:constructor make-bibtex-document
                                (&key entries strings preamble diagnostics comments)))
  (entries nil)
  (strings nil)
  (preamble nil)
  (diagnostics nil)
  (comments 0))

(defstruct (bibtex-diagnostic (:constructor make-bibtex-diagnostic
                                  (severity code message &key entry-key)))
  severity code message entry-key)

(defun parse-bibtex (text)
  "解析 .bib 文本，返回 BIBTEX-DOCUMENT（entries 按源顺序）。

底层 `EBIB:PARSE-BIB-TEXT` 已经是 total 的：坏构造进 diagnostics，不 signal。
这里把 bib-file/bib-entry/bib-field 投影成导入层的小结构。"
  (check-type text string)
  (let* ((file (ebib:parse-bib-text text))
         (entries
           (loop for entry in (reverse (ebib:bib-file-entries file))
                 collect (make-bibtex-entry
                          (string-downcase (ebib:bib-entry-type entry))
                          (ebib:bib-entry-key entry)
                          (loop for field in (ebib:bib-entry-fields entry)
                                collect (cons (string-downcase
                                               (ebib:bib-field-name field))
                                              (ebib:bib-field-value field))))))
         (strings
           (loop for key being the hash-keys of (ebib:bib-file-strings file)
                   using (hash-value value)
                 collect (cons (string-downcase key) value)))
         (diagnostics
           (loop for diagnostic in (ebib:bib-file-diagnostics file)
                 collect (make-bibtex-diagnostic
                          (if (eq (ebib:bib-diagnostic-severity diagnostic) :error)
                              :error :warning)
                          (ebib:bib-diagnostic-code diagnostic)
                          (ebib:bib-diagnostic-message diagnostic)
                          :entry-key (ebib:bib-diagnostic-entry-key diagnostic)))))
    (make-bibtex-document
     :entries entries
     :strings strings
     :preamble (ebib:bib-file-preamble file)
     :diagnostics diagnostics
     :comments (length (ebib:bib-file-comments file)))))
