;;; 引用的用户命令：插入、编辑、文档内引用扫描。
;;;
;;; 插入走 `SESSION-EDIT :INSERT-OBJECT`（与 eikon 的链接/图片/公式同一条事务路径）；
;;; 编辑原地改对象并用 `NOTE-DOCUMENT-OBJECT-EDIT` 记撤销，与 link 的编辑协议一致。
;;; 打开列表/条目编辑器这些 UI 动作在 eikonal.ebib.ui。
(cl:in-package #:eikonal.ebib.page)

;;; ---------------------------------------------------------------------------
;;; 小工具
;;; ---------------------------------------------------------------------------

(defun citation-key-completions ()
  "当前 ebib 会话里所有条目的 key（给迷你缓冲 TAB 补全）；没有数据库时 NIL。"
  (let ((database core:*default-database*))
    (when database
      (sort (mapcar #'core:bib-entry-key (core:all-entries database))
            #'string-lessp))))

(defun %refresh-eikon-generated-blocks (session)
  "Best-effort: refresh eikon's derived TOC/bibliography after a citation edit.

The page layer stays independent of eikonal: when the .eikon mode is not
loaded the lookup is simply NIL."
  (let* ((package (find-package "EIKONAL.EIKON"))
         (symbol (and package
                      (find-symbol "EIKON-UPDATE-GENERATED-BLOCKS" package))))
    (when (and symbol (fboundp symbol))
      (ignore-errors (funcall symbol (api:session-document session))))))

(defun %citation-session ()
  "当前 document session；不是 tree document 时报一条用户能懂的错误。"
  (let ((session (api:current-document-session)))
    (unless session
      (error "当前窗口不是 document surface；引用只能插进 .eikon 页面。"))
    (unless (typep (api:session-document session) 'base:tree-document)
      (error "当前文档不是 tree document；引用只能插进 .eikon 页面。"))
    session))

(defun %citation-caret (session)
  (api:view-state-caret (api:session-view-state session)))

(defun %citation-object-at-point (session)
  (let ((object (api:session-object-at session (%citation-caret session))))
    (when (typep object 'citation-object)
      object)))

(defun %join-names (keywords)
  (format nil "~{~a~^, ~}" (mapcar (lambda (keyword)
                                     (string-downcase (symbol-name keyword)))
                                   keywords)))

(defun %read-citation-field (prompt &key default completions)
  (api:read-minibuffer-line (clim:frame-standard-input clim:*application-frame*)
                            prompt
                            :default default
                            :completions completions))

(defun %read-citation-keys (&key default)
  "读一个或多个 key（逗号分隔），返回字符串表；取消/空输入按 DEFAULT。"
  (multiple-value-bind (input cancelled-p)
      (%read-citation-field "Citation keys（逗号分隔）"
                            :default default
                            :completions (citation-key-completions))
    (unless cancelled-p
      (let ((input (string-trim '(#\Space #\Tab) (or input ""))))
        (unless (zerop (length input))
          (%normalize-keys input))))))

;;; ---------------------------------------------------------------------------
;;; 插入
;;; ---------------------------------------------------------------------------

(api:define-user-command (citation-insert
                          :name "Insert citation"
                          :command-table api:global-table) ()
  "在光标处插入一个文献引用（key 逗号分隔，TAB 用 ebib 条目 key 补全）。

引用只存 key/pre/post/form；显示 author-year 时现查当前 ebib 会话。插进 .eikon
tree document 才是结构化对象；纯文本缓冲仍请用 ebib 的文本 citation backend。"
  (handler-case
      (let* ((session (%citation-session))
             (keys (%read-citation-keys)))
        (unless keys
          (api:display-message "没有插入引用：key 是空的。")
          (return-from citation-insert nil))
        (let ((object (make-citation :keys keys)))
          (insert-citation-into-session session object)
          (%refresh-eikon-generated-blocks session)
          (api:refresh-current-pane clim:*application-frame*)
          (api:display-message "已插入引用：~a" (citation-display-text object))
          object))
    (error (condition)
      (api:display-message "没有插入引用：~a" condition)
      nil)))

;;; ---------------------------------------------------------------------------
;;; 编辑
;;; ---------------------------------------------------------------------------

(api:define-user-command (citation-edit
                          :name "Edit citation"
                          :command-table api:global-table) ()
  "改光标处引用的 keys / pre / post / form（一个事务，可撤销）。"
  (handler-case
      (let* ((session (%citation-session))
             (object (%citation-object-at-point session)))
        (unless object
          (api:display-message "光标处没有文献引用。")
          (return-from citation-edit nil))
        (let* ((before (list (copy-list (citation-keys object))
                             (citation-pre object)
                             (citation-post object)
                             (citation-form object))))
          (multiple-value-bind (keys cancelled-p)
              (%read-citation-keys :default (format nil "~{~a~^,~}"
                                                    (citation-keys object)))
            (when cancelled-p
              (return-from citation-edit nil))
            (unless keys
              (api:display-message "key 是空的；引用没有改。")
              (return-from citation-edit nil))
            (multiple-value-bind (pre pre-cancelled-p)
                (%read-citation-field "Citation pre（可空）"
                                      :default (or (citation-pre object) ""))
              (when pre-cancelled-p
                (return-from citation-edit nil))
              (multiple-value-bind (post post-cancelled-p)
                  (%read-citation-field "Citation post（可空）"
                                        :default (or (citation-post object) ""))
                (when post-cancelled-p
                  (return-from citation-edit nil))
                (multiple-value-bind (form form-cancelled-p)
                    (%read-citation-field
                     "Citation form（parenthetical/textual）"
                     :default (string-downcase (symbol-name (citation-form object)))
                     :completions '("parenthetical" "textual"))
                  (when form-cancelled-p
                    (return-from citation-edit nil))
                  (let ((after (list keys pre post
                                     (%normalize-form (string-trim
                                                       '(#\Space #\Tab)
                                                       (or form ""))))))
                    (labels ((install (values)
                               (edit-citation-object
                                object
                                :keys (first values)
                                :pre (second values)
                                :post (third values)
                                :form (fourth values))))
                      (install after)
                      (api:note-document-object-edit
                       (api:session-document session)
                       (lambda () (install before))
                       (lambda () (install after))))
                    (%refresh-eikon-generated-blocks session)
                    (api:refresh-current-pane clim:*application-frame*)
                    (api:display-message "已改引用：~a"
                                         (citation-display-text object))
                    object)))))))
    (error (condition)
      (api:display-message "引用没有改：~a" condition)
      nil)))

;;; ---------------------------------------------------------------------------
;;; 文档内引用扫描（P3 的基础查询）
;;; ---------------------------------------------------------------------------

(defun citations-in-document (document)
  "DOCUMENT 里的所有引用，按文档顺序。

每项是 `(:index :path :keys :object)`：INDEX 是第几个引用，PATH 是节点路径
（块内引用也有），KEYS 是对象自己的 key 表。与 links-in-document 同构。"
  (let ((found '()))
    (labels ((walk (nodes path)
               (loop for node in nodes
                     for index from 0
                     do (case (api:node-kind node)
                          (:inline-object
                           (let ((object (api:node-object node)))
                             (when (typep object 'citation-object)
                               (push (list :index (length found)
                                           :path (append path (list index))
                                           :keys (copy-list (citation-keys object))
                                           :object object)
                                     found))))
                          (:block
                           (walk (coerce (api:node-children node) 'list)
                                 (append path (list index))))))))
      (walk (coerce (api:document-nodes document) 'list) '()))
    (nreverse found)))
