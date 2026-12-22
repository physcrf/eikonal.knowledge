;;;; eikonal.ebib — multi-file database, queries and saving.
(cl:in-package #:ebib)

;;; ---------------------------------------------------------------------------
;;; Paths
;;; ---------------------------------------------------------------------------

(defun %canonical-path (path)
  (let ((pathname (etypecase path
                    (pathname path)
                    (string (uiop:parse-native-namestring path)))))
    (uiop:ensure-absolute-pathname pathname (uiop:getcwd))))

(defun %path-key (path)
  (namestring (%canonical-path path)))

(defun %file-entries (file)
  (remove-if #'bib-entry-deleted-p (bib-file-entries file)))

;;; ---------------------------------------------------------------------------
;;; Database lifecycle
;;; ---------------------------------------------------------------------------

(defparameter *default-bib-file* nil
  "还没有数据库时 EBIB 默认打开的文件；NIL 表示没有默认，打开时问路径。

可以给路径或字符串，`~/` 会展开。不想改 Lisp 也可以设环境变量
EIKONAL_BIB_FILE，读的时候先看这个变量、再看本变量。文件不存在的当作没设，
调用方于是退回问路径，而不是报错。")

(defun default-bib-file-pathname ()
  "把默认 bib 文件（EIKONAL_BIB_FILE 或 *DEFAULT-BIB-FILE*）解析成绝对路径。

`~/` 展开成家目录；没设、或者设了但文件不在，都给 NIL —— 调用方据此退回问路径。"
  (let* ((env (uiop:getenv "EIKONAL_BIB_FILE"))
         ;; 空的环境变量等于没设，否则 DSH/run.sh 里留个空串就把 *DEFAULT-BIB-FILE* 屏蔽了。
         (value (if (and env (plusp (length (string-trim '(#\Space #\Tab) env))))
                    env
                    *default-bib-file*))
         (string (and value (etypecase value
                              (pathname (namestring value))
                              (string value)))))
    (when (and string (plusp (length string)))
      (let* ((expanded (if (and (>= (length string) 2) (string= "~/" string :end2 2))
                           (namestring (merge-pathnames (subseq string 2)
                                                        (user-homedir-pathname)))
                           string))
             (pathname (uiop:ensure-absolute-pathname
                        (uiop:parse-native-namestring expanded) (uiop:getcwd))))
        (probe-file pathname)))))

(defun current-database ()
  "The default database, creating an empty one when necessary."
  (or *default-database*
      (setf *default-database* (make-bib-database))))

(defun ensure-database (&optional database)
  (or database *default-database* (current-database)))

(defun database-files (database)
  (bib-database-files database))

(defun database-index (database)
  (bib-database-index database))

(defun database-file-index (database)
  (bib-database-file-index database))

(defun database-dirty-p (database)
  (and database
       (or (bib-database-dirty-p database)
           (some #'file-dirty-p (bib-database-files database)))))

(defun %native-field-value (field)
  (ebib.native:field-value field))

(defun %bib-entry-from-native (native-entry file)
  "Project a native entry into a v1 BIB-ENTRY for the v1 API/LaTeX bridge."
  (let* ((now (or (ebib.native:entry-modified native-entry) ""))
         (entry
           (make-bib-entry
            :key (ebib.native:entry-key native-entry)
            :type (ebib.native:entry-type native-entry)
            :fields (loop for field in (ebib.native:entry-fields native-entry)
                          collect (make-bib-field
                                   :name (ebib.native:field-name field)
                                   :value (%native-field-value field)
                                   :raw (format nil "{~a}" (%native-field-value field))
                                   :style :braced))
            :file file)))
    (declare (ignore now))
    entry))

(defun %native-library->bib-file (database library canonical)
  "A read-only BIB-FILE view of LIBRARY, registered in DATABASE.

latex/eikon keep calling the v1 API; the bridge keeps `.ebib` and `.bib` on the
same code path.  SAVE-FILE refuses these files (native saves go through
EBIB.NATIVE / the UI)."
  (let* ((file (make-bib-file
                :path canonical
                :source ""
                :entries nil
                :strings (make-hash-table :test #'equalp)
                :preamble (let ((preamble (ebib.native:library-preamble library)))
                            (when preamble (list preamble)))
                :native-library library)))
    (setf (bib-file-entries file)
          (loop for native-entry in (ebib.native:library-entries library)
                unless (ebib.native:entry-deleted-p native-entry)
                  collect (%bib-entry-from-native native-entry file)))
    (setf (bib-file-database file) database)
    (push file (bib-database-files database))
    (setf (bib-database-files database)
          (nreverse (bib-database-files database)))
    (setf (gethash (%path-key canonical) (bib-database-file-index database)) file)
    (reindex-database database)
    file))

(defun load-file (database path &key (if-loaded :reuse))
  "Load PATH into DATABASE and return its BIB-FILE.

`.ebib` libraries are exposed through a read-only v1 BIB-FILE bridge (NL1.6);
`.bib` keeps the original reader.  IF-LOADED is :REUSE (default) or :RELOAD.
A reload replaces the file object and therefore invalidates entry references;
SAVE-FILE keeps entry identity."
  (let* ((canonical (%canonical-path path))
         (key (%path-key canonical))
         (existing (gethash key (bib-database-file-index database))))
    (cond
      ((and existing (eq if-loaded :reuse))
       existing)
      ((and existing (eq if-loaded :reload))
       (reload-file database existing :force t))
      (t
       (if (string-equal (or (pathname-type canonical) "") "ebib")
           (%native-library->bib-file database
                                      (ebib.native:load-library canonical)
                                      canonical)
           (let ((file (read-bib-file canonical)))
             (setf (bib-file-path file) canonical
                   (bib-file-database file) database)
             (push file (bib-database-files database))
             (setf (bib-database-files database)
                   (nreverse (bib-database-files database)))
             (setf (gethash key (bib-database-file-index database)) file)
             (reindex-database database)
             file))))))

(defun load-files (database paths)
  (mapcar (lambda (path) (load-file database path)) paths))

(defun load-database (paths &key (database (make-bib-database)))
  "Create (or fill) a database from PATHS.  Sets *DEFAULT-DATABASE* when unset."
  (load-files database paths)
  (unless *default-database*
    (setf *default-database* database))
  database)

(defun find-file (database file-or-path)
  "Return the loaded BIB-FILE for FILE-OR-PATH, or NIL."
  (if (typep file-or-path 'bib-file)
      file-or-path
      (gethash (%path-key file-or-path)
               (bib-database-file-index database))))

(defun reload-file (database file-or-path &key force)
  "Re-read a file from disk, replacing its BIB-FILE object.

Signals BIB-ERROR when the file has unsaved edits and FORCE is false."
  (let* ((old (find-file database file-or-path))
         (path (if old (bib-file-path old) file-or-path)))
    (unless old
      (return-from reload-file (load-file database path)))
    (when (and (file-dirty-p old) (not force))
      (error 'bib-error
             :message "File has unsaved edits; pass :force t to reload"))
    (let ((new (read-bib-file path)))
      (setf (bib-file-path new) path
            (bib-file-database new) database)
      (setf (bib-database-files database)
            (substitute new old (bib-database-files database) :test #'eq))
      (remhash (%path-key path) (bib-database-file-index database))
      (setf (gethash (%path-key path) (bib-database-file-index database)) new)
      (reindex-database database)
      new)))

;;; ---------------------------------------------------------------------------
;;; Saving
;;; ---------------------------------------------------------------------------

(defun %adopt-parsed-file (file parsed)
  "Move PARSED's freshly saved state into FILE, preserving FILE's entry objects.

After a save the source offsets, raw blocks and dirty flags must describe the new
text.  Re-parsing gives correct offsets; matching entries by key then keeps the
objects the UI/callers already hold alive.  Newly created entries simply adopt
the parsed object."
  (let ((old-entries (copy-list (bib-file-entries file)))
        (mapping '())
        (adopted '()))
    (dolist (parsed-entry (bib-file-entries parsed))
      (let ((old (find (bib-entry-key parsed-entry) old-entries
                       :key #'bib-entry-key :test #'string=)))
        (if old
            (progn
              (setf old-entries (remove old old-entries :test #'eq)
                    (bib-entry-type old) (bib-entry-type parsed-entry)
                    (bib-entry-fields old) (bib-entry-fields parsed-entry)
                    (bib-entry-raw old) (bib-entry-raw parsed-entry)
                    (bib-entry-start old) (bib-entry-start parsed-entry)
                    (bib-entry-end old) (bib-entry-end parsed-entry)
                    (bib-entry-dirty-p old) nil
                    (bib-entry-crossref old) nil
                    (bib-entry-deleted-p old) nil
                    (bib-entry-file old) file)
              (push (cons parsed-entry old) mapping)
              (push old adopted))
            (progn
              (setf (bib-entry-file parsed-entry) file)
              (push (cons parsed-entry parsed-entry) mapping)
              (push parsed-entry adopted)))))
    ;; Point parsed source items at the adopted entry objects.
    (dolist (item (bib-file-items parsed))
      (when (eq (bib-source-item-kind item) :entry)
        (let ((pair (assoc (bib-source-item-object item) mapping :test #'eq)))
          (when pair
            (setf (bib-source-item-object item) (cdr pair))))))
    (setf (bib-file-source file) (bib-file-source parsed)
          (bib-file-items file) (bib-file-items parsed)
          (bib-file-entries file) (nreverse adopted)
          (bib-file-strings file) (bib-file-strings parsed)
          (bib-file-preamble file) (bib-file-preamble parsed)
          (bib-file-comments file) (bib-file-comments parsed)
          (bib-file-diagnostics file) (bib-file-diagnostics parsed)
          (bib-file-dirty-p file) nil)
    ;; Re-index after the adopted list is in place.
    (when (bib-file-database file)
      (reindex-database (bib-file-database file)))
    file))

(defun save-file (database file-or-path &key path)
  "Save a loaded file.  Returns the target pathname.

Writes atomically, then re-parses the saved text so subsequent edits have valid
source offsets.  Entry object identity is preserved."
  (let* ((file (find-file database file-or-path))
         (target (or path (and file (bib-file-path file)) file-or-path)))
    (unless file
      (error 'bib-undefined-file-error
             :message "File is not loaded in this database"
             :path (namestring target)))
    (when (bib-file-native-library file)
      (error 'bib-error
             :message (format nil "~a 是原生 .ebib 库；用原生 API/UI 保存"
                              (namestring target))))
    (write-bib-file file target)
    (let* ((old-path (bib-file-path file))
           (canonical (%canonical-path target))
           (parsed (read-bib-file canonical)))
      (%adopt-parsed-file file parsed)
      (setf (bib-file-path file) canonical)
      ;; Keep the index key in sync if SAVE-FILE was used with a new path.
      (when old-path
        (remhash (%path-key old-path) (bib-database-file-index database)))
      (setf (gethash (%path-key canonical) (bib-database-file-index database))
            file))
    (setf (bib-database-dirty-p database)
          (some #'file-dirty-p (bib-database-files database)))
    target))

(defun save-all (database)
  (loop for file in (copy-list (bib-database-files database))
        collect (save-file database file)))

(defun close-file (database file-or-path &key save)
  (let ((file (find-file database file-or-path)))
    (when file
      (when save (save-file database file))
      (setf (bib-database-files database)
            (remove file (bib-database-files database) :test #'eq))
      (remhash (%path-key (bib-file-path file))
               (bib-database-file-index database))
      (reindex-database database))
    file))

(defun close-database (database &key save)
  (when save (save-all database))
  (when (eq database *default-database*)
    (setf *default-database* nil))
  (setf (bib-database-files database) nil)
  (clrhash (bib-database-index database))
  (clrhash (bib-database-file-index database))
  database)

;;; ---------------------------------------------------------------------------
;;; Indexing and duplicate keys
;;; ---------------------------------------------------------------------------

(defun %clear-duplicate-diagnostics (database)
  (dolist (file (bib-database-files database))
    (setf (bib-file-diagnostics file)
          (remove :duplicate-key (bib-file-diagnostics file)
                  :key #'bib-diagnostic-code))))

(defun reindex-database (database)
  "Rebuild KEY -> entry list and report duplicate keys.

Duplicate keys are kept, not merged: the first entry in file order remains the
default lookup result."
  (let ((index (bib-database-index database)))
    (clrhash index)
    (%clear-duplicate-diagnostics database)
    (dolist (file (bib-database-files database))
      (dolist (entry (bib-file-entries file))
        (unless (bib-entry-deleted-p entry)
          (let* ((key (bib-entry-key entry))
                 (existing (gethash key index)))
            (when existing
              (let ((first (first existing)))
                (add-diagnostic
                 (bib-entry-file entry) :warning :duplicate-key
                 (format nil "Duplicate citation key ~s (first defined in ~a)"
                         key (or (ignore-errors
                                   (namestring (bib-file-path
                                                (bib-entry-file first))))
                                 "another file"))
                 :entry-key key
                 :start (bib-entry-start entry)
                 :end (bib-entry-end entry))))
            (setf (gethash key index) (append existing (list entry)))
            (setf (bib-entry-crossref entry) nil))))))
  database)

;;; ---------------------------------------------------------------------------
;;; Queries
;;; ---------------------------------------------------------------------------

(defun all-entries (database &key file)
  "All live entries in DATABASE, in file/load order."
  (let ((files (if file
                   (list (find-file database file))
                   (bib-database-files database))))
    (loop for bib-file in files
          when bib-file
            append (loop for entry in (bib-file-entries bib-file)
                         unless (bib-entry-deleted-p entry)
                           collect entry))))

(defun find-entry (database key &key file all)
  "Find entries with citation KEY.

Returns the first entry in load order, or with ALL a list (possibly empty).
Repeated keys are retained by the index; this is where the caller can see them."
  (let* ((key (string key))
         (entries (gethash key (bib-database-index database))))
    (when file
      (let ((file (find-file database file)))
        (setf entries (remove-if-not (lambda (entry)
                                      (eq (bib-entry-file entry) file))
                                    entries))))
    (if all entries (first entries))))

(defun %substring-match-p (needle haystack)
  (and haystack
       (search (string-downcase needle)
               (string-downcase haystack)
               :test #'char=)))

(defun find-entries (database &key key type year author title field value
                                  (value-test #'string-equal) query file)
  "General entry query.

Every supplied criterion must match.  AUTHOR/TITLE/QUERY use case-insensitive
substring matching; KEY/TYPE/YEAR use string equality.  FIELD plus VALUE checks
one named field (in the entry or inherited through crossref)."
  (let ((wanted-file (and file (find-file database file))))
    (remove-if-not
     (lambda (entry)
       (and (or (null wanted-file)
                (eq (bib-entry-file entry) wanted-file))
            (or (null key) (string= key (bib-entry-key entry)))
            (or (null type) (string-equal type (bib-entry-type entry)))
            (or (null year) (string= year (entry-year entry :database database)))
            (or (null author)
                (%substring-match-p author
                                    (entry-field entry "author"
                                                 :database database)))
            (or (null title)
                (%substring-match-p title
                                    (entry-field entry "title"
                                                 :database database)))
            (or (null field)
                (let ((actual (entry-field entry field :database database)))
                  (and actual
                       (or (null value)
                           (funcall value-test value actual)))))
            (or (null query)
                (%substring-match-p
                 query
                 (with-output-to-string (out)
                   (format out "~a ~a ~a"
                           (bib-entry-key entry)
                           (bib-entry-type entry)
                           (or (entry-field entry "author" :database database) ""))
                   (dolist (field (bib-entry-fields entry))
                     (write-char #\Space out)
                     (write-string (bib-field-name field) out)
                     (write-char #\Space out)
                     (write-string (bib-field-value field) out)))))))
     (all-entries database))))

(defun entry-keys (database &key file)
  (mapcar #'bib-entry-key (all-entries database :file file)))

(defun database-diagnostics (database)
  "All diagnostics, ordered by file load order and source position."
  (loop for file in (bib-database-files database)
        append (sort (copy-list (bib-file-diagnostics file))
                     #'< :key #'bib-diagnostic-start)))
