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
  "Optional (OBJECT DOCUMENT) -> body/NIL [, NUMERIC-P [, STYLED-RUNS]] installed by eikon (XR1 X4).

The provider returns the citation *body* (numeric `[1, 3]` or author-year).
NIL means fall back to the ebib author-year labels.  An optional second value
NUMERIC-P defaults to `(not (null body))`; providers returning `(values BODY NIL)`
use the author-year prefix/parentheses/item path with a custom body.  STYLED-RUNS,
when present, is a list of (TEXT ATTRIBUTES) pieces for BODY and lets drawing
preserve inline styles; the caret/plain display still uses BODY.  ebib stays
independent of eikon: only this hook is shared.")

(defvar *citation-database* nil
  "显示/解析时绑定的书级数据库；NIL 时用 ebib 的 *DEFAULT-DATABASE*。")

(defvar *citation-entry-resolver* nil
  "Optional (KEY) -> entry/plist/NIL installed by the UI (NL1.4).

The native library returns a plist `(:summary 'Knuth 1984')` (or the entry's
key/title/author/year); the default path keeps the v1 `EBIB` database lookup.
A non-NIL plist entry's `:summary` is used for author-year labels.")

(defun citation-key-entry (key &optional database)
  "KEY 的条目；DATABASE 优先，其次 *CITATION-DATABASE*，再退 resolver/会话默认库。

显式给的 DATABASE（例如书级作用域里 .bib 载入的 v1 数据库）必须先查：
`*CITATION-ENTRY-RESOLVER*` 只查原生会话库，拿它回答所有查找会让书级
bibliography 里的 key 永远显示成 `[key?]`。没给数据库时才用 resolver
（原生库不构造 v1 entry），再退 v1 的 *DEFAULT-DATABASE*。"
  (let ((database (or database *citation-database*)))
    (cond
      (database (core:find-entry database key))
      (*citation-entry-resolver* (funcall *citation-entry-resolver* key))
      (t (let ((default core:*default-database*))
           (and default (core:find-entry default key)))))))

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

(defun %citation-trim-range (string start end)
  "Trim whitespace around STRING[START,END); return (values START END)."
  (loop while (and (< start end)
                   (member (char string start)
                           '(#\Space #\Tab #\Newline #\Return)))
        do (incf start))
  (loop while (and (< start end)
                   (member (char string (1- end))
                           '(#\Space #\Tab #\Newline #\Return)))
        do (decf end))
  (values start end))

(defun %citation-numeric-body-items (body)
  "Parse the items of a numeric body such as `[15, 16, 17]`.

Return a list of (TEXT START END) where START/END index BODY.  NIL when the
body has no bracketed item list.  Separators are not part of any item; the
caller uses that so a caret on a comma/bracket has no single reference."
  (let ((left (position #\[ body))
        (right (position #\] body :from-end t)))
    (when (and left right (< left right))
      (let ((items '())
            (start (1+ left)))
        (loop
          (let* ((comma (position #\, body :start start :end right))
                 (end (or comma right)))
            (multiple-value-bind (trim-start trim-end)
                (%citation-trim-range body start end)
              (push (list (subseq body trim-start trim-end)
                          trim-start trim-end)
                    items))
            (if comma
                (setf start (1+ comma))
                (return))))
        (nreverse items)))))

(defun %citation-author-year-items (object body)
  "Key spans when BODY is the author-year join of OBJECT's labels, else NIL."
  (let* ((form (citation-form object))
         (database (citation-database object))
         (labels (mapcar (lambda (key) (%citation-key-label key form database))
                         (citation-keys object)))
         (author-body (format nil "~{~a~^; ~}" labels)))
    (when (string= body author-body)
      (let ((position 0)
            (items '()))
        (loop for key in (citation-keys object)
              for label in labels
              do (push (list key label position (+ position (length label)))
                       items)
                 (incf position (+ (length label) 2)))
        (nreverse items)))))

(defun %citation-display-items (object body numeric)
  "Per-key (KEY TEXT START END) in BODY, or NIL when it cannot be attributed."
  (if numeric
      (let ((parsed (%citation-numeric-body-items body)))
        (when (and parsed
                   (= (length parsed) (length (citation-keys object))))
          (loop for (text start end) in parsed
                for key in (citation-keys object)
                collect (list key text start end))))
      (%citation-author-year-items object body)))

(defun %citation-display-parts (object)
  "Return (values PREFIX BODY SUFFIX ITEMS) for OBJECT's rendered text.

ITEMS are (KEY TEXT START END) positions in the full PREFIX+BODY+SUFFIX text.
Kept next to CITATION-DISPLAY-TEXT so the character the caret covers and the
reference it reports can never use two different spellings."
  (let* ((pre (citation-pre object))
         (post (citation-post object))
         (form (citation-form object))
         (database (citation-database object))
         (labels (mapcar (lambda (key) (%citation-key-label key form database))
                         (citation-keys object)))
         (author-body (format nil "~{~a~^; ~}" labels))
         (body (or (citation-display-body object) author-body))
         (numeric (citation-display-numeric-p object))
         (all-missing (= (length labels)
                         (length (citation-missing-keys object))))
         (prefix "")
         (suffix ""))
    (cond
      ;; Numeric bodies already carry their own square brackets ([1, 3] /
      ;; [key?]); wrapping them in the author-year parentheses produced ([1]).
      (numeric
       (setf prefix (if pre (concatenate 'string pre " ") "")
             suffix (if post (concatenate 'string ", " post) "")))
      (all-missing nil)
      ((eq form :parenthetical)
       (setf prefix (concatenate 'string "("
                                 (if pre (concatenate 'string pre " ") ""))
             suffix (concatenate 'string
                                 (if post (concatenate 'string ", " post) "")
                                 ")")))
      (t
       (setf prefix (if pre (concatenate 'string pre " ") "")
             suffix (if post (concatenate 'string ", " post) ""))))
    (let ((base (length prefix))
          (items (%citation-display-items object body numeric)))
      (values prefix body suffix
              (loop for (key text start end) in items
                    collect (list key text (+ base start) (+ base end)))))))

(defun citation-display-text (object)
  "OBJECT 的可读文字：author-year，单/多 key、pre/post、括号/叙述式。

规则固定在这里（实现与测试共用）：
  括号式 `(see Knuth 1984, p. 3)`
  叙述式 `see Knuth (1984), p. 3`
多个 key 用 `; ` 分隔；缺 key 显示 `[key?]`。所有 key 都缺时不再套括号，整段就是
`[key?]`——这是明确的降级标记，不是一条能解析的引用。"
  (multiple-value-bind (prefix body suffix)
      (%citation-display-parts object)
    (concatenate 'string prefix body suffix)))

(defun citation-display-item-at-index (object index)
  "The (values KEY TEXT) displayed at character INDEX of OBJECT, or NIL.

INDEX is into CITATION-DISPLAY-TEXT.  Text not owned by a key (brackets,
separators, pre/post) has no single item."
  (multiple-value-bind (prefix body suffix items)
      (%citation-display-parts object)
    (declare (ignore prefix body suffix))
    (loop for (key text start end) in items
          when (and (<= start index) (< index end))
            return (values key text))))

(defun citation-key-at-index (object index)
  "The citation key whose display contains character INDEX, or NIL."
  (nth-value 0 (citation-display-item-at-index object index)))

(defun citation-reset-display-body (object)
  "Drop the cached derived body (e.g. after a style switch)."
  (setf (citation-display-body object) nil
        (citation-display-numeric-p object) nil
        (citation-provider-runs object) nil
        (citation-display-runs object) nil)
  object)

(defun citation-apply-provider (object document)
  "Install the eikon provider's body for OBJECT and return it.

The provider may return a second value NUMERIC-P; when omitted it defaults to
whether BODY is non-NIL, preserving numeric providers.  A non-numeric body is
rendered through the author-year prefix/parentheses path."
  (when (and *citation-text-provider* document)
    (let* ((values (multiple-value-list
                    (ignore-errors
                      (funcall *citation-text-provider* object document))))
           (body (first values))
           (numeric-p (if (rest values)
                          (second values)
                          (not (null body))))
           (runs (and (not (null body)) (third values))))
      (setf (citation-display-body object) body
            (citation-display-numeric-p object)
            (and numeric-p (not (null body)))
            (citation-provider-runs object) runs
            (citation-display-runs object) nil)))
  (values (citation-display-body object)
          (citation-display-numeric-p object)))

(defun %citation-run-style (base attributes)
  (let* ((base-family (clim:text-style-family base))
         (family (if (getf attributes :code) :fix base-family))
         (bold (getf attributes :bold))
         (italic (getf attributes :italic))
         (face (cond
                 ((and bold italic) :bold-italic)
                 (bold :bold)
                 (italic :italic)
                 (t (clim:text-style-face base))))
         (base-size (or (ignore-errors (clim:text-style-size base)) 10))
         (script (getf attributes :script))
         (size (if (member script '(:super :sub))
                   (max 6 (round (* base-size 0.7)))
                   base-size)))
    (or (ignore-errors (clim:make-text-style family face size)) base)))

(defun %citation-display-run-segments (object)
  "Return full display (text attributes) segments when provider runs match body."
  (let ((runs (citation-provider-runs object)))
    (when (and (listp runs)
               (every (lambda (run)
                        (and (consp run) (stringp (first run))))
                      runs))
      (multiple-value-bind (prefix body suffix)
          (%citation-display-parts object)
        (let ((joined (with-output-to-string (out)
                        (dolist (run runs)
                          (write-string (first run) out)))))
          (when (string= joined body)
            (append
             (when (plusp (length prefix))
               (list (list prefix nil)))
             runs
             (when (plusp (length suffix))
               (list (list suffix nil))))))))))

(defun citation-plain-text (object)
  "纯文本投影：与显示文字一致（复制/搜索/聊天可见）。"
  (citation-display-text object))

(defun %citation-strip-protection (text)
  "Drop BibTeX case-protection braces from TEXT, keeping escapes intact."
  (if (null text)
      nil
      (with-output-to-string (out)
        (let ((escaped nil))
          (loop for character across text
                do (cond
                     (escaped
                      (write-char character out)
                      (setf escaped nil))
                     ((char= character #\\)
                      (write-char character out)
                      (setf escaped t))
                     ((or (char= character #\{) (char= character #\}))
                      nil)
                     (t (write-char character out))))))))

(defun %citation-entry-parts (entry)
  "Return (values SUMMARY TITLE YEAR AUTHOR JOURNAL) for a v1 entry or plist."
  (cond
    ((consp entry)
     (values (getf entry :summary)
             (getf entry :title)
             (getf entry :year)
             (getf entry :author)
             (getf entry :journal)))
    (t
     (values (core:entry-summary entry)
             (core:entry-title entry)
             (core:entry-year entry)
             (core:entry-author entry)
             (core:entry-field entry "journal")))))

(defun citation-entry-description (key &optional database)
  "A short one-line description of KEY for minibuffer display.

Uses the same database resolution as CITATION-ENTRY-LABEL, so what the caret
reports here matches the text the citation was painted with."
  (let ((entry (citation-key-entry key database)))
    (if (null entry)
        "文献库里没有这个条目"
        (multiple-value-bind (summary title year author journal)
            (%citation-entry-parts entry)
          (declare (ignore author))
          (let* ((title (and title (%citation-strip-protection title)))
                 (journal (and journal (%citation-strip-protection journal)))
                 (title-part (cond
                               ((and title journal)
                                (format nil "~a, ~a" title journal))
                               (title title)
                               (t nil)))
                 (parts '()))
            (when (and summary (plusp (length summary)))
              (push summary parts))
            (when title-part (push title-part parts))
            (when (and year
                       (plusp (length year))
                       (not (and summary (search year summary))))
              (push year parts))
            (if parts
                (format nil "~{~a~^ — ~}" (nreverse parts))
                "没有作者/标题/年份字段"))))))

(defun citation-display-info (object index)
  "Minibuffer text for the character INDEX of OBJECT's display."
  (multiple-value-bind (key text)
      (citation-display-item-at-index object index)
    (if key
        (format nil "文献 ~a（~a）：~a"
                text key
                (citation-entry-description key (citation-database object)))
        (format nil "文献引用：~a" (citation-display-text object)))))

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

;;; ---------------------------------------------------------------------------
;;; 光标：进入引用的显示文字
;;; ---------------------------------------------------------------------------
;;;
;;; 引用是文字型对象，光标以前只停在对象两侧。用户 2026-12-16 要求引用里的
;;; `[15, 16, 17]` 也能像普通字符串一样走进去：文档位置的 INTERNAL 槽存显示文字
;;; 的字符下标（与公式的内部坐标同一协议），对象自己画这一格的块光标，并在
;;; minibuffer 报出光标下那条文献。
;;;
;;; `INLINE-OBJECT-TEXT-LIKE-P` 让这个对象不带“对象边界”额外停靠位：普通左右键
;;; 落到它上面就直接进入字符，走到边时清掉 INTERNAL 并接着走相邻文本。引用仍是
;;; 结构对象（key/pre/post/form），所以内部拒绝浏览器式文本插入/删除。

(defun %citation-pane-session (&optional pane (fallback t))
  "The document session for PANE, or the current one when PANE has none."
  (or (and pane
           (ignore-errors (api:document-surface-session pane)))
      (and fallback
           (ignore-errors (api:current-document-session)))))

(defun %citation-node-object (document path)
  "The inline object at PATH, or NIL when PATH is not an inline-object node."
  (let ((node (and document path
                   (ignore-errors (api:document-node-at-path document path)))))
    (and node
         (eq (api:node-kind node) :inline-object)
         (api:node-object node))))

(defun %citation-caret-internal (pane object &key (fallback t))
  "Return (values PATH INDEX) when PANE's caret is inside OBJECT, else NIL."
  (let* ((session (%citation-pane-session pane fallback))
         (state (and session (api:session-view-state session)))
         (document (and session (api:session-document session)))
         (caret (and state (api:view-state-caret state)))
         (internal (and caret (api:document-position-internal caret))))
    (when (and document caret internal
               (= (length internal) 1)
               (integerp (aref internal 0)))
      (let ((path (api:document-position-path caret)))
        (when (eq object (%citation-node-object document path))
          (values path (aref internal 0)))))))

(defun %citation-object-node-path (document caret object)
  "PATH of OBJECT from CARET: its node, or the sibling just before CARET.

The second case is how a right-boundary caret enters: the document position is
at column 0 of the following text node, not on the object itself."
  (let* ((path (api:document-position-path caret))
         (depth (length path))
         (offset (api:document-position-offset caret))
         (node (and depth
                    (ignore-errors (api:document-node-at-path document path)))))
    (cond
      ((and node
            (eq (api:node-kind node) :inline-object)
            (eq (api:node-object node) object))
       path)
      ((and (zerop offset)
            (plusp depth)
            (plusp (aref path (1- depth)))
            (or (null node)
                (eq (api:node-kind node) :text)))
       (let ((previous (copy-seq path)))
         (decf (aref previous (1- depth)))
         (when (eq object (%citation-node-object document previous))
           previous)))
      (t nil))))

(defun %citation-show-info (object index)
  "Report the reference under INDEX in the minibuffer."
  (api:display-message "~a" (citation-display-info object index)))

(defun %citation-string-width (stream text style)
  "Width of TEXT on STREAM, with a proportional fallback when unmeasurable."
  (or (and stream
           (ignore-errors
             (clim:stream-string-width stream text :text-style style)))
      (* (or (and style (ignore-errors (clim:text-style-size style))) 10)
         (length text)
         0.5)))

(defun %citation-display-index-at-x (object x stream)
  "The character index of OBJECT's display at local pixel X."
  (let* ((text (citation-display-text object))
         (style (and stream (ignore-errors (clim:medium-text-style stream))))
         (length (length text)))
    (cond
      ((zerop length) 0)
      ((<= x 0) 0)
      (t
       (loop for index from 0 below length
             for right = (%citation-string-width
                          stream (subseq text 0 (1+ index)) style)
             when (< x right) return index
             finally (return (1- length)))))))

(defun %citation-draw-internal-caret (object stream x y ascent)
  "Draw the block caret over OBJECT's current display character, if any."
  (multiple-value-bind (path index)
      (%citation-caret-internal stream object :fallback nil)
    (declare (ignore path))
    (when index
      (let* ((text (citation-display-text object))
             (index (max 0 (min index (1- (length text)))))
             (style (clim:medium-text-style stream))
             (prefix-width (%citation-string-width
                            stream (subseq text 0 index) style))
             (character (string (char text index)))
             (character-width (%citation-string-width stream character style))
             (size (or (ignore-errors (clim:text-style-size style)) 10))
             (line-ascent (or (ignore-errors
                               (clim:text-style-ascent style stream))
                              ascent))
             (line-descent (or (ignore-errors
                                (clim:text-style-descent style stream))
                               (* size 0.25)))
             (height (+ line-ascent line-descent))
             (top (- y line-ascent))
             (ink (or (ignore-errors
                       (api:theme-face-ink :cursor :background nil))
                      (clim:make-rgb-color 0.28 0.47 1.0)))
             (text-ink (or (ignore-errors
                            (api:theme-face-ink :cursor :foreground nil))
                           clim:+white+)))
        (clim:draw-rectangle*
         stream
         (+ x prefix-width)
         (+ top (round (* height 0.10)))
         (+ x prefix-width character-width)
         (+ top (- height (round (* height 0.05))))
         :filled t :ink ink)
        (clim:draw-text* stream character (+ x prefix-width) y
                         :ink text-ink :text-style style)
        t))))

(defmethod api:inline-object-typeset-box ((object citation-object)
                                          &key stream width document numbering
                                            metrics)
  "The citation body for the current document (numeric/author-year), measured.

DOCUMENT is the typeset context's document; the eikon provider decides the body
from the style index.  The cached body is what DRAW-INLINE-OBJECT uses, so the
box and the painted text agree even when no document is available at draw time."
  (declare (ignore width numbering))
  ;; Keep NIL too: switching numeric -> author-year must drop the old [1].
  (citation-apply-provider object document)
  (let* ((text (citation-display-text object))
         (style (and stream (ignore-errors (clim:medium-text-style stream))))
         (segments (%citation-display-run-segments object))
         (runs
           (when segments
             (loop for (run-text attributes) in segments
                   when (and run-text (plusp (length run-text)))
                     collect (let* ((run-style
                                      (and style
                                           (ignore-errors
                                             (%citation-run-style
                                              style attributes))))
                                    (width
                                      (or (and metrics
                                               (nth-value
                                                0
                                                (eikonal.typesetting:measure-run
                                                 metrics run-style run-text)))
                                          (and stream
                                               (ignore-errors
                                                 (clim:stream-string-width
                                                  stream run-text
                                                  :text-style
                                                  (or run-style style))))
                                          (length run-text))))
                             (list run-text attributes width)))))
         (size (or (ignore-errors (clim:text-style-size style)) 10)))
    (setf (citation-display-runs object) runs)
    (multiple-value-bind (text-width ascent descent)
        (if metrics
            (eikonal.typesetting:measure-run metrics nil text)
            (values (or (ignore-errors (clim:stream-string-width stream text))
                        (* size (length text) 0.5))
                    (* size 0.75)
                    (* size 0.25)))
      (eikonal.typesetting:make-hbox
       :width (max 0.0 (if runs
                           (reduce #'+ runs :key #'third :initial-value 0.0)
                           text-width))
       :height ascent
       :depth descent))))

(defmethod api:draw-inline-object ((object citation-object) stream x y ascent)
  (let* ((text (citation-display-text object))
         (style (clim:medium-text-style stream))
         (ink (%citation-ink object))
         (runs (citation-display-runs object))
         (width (if runs
                    (reduce #'+ runs :key #'third :initial-value 0.0)
                    (clim:stream-string-width stream text :text-style style))))
    (if runs
        (let ((cursor x)
              (base-size (or (ignore-errors (clim:text-style-size style)) 10)))
          (dolist (run runs)
            (destructuring-bind (run-text attributes run-width) run
              (when (plusp (length run-text))
                (let* ((run-style (%citation-run-style style attributes))
                       (script (getf attributes :script))
                       (run-y (cond
                                ((eq script :super)
                                 (- y (* 0.35 base-size)))
                                ((eq script :sub)
                                 (+ y (* 0.15 base-size)))
                                (t y))))
                  (clim:draw-text* stream run-text cursor run-y
                                   :ink ink :text-style run-style)
                  (when (getf attributes :strikethrough)
                    (let ((strike-y (- run-y (* base-size 0.3))))
                      (clim:draw-line* stream cursor strike-y
                                       (+ cursor run-width) strike-y
                                       :ink ink)))
                  (incf cursor run-width))))))
        (clim:draw-text* stream text x y :ink ink :text-style style))
    ;; 解析成功才画下划线：缺 key 的警示文字不该看起来像可点的正常引用。
    (when (citation-resolved-p object)
      (clim:draw-line* stream x (+ y 3) (+ x width) (+ y 3) :ink ink))
    ;; 光标在引用内部时，这一格的块光标由对象自己画（surface 的普通光标让位），
    ;; 位置按显示文字逐字计算，不走对象整盒。
    (%citation-draw-internal-caret object stream x y ascent)
    object))

(defmethod api:inline-object-click ((object citation-object) pane line column x y)
  "只读视图点击打开条目；可编辑视图点击落入显示文字的那一格。

可编辑视图里单击引用不再只是选整个对象：光标停在点击处的字符上，之后左右键
逐字走过 `[15, 16, 17]`（用户 2026-12-16）。"
  (declare (ignore line column y))
  (let* ((session (%citation-pane-session pane))
         (read-only (and session (api:session-read-only-p session))))
    (if read-only
        (progn (open-citation object) t)
        (let ((state (and session (api:session-view-state session)))
              (index (%citation-display-index-at-x object x pane)))
          (when (and state (integerp index))
            (let* ((document (api:session-document session))
                   (caret (api:view-state-caret state))
                   (path (and caret
                              (%citation-object-node-path
                               document caret object))))
              (when path
                (setf (api:view-state-selection state) nil)
                (setf (api:view-state-caret state)
                      (api:make-document-position-path
                       path 0 (vector index)))
                (%citation-show-info object index)
                t)))))))

(defmethod api:inline-object-position-at ((object citation-object)
                                          x y &optional stream)
  "Object-internal coordinate for a click at local pixel X."
  (declare (ignore y))
  (vector (%citation-display-index-at-x object x stream)))

(defmethod api:inline-object-enter ((object citation-object) direction)
  "Enter OBJECT's display text at the edge the caret came from."
  (when (member direction '(:left :right))
    (let* ((session (%citation-pane-session))
           (state (and session (api:session-view-state session)))
           (document (and session (api:session-document session)))
           (caret (and state (api:view-state-caret state)))
           (path (and document caret
                      (%citation-object-node-path document caret object))))
      (when path
        (let* ((text (citation-display-text object))
               (length (length text))
               (index (if (eq direction :left)
                          (max 0 (1- length))
                          0)))
          (setf (api:view-state-caret state)
                (api:make-document-position-path path 0 (vector index)))
          (%citation-show-info object index)
          t)))))

(defmethod api:inline-object-move ((object citation-object) direction)
  "Move the caret one character through OBJECT's display text.

NIL at either edge clears INTERNAL so the surface's ordinary left/right motion
takes the caret back out of the object."
  (let* ((session (%citation-pane-session))
         (state (and session (api:session-view-state session)))
         (document (and session (api:session-document session)))
         (caret (and state (api:view-state-caret state))))
    (when (and document caret)
      (multiple-value-bind (path index) (%citation-caret-internal nil object)
        (when path
          (let* ((text (citation-display-text object))
                 (length (length text)))
            (when (plusp length)
              (let* ((index (max 0 (min index (1- length))))
                     (next (case direction
                             (:left (1- index))
                             (:right (1+ index))
                             (t nil))))
                (cond
                  ((null next)
                   ;; Up/down leaves the character walk immediately; the
                   ;; surface's ordinary motion picks up from the object gap.
                   (setf (api:view-state-caret state)
                         (api:make-document-position-path path 0))
                   nil)
                  ((<= 0 next (1- length))
                   (setf (api:view-state-caret state)
                         (api:make-document-position-path
                          path 0 (vector next)))
                   (%citation-show-info object next)
                   t)
                  (t
                   ;; Reached the display edge: leave the object, but keep the
                   ;; document position on the object's own gap.
                   (setf (api:view-state-caret state)
                         (api:make-document-position-path path 0))
                   nil))))))))))

(defmethod api:inline-object-caret-p ((object citation-object) pane)
  "True when PANE's caret is inside OBJECT's display text."
  (multiple-value-bind (path index)
      (%citation-caret-internal pane object :fallback nil)
    (declare (ignore path))
    (and index t)))

(defmethod api:inline-object-text-like-p ((object citation-object))
  "The citation body walks like a string: no extra object-boundary stops."
  (declare (ignore object))
  t)

(defun %citation-refuse-internal-edit ()
  "Consume an edit key inside the display text; the object itself is not text."
  (api:display-message
   "文献引用内部不可编辑；M-x citation-edit 修改，C-c C-o 打开条目。")
  t)

(defmethod api:inline-object-insert-character ((object citation-object) character)
  "Typing inside the displayed citation must not insert text before the object."
  (declare (ignore character))
  (when (%citation-caret-internal nil object)
    (%citation-refuse-internal-edit)))

(defmethod api:inline-object-delete ((object citation-object) direction)
  "Backspace/Delete inside the displayed citation is a refusal, not a node delete.

Without this, the ordinary backspace range would delete the preceding text (or
Delete would remove the whole citation) while the caret merely looks like it is
on a character."
  (declare (ignore direction))
  (when (%citation-caret-internal nil object)
    (%citation-refuse-internal-edit)))

(defmethod api:inline-object-newline ((object citation-object))
  "Enter inside the citation is refused for the same reason as typing."
  (when (%citation-caret-internal nil object)
    (%citation-refuse-internal-edit)))

(defmethod api:inline-object-kill ((object citation-object))
  "C-k inside the citation is refused; the surrounding line stays intact."
  (when (%citation-caret-internal nil object)
    (%citation-refuse-internal-edit)))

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
