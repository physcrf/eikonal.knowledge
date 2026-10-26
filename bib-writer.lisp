;;;; eikonal.ebib — .bib writer.
;;;;
;;;; Round-trip rule: an unmodified file is written from the original source;
;;;; an unmodified entry is written from its own RAW; only dirty entries are
;;;; rebuilt canonically.  This is what makes load → save byte-identical while
;;;; still allowing field edits.
(cl:in-package #:ebib)

;;; ---------------------------------------------------------------------------
;;; Canonical field values
;;; ---------------------------------------------------------------------------

(defun %balanced-braces-p (string)
  "True when every { in STRING has a matching }, ignoring backslash escapes."
  (let ((depth 0)
        (index 0)
        (length (length string)))
    (loop while (< index length)
          do (let ((character (char string index)))
               (cond
                 ((char= character #\\)
                  (incf index 2))
                 ((char= character #\{)
                  (incf depth)
                  (incf index))
                 ((char= character #\})
                  (decf depth)
                  (when (minusp depth) (return-from %balanced-braces-p nil))
                  (incf index))
                 (t (incf index)))))
    (zerop depth)))

(defun %quoted-value (value)
  "Render VALUE as a BibTeX quoted value, escaping embedded double quotes."
  (with-output-to-string (out)
    (write-char #\" out)
    (loop for character across value
          do (when (char= character #\")
               (write-char #\\ out))
             (write-char character out))
    (write-char #\" out)))

(defun %canonical-field-value (field)
  (let ((value (or (bib-field-value field) "")))
    (if (%balanced-braces-p value)
        (format nil "{~a}" value)
        (%quoted-value value))))

(defun %field-value-source (field)
  "The source text to put on the right-hand side of NAME = ...

Unchanged fields keep their original lexical form (braces, quotes, #-concat,
macro names).  Dirty/new fields get the canonical braced form."
  (let ((raw (bib-field-raw field)))
    (if (and (not (bib-field-dirty-p field))
             raw
             (plusp (length raw)))
        raw
        (%canonical-field-value field))))

;;; ---------------------------------------------------------------------------
;;; Canonical entries
;;; ---------------------------------------------------------------------------

(defun %bib-entry-text (entry)
  "Canonical writer for a dirty or newly created entry."
  (with-output-to-string (out)
    (format out "@~a{~a" (or (bib-entry-type entry) "misc") (bib-entry-key entry))
    (let ((fields (remove-if (lambda (field)
                               (zerop (length (bib-field-name field))))
                             (bib-entry-fields entry))))
      (when fields
        (write-char #\, out)
        (loop for field in fields
              for first = t then nil
              do (unless first
                   (write-string "," out))
                 (format out "~%~a = ~a"
                         (string-downcase (bib-field-name field))
                         (%field-value-source field)))))
    (format out "~%}~%")))

(defun %entry-new-p (entry)
  (or (null (bib-entry-raw entry))
      (zerop (length (bib-entry-raw entry)))))

(defun %entry-source (entry)
  (if (or (%entry-new-p entry)
          (bib-entry-dirty-p entry))
      (%bib-entry-text entry)
      (bib-entry-raw entry)))

;;; ---------------------------------------------------------------------------
;;; Whole file
;;; ---------------------------------------------------------------------------

(defun bib-file-text (file)
  "Render FILE's current state as a string.

Every untouched byte comes from BIB-FILE-SOURCE.  Dirty entries are replaced in
place; deleted entries are omitted; new entries are appended at the end."
  (let* ((source (or (bib-file-source file) ""))
         (source-length (length source))
         (body
           (with-output-to-string (out)
             (let ((position 0))
               (dolist (item (bib-file-items file))
                 (let ((start (max 0 (min source-length
                                         (bib-source-item-start item))))
                       (end (max 0 (min source-length
                                       (bib-source-item-end item)))))
                   (when (< position start)
                     (write-string source out :start position :end start))
                   (when (<= start end)
                     (case (bib-source-item-kind item)
                       (:entry
                        (let ((entry (bib-source-item-object item)))
                          (unless (bib-entry-deleted-p entry)
                            (write-string (%entry-source entry) out))))
                       (t
                        (write-string (or (bib-source-item-raw item) "") out))))
                   (setf position (max position end))))
               (when (< position source-length)
                 (write-string source out :start position)))))
         (new-entries
           (loop for entry in (bib-file-entries file)
                 unless (bib-entry-deleted-p entry)
                   when (%entry-new-p entry)
                     collect entry)))
    (if (null new-entries)
        body
        (with-output-to-string (out)
          (write-string body out)
          (unless (or (zerop (length body))
                      (char= (char body (1- (length body))) #\Newline))
            (write-char #\Newline out))
          (loop for entry in new-entries
                for first = t then nil
                do (unless first
                     (write-char #\Newline out))
                   (write-string (%bib-entry-text entry) out))))))

;;; ---------------------------------------------------------------------------
;;; Atomic write
;;; ---------------------------------------------------------------------------

(defun %temporary-bib-path (path)
  (merge-pathnames
   (format nil ".~a.ebib-~d-~d.tmp"
           (or (pathname-name path) "bib")
           (get-universal-time)
           (random 1000000))
   (uiop:pathname-directory-pathname path)))

(defun write-bib-file (file path)
  "Write FILE to PATH atomically (UTF-8, LF inside canonical entries).

The original file is untouched if encoding or writing fails.  Returns PATH.
This function does not clear the file's dirty flag; SAVE-FILE does that after it
has reparsed the saved text."
  (let* ((target (pathname path))
         (text (bib-file-text file))
         (temporary (%temporary-bib-path target)))
    (handler-case
        (progn
          (with-open-file (out temporary
                               :direction :output
                               :if-exists :supersede
                               :if-does-not-exist :create
                               :external-format :utf-8)
            (write-string text out))
          (uiop:rename-file-overwriting-target temporary target))
      (error (condition)
        (ignore-errors (delete-file temporary))
        (error condition)))
    target))
