;;; 引用的显示：author-year 解析、度量、绘制、打开与插入。
;;;
;;; 对象数据在 OBJECTS.LISP；这里只回答「显示成什么、占多大、怎么落地」。
;;; 解析只查当前 ebib 会话的 `*default-database*`（CB1 §4 的 v1 决策）；文档
;;; 不自动读 `.bib`，`bibliography-load` 才把文件装进会话。
(cl:in-package #:eikonal.ebib.page)

;;; ---------------------------------------------------------------------------
;;; 解析：key → 条目 → author-year
;;; ---------------------------------------------------------------------------

(defvar *citation-text-provider* nil
  "Optional (OBJECT DOCUMENT) -> string/NIL installed by eikon (XR1 X4).

The provider returns the citation *body* (numeric `[1, 3]` or author-year); NIL
means fall back to the ebib author-year labels.  ebib stays independent of
eikon: only this hook is shared.")

(defvar *citation-database* nil
  "显示/解析时绑定的书级数据库；NIL 时用 ebib 的 *DEFAULT-DATABASE*。")

(defvar *citation-entry-resolver* nil
  "Optional (KEY) -> entry/plist/NIL installed by the UI (NL1.4).

The native library returns a plist `(:summary 'Knuth 1984')` (or the entry's
key/title/author/year); the default path keeps the v1 `EBIB` database lookup.
A non-NIL plist entry's `:summary` is used for author-year labels.")

(defun citation-key-entry (key &optional database)
  "KEY 的条目；DATABASE 优先，其次 *CITATION-DATABASE*，再退会话默认库。

装了 `*CITATION-ENTRY-RESOLVER*` 时由它回答（原生库不构造 v1 entry）。"
  (if *citation-entry-resolver*
      (funcall *citation-entry-resolver* key)
      (let ((database (or database *citation-database* core:*default-database*)))
        (and database (core:find-entry database key)))))

(defun citation-entry-summary (key &optional database)
  "KEY 的 author-year 标签；兼容 v1 entry 与 resolver 的 plist。"
  (let ((entry (citation-key-entry key database)))
    (cond
      ((null entry) nil)
      ((consp entry) (or (getf entry :summary)
                         (format nil "~@[~a~]~@[ ~a~]"
                                 (getf entry :author) (getf entry :year))))
      (t (core:entry-summary entry)))))

(defun citation-entry-label (key &optional database)
  "KEY 的 author-year 标签（`Knuth 1984` / `Knuth et al. 1984`）；缺库/缺 key 时 NIL。

复用 ebib 核心公开的 ENTRY-SUMMARY（v1）或原生 resolver 的 `:SUMMARY`：页面层
不另写一份 family-name 启发式，免得显示与 ebib 列表/导出各说一套。"
  (citation-entry-summary key database))

(defun citation-missing-keys (object)
  "OBJECT 里在它的数据库（或会话默认库）查不到的 key（有序）。"
  (let ((database (citation-database object)))
    (remove-if (lambda (key) (citation-key-entry key database))
               (citation-keys object))))

(defun citation-resolved-p (object)
  "OBJECT 的每个 key 都能解析吗？"
  (null (citation-missing-keys object)))

(defun %summary-author-year (summary)
  "把 `Knuth 1984` / `Knuth et al. 1984` 拆成 author 与 4 位年份。

拆不出来时返回 NIL，调用方原样用 SUMMARY（例如只有 author 或只有 year 的条目）。"
  (when summary
    (let ((space (position #\Space summary :from-end t)))
      (when (and space
                 (= 4 (- (length summary) (1+ space)))
                 (every #'digit-char-p (subseq summary (1+ space))))
        (values (subseq summary 0 space)
                (subseq summary (1+ space)))))))

(defun %citation-key-label (key form database)
  "一个 key 在 FORM 下的显示文字；缺 key 时 `[key?]`。"
  (let ((label (citation-entry-label key database)))
    (cond
      ((null label) (format nil "[~a?]" key))
      ((eq form :textual)
       (multiple-value-bind (author year) (%summary-author-year label)
         (if (and author year)
             (format nil "~a (~a)" author year)
             label)))
      (t label))))

(defun citation-display-text (object)
  "OBJECT 的可读文字：author-year，单/多 key、pre/post、括号/叙述式。

规则固定在这里（实现与测试共用）：
  括号式 `(see Knuth 1984, p. 3)`
  叙述式 `see Knuth (1984), p. 3`
多个 key 用 `; ` 分隔；缺 key 显示 `[key?]`。所有 key 都缺时不再套括号，整段就是
`[key?]`——这是明确的降级标记，不是一条能解析的引用。"
  (let* ((form (citation-form object))
         (keys (citation-keys object))
         (database (citation-database object))
         (labels (mapcar (lambda (key) (%citation-key-label key form database)) keys))
         (body (or (citation-display-body object)
                   (format nil "~{~a~^; ~}" labels)))
         (numeric (citation-display-numeric-p object))
         (pre (citation-pre object))
         (post (citation-post object))
         (all-missing (= (length labels)
                         (length (citation-missing-keys object)))))
    (cond
      ;; Numeric bodies already carry their own square brackets ([1, 3] /
      ;; [key?]); wrapping them in the author-year parentheses produced ([1]).
      (numeric
       (format nil "~@[~a ~]~a~@[, ~a~]" pre body post))
      (all-missing body)
      ((eq form :parenthetical)
       (format nil "(~@[~a ~]~a~@[, ~a~])" pre body post))
      (t
       (format nil "~@[~a ~]~a~@[, ~a~]" pre body post)))))

(defun citation-reset-display-body (object)
  "Drop the cached derived body (e.g. after a style switch)."
  (setf (citation-display-body object) nil
        (citation-display-numeric-p object) nil)
  object)

(defun citation-plain-text (object)
  "纯文本投影：与显示文字一致（复制/搜索/聊天可见）。"
  (citation-display-text object))

;;; ---------------------------------------------------------------------------
;;; 打开
;;; ---------------------------------------------------------------------------

(defvar *citation-opener* nil
  "把引用对象变成「打开条目」的函数；由 eikonal.ebib.ui 安装。

page 层不依赖 ui，所以这里只放钩子：有 UI 时打开条目编辑器/列表，没有就给一条
明确消息，而不是把 key 当 URL 复制到 kill ring。")

(defun open-citation (object)
  "打开 OBJECT 指向的文献条目；返回打开动作的结果。"
  (if (functionp *citation-opener*)
      (funcall *citation-opener* object)
      (progn
        (api:display-message
         "引用 ~a：打开条目需要 ebib 列表 UI（M-x ebib）。"
         (citation-display-text object))
        nil)))

(defmethod api:open-link ((object citation-object))
  "C-c C-o / 只读页面点击：引用不是 URL，交给 ebib 的打开动作。"
  (open-citation object))

;;; ---------------------------------------------------------------------------
;;; 排版
;;; ---------------------------------------------------------------------------

(defmethod api:inline-object-p ((object citation-object))
  t)

(defmethod api:inline-object-metrics ((object citation-object) stream)
  (api:text-render-metrics (citation-display-text object)
                           stream
                           (clim:medium-text-style stream)))

(defun %citation-ink (object)
  "解析成功用 link face，缺 key 用 warning face（明确降级，不删对象）。"
  (if (citation-resolved-p object)
      (or (ignore-errors (api:theme-face-ink :link :foreground nil))
          (clim:make-rgb-color 0.20 0.35 0.75))
      (or (ignore-errors (api:theme-face-ink :warning :foreground nil))
          (clim:make-rgb-color 0.75 0.45 0.10))))

(defmethod api:inline-object-typeset-box ((object citation-object)
                                          &key stream width document numbering
                                            metrics)
  "The citation body for the current document (numeric/author-year), measured.

DOCUMENT is the typeset context's document; the eikon provider decides the body
from the style index.  The cached body is what DRAW-INLINE-OBJECT uses, so the
box and the painted text agree even when no document is available at draw time."
  (declare (ignore width numbering))
  (when (and *citation-text-provider* document)
    (let ((body (ignore-errors (funcall *citation-text-provider* object document))))
      ;; Set NIL too: switching numeric -> author-year must drop the old [1].
      (setf (citation-display-body object) body
            (citation-display-numeric-p object) (not (null body)))))
  (let* ((text (citation-display-text object))
         (size (or (ignore-errors
                     (clim:text-style-size (clim:medium-text-style stream)))
                   10)))
    (multiple-value-bind (text-width ascent descent)
        (if metrics
            (eikonal.typesetting:measure-run metrics nil text)
            (values (or (ignore-errors (clim:stream-string-width stream text))
                        (* size (length text) 0.5))
                    (* size 0.75)
                    (* size 0.25)))
      (eikonal.typesetting:make-hbox
       :width (max 0.0 text-width)
       :height ascent
       :depth descent))))

(defmethod api:draw-inline-object ((object citation-object) stream x y ascent)
  (declare (ignore ascent))
  (let* ((text (citation-display-text object))
         (style (clim:medium-text-style stream))
         (ink (%citation-ink object))
         (width (clim:stream-string-width stream text :text-style style)))
    (clim:draw-text* stream text x y :ink ink :text-style style)
    ;; 解析成功才画下划线：缺 key 的警示文字不该看起来像可点的正常引用。
    (when (citation-resolved-p object)
      (clim:draw-line* stream x (+ y 3) (+ x width) (+ y 3) :ink ink))
    object))

(defmethod api:inline-object-click ((object citation-object) pane line column x y)
  "只读视图点击打开条目；可编辑视图只提示 C-c C-o（保留放光标语义）。"
  (declare (ignore pane line column x y))
  (let ((session (api:current-document-session)))
    (if (and session (api:session-read-only-p session))
        (progn (open-citation object) t)
        (progn
          (api:display-message
           "引用：~a（C-c C-o 打开）" (citation-display-text object))
          nil))))

(defmethod api:inline-object-presentation-type ((object citation-object))
  (clim:presentation-type-of object))

;;; ---------------------------------------------------------------------------
;;; 插入
;;; ---------------------------------------------------------------------------

(defun insert-citation-into-session (session object)
  "把 OBJECT 作为行内对象插到 SESSION 的光标处（替换选区）；返回 OBJECT。

tree document 的结构入口：走 `SESSION-EDIT :INSERT-OBJECT`，由 mode/节点能力
检查（:inline.object）并进事务，undo/redo 与 dirty 照常。"
  (let* ((caret (api:view-state-caret (api:session-view-state session)))
         (range (api:make-document-range caret caret)))
    (api:session-edit session :insert-object
                      :range range
                      :nodes (list (citation-object-node object)))
    object))

(defun insert-citation-into-buffer (buffer cursor object)
  "把 OBJECT 作为行内对象插到 BUFFER 的 CURSOR 处；返回 OBJECT。

保留给「目标仍是 buffer」的调用方（.eikon 走 SESSION 版）；纯文本缓冲不经过这里，
仍按 citation backend 插字面字符串。"
  (api:insert-nodes-at-cursor buffer cursor
                              (list (citation-object-node object)))
  object)
