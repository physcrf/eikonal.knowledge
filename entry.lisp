;;;; entry.lisp — 原生 entry 构造、字段访问与基本 CRUD（NL1.1/NL1.2 起点）。
(cl:in-package #:ebib.native)

(defun %touch-entry (entry)
  (setf (entry-modified entry) (%now-iso))
  (let ((library (entry-library entry)))
    (when library
      (setf (library-dirty-p library) t)
      (%reindex-entry entry)))
  entry)

(defun make-entry (&key id key type (fields nil) tags collections status rating
                     (added nil added-p) (modified nil modified-p)
                     read-at attachments notes note-file relations aliases
                     provenance extra library)
  "构造 entry；ID 缺省时生成 26 字符 id，KEY 必填（或按库模板生成由 ADD-ENTRY 负责）。"
  (let ((now (%now-iso)))
    (%make-entry
     :id (or id (generate-entry-id))
     :key (or key "")
     :type (normalize-key (or type "misc"))
     :fields (mapcar (lambda (pair)
                       (if (field-p pair) pair
                           (make-field (normalize-key (car pair)) (cdr pair))))
                     fields)
     :tags (copy-list tags)
     :collections (copy-list collections)
     :status (and status (normalize-key status))
     :rating (or rating 0)
     :added (if added-p added now)
     :modified (if modified-p modified now)
     :read-at read-at
     :attachments (copy-list attachments)
     :notes notes
     :note-file note-file
     :relations (copy-list relations)
     :aliases (copy-list aliases)
     :provenance (copy-list provenance)
     :extra (copy-tree extra)
     :library library)))

(defun entry-fields-alist (entry)
  (loop for field in (entry-fields entry)
        collect (cons (field-name field) (field-value field))))

(defun entry-field (entry name &key inherit database)
  "NAME 的 (values value field)；INHERIT 时沿 :crossref 继承（最多 4 层）。

DATABASE 用于继承目标跨库查找（NIL 时只在 entry 自己的库里找）。"
  (declare (ignorable database))
  (labels ((lookup (entry depth)
             (when (and entry (< depth 4))
               (let ((field (find (normalize-key name) (entry-fields entry)
                                  :key #'field-name :test #'string=)))
                 (if field
                     (values (field-value field) field)
                     (when inherit
                       (let* ((library (entry-library entry))
                              (crossref (find "crossref" (entry-relations entry)
                                              :key (lambda (relation)
                                                     (normalize-key (relation-type relation)))
                                              :test #'string=))
                              (target (and crossref library
                                           (gethash (relation-target crossref)
                                                    (library-entry-index library)))))
                         (when target (lookup target (1+ depth))))))))))
    (lookup entry 0)))

(defun entry-field-value (entry name &key inherit)
  (entry-field entry name :inherit inherit))

(defun entry-authors (entry)
  "BibTeX 风格的 author 字符串按顶层 ` and ` 拆开；没有给 NIL。"
  (let ((author (entry-field-value entry "author")))
    (and author
         (loop with start = 0
               for position = (search " and " author :start2 start)
               collect (string-trim '(#\Space #\Tab)
                                    (subseq author start position))
               while position
               do (setf start (+ position 5))))))

(defun entry-author (entry)
  (let ((authors (entry-authors entry)))
    (and authors (first authors))))

(defun entry-year (entry)
  (entry-field-value entry "year"))

(defun entry-title (entry)
  (entry-field-value entry "title"))

(defun %set-field (entry name value)
  (let* ((name (normalize-key name))
         (field (find name (entry-fields entry) :key #'field-name :test #'string=)))
    (if value
        (if field
            (setf (field-value field) value)
            (setf (entry-fields entry)
                  (append (entry-fields entry) (list (make-field name value)))))
        (when field
          (setf (entry-fields entry) (remove field (entry-fields entry)))))
    (%touch-entry entry)
    value))

(defun set-entry-field (entry name value)
  (when value (check-type value string))
  (%set-field entry name value))

(defun set-entry-fields (entry fields)
  "整体替换字段（保序）；FIELDS 是 ((\"name\" . \"value\") ...) 或 FIELD 列表。"
  (setf (entry-fields entry)
        (mapcar (lambda (pair)
                  (if (field-p pair) pair
                      (make-field (normalize-key (car pair)) (cdr pair))))
                fields))
  (%touch-entry entry)
  entry)

(defun remove-entry-field (entry name)
  (let ((before (entry-fields entry)))
    (%set-field entry name nil)
    (/= (length before) (length (entry-fields entry)))))

(defun set-entry-type (entry type)
  (setf (entry-type entry) (normalize-key type))
  (%touch-entry entry)
  (entry-type entry))

(defun set-entry-status (entry status)
  (when status
    (unless (member (normalize-key status)
                    '("unread" "reading" "read" "reference" "abandoned")
                    :test #'string=)
      (error 'native-error :message (format nil "未知阅读状态：~s" status))))
  (setf (entry-status entry) (and status (normalize-key status)))
  (%touch-entry entry)
  (entry-status entry))

(defun set-entry-rating (entry rating)
  (check-type rating integer)
  (unless (<= 0 rating 5)
    (error 'native-error :message (format nil "rating 必须在 0–5：~s" rating)))
  (setf (entry-rating entry) rating)
  (%touch-entry entry)
  rating)

(defun set-entry-notes (entry text)
  (when text (check-type text string))
  (setf (entry-notes entry) text)
  (%touch-entry entry)
  text)

(defun add-entry-tag (entry tag)
  (check-type tag string)
  (unless (member tag (entry-tags entry) :test #'string-equal)
    (setf (entry-tags entry) (append (entry-tags entry) (list tag))))
  (%touch-entry entry)
  tag)

(defun remove-entry-tag (entry tag)
  (let ((before (length (entry-tags entry))))
    (setf (entry-tags entry)
          (remove tag (entry-tags entry) :test #'string-equal))
    (when (/= before (length (entry-tags entry)))
      (%touch-entry entry)
      t)))

(defun add-attachment (entry path &key (kind "file") label sha256)
  (let ((attachment (make-attachment :id (generate-entry-id)
                                     :kind (normalize-key kind)
                                     :path path
                                     :label label
                                     :sha256 sha256
                                     :added (%now-iso))))
    (setf (entry-attachments entry) (append (entry-attachments entry)
                                            (list attachment)))
    (%touch-entry entry)
    attachment))

(defun add-relation (entry type target)
  (let ((type (normalize-key type))
        (target (if (entry-p target) (entry-id target) target)))
    (unless (find-if (lambda (relation)
                       (and (string= type (relation-type relation))
                            (string= target (relation-target relation))))
                     (entry-relations entry))
      (setf (entry-relations entry)
            (append (entry-relations entry)
                    (list (make-relation :type type :target target))))
      (%touch-entry entry))
    (find-if (lambda (relation)
               (and (string= type (relation-type relation))
                    (string= target (relation-target relation))))
             (entry-relations entry))))

;;; ---------------------------------------------------------------------------
;;; Library 上的 CRUD
;;; ---------------------------------------------------------------------------

(defun %ensure-unique-key (library key &optional (except nil))
  (let ((existing (gethash key (library-key-index library))))
    (when (and existing (not (eq existing except)))
      (error 'native-duplicate-key-error :key key))))

(defun add-entry (library &key id key type fields tags collections status rating
                              notes aliases provenance extra)
  "给 LIBRARY 加一条 entry；KEY 缺省按 `:key-template` 从字段生成。"
  (unless key
    (setf key (or (entry-field-value
                   (make-entry :fields fields :type type) "title")
                  "untitled")))
  ;; KEY 保留大小写（citation 句柄）；只有 type/status/字段名小写。
  (check-type key string)
  (%ensure-unique-key library key)
  (let ((entry (make-entry :id id :key key :type type :fields fields
                           :tags tags :collections collections
                           :status status :rating rating :notes notes
                           :aliases aliases :provenance provenance
                           :extra extra :library library)))
    (setf (library-entries library) (append (library-entries library)
                                            (list entry)))
    (%index-entry library entry)
    (setf (library-dirty-p library) t)
    entry))

(defun rename-entry-key (entry new-key &key (if-duplicate :error))
  "改 citation key；旧 key 进 aliases，索引同步。

IF-DUPLICATE：`:error`（默认）/`:suffix`（自动加 -N）。返回 entry。"
  (check-type new-key string)
  (unless (valid-entry-key-p new-key)
    (error 'native-error :message (format nil "非法 entry key：~s" new-key)))
  (let* ((library (entry-library entry))
         (old-key (entry-key entry))
         (existing (and library (find-entry library new-key)))
         (final-key
           (cond
             ((or (null existing) (eq existing entry)) new-key)
             ((eq if-duplicate :suffix)
              (loop for index from 2
                    for candidate = (format nil "~a-~d" new-key index)
                    unless (find-entry library candidate)
                      return candidate))
             (t (error 'native-duplicate-key-error :key new-key)))))
    (unless (string= old-key final-key)
      (setf (entry-key entry) final-key)
      (unless (member old-key (entry-aliases entry) :test #'string=)
        (setf (entry-aliases entry)
              (append (entry-aliases entry) (list old-key))))
      (%touch-entry entry))
    entry))

(defun find-entry (library key)
  (and key (gethash key (library-key-index library))))

(defun find-entry-by-id (library id)
  (and id (gethash id (library-entry-index library))))

(defun all-entries (library)
  (remove-if #'entry-deleted-p (library-entries library)))

(defun delete-entry (entry &key purge)
  (let ((library (entry-library entry)))
    (setf (entry-deleted-p entry) t)
    (when library
      (setf (library-entries library)
            (remove entry (library-entries library))
            (library-dirty-p library) t)
      (remhash (entry-id entry) (library-entry-index library))
      (remhash (entry-key entry) (library-key-index library))
      (dolist (alias (entry-aliases entry))
        (remhash alias (library-key-index library)))
      (when purge
        (dolist (other (library-entries library))
          (setf (entry-relations other)
                (remove (entry-id entry) (entry-relations other)
                        :key #'relation-target :test #'string=)))))
    t))
