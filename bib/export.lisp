;;;; export.lisp — native library → .bib（NL1.3）。
(cl:in-package #:ebib.bib)

(defun %escape-bib-value (value)
  "把裸 `{`/`}` 转义，避免破坏条目边界；其余字符原样（UTF-8）。"
  (with-output-to-string (out)
    (loop for char across value
          do (case char
               (#\{ (write-string "\\{" out))
               (#\} (write-string "\\}" out))
               (t (write-char char out))))))

(defun %entry-key-for-id (library id)
  (let ((entry (find-entry-by-id library id)))
    (and entry (entry-key entry))))

(defun %export-fields (library entry)
  "字段顺序：原字段（去掉 keywords/annote/file/crossref）→ tags/notes/attachments/relations。"
  (let ((fields '()))
    (dolist (field (entry-fields entry))
      (unless (member (field-name field)
                      '("keywords" "annote" "file" "crossref")
                      :test #'string=)
        (push (cons (field-name field) (field-value field)) fields)))
    (when (entry-tags entry)
      (push (cons "keywords" (format nil "~{~a~^, ~}" (entry-tags entry))) fields))
    (when (entry-notes entry)
      (push (cons "annote" (entry-notes entry)) fields))
    (let ((attachments (entry-attachments entry)))
      (when attachments
        (push (cons "file"
                    (format nil "~{~a~^; ~}"
                            (mapcar (lambda (attachment)
                                      (format nil "~@[~a:~]~a~@[:~a~]"
                                              (attachment-label attachment)
                                              (attachment-path attachment)
                                              (attachment-kind attachment)))
                                    attachments)))
              fields)))
    (dolist (relation (entry-relations entry))
      (when (string-equal (or (relation-type relation) "") "crossref")
        (let ((key (%entry-key-for-id library (relation-target relation))))
          (when key (push (cons "crossref" key) fields)))))
    (nreverse fields)))

(defun %write-entry (library entry stream)
  (let ((fields (%export-fields library entry)))
    (format stream "~&@~a{~a,~%" (entry-type entry) (entry-key entry))
    (loop for tail on fields
          for (name . value) = (car tail)
          do (format stream "  ~a = {~a}~:[~;,~]~%"
                     name (%escape-bib-value value) (cdr tail)))
    (format stream "}~%~%")))

(defun export-bibtex (library path &key entries)
  "把 LIBRARY（或 ENTRIES 子集）写成 .bib；返回 PATH。"
  (let ((path (pathname path))
        (entries (or entries (library-entries library))))
    (ensure-directories-exist path)
    (with-open-file (stream path :direction :output :if-exists :supersede
                                  :if-does-not-exist :create
                                  :external-format :utf-8)
      (when (library-preamble library)
        (format stream "@preamble{~a}~%~%" (library-preamble library)))
      (dolist (entry entries)
        (%write-entry library entry stream)))
    path))
