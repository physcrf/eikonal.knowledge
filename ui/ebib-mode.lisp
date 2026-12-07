;;;; eikonal.ebib.ui — the database list buffer (ebib-mode).
(cl:in-package #:eikonal.ebib.ui)

(defvar ebib-mode)

;;; ---------------------------------------------------------------------------
;;; Buffer helpers
;;; ---------------------------------------------------------------------------

(defun find-ebib-buffer ()
  (find "*Ebib*" (frame:buffers clim:*application-frame*)
        :key (lambda (buffer) (ignore-errors (utils:name buffer)))
        :test #'string=))

(defun set-buffer-text (buffer text &key (line 0))
  "Replace BUFFER's contents with TEXT and put point on LINE."
  (setf (base:buffer-read-only-p buffer) nil)
  (editor:erase-buffer-document buffer)
  (insert-characters buffer (point buffer) text)
  (edit:move-cursor-to-line (point buffer) line 0)
  buffer)

(defun %one-line (value &optional (limit 40))
  (let ((text (or value "")))
    (setf text (substitute #\Space #\Tab text))
    (setf text (substitute #\Space #\Newline text))
    (setf text (substitute #\Space #\Return text))
    (if (> (length text) limit)
        (concatenate 'string (subseq text 0 (max 0 (- limit 3))) "...")
        text)))

(defun %sort-entries (entries order)
  (let ((key (ecase order
               (:file (lambda (entry) (declare (ignore entry)) ""))
               (:key #'core:bib-entry-key)
               (:type #'core:bib-entry-type)
               (:year (lambda (entry) (or (core:entry-year entry) "")))
               (:author (lambda (entry) (or (core:entry-author entry) "")))
               (:title (lambda (entry) (or (core:entry-title entry) ""))))))
    (if (eq order :file)
        entries
        (sort (copy-list entries) #'string-lessp :key key))))

(defun refresh-ebib-buffer (&optional (buffer (find-ebib-buffer)))
  "Rebuild BUFFER's list from the current database, filter and sort order."
  (when buffer
    (let* ((database core:*default-database*)
           (filter (buffer-local-value buffer :ebib-filter))
           (order (or (buffer-local-value buffer :ebib-sort) :file))
           (entries (if (and database filter (plusp (length filter)))
                        (core:find-entries database :query filter)
                        (and database (core:all-entries database))))
           (entries (%sort-entries entries order)))
      (setf (buffer-local-value buffer :ebib-entries) entries)
      (let ((text
              (with-output-to-string (out)
                (format out "Key~cType~cYear~cAuthor~cTitle~%"
                        #\Tab #\Tab #\Tab #\Tab)
                (dolist (entry entries)
                  (format out "~a~c~a~c~a~c~a~c~a~%"
                          (%one-line (core:bib-entry-key entry) 28)
                          #\Tab
                          (%one-line (core:bib-entry-type entry) 12)
                          #\Tab
                          (%one-line (core:entry-year entry) 6)
                          #\Tab
                          (%one-line (core:entry-author entry) 24)
                          #\Tab
                          (%one-line (core:entry-title entry) 50))))))
        (set-buffer-text buffer text :line (if entries 1 0)))
      (setf (base:buffer-read-only-p buffer) t)
      (mini:display-message "Ebib：~d 条~@[（过滤：~a）~]"
                            (length entries) filter)
      entries)))

(defun ebib-refresh-buffer (&optional (buffer (find-ebib-buffer)))
  "Compatibility entry point; see REFRESH-EBIB-BUFFER."
  (refresh-ebib-buffer buffer))

(defun current-ebib-entry (&optional (buffer (current-buffer)))
  (when buffer
    (let ((line (current-line-number buffer))
          (entries (buffer-local-value buffer :ebib-entries)))
      (when (and entries line (>= line 1) (< (1- line) (length entries)))
        (nth (1- line) entries)))))

;;; ---------------------------------------------------------------------------
;;; Opening the database
;;; ---------------------------------------------------------------------------

(defun ebib-read-path (prompt &key default)
  (multiple-value-bind (line cancelled-p)
      (read-minibuffer-line (clim:frame-standard-input clim:*application-frame*)
                            prompt :default default)
    (unless cancelled-p
      (let ((line (string-trim '(#\Space #\Tab #\Newline #\Return)
                               (or line ""))))
        (unless (zerop (length line))
          (uiop:parse-native-namestring line))))))

(defun ebib-load-file (path)
  "Load PATH into the default ebib database.  Returns the database or NIL."
  (let ((database (or core:*default-database* (core:make-bib-database))))
    (handler-case
        (progn
          (core:load-file database path)
          (setf core:*default-database* database)
          (mini:display-message "Ebib 已加载：~a" (namestring path))
          database)
      (error (condition)
        (mini:display-message "Ebib 打不开 ~a：~a" (namestring path) condition)
        nil))))

(defun ensure-ebib-database ()
  "确保有个能用的数据库：默认 bib 文件（CORE:DEFAULT-BIB-FILE-PATHNAME）优先，
没有默认或默认文件不在时再问路径。"
  (let ((database core:*default-database*))
    (unless (and database (core:database-files database))
      (let ((path (or (core:default-bib-file-pathname)
                      (ebib-read-path "BibTeX 文件："))))
        (when path
          (setf database (ebib-load-file path)))))
    database))

(defun ebib-show-list (&key for-insertion)
  "Open the *Ebib* database list (M-x ebib).

FOR-INSERTION remembers the current editor target as the citation insertion
target.  A text buffer is the old behaviour; a `.eikon` page has no buffer, so
its document session is remembered instead (CB1).  Returns the list buffer, or
NIL when no database could be opened."
  (let ((database (ensure-ebib-database)))
    (unless database
      (return-from ebib-show-list nil))
    (let* ((current (ignore-errors (current-buffer)))
           (session (and (null current)
                         (ignore-errors (current-document-session))))
           (buffer (or (find-ebib-buffer)
                       (let ((buffer (eikonal.base:make-empty-text-buffer)))
                         (setf (utils:name buffer) "*Ebib*")
                         (editor:set-buffer-mode buffer ebib-mode)
                         (eikonal.editor.api:show-buffer buffer)
                         (setf (buffer-local-value buffer :ebib-sort) :file)
                         buffer))))
      (when (and current (not (eq current buffer)))
        (setf (buffer-local-value buffer :ebib-return-buffer) current)
        (setf (buffer-local-value buffer :ebib-return-session) nil))
      (when (and session
                 (not (eq session (buffer-local-value buffer :ebib-return-session))))
        (setf (buffer-local-value buffer :ebib-return-session) session)
        (setf (buffer-local-value buffer :ebib-return-buffer) nil))
      (setf (buffer-local-value buffer :ebib-for-insertion) for-insertion)
      (refresh-ebib-buffer buffer)
      (eikonal.editor.api:show-buffer buffer)
      buffer)))

;;; ---------------------------------------------------------------------------
;;; Mode
;;; ---------------------------------------------------------------------------

(clim:define-command-table ebib-table
  :inherit-from (fundamental-table))

(define-mode ebib-mode
    (:description "Ebib database"
     :lighter "Ebib"
     :command-table 'ebib-table
     :comment-syntax "% ")
  nil)
