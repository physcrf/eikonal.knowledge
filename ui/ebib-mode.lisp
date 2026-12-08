;;;; eikonal.ebib.ui — the database list buffer (ebib-mode), native model (NL1.4).
(cl:in-package #:eikonal.ebib.ui)

(defvar ebib-mode)

(defvar *ebib-database* nil
  "当前 UI 的 native database；`ebib` 第一次打开时创建。")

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

(defvar *ebib-columns*
  '(:key :type :year :author :title)
  "默认列表列；缓冲区/库设置可覆盖。")

(defparameter *ebib-column-widths*
  '((:key . 28) (:type . 12) (:year . 6) (:author . 24) (:title . 50)
    (:journal . 24) (:tags . 20) (:status . 10) (:rating . 6) (:notes . 30)))

(defun %column-width (column)
  (or (cdr (assoc column *ebib-column-widths*)) 20))

(defun %column-title (column)
  (string-capitalize (string-downcase (symbol-name column))))

(defun %column-value (entry column)
  (case column
    (:key (native:entry-key entry))
    (:type (native:entry-type entry))
    (:year (native:entry-year entry))
    (:author (native:entry-author entry))
    (:title (native:entry-title entry))
    (:journal (native:entry-field-value entry "journal"))
    (:booktitle (native:entry-field-value entry "booktitle"))
    (:tags (format nil "~{~a~^,~}" (native:entry-tags entry)))
    (:status (native:entry-status entry))
    (:rating (let ((rating (native:entry-rating entry)))
               (and rating (princ-to-string rating))))
    (:notes (native:entry-notes entry))
    (otherwise (native:entry-field-value entry
                                         (string-downcase (symbol-name column))))))

(defun %normalize-columns (columns)
  (when columns
    (let ((normalized
            (remove-duplicates
             (loop for column in columns
                   for keyword = (etypecase column
                                   (keyword column)
                                   (symbol (intern (string-upcase (symbol-name column))
                                                   :keyword))
                                   (string (intern (string-upcase column) :keyword)))
                   when (assoc keyword *ebib-column-widths*)
                     collect keyword)
             :test #'eq :from-end t)))
      (when normalized normalized))))

(defun %library-columns (library)
  (and library (%normalize-columns (getf (native:library-settings library)
                                         :columns))))

(defun %effective-columns (buffer)
  (or (buffer-local-value buffer :ebib-columns)
      (%library-columns (ebib-current-library))
      *ebib-columns*))

(defun %tab-join (items)
  (with-output-to-string (out)
    (loop for item in items
          for first = t then nil
          unless first do (write-char #\Tab out)
          do (princ item out))))

(defun %entry-marked-p (buffer entry)
  (let ((marks (buffer-local-value buffer :ebib-marks)))
    (and marks (gethash (native:entry-id entry) marks) t)))

(defun %sort-entries (entries order)
  (if (eq order :file)
      entries
      (native:sort-entries entries (list (string-downcase (symbol-name order))))))

(defun refresh-ebib-buffer (&optional (buffer (find-ebib-buffer)))
  "Rebuild BUFFER's list from the native database, filter and sort order."
  (when buffer
    (let* ((database *ebib-database*)
           (filter (buffer-local-value buffer :ebib-filter))
           (order (or (buffer-local-value buffer :ebib-sort) :file))
           (entries
             (cond
               ((null database) '())
               ((and filter (plusp (length filter)))
                (native:find-entries database :query filter :all t))
               (t (native:all-entries database :all t))))
           (entries (%sort-entries entries order)))
      (setf (buffer-local-value buffer :ebib-entries) entries)
      (let* ((columns (%effective-columns buffer))
             (text
               (with-output-to-string (out)
                 (format out " ~a~%" (%tab-join (mapcar #'%column-title columns)))
                 (dolist (entry entries)
                   (format out "~c~a~%"
                           (if (%entry-marked-p buffer entry) #\* #\Space)
                           (%tab-join
                            (mapcar (lambda (column)
                                      (%one-line (%column-value entry column)
                                                 (%column-width column)))
                                    columns)))))))
        (set-buffer-text buffer text :line (if entries 1 0)))
      (setf (base:buffer-read-only-p buffer) t)
      (let ((marked (buffer-local-value buffer :ebib-marks)))
        (mini:display-message "Ebib：~d 条~@[（过滤：~a）~]~@[（标记 ~d）~]"
                              (length entries) filter
                              (and marked (hash-table-count marked))))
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

(defun %extension (path)
  (string-downcase (or (pathname-type path) "")))

(defun ebib-load-file (path)
  "Load PATH into *EBIB-DATABASE*。

`.ebib` 直接打开；`.bib` 经 `eikonal.ebib.bib` 导入成一个 transient 库（s 会
要求另存为 `.ebib`，源文件不动）。返回 database 或 NIL。"
  (let* ((path (pathname path))
         (database (or *ebib-database*
                       (setf *ebib-database* (native:make-database)))))
    (handler-case
        (let ((library
                (cond
                  ((string= (%extension path) "ebib")
                   (native:open-library database path))
                  ((string= (%extension path) "bib")
                   (let ((library (native:make-library
                                   :name (pathname-name path))))
                     (bib:import-bibtex database path :into library)
                     (setf (native:library-transient-p library) t
                           (native:library-read-only-p library) nil)
                     (native:register-library database library)
                     library))
                  (t (error "只支持 .ebib / .bib：~a" path)))))
          (setf *ebib-database* database)
          (mini:display-message "Ebib 已加载：~a（~a 条）"
                                (namestring path)
                                (length (native:library-entries library)))
          database)
      (error (condition)
        (mini:display-message "Ebib 打不开 ~a：~a" (namestring path) condition)
        nil))))

(defun ensure-ebib-database ()
  "确保有个能用的 database；没有就问一个 .ebib/.bib 路径。"
  (let ((database *ebib-database*))
    (unless (and database (native:database-libraries database))
      (let ((path (ebib-read-path "文献库（.ebib / .bib）：")))
        (when path
          (setf database (ebib-load-file path)))))
    (or *ebib-database* database)))

(defun ebib-show-list (&key for-insertion)
  "Open the *Ebib* database list (M-x ebib)."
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
