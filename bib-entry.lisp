;;;; eikonal.ebib — entries, field access, crossref and small queries.
(cl:in-package #:ebib)

;;; ---------------------------------------------------------------------------
;;; Field lookup
;;; ---------------------------------------------------------------------------

(defun entry-field-object (entry name)
  "The last local field named NAME (BibTeX's last-one-wins rule), or NIL."
  (find (string-downcase (string name)) (bib-entry-fields entry)
        :key #'bib-field-name :test #'string= :from-end t))

(defun entry-has-field-p (entry name)
  (not (null (entry-field-object entry name))))

(defun entry-fields (entry)
  "Local fields of ENTRY, in file order."
  (bib-entry-fields entry))

(defun entry-crossref-key (entry)
  "The crossref target named by ENTRY, or NIL."
  (let ((field (entry-field-object entry "crossref")))
    (when field
      (let ((value (string-trim '(#\Space #\Tab #\Newline #\Return)
                                (bib-field-value field))))
        (unless (zerop (length value))
          value)))))

;;; ---------------------------------------------------------------------------
;;; crossref resolution
;;; ---------------------------------------------------------------------------

(defun %file-database (entry)
  (let ((file (bib-entry-file entry)))
    (and file (bib-file-database file))))

(defun %find-entry-by-key (database key &optional preferred-file)
  "Prefer PREFERRED-FILE, then the database's file load order."
  (let ((key (string key)))
    (or (and preferred-file
             (find key (bib-file-entries preferred-file)
                   :key #'bib-entry-key :test #'string=))
        (and database
             (let ((entries (gethash key (bib-database-index database))))
               (first entries)))
        (and (not database)
             preferred-file
             (find key (bib-file-entries preferred-file)
                   :key #'bib-entry-key :test #'string=)))))

(defun entry-crossref (entry &key database)
  "Resolve ENTRY's direct crossref parent.

Missing parents are a warning, not an error; the entry itself remains usable.
The result is cached on the entry until the database is re-indexed."
  (or (bib-entry-crossref entry)
      (let* ((database (or database (%file-database entry)))
             (key (entry-crossref-key entry)))
        (when key
          (let ((parent (%find-entry-by-key database key (bib-entry-file entry))))
            (cond
              (parent
               (setf (bib-entry-crossref entry) parent))
              (t
               (add-diagnostic (bib-entry-file entry) :warning :missing-crossref
                               (format nil "crossref target ~s does not exist" key)
                               :entry-key (bib-entry-key entry)
                               :start (or (let ((field (entry-field-object
                                                        entry "crossref")))
                                            (and field (bib-field-start field)))
                                          0))
               nil)))))))

;;; ---------------------------------------------------------------------------
;;; Inherited field lookup
;;; ---------------------------------------------------------------------------

(defun %entry-field (entry name inherit database seen)
  (let ((field (entry-field-object entry name)))
    (if field
        (values (bib-field-value field) field)
        (when inherit
          (let ((parent (entry-crossref entry :database database)))
            (when parent
              (cond
                ((member parent seen :test #'eq)
                 (add-diagnostic (bib-entry-file entry) :error :crossref-cycle
                                 (format nil "crossref cycle through ~s"
                                         (bib-entry-key parent))
                                 :entry-key (bib-entry-key entry)
                                 :start (bib-entry-start entry))
                 (values nil nil))
                (t
                 (%entry-field parent name t database
                               (cons entry seen))))))))))

(defun entry-field (entry name &key (inherit t) database)
  "Value of field NAME in ENTRY.

With INHERIT (the default) a missing field is looked up through crossref.  The
second value is the BIB-FIELD object that supplied the value, or NIL."
  (%entry-field entry (string-downcase (string name))
                inherit (or database (%file-database entry)) nil))

;;; ---------------------------------------------------------------------------
;;; Editing
;;; ---------------------------------------------------------------------------

(defun %touch-entry (entry)
  (setf (bib-entry-dirty-p entry) t)
  (let* ((file (bib-entry-file entry))
         (database (and file (bib-file-database file))))
    (when file (setf (bib-file-dirty-p file) t))
    (when database (setf (bib-database-dirty-p database) t)))
  entry)

(defun set-entry-field (entry name value &key database)
  "Set NAME to VALUE on ENTRY, creating the field (appended last) if needed.

NAME is normalized to lower case.  VALUE is coerced with PRINC-TO-STRING.
Returns VALUE.  Use REMOVE-ENTRY-FIELD to remove one.  DATABASE is accepted for
symmetry with ENTRY-FIELD; the entry already knows its database."
  (declare (ignore database))
  (let* ((name (string-downcase (string name)))
         (value (if (stringp value) value (princ-to-string value)))
         (field (entry-field-object entry name)))
    (if field
        (progn
          (setf (bib-field-value field) value
                (bib-field-dirty-p field) t)
          (%touch-entry entry))
        (progn
          (setf (bib-entry-fields entry)
                (append (bib-entry-fields entry)
                        (list (make-bib-field
                               :name name
                               :value value
                               :style :braced
                               :dirty-p t))))
          (%touch-entry entry)))
    value))

(defun set-entry-fields (entry fields)
  "Replace ENTRY's local fields with FIELDS, an ordered alist (NAME . VALUE).

Unlike repeated SET-ENTRY-FIELD calls this preserves the order typed in the entry
editor and can drop fields in one step.  Every field becomes dirty so the
canonical writer will render it."
  (setf (bib-entry-fields entry)
        (loop for (name . value) in fields
              collect (make-bib-field
                       :name (string-downcase (string name))
                       :value (if (stringp value) value (princ-to-string value))
                       :style :braced
                       :dirty-p t)))
  (%touch-entry entry)
  entry)

(defun remove-entry-field (entry name)
  "Remove every local field named NAME.  Returns T when something was removed."
  (let* ((name (string-downcase (string name)))
         (fields (bib-entry-fields entry))
         (remaining (remove name fields :key #'bib-field-name :test #'string=)))
    (if (= (length remaining) (length fields))
        nil
        (progn
          (setf (bib-entry-fields entry) remaining)
          (%touch-entry entry)
          t))))

(defun set-entry-type (entry type)
  (let ((type (string-downcase (string type))))
    (unless (string= type (bib-entry-type entry))
      (setf (bib-entry-type entry) type)
      (%touch-entry entry))
    type))

(defun rename-entry-key (entry new-key &key database (if-duplicate :error))
  "Change ENTRY's citation key.

IF-DUPLICATE is :ERROR (default), :SUFFIX, or :ALLOW.  A key collision is checked
against the whole database, not just the entry's own file."
  (let* ((new-key (string new-key))
         (database (or database (%file-database entry)))
         (conflict (and database
                        (remove entry (gethash new-key
                                               (bib-database-index database))
                                :test #'eq))))
    (when (and conflict (eq if-duplicate :error))
      (error 'bib-duplicate-key-error
             :message "Citation key already exists"
             :key new-key))
    (when (and conflict (eq if-duplicate :suffix))
      (setf new-key (unique-key database new-key :except entry)))
    (setf (bib-entry-key entry) new-key)
    (%touch-entry entry)
    (when database (reindex-database database))
    new-key))

;;; ---------------------------------------------------------------------------
;;; Adding / deleting
;;; ---------------------------------------------------------------------------

(defun %normalize-entry-fields (fields)
  "Accept an alist, a plist, or a list of BIB-FIELDs."
  (cond
    ((null fields) nil)
    ((every (lambda (item) (typep item 'bib-field)) fields) fields)
    ((and (consp (first fields))
          (not (keywordp (first fields))))
     (loop for (name . value) in fields
           collect (make-bib-field :name (string-downcase (string name))
                                   :value (if (stringp value)
                                              value
                                              (princ-to-string value))
                                   :style :braced :dirty-p t)))
    (t
     (loop for (name value) on fields by #'cddr
           collect (make-bib-field :name (string-downcase (string name))
                                   :value (if (stringp value)
                                              value
                                              (princ-to-string value))
                                   :style :braced :dirty-p t)))))

(defun add-entry (database file &key key type (fields nil) (if-duplicate :allow))
  "Add a new entry to FILE (a BIB-FILE object).

KEY is generated with GENERATE-KEY when NIL.  FIELDS accepts an alist
\((\"author\" . \"...\") ...), a plist (:author \"...\" :year \"1984\"), or a list
of BIB-FIELDs.  Returns the new BIB-ENTRY."
  (let* ((file (if (typep file 'bib-file)
                   file
                   (find-file database file)))
         (entry (make-bib-entry
                 :key (or key "")
                 :type (string-downcase (string (or type "misc")))
                 :fields (%normalize-entry-fields fields)
                 :raw ""
                 :start 0
                 :end 0
                 :file file
                 :dirty-p t)))
    (unless key
      (setf (bib-entry-key entry) (generate-key entry :database database)))
    (let ((conflict (and database
                         (gethash (bib-entry-key entry)
                                  (bib-database-index database)))))
      (case if-duplicate
        (:error
         (when conflict
           (error 'bib-duplicate-key-error
                  :message "Citation key already exists"
                  :key (bib-entry-key entry))))
        (:suffix
         (when conflict
           (setf (bib-entry-key entry)
                 (unique-key database (bib-entry-key entry)))))
        (t nil)))
    (setf (bib-entry-fields entry)
          (mapcar (lambda (field)
                    (setf (bib-field-dirty-p field) t)
                    field)
                  (bib-entry-fields entry)))
    (setf (bib-entry-file entry) file
          (bib-file-entries file) (append (bib-file-entries file)
                                          (list entry)))
    (setf (bib-file-dirty-p file) t)
    (when database
      (setf (bib-database-dirty-p database) t)
      (reindex-database database))
    entry))

(defun delete-entry (entry &key database)
  "Mark ENTRY deleted and remove it from its file's entry list.

The original source range is kept on disk until SAVE-FILE; the writer skips this
entry's item, so surrounding comments and whitespace survive."
  (let ((file (bib-entry-file entry)))
    (setf (bib-entry-deleted-p entry) t)
    (when file
      (setf (bib-file-entries file)
            (remove entry (bib-file-entries file) :test #'eq)
            (bib-file-dirty-p file) t))
    (let ((database (or database (and file (bib-file-database file)))))
      (when database
        (setf (bib-database-dirty-p database) t)
        (reindex-database database)))
    t))

;;; ---------------------------------------------------------------------------
;;; Convenience readers
;;; ---------------------------------------------------------------------------

(defun %split-authors (authors)
  "Split an author/editor field on a top-level ' and ' separator."
  (let ((parts '())
        (start 0)
        (index 0)
        (length (length authors))
        (brace-depth 0))
    (labels ((emit (end)
               (let ((part (string-trim '(#\Space #\Tab #\Newline #\Return)
                                        (subseq authors start end))))
                 (unless (zerop (length part))
                   (push part parts)))))
      (loop while (< index length)
            do (let ((character (char authors index)))
                 (cond
                   ((char= character #\\)
                    (incf index 2))
                   ((char= character #\{)
                    (incf brace-depth)
                    (incf index))
                   ((char= character #\})
                    (when (plusp brace-depth) (decf brace-depth))
                    (incf index))
                   ((and (zerop brace-depth)
                         (<= (+ index 5) length)
                         (char= (char authors index) #\Space)
                         (string-equal (subseq authors index (min length (+ index 5)))
                                       " and "))
                    (emit index)
                    (setf index (+ index 5)
                          start index))
                   (t (incf index)))))
      (emit length))
    (nreverse parts)))

(defun entry-authors (entry &key database)
  "List of author strings, split on top-level ' and '."
  (let ((authors (entry-field entry "author" :database database)))
    (if authors (%split-authors authors) nil)))

(defun entry-author (entry &key database)
  (first (entry-authors entry :database database)))

(defun entry-year (entry &key database)
  "The year field, or the leading year of a biblatex date field."
  (or (entry-field entry "year" :database database)
      (let ((date (entry-field entry "date" :database database)))
        (when date
          (loop for index from 0 to (- (length date) 4)
                when (every #'digit-char-p (subseq date index (+ index 4)))
                  return (subseq date index (+ index 4)))))))

(defun entry-title (entry &key database)
  (entry-field entry "title" :database database))

(defun %strip-braces-and-tex (string)
  (with-output-to-string (out)
    (let ((index 0)
          (length (length string)))
      (loop while (< index length)
            do (let ((character (char string index)))
                 (cond
                   ((char= character #\\)
                    (incf index)
                    (when (< index length)
                      (if (alpha-char-p (char string index))
                          (loop while (and (< index length)
                                           (alpha-char-p (char string index)))
                                do (incf index))
                          (incf index))))
                   ((member character '(#\{ #\}) :test #'char=)
                    (incf index))
                   (t
                    (write-char character out)
                    (incf index))))))))

(defun entry-summary (entry &key database)
  "A short display label: \"Knuth 1984\", \"Knuth et al. 1984\", or the key."
  (let* ((authors (entry-authors entry :database database))
         (year (entry-year entry :database database))
         (first-last (and authors (%author-last-name (first authors))))
         (author-part (cond
                        ((null first-last) nil)
                        ((cdr authors) (format nil "~a et al." first-last))
                        (t first-last))))
    (cond
      ((and author-part year) (format nil "~a ~a" author-part year))
      (author-part author-part)
      (year year)
      (t (bib-entry-key entry)))))

(defun %author-last-name (author)
  "Best-effort last name for display/key generation."
  (let* ((cleaned (%strip-braces-and-tex (string author)))
         (comma (position #\, cleaned)))
    (string-trim '(#\Space #\Tab)
                 (if comma
                     (subseq cleaned 0 comma)
                     (let ((space (position #\Space cleaned :from-end t)))
                       (if space
                           (subseq cleaned (1+ space))
                           cleaned))))))
