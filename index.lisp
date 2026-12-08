;;;; index.lisp — 原生库的内存索引（NL1.2）。
;;;;
;;;; 索引是缓存，不是真相：打开/导入全量重建，编辑时按条目增量更新。键都做
;;;; 大小写不敏感（tag/type/status/year），collection 用 id。
(cl:in-package #:ebib.native)

(defun %bucket-add (table key entry)
  (when key
    (let ((bucket (gethash key table)))
      (unless (member entry bucket :test #'eq)
        (setf (gethash key table) (cons entry bucket))))))

(defun %bucket-remove (table key entry)
  (when key
    (setf (gethash key table)
          (remove entry (gethash key table) :test #'eq))))

(defun %entry-year-value (entry)
  "year 字段；没有时从 date 的前 4 个字符投影。"
  (let ((year (entry-field-value entry "year")))
    (if year
        year
        (let ((date (entry-field-value entry "date")))
          (and date (>= (length date) 4) (subseq date 0 4))))))

(defun %entry-text (entry)
  "查询用的拼接文本：所有字段值 + 笔记 + 标签（小写）。"
  (string-downcase
   (with-output-to-string (out)
     (dolist (field (entry-fields entry))
       (write-string (field-value field) out)
       (write-char #\Space out))
     (when (entry-notes entry) (write-string (entry-notes entry) out))
     (dolist (tag (entry-tags entry))
       (write-char #\Space out)
       (write-string tag out)))))

(defun %index-entry (library entry)
  "把 ENTRY 的所有索引项加进 LIBRARY（重复调用幂等）。"
  (let ((id (entry-id entry))
        (key (entry-key entry)))
    (setf (gethash id (library-entry-index library)) entry)
    (setf (gethash key (library-key-index library)) entry)
    (dolist (alias (entry-aliases entry))
      (unless (gethash alias (library-key-index library))
        (setf (gethash alias (library-key-index library)) entry))
      (setf (gethash alias (library-alias-index library)) entry))
    (%bucket-add (library-type-index library) (entry-type entry) entry)
    (%bucket-add (library-year-index library) (%entry-year-value entry) entry)
    (dolist (tag (entry-tags entry))
      (%bucket-add (library-tag-index library) (string-downcase tag) entry))
    (dolist (collection (entry-collections entry))
      (%bucket-add (library-collection-index library) collection entry))
    (%bucket-add (library-status-index library) (entry-status entry) entry)
    (setf (gethash id (library-text-cache library)) (%entry-text entry)))
  entry)

(defun %unindex-entry (library entry)
  "从所有索引里去掉 ENTRY；重复调用幂等。"
  (let ((id (entry-id entry))
        (key (entry-key entry)))
    (remhash id (library-entry-index library))
    (when (eq entry (gethash key (library-key-index library)))
      (remhash key (library-key-index library)))
    (dolist (alias (entry-aliases entry))
      (when (eq entry (gethash alias (library-key-index library)))
        (remhash alias (library-key-index library)))
      (when (eq entry (gethash alias (library-alias-index library)))
        (remhash alias (library-alias-index library))))
    (%bucket-remove (library-type-index library) (entry-type entry) entry)
    (%bucket-remove (library-year-index library) (%entry-year-value entry) entry)
    (dolist (tag (entry-tags entry))
      (%bucket-remove (library-tag-index library) (string-downcase tag) entry))
    (dolist (collection (entry-collections entry))
      (%bucket-remove (library-collection-index library) collection entry))
    (%bucket-remove (library-status-index library) (entry-status entry) entry)
    (remhash id (library-text-cache library)))
  entry)

(defun %reindex-entry (entry)
  "条目字段/标签/集合/状态变化后更新索引（库存在时）。"
  (let ((library (entry-library entry)))
    (when library
      (%unindex-entry library entry)
      (%index-entry library entry)))
  entry)

(defun %index-library (library)
  (clrhash (library-entry-index library))
  (clrhash (library-key-index library))
  (clrhash (library-alias-index library))
  (clrhash (library-type-index library))
  (clrhash (library-year-index library))
  (clrhash (library-tag-index library))
  (clrhash (library-collection-index library))
  (clrhash (library-status-index library))
  (clrhash (library-text-cache library))
  (dolist (entry (library-entries library))
    (%index-entry library entry))
  library)

(defun rebuild-indexes (library)
  "显式全量重建（外部直接改了 entries 列表后调用）。"
  (%index-library library))

(defun %text-cache-of (library entry)
  (or (gethash (entry-id entry) (library-text-cache library))
      (%entry-text entry)))
