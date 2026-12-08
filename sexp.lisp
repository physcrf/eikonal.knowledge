;;;; sexp.lisp — .ebib 的 reader / validator / writer（NL1.1）。
;;;;
;;;; 只把 CL reader 当 tokenizer：*READ-EVAL* NIL、*READ-CIRCLE* NIL、包绑 CL-USER，
;;;; 读完立刻走白名单 validator。写回用固定顺序的 plist + PRIN1 pretty，保证同一
;;;; 模型两次写字节一致。
(cl:in-package #:ebib.native)

(defparameter +format-version+ 1)
(defparameter +max-file-size+ (* 32 1024 1024))
(defparameter +max-depth+ 32)
(defparameter +max-string-length+ (* 1024 1024))

;;; ---------------------------------------------------------------------------
;;; Conditions
;;; ---------------------------------------------------------------------------

(define-condition native-error (error)
  ((message :initarg :message :initform "ebib 原生库错误" :reader native-error-message))
  (:report (lambda (condition stream)
             (write-string (native-error-message condition) stream))))

(define-condition native-format-error (native-error)
  ((path :initarg :path :initform nil :reader native-format-error-path)
   (line :initarg :line :initform nil :reader native-format-error-line)
   (column :initarg :column :initform nil :reader native-format-error-column)
   (detail :initarg :detail :initform nil :reader native-format-error-detail)
   (limit :initarg :limit :initform nil :reader native-format-error-limit))
  (:report (lambda (condition stream)
             (format stream "~@[~a:~]~@[~d:~]~@[~d: ~]~a~@[（限制：~a）~]"
                     (native-format-error-path condition)
                     (native-format-error-line condition)
                     (native-format-error-column condition)
                     (or (native-format-error-detail condition)
                         (native-error-message condition))
                     (native-format-error-limit condition)))))

(define-condition native-validation-error (native-error)
  ((path :initarg :path :initform nil :reader native-validation-error-path)
   (problems :initarg :problems :initform nil
             :reader native-validation-error-problems))
  (:report (lambda (condition stream)
             (format stream "库校验失败~@[（~a）~]：~{~a~^；~}"
                     (native-validation-error-path condition)
                     (native-validation-error-problems condition)))))

(define-condition native-unknown-format-error (native-error)
  ((path :initarg :path :initform nil :reader native-format-error-path)
   (found :initarg :found :initform nil
          :reader native-unknown-format-error-found)
   (supported :initarg :supported :initform +format-version+
              :reader native-unknown-format-error-supported))
  (:report (lambda (condition stream)
             (format stream "~@[~a: ~]不支持的 :format ~s（当前支持 ~s）；请迁移。"
                     (native-format-error-path condition)
                     (native-unknown-format-error-found condition)
                     (native-unknown-format-error-supported condition)))))

(define-condition native-duplicate-id-error (native-error)
  ((id :initarg :id :reader native-duplicate-id-error-id))
  (:report (lambda (condition stream)
             (format stream "条目 id 重复：~a" (native-duplicate-id-error-id condition)))))

(define-condition native-duplicate-key-error (native-error)
  ((key :initarg :key :reader native-duplicate-key-error-key))
  (:report (lambda (condition stream)
             (format stream "条目 key 重复：~a" (native-duplicate-key-error-key condition)))))

(define-condition native-read-only-error (native-error)
  ((library :initarg :library :reader native-read-only-error-library))
  (:report (lambda (condition stream)
             (format stream "库 ~a 是只读/临时库；请另存为 .ebib。"
                     (ignore-errors (library-name
                                     (native-read-only-error-library condition)))))))

(define-condition native-write-error (native-error)
  ((path :initarg :path :reader native-write-error-path)
   (detail :initarg :detail :reader native-write-error-detail))
  (:report (lambda (condition stream)
             (format stream "写 ~a 失败：~a"
                     (native-write-error-path condition)
                     (native-write-error-detail condition)))))

(define-condition native-external-modification-error (native-error)
  ((path :initarg :path :reader native-external-modification-error-path)
   (expected :initarg :expected :reader native-external-modification-error-expected)
   (actual :initarg :actual :reader native-external-modification-error-actual))
  (:report (lambda (condition stream)
             (format stream "磁盘上的库已变化（~a）：内存 revision ~s，磁盘 ~s；用 :force t 覆盖或重读。"
                     (native-external-modification-error-path condition)
                     (native-external-modification-error-expected condition)
                     (native-external-modification-error-actual condition)))))

(defun %format-error (path &key line column detail limit)
  (error 'native-format-error :path (and path (namestring path))
         :line line :column column :detail detail :limit limit))

;;; ---------------------------------------------------------------------------
;;; 小工具
;;; ---------------------------------------------------------------------------

(defparameter +eof+ (gensym "EOF"))

(defparameter +library-head+ (intern "EBIB-LIBRARY" (find-package '#:cl-user))
  "顶层 form 的头符号；读的时候用 CL-USER，写的时候也写这个包里的符号。")

(defun %library-head-p (symbol)
  (and (symbolp symbol)
       (string-equal (symbol-name symbol) "EBIB-LIBRARY")))

(defun %keyword-p (object)
  (and (symbolp object) object (keywordp object)))

(defun %string-list-p (object)
  (and (listp object) (every #'stringp object)))

(defun %check-string (value path detail)
  (unless (stringp value)
    (%format-error path :detail (format nil "~a 必须是字符串，得到 ~s" detail value)))
  (when (> (length value) +max-string-length+)
    (%format-error path :detail (format nil "~a 超过字符串长度上限" detail)
                   :limit +max-string-length+))
  value)

(defun %check-data (object path &optional (depth 0))
  "只允许字符串、整数、t/nil、keyword、点对/列表；拒绝其它对象与超深嵌套。"
  (when (> depth +max-depth+)
    (%format-error path :detail "嵌套过深" :limit +max-depth+))
  (cond
    ((stringp object)
     (when (> (length object) +max-string-length+)
       (%format-error path :detail "字符串过长" :limit +max-string-length+))
     object)
    ((integerp object) object)
    ((member object '(t nil) :test #'eq) object)
    ((and (symbolp object) (keywordp object)) object)
    ((consp object)
     (%check-data (car object) path (1+ depth))
     (%check-data (cdr object) path (1+ depth))
     object)
    (t
     (%format-error path :detail (format nil "不允许的数据对象 ~s（~a）"
                                         object (type-of object))))))

(defun %line-column (path position)
  "把文件字节位置换算成 1 起的行列（读失败时用；文件很小，直接扫）。"
  (when (and path position)
    (ignore-errors
      (with-open-file (in path :external-format :utf-8)
        (let ((line 1) (column 1) (index 0))
          (loop while (< index position)
                for char = (read-char in nil nil)
                while char
                do (incf index)
                   (if (char= char #\Newline)
                       (progn (incf line) (setf column 1))
                       (incf column)))
          (values line column))))))

(defun %skip-space-and-comments (stream)
  "跳过空白和 `;` 行注释；返回下一个非空白字符（不消费）或 NIL。"
  (loop
    (let ((char (peek-char nil stream nil nil)))
      (cond
        ((null char) (return nil))
        ((member char '(#\Space #\Tab #\Newline #\Return #\Page))
         (read-char stream))
        ((char= char #\;)
         (loop for c = (read-char stream nil nil)
               while (and c (not (char= c #\Newline)))))
        (t (return char))))))

;;; ---------------------------------------------------------------------------
;;; Reader
;;; ---------------------------------------------------------------------------

(defun %file-size (path)
  (with-open-file (in path :element-type '(unsigned-byte 8))
    (file-length in)))

(defun read-library-data (path)
  "读 PATH 的一个顶层 `(ebib-library ...)`，校验并返回 canonical plist。

错误统一是 NATIVE-FORMAT-ERROR（带路径/行列），`:format` 不认识时是
NATIVE-UNKNOWN-FORMAT-ERROR。不做模型构造（见 LOAD-LIBRARY）。"
  (let ((path (pathname path)))
    (unless (probe-file path)
      (error 'native-error :message (format nil "文件不存在：~a" path)))
    (when (> (%file-size path) +max-file-size+)
      (%format-error path :detail "文件超过大小上限" :limit +max-file-size+))
    (let ((form nil) (position nil))
      (handler-case
          (with-open-file (stream path :external-format :utf-8)
            (let ((*read-eval* nil)
                  (*read-circle* nil)
                  (*read-base* 10)
                  (*package* (find-package '#:cl-user)))
              (%skip-space-and-comments stream)
              (setf position (file-position stream)
                    form (read stream nil +eof+))
              (when (eq form +eof+)
                (%format-error path :detail "空文件：缺少 (ebib-library ...)"))
              ;; 只允许一个顶层 form；后续只能是空白/注释。
              (when (%skip-space-and-comments stream)
                (%format-error path :detail "顶层只能有一个 (ebib-library ...) form"))))
        (native-error (condition) (error condition))
        (error (condition)
          (multiple-value-bind (line column)
              (%line-column path position)
            (%format-error path :line line :column column
                           :detail (format nil "读取失败：~a" condition)))))
      (validate-library-form form :path path))))

;;; ---------------------------------------------------------------------------
;;; Validator
;;; ---------------------------------------------------------------------------

(defparameter +library-keys+
  '(:format :id :name :created :modified :revision :settings :strings :preamble
    :collections :saved-searches :entries :extra))

(defparameter +entry-keys+
  '(:id :key :type :fields :tags :collections :status :rating :added :modified
    :read-at :attachments :notes :note-file :relations :aliases :provenance :extra))

(defparameter +entry-key-pattern+ "^[A-Za-z0-9:._-]+$")

(defun valid-entry-key-p (key)
  (and (stringp key)
       (plusp (length key))
       (not (find-if (lambda (char)
                       (member char '(#\Space #\, #\{ #\} #\Newline #\Tab)))
                     key))))

(defun normalize-key (key)
  "字段名/类型/状态统一小写；NIL 给 NIL。"
  (and key (string-downcase key)))

(defun %check-plist (plist path what)
  (unless (and (listp plist) (evenp (length plist)))
    (%format-error path :detail (format nil "~a 必须是偶数长度 plist" what)))
  (loop for (key) on plist by #'cddr
        unless (keywordp key)
          do (%format-error path :detail (format nil "~a 的键必须是 keyword，得到 ~s"
                                                  what key)))
  plist)

(defun %unknown-keys->extra (plist known path)
  "把 PLIST 里不在 KNOWN 的键收进 ((\"key\" . value) ...)；值过数据检查。"
  (loop for (key value) on plist by #'cddr
        unless (member key known :test #'eq)
          collect (cons (string-downcase (symbol-name key))
                        (%check-data value path))))

(defun %validate-settings (settings path)
  (when settings
    (%check-plist settings path ":settings")
    (loop for (key value) on settings by #'cddr
          do (case key
               (:default-type (%check-string value path ":settings :default-type"))
               (:key-template (%check-string value path ":settings :key-template"))
               (:sort (unless (%string-list-p value)
                        (%format-error path :detail ":settings :sort 必须是字符串列表")))
               (:columns (unless (%string-list-p value)
                           (%format-error path :detail ":settings :columns 必须是字符串列表")))
               (otherwise (%check-data value path)))))
  settings)

(defun %validate-strings (strings path)
  (when strings
    (unless (and (listp strings)
                 (every (lambda (pair)
                          (and (consp pair)
                               (stringp (car pair))
                               (stringp (cdr pair))))
                        strings))
      (%format-error path :detail ":strings 必须是 ((\"缩写\" . \"值\") ...)")))
  strings)

(defun %validate-collections (collections path)
  (let ((ids '()))
    (dolist (collection collections)
      (%check-plist collection path "collection")
      (let ((id (getf collection :id))
            (name (getf collection :name))
            (parent (getf collection :parent))
            (order (getf collection :order 0)))
        (%check-string id path "collection :id")
        (%check-string name path "collection :name")
        (when parent (%check-string parent path "collection :parent"))
        (unless (integerp order)
          (%format-error path :detail "collection :order 必须是整数"))
        (when (member id ids :test #'string=)
          (%format-error path :detail (format nil "collection id 重复：~a" id)))
        (push id ids)))
    ;; 父存在 + 无环
    (dolist (collection collections)
      (let ((parent (getf collection :parent)))
        (when parent
          (unless (find parent collections :key (lambda (c) (getf c :id))
                                              :test #'string=)
            (%format-error path :detail (format nil "collection ~s 的父 ~a 不存在"
                                                (getf collection :name) parent)))))
      (loop with seen = '()
            for id = (getf collection :id) then (getf (find id collections
                                                            :key (lambda (c) (getf c :id))
                                                            :test #'string=)
                                                      :parent)
            while id
            do (when (member id seen :test #'string=)
                 (%format-error path :detail "collection 父子关系成环"))
               (push id seen)))
    collections))

(defun %validate-saved-searches (searches path)
  (dolist (search searches)
    (%check-plist search path "saved-search")
    (%check-string (getf search :name) path "saved-search :name")
    (%check-string (getf search :query) path "saved-search :query")
    (let ((sort (getf search :sort)))
      (when (and sort (not (%string-list-p sort)))
        (%format-error path :detail "saved-search :sort 必须是字符串列表"))))
  searches)

(defun %validate-field-alist (fields path)
  (unless (and (listp fields)
               (every (lambda (pair)
                        (and (consp pair)
                             (stringp (car pair))
                             (stringp (cdr pair))))
                      fields))
    (%format-error path :detail ":fields 必须是 ((\"name\" . \"value\") ...)"))
  (loop for (name . value) in fields
        do (%check-string name path "field name")
           (%check-string value path (format nil "field ~a" name)))
  (mapcar (lambda (pair) (cons (normalize-key (car pair)) (cdr pair))) fields))

(defun %validate-attachments (attachments path)
  (dolist (attachment attachments)
    (%check-plist attachment path "attachment")
    (%check-string (getf attachment :id) path "attachment :id")
    (%check-string (getf attachment :kind) path "attachment :kind")
    (%check-string (getf attachment :path) path "attachment :path")
    (let ((label (getf attachment :label))
          (sha (getf attachment :sha256))
          (added (getf attachment :added)))
      (when label (%check-string label path "attachment :label"))
      (when sha (%check-string sha path "attachment :sha256"))
      (when added (%check-string added path "attachment :added"))))
  attachments)

(defun %validate-relations (relations path)
  (dolist (relation relations)
    (%check-plist relation path "relation")
    (%check-string (getf relation :type) path "relation :type")
    (%check-string (getf relation :target) path "relation :target"))
  relations)

(defun %validate-provenance (provenance path)
  (when provenance
    (%check-plist provenance path "entry :provenance")
    (loop for cell on provenance by #'cddr
          for value = (second cell)
          when value
            do (%check-string value path "entry :provenance 值")))
  provenance)

(defun validate-entry-form (entry path)
  "校验一个 entry plist，返回 canonical plist（未知键进 :extra）。"
  (%check-plist entry path "entry")
  (let ((id (getf entry :id))
        (key (getf entry :key))
        (type (getf entry :type))
        (added (getf entry :added))
        (modified (getf entry :modified)))
    (%check-string id path "entry :id")
    (%check-string key path "entry :key")
    (%check-string type path "entry :type")
    (%check-string added path "entry :added")
    (%check-string modified path "entry :modified")
    (unless (valid-entry-key-p key)
      (%format-error path :detail (format nil "非法 entry key：~s" key)))
    (let ((tags (getf entry :tags))
          (collections (getf entry :collections))
          (status (getf entry :status))
          (rating (getf entry :rating 0))
          (read-at (getf entry :read-at))
          (notes (getf entry :notes))
          (note-file (getf entry :note-file))
          (aliases (getf entry :aliases))
          (fields (getf entry :fields)))
      (unless (or (null tags) (%string-list-p tags))
        (%format-error path :detail "entry :tags 必须是字符串列表"))
      (unless (or (null collections) (%string-list-p collections))
        (%format-error path :detail "entry :collections 必须是 id 字符串列表"))
      (when status (%check-string status path "entry :status"))
      (unless (and (integerp rating) (<= 0 rating 5))
        (%format-error path :detail "entry :rating 必须是 0–5 的整数"))
      (when read-at (%check-string read-at path "entry :read-at"))
      (when notes (%check-string notes path "entry :notes"))
      (when note-file (%check-string note-file path "entry :note-file"))
      (unless (or (null aliases) (%string-list-p aliases))
        (%format-error path :detail "entry :aliases 必须是字符串列表"))
      (list :id id
            :key key
            :type (normalize-key type)
            :fields (%validate-field-alist (or fields '()) path)
            :tags tags
            :collections collections
            :status (and status (normalize-key status))
            :rating rating
            :added added
            :modified modified
            :read-at read-at
            :attachments (%validate-attachments (getf entry :attachments) path)
            :notes notes
            :note-file note-file
            :relations (%validate-relations (getf entry :relations) path)
            :aliases aliases
            :provenance (%validate-provenance (getf entry :provenance) path)
            :extra (append (copy-tree (getf entry :extra))
                           (%unknown-keys->extra entry +entry-keys+ path))))))

(defun validate-library-form (form &key path)
  "校验顶层 FORM，返回 canonical library plist。

`(ebib-library . plist)`；`:format` 必须是 1；条目 id/key 库内唯一；未知键进
`:extra`。形状/类型错误抛 NATIVE-FORMAT-ERROR。"
  (unless (and (consp form) (%library-head-p (car form)))
    (%format-error path :detail "顶层必须是 (ebib-library ...)"))
  (let ((plist (cdr form)))
    (%check-plist plist path "ebib-library")
    (let ((format (getf plist :format)))
      (unless (eql format +format-version+)
        (error 'native-unknown-format-error :path (and path (namestring path))
                                             :found format
                                             :supported +format-version+)))
    (let ((id (getf plist :id))
          (name (getf plist :name))
          (created (getf plist :created))
          (modified (getf plist :modified))
          (revision (getf plist :revision))
          (entries (getf plist :entries))
          (strings (getf plist :strings))
          (preamble (getf plist :preamble)))
      (%check-string id path "library :id")
      (%check-string name path "library :name")
      (%check-string created path "library :created")
      (%check-string modified path "library :modified")
      (unless (and (integerp revision) (not (minusp revision)))
        (%format-error path :detail "library :revision 必须是非负整数"))
      (when preamble (%check-string preamble path "library :preamble"))
      (let ((canonical-entries
              (loop for entry in entries
                    collect (validate-entry-form entry path))))
        ;; 库内唯一
        (loop with ids = (make-hash-table :test #'equal)
              with keys = (make-hash-table :test #'equal)
              for entry in canonical-entries
              for entry-id = (getf entry :id)
              for entry-key = (getf entry :key)
              do (when (gethash entry-id ids)
                   (error 'native-duplicate-id-error :id entry-id))
                 (setf (gethash entry-id ids) t)
                 (when (gethash entry-key keys)
                   (error 'native-duplicate-key-error :key entry-key))
                 (setf (gethash entry-key keys) t))
        (list :format +format-version+
              :id id
              :name name
              :created created
              :modified modified
              :revision revision
              :settings (%validate-settings (getf plist :settings) path)
              :strings (%validate-strings strings path)
              :preamble preamble
              :collections (%validate-collections (getf plist :collections) path)
              :saved-searches (%validate-saved-searches
                               (getf plist :saved-searches) path)
              :entries canonical-entries
              :extra (append (copy-tree (getf plist :extra))
                             (%unknown-keys->extra plist +library-keys+ path)))))))

;;; ---------------------------------------------------------------------------
;;; Writer
;;; ---------------------------------------------------------------------------

(defun write-library-data (plist stream)
  "把 canonical library PLIST 写成 `.ebib`；固定 PLIST 顺序由 LIBRARY-PLIST 负责。

同一模型连续写两次字节一致（SBCL 的 PRIN1 pretty 对相同结构是确定的；手写
writer 留给 NL1.1 后续需要更严的布局时替换本函数，调用方不变）。"
  (let ((*print-pretty* t)
        (*print-case* :downcase)
        (*print-circle* nil)
        (*print-readably* nil)
        (*print-base* 10)
        (*print-right-margin* 100)
        (*package* (find-package '#:cl-user)))
    (write (cons +library-head+ plist) :stream stream :pretty t :case :downcase)
    (terpri stream))
  plist)

(defun diagnostic-message (severity code message)
  (list :severity severity :code code :message message))
