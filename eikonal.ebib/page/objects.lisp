;;; 引用对象：纯数据。
;;;
;;; CITATION-OBJECT 只存 key / pre / post / form —— 不存 author/year/title，
;;; 也不存任何解析结果。显示时按当前 ebib 会话的 `*default-database*` 现查
;;; （见 RENDER.LISP），所以同一个 `.eikon` 页面在不同数据库/不同机器上都能读。
;;;
;;; 序列化写 `(eikonal.ebib.page:citation …)`（MAKE-CITATION 的短别名）；
;;; `eikonal-requires` 由页面写端从页面操作符自动推导，老编辑器读到未知构造器
;;; 就是 placeholder。
(cl:in-package #:eikonal.ebib.page)

(defparameter *citation-forms* '(:parenthetical :textual)
  "支持的引用形态：括号式 `(Knuth 1984)` 与叙述式 `Knuth (1984)`。")

;;; ---------------------------------------------------------------------------
;;; 规范化
;;; ---------------------------------------------------------------------------

(defun %blank-string-p (value)
  (and (stringp value)
       (zerop (length (string-trim '(#\Space #\Tab #\Newline #\Return) value)))))

(defun %clean-text (value)
  "PRE/POST 的规范值：字符串去首尾空白；空串与 NIL 都算没有。"
  (cond
    ((null value) nil)
    ((stringp value)
     (let ((trimmed (string-trim '(#\Space #\Tab #\Newline #\Return) value)))
       (unless (zerop (length trimmed)) trimmed)))
    (t (error "引用的 pre/post 必须是字符串或 NIL，收到 ~s。" value))))

(defun %split-keys (string)
  "把逗号分隔的 key 串拆成表；空段丢掉。"
  (loop with start = 0
        for comma = (position #\, string :start start)
        for end = (or comma (length string))
        for key = (string-trim '(#\Space #\Tab #\Newline #\Return)
                               (subseq string start end))
        unless (zerop (length key)) collect key
        while comma
        do (setf start (1+ comma))))

(defun %normalize-keys (keys)
  "KEYS → 非空字符串表；接受列表或逗号分隔字符串。"
  (let ((list (cond
                ((null keys) nil)
                ((stringp keys) (%split-keys keys))
                ((listp keys)
                 (loop for key in keys
                       for text = (cond
                                    ((stringp key)
                                     (string-trim '(#\Space #\Tab #\Newline #\Return)
                                                  key))
                                    ((symbolp key)
                                     (string-downcase (symbol-name key)))
                                    ((and key (princ-to-string key)))
                                    (t nil))
                       when (and text (plusp (length text)))
                         collect text))
                (t (error "引用的 keys 必须是 key 表或逗号分隔字符串，收到 ~s。"
                          keys)))))
    (unless list
      (error "引用至少要有一个 citation key。"))
    list))

(defun %normalize-form (form)
  (let ((form (if (stringp form) (intern (string-upcase form) :keyword) form)))
    (unless (member form *citation-forms* :test #'eq)
      (error "引用的 form 只能是 ~{~s~^ / ~}，收到 ~s。"
             *citation-forms* form))
    form))

;;; ---------------------------------------------------------------------------
;;; 对象
;;; ---------------------------------------------------------------------------

(defvar *citation-database-provider* nil
  "可选：造新 citation 时给数据库的函数（书级作用域由 eikonal.eikon 安装）。")

(defclass citation-object ()
  ((keys :initarg :keys :reader citation-keys
         :documentation "一个或多个 citation key（有序、无重复）。")
   (pre :initarg :pre :initform nil :reader citation-pre
        :documentation "括号内/前的文字；NIL 表示没有。")
   (post :initarg :post :initform nil :reader citation-post
         :documentation "括号内/后的文字；NIL 表示没有。")
   (form :initarg :form :initform :parenthetical :reader citation-form
         :documentation ":PARENTHETICAL `(Knuth 1984)` 或 :TEXTUAL `Knuth (1984)`。")
   (database :initarg :database :initform nil :accessor citation-database
             :documentation "可选的书级数据库；NIL 时查 ebib 会话默认库。")
   (%display-body :initform nil :accessor citation-display-body
                  :documentation "最近一次由文档 style 算出的显示正文（numeric/author-year）；绘制复用。")
   (%display-numeric-p :initform nil :accessor citation-display-numeric-p
                       :documentation "DISPLAY-BODY 是否是 numeric 投影；numeric 不再套圆括号。")
   (%provider-runs :initform nil :accessor citation-provider-runs
                   :documentation "provider 返回的带样式正文片段（不含括号/pre/post）。")
   (%display-runs :initform nil :accessor citation-display-runs
                  :documentation "最近一次排版算出的带宽度绘制片段。"))
  (:documentation
   "A citation as a document object: keys plus pre/post/form, nothing resolved.

It is deliberately not a link: the visible label is derived at draw time from the
ebib database, and the stored shape is independent of the bibliography files."))

(defun make-citation (&key keys pre post (form :parenthetical) database)
  "造一个引用对象：KEYS 是一个或多个 key，PRE/POST 是可选文字。

只保存 key / pre / post / form；author-year 在显示时查 ebib。DATABASE 未给时
问 *CITATION-DATABASE-PROVIDER*（书级作用域），再退回会话默认库。"
  (let* ((keys (%normalize-keys keys))
         (clean-keys (remove-duplicates keys :test #'string= :from-end t))
         (database (or database
                       (and *citation-database-provider*
                            (ignore-errors (funcall *citation-database-provider*))))))
    (make-instance 'citation-object
                   :keys clean-keys
                   :pre (%clean-text pre)
                   :post (%clean-text post)
                   :form (%normalize-form form)
                   :database database)))

(defun citation (&key keys pre post (form :parenthetical) database)
  "MAKE-CITATION 的短别名：`.eikon` 页面与文档里写文献引用用这个。

`MAKE-CITATION` 仍是 Lisp 构造器，但不再是页面操作符：旧页面写 `make-citation` 会得到占位，
读入时打一次退役告警；迁移脚本见 `tools/migrate-page-dialect.py`。
"
  (make-citation :keys keys :pre pre :post post :form form :database database))

(defun citation-set-database (object database)
  "把 OBJECT 的数据库设成 DATABASE（书级作用域用）。"
  (setf (citation-database object) database))

(defun citation-object-p (object)
  "OBJECT 是引用对象吗？"
  (typep object 'citation-object))

(defun citation-object-node (object)
  "An INLINE-OBJECT node holding OBJECT."
  (api:make-inline-object object))

(defun edit-citation-object (object &key keys (pre nil pre-p) (post nil post-p)
                                      (form nil form-p))
  "原地改 OBJECT 的字段；只改给了的。返回 OBJECT。

不改对象身份：撤销/重做和排版缓存都按对象身份走（与 link 的编辑协议一致）。"
  (when keys
    (setf (slot-value object 'keys)
          (remove-duplicates (%normalize-keys keys)
                             :test #'string= :from-end t)))
  (when pre-p
    (setf (slot-value object 'pre) (%clean-text pre)))
  (when post-p
    (setf (slot-value object 'post) (%clean-text post)))
  (when form-p
    (setf (slot-value object 'form) (%normalize-form form)))
  object)

(defmethod print-object ((object citation-object) stream)
  (print-unreadable-object (object stream :type t)
    (format stream "~{~a~^,~}~@[ pre=~s~]~@[ post=~s~] (~s)"
            (citation-keys object)
            (citation-pre object)
            (citation-post object)
            (citation-form object))))

(defmethod make-load-form ((object citation-object) &optional environment)
  (declare (ignore environment))
  ;; 用 LIST 写 key 表：页面读端只允许字面量/QUOTE/LIST，不执行任意代码。
  `(eikonal.ebib.page:citation
    :keys (list ,@(citation-keys object))
    :pre ,(citation-pre object)
    :post ,(citation-post object)
    :form ,(citation-form object)))

;;; ---------------------------------------------------------------------------
;;; document 协议
;;; ---------------------------------------------------------------------------

(defmethod api:document-object-kind ((object citation-object))
  :citation)

(defmethod api:document-object-link-target ((object citation-object))
  "可打开目标就是第一个 key；真正打开由 OPEN-CITATION 按 UI 能力分派。

返回非 NIL 让 surface 的 hit-test 把引用当可打开对象（`C-c C-o`/hover/链接查询），
但引用不是 URL，所以 `open-link` 有专门方法，不会落到字符串/外部打开器。"
  (first (citation-keys object)))

(defmethod api:document-object-plain-text ((object citation-object))
  "复制/搜索/聊天里看到的文字与显示一致（缺 key 时是 `[key?]`）。"
  (citation-plain-text object))

(defmethod api:document-object-details ((object citation-object)
                                        &key &allow-other-keys)
  (list :citation-keys (copy-list (citation-keys object))
        :citation-form (citation-form object)
        :citation-pre (citation-pre object)
        :citation-post (citation-post object)
        :citation-missing-keys (citation-missing-keys object)))

(api:register-document-object-kind
 :citation :package "eikonal.ebib.page"
 :capability :inline.object
 :documentation "文献引用：只存 key/pre/post/form，显示时查 ebib。")

(api:register-package-lifecycle
 "ebib"
 :teardown (lambda (descriptor)
             (declare (ignore descriptor))
             (api:unregister-document-object-kind :citation)))

;;; `.eikon` 页面构造器登记（EF1 §3.6）：provider 写进 eikonal-requires。
;;; 旧的 MAKE-CITATION 只是 Lisp 构造器，不再登记为页面操作符。
(eval-when (:load-toplevel :execute)
  (eikonal.page:define-page-operator
      'citation
    :provider :eikonal.ebib.page
    :documentation "造一个文献引用对象（key/pre/post/form）。"))
