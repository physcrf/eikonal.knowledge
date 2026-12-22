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
       (labels ((save (&key force)
                  (native:save-library library :force force)
                  (refresh-ebib-buffer)
                  (mini:display-message "已保存：~a"
                                        (namestring (native:library-path library)))
                  t))
         (handler-case
             (save)
           (native:native-external-modification-error (condition)
             (multiple-value-bind (answer cancelled-p)
                 (read-minibuffer-line
                  (clim:frame-standard-input clim:*application-frame*)
                  (format nil "磁盘已变化（~a）：覆盖？（yes/no）"
                          (native:native-external-modification-error-path condition))
                  :default "no")
               (if (and (not cancelled-p) answer
                        (string-equal (string-trim '(#\Space #\Tab) answer)
                                      "yes"))
                   (handler-case (save :force t)
                     (error (condition)
                       (mini:display-message "保存失败：~a" condition)
                       nil))
                   (progn (mini:display-message "保存取消；g 可重读")
                          nil))))
           (error (condition)
             (mini:display-message "保存失败：~a" condition)
             nil)))))))

;;; ---------------------------------------------------------------------------
;;; NL1.5：标记、元数据、批量、虚拟库、列
;;; ---------------------------------------------------------------------------

(defun ebib-marks (buffer)
  (or (buffer-local-value buffer :ebib-marks)
      (setf (buffer-local-value buffer :ebib-marks)
            (make-hash-table :test #'equal))))

(defun ebib-marked-entries (&optional (buffer (find-ebib-buffer)))
  "标记的条目；没有标记时退回当前条目（批量命令对单条也适用）。"
  (when buffer
    (let* ((entries (buffer-local-value buffer :ebib-entries))
           (marks (buffer-local-value buffer :ebib-marks))
           (marked (and marks
                        (remove-if-not
                         (lambda (entry) (gethash (native:entry-id entry) marks))
                         entries))))
      (or (and marked (plusp (length marked)) marked)
          (let ((current (current-ebib-entry buffer)))
            (and current (list current)))))))

(defun ebib-toggle-mark (&optional (buffer (current-buffer)))
  (let ((entry (and buffer (current-ebib-entry buffer))))
    (unless entry
      (mini:display-message "光标下没有条目")
      (return-from ebib-toggle-mark nil))
    (let* ((marks (ebib-marks buffer))
           (id (native:entry-id entry)))
      (if (gethash id marks)
          (remhash id marks)
          (setf (gethash id marks) entry))
      (refresh-ebib-buffer buffer)
      (mini:display-message "~a ~a"
                            (if (gethash id (ebib-marks buffer)) "已标记" "取消标记")
                            (native:entry-key entry))
      t)))

(defun ebib-clear-marks (&optional (buffer (find-ebib-buffer)))
  (when (and buffer (buffer-local-value buffer :ebib-marks))
    (clrhash (buffer-local-value buffer :ebib-marks))
    (refresh-ebib-buffer buffer)
    (mini:display-message "已清除标记")
    t))

(defun ebib-batch-apply (function label)
  (let ((entries (ebib-marked-entries)))
    (unless entries
      (mini:display-message "没有条目")
      (return-from ebib-batch-apply nil))
    (dolist (entry entries)
      (funcall function entry))
    (refresh-ebib-buffer)
    (mini:display-message "~a：~d 条（s 保存库）" label (length entries))
    (length entries)))

(defun ebib-batch-add-tag (tag)
  (ebib-batch-apply (lambda (entry) (native:add-entry-tag entry tag))
                    (format nil "加标签 ~a" tag)))

(defun ebib-batch-remove-tag (tag)
  (ebib-batch-apply (lambda (entry) (native:remove-entry-tag entry tag))
                    (format nil "去标签 ~a" tag)))

(defun ebib-batch-set-status (status)
  (ebib-batch-apply (lambda (entry) (native:set-entry-status entry status))
                    (format nil "状态 ~a" status)))

(defun ebib-batch-set-rating (rating)
  (ebib-batch-apply (lambda (entry) (native:set-entry-rating entry rating))
                    (format nil "评分 ~a" rating)))

(defun ebib-batch-set-notes (text)
  (ebib-batch-apply (lambda (entry) (native:set-entry-notes entry text))
                    "改 notes"))

(defun ebib-batch-add-attachment (path)
  (ebib-batch-apply (lambda (entry)
                      (native:add-attachment entry path
                                             :kind (or (pathname-type path) "file")))
                    (format nil "附件 ~a" (file-namestring path))))

(defun ebib-save-virtual-library (name query &key sort)
  (let ((library (ebib-current-library)))
    (unless library
      (mini:display-message "没有库")
      (return-from ebib-save-virtual-library nil))
    (native:save-search library name query :sort sort)
    (mini:display-message "虚拟库 ~a = ~a（s 保存）" name query)
    name))

(defun ebib-apply-virtual-library (name &optional (buffer (find-ebib-buffer)))
  (let* ((library (ebib-current-library))
         (search (and library
                      (find name (native:saved-searches library)
                            :key (lambda (item) (getf item :name))
                            :test #'string=))))
    (cond
      ((null search)
       (mini:display-message "没有虚拟库：~a" name)
       nil)
      ((null buffer) nil)
      (t
       (setf (buffer-local-value buffer :ebib-filter) (getf search :query))
       (let ((sort (first (getf search :sort))))
         (when sort
           (setf (buffer-local-value buffer :ebib-sort)
                 (intern (string-upcase (string sort)) :keyword))))
       (refresh-ebib-buffer buffer)
       (mini:display-message "虚拟库 ~a：~a" name (getf search :query))
       t))))

(defun ebib-virtual-libraries (&optional (library (ebib-current-library)))
  (and library (mapcar (lambda (item) (getf item :name))
                       (native:saved-searches library))))

(defun ebib-set-columns (columns &optional (buffer (find-ebib-buffer)))
  "设置列表列（列关键字列表）；同时写进库设置，下次打开沿用。"
  (let ((normalized (%normalize-columns columns)))
    (unless normalized
      (mini:display-message "没有有效列")
      (return-from ebib-set-columns nil))
    (when buffer
      (setf (buffer-local-value buffer :ebib-columns) normalized))
    (let ((library (ebib-current-library)))
      (when library
        (setf (getf (native:library-settings library) :columns)
              (mapcar (lambda (column) (string-downcase (symbol-name column)))
                      normalized))
        (setf (native:library-dirty-p library) t)))
    (when buffer (refresh-ebib-buffer buffer))
    normalized))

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
;;; NL1.5 list commands: marks / metadata / batch / virtual libraries / columns
;;; ---------------------------------------------------------------------------

(define-command (com-ebib-mark :name "Ebib mark entry" :command-table ebib-table) ()
  (ebib-toggle-mark (current-buffer)))

(define-command (com-ebib-unmark-all :name "Ebib clear marks" :command-table ebib-table) ()
  (ebib-clear-marks (current-buffer)))

(define-command (com-ebib-add-tag :name "Ebib add tag" :command-table ebib-table) ()
  (let ((buffer (current-buffer)))
    (multiple-value-bind (tag cancelled-p)
        (read-minibuffer-line
         (clim:frame-standard-input clim:*application-frame*)
         "标签：" :completions
         (let ((tags '()))
           (dolist (entry (ebib-marked-entries buffer))
             (dolist (tag (native:entry-tags entry))
               (pushnew tag tags :test #'string-equal)))
           tags))
      (unless cancelled-p
        (let ((tag (and tag (string-trim '(#\Space #\Tab) tag))))
          (when (and tag (plusp (length tag)))
            (ebib-batch-add-tag tag)))))))

(define-command (com-ebib-remove-tag :name "Ebib remove tag" :command-table ebib-table) ()
  (let ((buffer (current-buffer)))
    (multiple-value-bind (tag cancelled-p)
        (read-minibuffer-line
         (clim:frame-standard-input clim:*application-frame*)
         "去掉标签：" :completions
         (let ((tags '()))
           (dolist (entry (ebib-marked-entries buffer))
             (dolist (tag (native:entry-tags entry))
               (pushnew tag tags :test #'string-equal)))
           tags))
      (unless cancelled-p
        (let ((tag (and tag (string-trim '(#\Space #\Tab) tag))))
          (when (and tag (plusp (length tag)))
            (ebib-batch-remove-tag tag)))))))

(define-command (com-ebib-set-status :name "Ebib set status" :command-table ebib-table) ()
  (multiple-value-bind (status cancelled-p)
      (read-minibuffer-line
       (clim:frame-standard-input clim:*application-frame*)
       "状态（unread/reading/read/skimmed）：" :default "read"
       :completions '("unread" "reading" "read" "skimmed"))
    (unless cancelled-p
      (let ((status (and status (string-trim '(#\Space #\Tab) status))))
        (when (and status (plusp (length status)))
          (ebib-batch-set-status (string-downcase status)))))))

(define-command (com-ebib-set-rating :name "Ebib set rating" :command-table ebib-table) ()
  (multiple-value-bind (rating cancelled-p)
      (read-minibuffer-line
       (clim:frame-standard-input clim:*application-frame*)
       "评分（1–5，0 清除）：" :default "5"
       :completions '("1" "2" "3" "4" "5" "0"))
    (unless cancelled-p
      (let ((rating (ignore-errors (parse-integer (or rating "") :junk-allowed t))))
        (if (and rating (<= 0 rating 5))
            (ebib-batch-set-rating rating)
            (mini:display-message "评分要是 0–5"))))))

(define-command (com-ebib-notes :name "Ebib set notes" :command-table ebib-table) ()
  (multiple-value-bind (text cancelled-p)
      (read-minibuffer-line
       (clim:frame-standard-input clim:*application-frame*)
       "Notes（空 = 清除）：")
    (unless cancelled-p
      (ebib-batch-set-notes (or text "")))))

(define-command (com-ebib-attach :name "Ebib attach file" :command-table ebib-table) ()
  (let ((path (ebib-read-path "附件路径：")))
    (when path
      (ebib-batch-add-attachment path))))

(define-command (com-ebib-save-search :name "Ebib save virtual library" :command-table ebib-table) ()
  (let* ((buffer (current-buffer))
         (filter (or (buffer-local-value buffer :ebib-filter) "")))
    (multiple-value-bind (name cancelled-p)
        (read-minibuffer-line
         (clim:frame-standard-input clim:*application-frame*)
         "虚拟库名：" :default (if (plusp (length filter)) filter "all"))
      (unless cancelled-p
        (multiple-value-bind (query cancelled-p2)
            (read-minibuffer-line
             (clim:frame-standard-input clim:*application-frame*)
             "过滤条：" :default filter)
          (unless cancelled-p2
            (let ((name (and name (string-trim '(#\Space #\Tab) name)))
                  (query (or query "")))
              (when (and name (plusp (length name)))
                (ebib-save-virtual-library
                 name query
                 :sort (list (string-downcase
                              (symbol-name (or (buffer-local-value buffer :ebib-sort)
                                               :file)))))))))))))

(define-command (com-ebib-apply-search :name "Ebib apply virtual library" :command-table ebib-table) ()
  (multiple-value-bind (name cancelled-p)
      (read-minibuffer-line
       (clim:frame-standard-input clim:*application-frame*)
       "虚拟库：" :completions (ebib-virtual-libraries))
    (unless cancelled-p
      (let ((name (and name (string-trim '(#\Space #\Tab) name))))
        (when (and name (plusp (length name)))
          (ebib-apply-virtual-library name (current-buffer)))))))

(define-command (com-ebib-columns :name "Ebib columns" :command-table ebib-table) ()
  (let* ((buffer (current-buffer))
         (current (%effective-columns buffer)))
    (multiple-value-bind (input cancelled-p)
        (read-minibuffer-line
         (clim:frame-standard-input clim:*application-frame*)
         "列（逗号分隔：key,type,year,author,title,journal,tags,status,rating,notes）："
         :default (format nil "~{~a~^,~}"
                          (mapcar (lambda (column)
                                    (string-downcase (symbol-name column)))
                                  current))
         :completions '("key" "type" "year" "author" "title" "journal"
                        "tags" "status" "rating" "notes"))
      (unless cancelled-p
        (let ((columns (loop for item in (uiop:split-string (or input "") :separator '(#\,))
                             for name = (string-trim '(#\Space #\Tab) item)
                             when (plusp (length name))
                               collect (intern (string-upcase name) :keyword))))
          (ebib-set-columns columns buffer))))))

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
(bind-key 'ebib-table '(#\m) 'com-ebib-mark)
(bind-key 'ebib-table '(#\M) 'com-ebib-unmark-all)
(bind-key 'ebib-table '(#\+) 'com-ebib-add-tag)
(bind-key 'ebib-table '(#\-) 'com-ebib-remove-tag)
(bind-key 'ebib-table '(#\!) 'com-ebib-set-status)
(bind-key 'ebib-table '(#\#) 'com-ebib-set-rating)
(bind-key 'ebib-table '(#\N) 'com-ebib-notes)
(bind-key 'ebib-table '(#\A) 'com-ebib-attach)
(bind-key 'ebib-table '(#\v) 'com-ebib-save-search)
(bind-key 'ebib-table '(#\V) 'com-ebib-apply-search)
(bind-key 'ebib-table '(#\C) 'com-ebib-columns)

(bind-key 'ebib-entry-table '((#\c :control) (#\c :control))
          'com-ebib-entry-commit)
(bind-key 'ebib-entry-table '((#\c :control) (#\k :control))
          'com-ebib-entry-cancel)
