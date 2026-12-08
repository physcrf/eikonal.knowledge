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
      (let ((text
              (with-output-to-string (out)
                (format out "Key~cType~cYear~cAuthor~cTitle~%"
                        #\Tab #\Tab #\Tab #\Tab)
                (dolist (entry entries)
                  (format out "~a~c~a~c~a~c~a~c~a~%"
                          (%one-line (native:entry-key entry) 28)
                          #\Tab
                          (%one-line (native:entry-type entry) 12)
                          #\Tab
                          (%one-line (native:entry-year entry) 6)
                          #\Tab
                          (%one-line (native:entry-author entry) 24)
                          #\Tab
                          (%one-line (native:entry-title entry) 50))))))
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
