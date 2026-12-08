;;;; eikonal.ebib.ui — commands (native model, NL1.4).
(cl:in-package #:eikonal.ebib.ui)

;;; ---------------------------------------------------------------------------
;;; Small helpers
;;; ---------------------------------------------------------------------------

(defun %native-summary (entry)
  "Author-year summary for citations: first surname (+ et al.) + year."
  (let* ((author (native:entry-author entry))
         (year (native:entry-year entry))
         (surname (and author
                       (string-trim '(#\Space #\Tab)
                                    (subseq author 0 (or (position #\, author)
                                                          (length author))))))
         (many (and author (search " and " author))))
    (cond
      ((and surname year)
       (format nil "~a~a ~a" surname (if many " et al." "") year))
      (year (princ-to-string year))
      (surname surname)
      (t (native:entry-key entry)))))

(defun native-citation-entry (key)
  "Citation resolver for the native library: KEY -> plist (or NIL)."
  (let ((entry (and *ebib-database*
                    (native:find-entry *ebib-database* key :all t))))
    (when entry
      (list :key (native:entry-key entry)
            :title (native:entry-title entry)
            :author (native:entry-author entry)
            :year (native:entry-year entry)
            :summary (%native-summary entry)))))

(setf eikonal.ebib.page:*citation-entry-resolver* #'native-citation-entry)

(defun ebib-current-library (&optional entry)
  (let ((entry (or entry (current-ebib-entry))))
    (or (and entry (native:entry-library entry))
        (and *ebib-database* (native:default-library *ebib-database*))
        (and *ebib-database* (first (native:database-libraries *ebib-database*))))))

(defun ebib-save-current-library ()
  (let ((library (ebib-current-library)))
    (cond
      ((null library)
       (mini:display-message "没有可保存的文献库"))
      ((or (null (native:library-path library))
           (native:library-transient-p library))
       ;; `.bib` 导入的临时库 / 内存库：另存为 .ebib。
       (let ((path (ebib-read-path
                    "另存为 .ebib：" 
                    :default (format nil "~a.ebib"
                                     (native:library-name library)))))
         (if (null path)
             (mini:display-message "保存取消")
             (handler-case
                 (progn
                   (native:save-library library :path path)
                   (setf (native:library-transient-p library) nil)
                   (refresh-ebib-buffer)
                   (mini:display-message "已另存：~a" (namestring path))
                   t)
               (error (condition)
                 (mini:display-message "保存失败：~a" condition)
                 nil)))))
      (t
       (handler-case
           (progn
             (native:save-library library)
             (refresh-ebib-buffer)
             (mini:display-message "已保存：~a"
                                   (namestring (native:library-path library)))
             t)
         (error (condition)
           (mini:display-message "保存失败：~a" condition)
           nil))))))

(defun ebib-insertion-target ()
  "The *Ebib* buffer's insertion target: (values buffer session)."
  (let ((buffer (find-ebib-buffer)))
    (values (and buffer (buffer-local-value buffer :ebib-return-buffer))
            (and buffer (buffer-local-value buffer :ebib-return-session)))))

(defun ebib-structured-citation-target-p (session)
  "Can SESSION take a structured citation object?"
  (and session
       (not (session-read-only-p session))
       (typep (session-document session) 'base:tree-document)
       (eikonal.document:document-object-kind-registered-p :citation)))

(defun ebib-return-to-target (&optional (buffer (find-ebib-buffer)))
  "Put the editor back on the remembered insertion target."
  (let* ((target (and buffer (buffer-local-value buffer :ebib-return-buffer)))
         (session (and buffer (buffer-local-value buffer :ebib-return-session)))
         (frame clim:*application-frame*))
    (cond
      (session
       (eikonal.editor.api:show-session-in-main-surface frame session)
       (refresh-current-pane frame)
       t)
      ((and target (member target (frame:buffers frame) :test #'eq))
       (eikonal.editor.api:show-buffer target)
       t)
      (t nil))))

(defun ebib-insert-structured-citation (session entry)
  "Insert ENTRY's key as a citation object into the remembered tree SESSION."
  (let ((object (eikonal.ebib.page:make-citation
                 :keys (list (native:entry-key entry)))))
    (eikonal.ebib.page:insert-citation-into-session session object)
    (ebib-return-to-target)
    (mini:display-message "已插入引用：~a"
                          (eikonal.ebib.page:citation-display-text object))
    object))

(defun ebib-insert-text-citation (target entry)
  "The pre-CB1 path: format ENTRY's key with a citation backend, insert as text."
  (let ((backends (core:list-citation-backends)))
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
        (return-from ebib-insert-text-citation nil))
      (let* ((choice (if (and choice (plusp (length choice)))
                         choice
                         "plain"))
             (backend (core:find-citation-backend
                       (intern (string-upcase choice) :keyword) :errorp nil)))
        (unless backend
          (mini:display-message "未知 citation backend：~a" choice)
          (return-from ebib-insert-text-citation nil))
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
                (return-from ebib-insert-text-citation nil))
              (setf command (and input (plusp (length input)) input))))
          (let* ((request (core:make-citation-request
                           :keys (list (native:entry-key entry))
                           :command command))
                 (text (core:format-citation backend request)))
            (eikonal.editor.api:show-buffer target)
            (insert-characters target (point target) text)
            (mini:display-message "已插入：~a" text)
            text))))))

(defun ebib-insert-citation-for-entry (entry)
  "Insert a citation for ENTRY at the remembered target."
  (unless entry
    (mini:display-message "当前行没有条目")
    (return-from ebib-insert-citation-for-entry nil))
  (multiple-value-bind (target session) (ebib-insertion-target)
    (cond
      ((ebib-structured-citation-target-p session)
       (ebib-insert-structured-citation session entry))
      ((and target (member target (frame:buffers clim:*application-frame*)
                           :test #'eq))
       (ebib-insert-text-citation target entry))
      (session
       (mini:display-message
        "目标页面只读或没有登记 :citation；没有插入引用。"))
      (t
       (mini:display-message
        "没有插入目标；请从要插入引用的缓冲区或 .eikon 页面运行 M-x ebib-insert-citation")))))

(defun ebib-move-to-entry (delta)
  (let* ((buffer (current-buffer))
         (entries (and buffer (buffer-local-value buffer :ebib-entries)))
         (line (current-line-number buffer))
         (target (and entries (max 1 (min (length entries) (+ line delta))))))
    (when target
      (ebib-move-list-cursor buffer target))))

(defun ebib-move-list-cursor (buffer line)
  "Put BUFFER's list cursor on 1-based LINE and sync the visible session caret."
  (edit:move-cursor-to-line (point buffer) line 0)
  (let ((session (ignore-errors (current-document-session))))
    (when (and session (eq (session-document session) buffer))
      (setf (view-state-caret (session-view-state session))
            (document-line-column-position buffer line 0))
      (refresh-current-pane clim:*application-frame*)))
  line)

(defun ebib-reveal-entry (entry)
  "Show ENTRY in the *Ebib* list, clearing the filter if it hides the entry."
  (let ((buffer (find-ebib-buffer)))
    (when buffer
      (when (buffer-local-value buffer :ebib-filter)
        (setf (buffer-local-value buffer :ebib-filter) nil)
        (refresh-ebib-buffer buffer))
      (let* ((entries (buffer-local-value buffer :ebib-entries))
             (index (position (native:entry-key entry) entries
                              :key #'native:entry-key :test #'string=)))
        (eikonal.editor.api:show-buffer buffer)
        (when index
          (ebib-move-list-cursor buffer (1+ index)))
        t))))

(defun ebib-open-citation (object)
  "Open the entry behind citation OBJECT (first key for multi-key citations)."
  (let* ((key (first (eikonal.ebib.page:citation-keys object)))
         (entry (and key *ebib-database*
                     (native:find-entry *ebib-database* key :all t))))
    (cond
      ((null entry)
       (mini:display-message "当前 ebib 会话里没有引用 key：~a" key)
       nil)
      ((null (find-ebib-buffer))
       (when (ebib-show-list)
         (ebib-reveal-entry entry)
         (mini:display-message "Ebib：~a / ~a"
                               (native:entry-key entry)
                               (or (native:entry-title entry) ""))
         t))
      (t
       (when (ebib-reveal-entry entry)
         (mini:display-message "Ebib：~a / ~a"
                               (native:entry-key entry)
                               (or (native:entry-title entry) ""))
         t)))))

(setf eikonal.ebib.page:*citation-opener* #'ebib-open-citation)

;;; ---------------------------------------------------------------------------
;;; Commands available from M-x everywhere
;;; ---------------------------------------------------------------------------

(define-user-command (ebib :name "ebib" :command-table global-table) ()
  "Open the Ebib database list."
  (ebib-show-list))

(define-user-command (ebib-open :name "ebib-open" :command-table global-table) ()
  "Open a .ebib library (or import a .bib) in the Ebib database."
  (let ((path (ebib-read-path "文献库（.ebib / .bib）：")))
    (when path
      (when (ebib-load-file path)
        (ebib-show-list)))))

(define-user-command (ebib-insert-citation
                      :name "ebib-insert-citation" :command-table global-table) ()
  "Open Ebib and choose a citation to insert at the current point."
  (when (ebib-show-list :for-insertion t)
    (multiple-value-bind (target session) (ebib-insertion-target)
      (mini:display-message
       (cond
         (session "在 *Ebib* 里按 c 插入引用；目标：当前 .eikon 页面")
         (target "在 *Ebib* 里按 c 插入引用；目标：~a"
                 (ignore-errors (utils:name target)))
         (t "在 *Ebib* 里按 c 插入引用。"))))))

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
  (let ((library (ebib-current-library)))
    (unless library
      (mini:display-message "先打开一个文献库")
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
           "Citation key（空 = untitled）：")
        (when cancelled-p
          (return-from com-ebib-add nil))
        (let* ((type (if (and type (plusp (length type))) type "article"))
               (key (if (and key (plusp (length key)))
                        key
                        "untitled"))
               (entry (handler-case
                          (native:add-entry library :type type :key key)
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
         (format nil "删除 ~a？（yes/no）" (native:entry-key entry))
         :default "no")
      (when (and (not cancelled-p)
                 answer
                 (string-equal (string-trim '(#\Space #\Tab) answer) "yes"))
        (native:delete-entry entry)
        (refresh-ebib-buffer)
        (mini:display-message "已删除；s 保存库")))))

(define-command (com-ebib-save :name "Ebib save library" :command-table ebib-table) ()
  (ebib-save-current-library))

(define-command (com-ebib-save-all :name "Ebib save all" :command-table ebib-table) ()
  (unless *ebib-database*
    (mini:display-message "没有数据库")
    (return-from com-ebib-save-all nil))
  (handler-case
      (multiple-value-bind (saved failed) (native:save-all *ebib-database*)
        (refresh-ebib-buffer)
        (mini:display-message "已保存 ~d 个库~@[，失败 ~d~]"
                              (length saved) (length failed)))
    (error (condition)
      (mini:display-message "保存失败：~a" condition))))

(define-command (com-ebib-reload :name "Ebib reload" :command-table ebib-table) ()
  (let* ((database *ebib-database*)
         (library (ebib-current-library)))
    (cond
      ((or (null database) (null library))
       (mini:display-message "没有可重读的库"))
      ((null (native:library-path library))
       (mini:display-message "这个库还没有文件；先保存"))
      (t
       (handler-case
           (let ((path (native:library-path library)))
             (native:close-library library :save nil)
             (native:open-library database path :if-loaded :error)
             (refresh-ebib-buffer)
             (mini:display-message "已重新读取：~a" (namestring path)))
         (error (condition)
           (mini:display-message "重读失败：~a" condition)))))))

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
         (target (buffer-local-value buffer :ebib-return-buffer))
         (session (buffer-local-value buffer :ebib-return-session)))
    (handler-case
        (eikonal.editor.api:close-buffer buffer)
      (error (condition)
        (mini:display-message "关不掉：~a" condition)
        (return-from com-ebib-quit nil)))
    (cond
      (session (ebib-return-to-target buffer))
      ((and target
            (member target (frame:buffers clim:*application-frame*) :test #'eq))
       (eikonal.editor.api:show-buffer target)))))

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
