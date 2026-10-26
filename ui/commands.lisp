;;;; eikonal.ebib.ui — commands.
(cl:in-package #:eikonal.ebib.ui)

;;; ---------------------------------------------------------------------------
;;; Small helpers
;;; ---------------------------------------------------------------------------

(defun ebib-current-file (&optional entry)
  (let ((entry (or entry (current-ebib-entry))))
    (or (and entry (core:bib-entry-file entry))
        (first (core:database-files core:*default-database*)))))

(defun ebib-save-current-file ()
  (let ((file (ebib-current-file)))
    (if (null file)
        (mini:display-message "没有可保存的 .bib 文件")
        (handler-case
            (progn
              (core:save-file core:*default-database* file)
              (refresh-ebib-buffer)
              (mini:display-message "已保存：~a" (namestring (core:bib-file-path file)))
              t)
          (error (condition)
            (mini:display-message "保存失败：~a" condition)
            nil)))))

(defun ebib-insert-citation-for-entry (entry)
  (let* ((target (and (find-ebib-buffer)
                      (buffer-local-value (find-ebib-buffer) :ebib-return-buffer)))
         (backends (core:list-citation-backends)))
    (unless entry
      (mini:display-message "当前行没有条目")
      (return-from ebib-insert-citation-for-entry nil))
    (unless (and target (member target (frame:buffers clim:*application-frame*)
                                :test #'eq))
      (mini:display-message "没有插入目标；请从要插入引用的缓冲区运行 M-x ebib-insert-citation")
      (return-from ebib-insert-citation-for-entry nil))
    (multiple-value-bind (choice cancelled-p)
        (read-minibuffer-line
         (clim:frame-standard-input clim:*application-frame*)
         (format nil "Citation backend~@[（~{~a~^, ~}）~]："
                 (mapcar #'symbol-name backends))
         :default "plain"
         :completions (mapcar (lambda (backend)
                                (string-downcase (symbol-name backend)))
                              backends))
      (when cancelled-p
        (return-from ebib-insert-citation-for-entry nil))
      (let* ((choice (if (and choice (plusp (length choice)))
                         choice
                         "plain"))
             (backend (core:find-citation-backend
                       (intern (string-upcase choice) :keyword) :errorp nil)))
        (unless backend
          (mini:display-message "未知 citation backend：~a" choice)
          (return-from ebib-insert-citation-for-entry nil))
        (let* ((commands (core:citation-backend-commands backend))
               (command nil))
          (when commands
            (multiple-value-bind (input cancelled)
                (read-minibuffer-line
                 (clim:frame-standard-input clim:*application-frame*)
                 (format nil "Citation command（~{~a~^, ~}）："
                         (mapcar #'car commands))
                 :default (or (core:citation-backend-default-command backend)
                              (caar commands))
                 :completions (mapcar #'car commands))
              (when cancelled
                (return-from ebib-insert-citation-for-entry nil))
              (setf command (and input (plusp (length input)) input))))
          (let* ((request (core:make-citation-request
                           :keys (list (core:bib-entry-key entry))
                           :command command))
                 (text (core:format-citation backend request)))
            (editor::show-buffer target)
            (insert-characters target (point target) text)
            (mini:display-message "已插入：~a" text)
            text))))))

(defun ebib-move-to-entry (delta)
  (let* ((buffer (current-buffer))
         (entries (buffer-local-value buffer :ebib-entries))
         (line (current-line-number buffer))
         (target (max 1 (min (length entries) (+ line delta)))))
    (when entries
      (edit:move-cursor-to-line (point buffer) target 0))))

;;; ---------------------------------------------------------------------------
;;; Commands available from M-x everywhere
;;; ---------------------------------------------------------------------------

(define-command (com-ebib :name "ebib" :command-table global-table) ()
  "Open the Ebib database list."
  (ebib))

(define-command (com-ebib-open :name "ebib-open" :command-table global-table) ()
  "Open a .bib file in the Ebib database."
  (let ((path (ebib-read-path "BibTeX 文件：")))
    (when path
      (when (ebib-open path)
        (ebib)))))

(define-command (com-ebib-insert-citation
                 :name "ebib-insert-citation" :command-table global-table) ()
  "Open Ebib and choose a citation to insert at the current point.

The current buffer is remembered as the insertion target.  In the Ebib list,
press c on an entry."
  (let ((target (current-buffer)))
    (when (ebib :for-insertion t)
      (let ((buffer (find-ebib-buffer)))
        (when (and buffer target (not (eq buffer target)))
          (setf (buffer-local-value buffer :ebib-return-buffer) target)
          (mini:display-message "在 *Ebib* 里按 c 插入引用；目标：~a"
                                (ignore-errors (utils:name target))))))))

;;; ---------------------------------------------------------------------------
;;; List commands
;;; ---------------------------------------------------------------------------

(define-command (com-ebib-edit :name "Ebib edit entry" :command-table ebib-table) ()
  (let ((entry (current-ebib-entry)))
    (cond
      (entry (open-entry-buffer entry :list-buffer (current-buffer)))
      (t (mini:display-message "光标下没有条目")))))

(define-command (com-ebib-cite :name "Ebib cite entry" :command-table ebib-table) ()
  (ebib-insert-citation-for-entry (current-ebib-entry)))

(define-command (com-ebib-add :name "Ebib add entry" :command-table ebib-table) ()
  (let ((file (ebib-current-file)))
    (unless file
      (mini:display-message "先打开一个 .bib 文件")
      (return-from com-ebib-add nil))
    (multiple-value-bind (type cancelled-p)
        (read-minibuffer-line
         (clim:frame-standard-input clim:*application-frame*)
         "Entry type：" :default "article"
         :completions '("article" "book" "inproceedings" "phdthesis"
                        "misc" "online" "incollection"))
      (when cancelled-p
        (return-from com-ebib-add nil))
      (multiple-value-bind (key cancelled-p)
          (read-minibuffer-line
           (clim:frame-standard-input clim:*application-frame*)
           "Citation key（空 = 自动生成）：")
        (when cancelled-p
          (return-from com-ebib-add nil))
        (let* ((type (if (and type (plusp (length type))) type "article"))
               (key (and key (plusp (length key)) key))
               (entry (handler-case
                          (core:add-entry core:*default-database* file
                                          :type type
                                          :key key
                                          :if-duplicate :suffix)
                        (error (condition)
                          (mini:display-message "新建失败：~a" condition)
                          nil))))
          (when entry
            (refresh-ebib-buffer)
            (open-entry-buffer entry :list-buffer (current-buffer))))))))

(define-command (com-ebib-delete :name "Ebib delete entry" :command-table ebib-table) ()
  (let ((entry (current-ebib-entry)))
    (unless entry
      (mini:display-message "光标下没有条目")
      (return-from com-ebib-delete nil))
    (multiple-value-bind (answer cancelled-p)
        (read-minibuffer-line
         (clim:frame-standard-input clim:*application-frame*)
         (format nil "删除 ~a？（yes/no）" (core:bib-entry-key entry))
         :default "no")
      (when (and (not cancelled-p)
                 answer
                 (string-equal (string-trim '(#\Space #\Tab) answer) "yes"))
        (core:delete-entry entry :database core:*default-database*)
        (refresh-ebib-buffer)
        (mini:display-message "已标记删除；s 保存文件")))))

(define-command (com-ebib-save :name "Ebib save file" :command-table ebib-table) ()
  (ebib-save-current-file))

(define-command (com-ebib-save-all :name "Ebib save all" :command-table ebib-table) ()
  (unless core:*default-database*
    (mini:display-message "没有数据库")
    (return-from com-ebib-save-all nil))
  (handler-case
      (progn
        (core:save-all core:*default-database*)
        (refresh-ebib-buffer)
        (mini:display-message "已保存全部 .bib 文件"))
    (error (condition)
      (mini:display-message "保存失败：~a" condition))))

(define-command (com-ebib-reload :name "Ebib reload" :command-table ebib-table) ()
  (let ((database core:*default-database*))
    (unless database
      (mini:display-message "没有数据库")
      (return-from com-ebib-reload nil))
    (handler-case
        (let ((file (ebib-current-file)))
          (if file
              (core:reload-file database file :force t)
              (dolist (file (copy-list (core:database-files database)))
                (core:reload-file database file :force t)))
          (refresh-ebib-buffer)
          (mini:display-message "已重新读取"))
      (error (condition)
        (mini:display-message "重读失败：~a" condition)))))

(define-command (com-ebib-filter :name "Ebib filter" :command-table ebib-table) ()
  (let ((buffer (current-buffer)))
    (multiple-value-bind (input cancelled-p)
        (read-minibuffer-line
         (clim:frame-standard-input clim:*application-frame*)
         "过滤（空 = 清除）："
         :default (or (buffer-local-value buffer :ebib-filter) ""))
      (unless cancelled-p
        (let ((input (and input (string-trim '(#\Space #\Tab) input))))
          (setf (buffer-local-value buffer :ebib-filter)
                (and input (plusp (length input)) input))
          (refresh-ebib-buffer buffer))))))

(define-command (com-ebib-sort :name "Ebib sort" :command-table ebib-table) ()
  (let ((buffer (current-buffer)))
    (multiple-value-bind (input cancelled-p)
        (read-minibuffer-line
         (clim:frame-standard-input clim:*application-frame*)
         "排序（file/key/type/year/author/title）："
         :default (string-downcase
                   (symbol-name (or (buffer-local-value buffer :ebib-sort) :file)))
         :completions '("file" "key" "type" "year" "author" "title"))
      (unless cancelled-p
        (let* ((input (if (and input (plusp (length input))) input "file"))
               (order (intern (string-upcase input) :keyword)))
          (unless (member order '(:file :key :type :year :author :title))
            (mini:display-message "未知排序方式：~a" input)
            (return-from com-ebib-sort nil))
          (setf (buffer-local-value buffer :ebib-sort) order)
          (refresh-ebib-buffer buffer))))))

(define-command (com-ebib-next :name "Ebib next entry" :command-table ebib-table) ()
  (ebib-move-to-entry 1))

(define-command (com-ebib-previous :name "Ebib previous entry" :command-table ebib-table) ()
  (ebib-move-to-entry -1))

(define-command (com-ebib-quit :name "Ebib quit" :command-table ebib-table) ()
  (let* ((buffer (current-buffer))
         (target (buffer-local-value buffer :ebib-return-buffer)))
    (handler-case
        (editor::close-buffer buffer)
      (error (condition)
        (mini:display-message "关不掉：~a" condition)
        (return-from com-ebib-quit nil)))
    (when (and target
               (member target (frame:buffers clim:*application-frame*)
                       :test #'eq))
      (editor::show-buffer target))))

;;; ---------------------------------------------------------------------------
;;; Entry editor commands
;;; ---------------------------------------------------------------------------

(define-command (com-ebib-entry-commit
                 :name "Ebib commit entry" :command-table ebib-entry-table) ()
  (commit-entry-buffer (current-buffer)))

(define-command (com-ebib-entry-cancel
                 :name "Ebib cancel entry" :command-table ebib-entry-table) ()
  (cancel-entry-buffer (current-buffer)))

;;; ---------------------------------------------------------------------------
;;; Keys
;;; ---------------------------------------------------------------------------

(bind-key 'ebib-table '(#\Return) 'com-ebib-edit)
(bind-key 'ebib-table '(#\Newline) 'com-ebib-edit)
(bind-key 'ebib-table '(#\c) 'com-ebib-cite)
(bind-key 'ebib-table '(#\a) 'com-ebib-add)
(bind-key 'ebib-table '(#\d) 'com-ebib-delete)
(bind-key 'ebib-table '(#\s) 'com-ebib-save)
(bind-key 'ebib-table '(#\S) 'com-ebib-save-all)
(bind-key 'ebib-table '(#\g) 'com-ebib-reload)
(bind-key 'ebib-table '(#\/) 'com-ebib-filter)
(bind-key 'ebib-table '(#\o) 'com-ebib-sort)
(bind-key 'ebib-table '(#\n) 'com-ebib-next)
(bind-key 'ebib-table '(#\p) 'com-ebib-previous)
(bind-key 'ebib-table '(#\q) 'com-ebib-quit)

(bind-key 'ebib-entry-table '((#\c :control) (#\c :control))
          'com-ebib-entry-commit)
(bind-key 'ebib-entry-table '((#\c :control) (#\k :control))
          'com-ebib-entry-cancel)
