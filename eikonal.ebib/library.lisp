;;;; library.lisp — 原生 library 对象、读写与原子保存（NL1.1）。
(cl:in-package #:ebib.native)

;;; ---------------------------------------------------------------------------
;;; 结构
;;; ---------------------------------------------------------------------------

(defstruct (collection (:constructor make-collection (&key id name parent (order 0))))
  id name parent order)

(defstruct (attachment (:constructor make-attachment
                         (&key id kind path label sha256 added)))
  id kind path label sha256 added)

(defstruct (relation (:constructor make-relation (&key type target)))
  type target)

(defstruct (field (:constructor make-field (name value)))
  name value)

(defstruct (entry (:constructor %make-entry)
                  (:conc-name entry-))
  id key type fields tags collections status rating added modified read-at
  attachments notes note-file relations aliases provenance extra
  library
  (deleted-p nil))

(defstruct (library (:constructor %make-library)
                    (:conc-name library-))
  path name id (format-version +format-version+) revision created modified
  settings strings preamble collections saved-searches entries
  diagnostics
  (dirty-p nil)
  (read-only-p nil)
  (transient-p nil)
  extra
  database
  disk-revision
  disk-mtime
  (entry-index (make-hash-table :test #'equal))
  (key-index (make-hash-table :test #'equal))
  (alias-index (make-hash-table :test #'equal))
  (type-index (make-hash-table :test #'equal))
  (year-index (make-hash-table :test #'equal))
  (tag-index (make-hash-table :test #'equal))
  (collection-index (make-hash-table :test #'equal))
  (status-index (make-hash-table :test #'equal))
  (text-cache (make-hash-table :test #'equal)))

;;; ---------------------------------------------------------------------------
;;; 时间 / id
;;; ---------------------------------------------------------------------------

(defparameter +crockford+ "0123456789ABCDEFGHJKMNPQRSTVWXYZ")

(defun %now-iso ()
  (multiple-value-bind (second minute hour day month year dow dst timezone)
      (get-decoded-time)
    (declare (ignore dow dst))
    (let* ((offset (- timezone))
           (sign (if (minusp offset) "-" "+"))
           (abs-offset (abs offset)))
      (format nil "~4,'0d-~2,'0d-~2,'0dT~2,'0d:~2,'0d:~2,'0d~a~2,'0d:~2,'0d"
              year month day hour minute second sign
              (floor abs-offset) (* 60 (mod abs-offset 1))))))

(defun generate-entry-id ()
  "26 字符 Crockford Base32：10 位时间 + 16 位随机。"
  (let* ((now (get-universal-time))
         (chars (make-string 26)))
    (dotimes (index 10)
      (setf (char chars (- 25 index))
            (char +crockford+ (mod now 32))
            now (floor now 32)))
    (loop for index from 0 below 16
          do (setf (char chars index)
                   (char +crockford+ (random 32))))
    (subseq chars 0 26)))

;;; ---------------------------------------------------------------------------
;;; plist -> 对象
;;; ---------------------------------------------------------------------------

(defun %plist->collection (plist)
  (make-collection :id (getf plist :id)
                   :name (getf plist :name)
                   :parent (getf plist :parent)
                   :order (or (getf plist :order) 0)))

(defun %plist->attachment (plist)
  (make-attachment :id (getf plist :id)
                   :kind (getf plist :kind)
                   :path (getf plist :path)
                   :label (getf plist :label)
                   :sha256 (getf plist :sha256)
                   :added (getf plist :added)))

(defun %plist->relation (plist)
  (make-relation :type (getf plist :type) :target (getf plist :target)))

(defun %plist->entry (plist library)
  (%make-entry
   :id (getf plist :id)
   :key (getf plist :key)
   :type (getf plist :type)
   :fields (loop for (name . value) in (getf plist :fields)
                 collect (make-field name value))
   :tags (copy-list (getf plist :tags))
   :collections (copy-list (getf plist :collections))
   :status (getf plist :status)
   :rating (or (getf plist :rating) 0)
   :added (getf plist :added)
   :modified (getf plist :modified)
   :read-at (getf plist :read-at)
   :attachments (mapcar #'%plist->attachment (getf plist :attachments))
   :notes (getf plist :notes)
   :note-file (getf plist :note-file)
   :relations (mapcar #'%plist->relation (getf plist :relations))
   :aliases (copy-list (getf plist :aliases))
   :provenance (copy-list (getf plist :provenance))
   :extra (copy-tree (getf plist :extra))
   :library library))

(defparameter +known-types+
  '("article" "book" "inbook" "incollection" "inproceedings" "phdthesis"
    "mastersthesis" "techreport" "unpublished" "preprint" "online" "webpage"
    "software" "dataset" "misc"))

(defparameter +required-fields+
  '(("article" "author" "title" "journal" "year")
    ("book" "author" "title" "publisher" "year")
    ("inbook" "author" "title" "booktitle" "year")
    ("incollection" "author" "title" "booktitle" "year")
    ("inproceedings" "author" "title" "booktitle" "year")
    ("phdthesis" "author" "title" "school" "year")
    ("mastersthesis" "author" "title" "school" "year")
    ("techreport" "author" "title" "institution" "year")
    ("unpublished" "author" "title" "year")
    ("preprint" "author" "title" "year")
    ("online" "title" "url")
    ("webpage" "title" "url")
    ("software" "title" "year")
    ("dataset" "title" "year")
    ("misc" "title")))

(defun %required-fields-for (type)
  (cdr (assoc type +required-fields+ :test #'string-equal)))

(defun %entry-field-value (entry name)
  (let ((field (find (normalize-key name) (entry-fields entry)
                     :key #'field-name :test #'string=)))
    (and field (field-value field))))

(defun %library-diagnostics (library)
  "读入/保存都不拒绝的软问题：未知类型、缺必填字段、附件不存在、缺关系目标。"
  (let ((diagnostics '())
        (path (library-path library)))
    (dolist (entry (library-entries library))
      (let ((type (entry-type entry)))
        (unless (member type +known-types+ :test #'string-equal)
          (push (list :severity :warning :code :unknown-type
                      :message (format nil "条目 ~a 的类型 ~a 不在内置 schema 里"
                                       (entry-key entry) type)
                      :entry (entry-key entry))
                diagnostics))
        (dolist (required (%required-fields-for type))
          (unless (%entry-field-value entry required)
            (push (list :severity :warning :code :missing-required-field
                        :message (format nil "条目 ~a（~a）缺必填字段 ~a"
                                         (entry-key entry) type required)
                        :entry (entry-key entry))
                  diagnostics)))
        (dolist (attachment (entry-attachments entry))
          (let ((file (attachment-path attachment)))
            (when (and file
                       (not (or (search "://" file)
                                (search "mailto:" file)))
                       path
                       (not (probe-file (merge-pathnames file
                                                         (uiop:pathname-directory-pathname path)))))
              (push (list :severity :warning :code :attachment-missing
                          :message (format nil "条目 ~a 的附件不存在：~a"
                                           (entry-key entry) file)
                          :entry (entry-key entry))
                    diagnostics))))
        (dolist (relation (entry-relations entry))
          (unless (gethash (relation-target relation) (library-entry-index library))
            (push (list :severity :warning :code :missing-relation-target
                        :message (format nil "条目 ~a 的关系目标 ~a 不存在"
                                         (entry-key entry) (relation-target relation))
                        :entry (entry-key entry))
                  diagnostics)))))
    (nreverse diagnostics)))

(defun %plist->library (plist path)
  (let ((library
          (%make-library
           :path (pathname path)
           :name (getf plist :name)
           :id (getf plist :id)
           :format-version (getf plist :format)
           :revision (getf plist :revision)
           :created (getf plist :created)
           :modified (getf plist :modified)
           :settings (copy-list (getf plist :settings))
           :strings (copy-tree (getf plist :strings))
           :preamble (getf plist :preamble)
           :collections (mapcar #'%plist->collection (getf plist :collections))
           :saved-searches (copy-tree (getf plist :saved-searches))
           :extra (copy-tree (getf plist :extra)))))
    (setf (library-entries library)
          (mapcar (lambda (entry) (%plist->entry entry library))
                  (getf plist :entries)))
    (%index-library library)
    (setf (library-diagnostics library) (%library-diagnostics library)
          (library-disk-revision library) (library-revision library)
          (library-disk-mtime library) (ignore-errors (file-write-date path)))
    library))

;;; ---------------------------------------------------------------------------
;;; 对象 -> plist
;;; ---------------------------------------------------------------------------

(defun %collection->plist (collection)
  (list :id (collection-id collection)
        :name (collection-name collection)
        :parent (collection-parent collection)
        :order (collection-order collection)))

(defun %attachment->plist (attachment)
  (list :id (attachment-id attachment)
        :kind (attachment-kind attachment)
        :path (attachment-path attachment)
        :label (attachment-label attachment)
        :sha256 (attachment-sha256 attachment)
        :added (attachment-added attachment)))

(defun %relation->plist (relation)
  (list :type (relation-type relation) :target (relation-target relation)))

(defun %entry->plist (entry)
  (list :id (entry-id entry)
        :key (entry-key entry)
        :type (entry-type entry)
        :fields (loop for field in (entry-fields entry)
                      collect (cons (field-name field) (field-value field)))
        :tags (copy-list (entry-tags entry))
        :collections (copy-list (entry-collections entry))
        :status (entry-status entry)
        :rating (entry-rating entry)
        :added (entry-added entry)
        :modified (entry-modified entry)
        :read-at (entry-read-at entry)
        :attachments (mapcar #'%attachment->plist (entry-attachments entry))
        :notes (entry-notes entry)
        :note-file (entry-note-file entry)
        :relations (mapcar #'%relation->plist (entry-relations entry))
        :aliases (copy-list (entry-aliases entry))
        :provenance (copy-list (entry-provenance entry))
        :extra (copy-tree (entry-extra entry))))

(defun library-plist (library)
  "按 format 1 的固定顺序给出 plist；空的可选键省略（保持文件紧凑、输出稳定）。"
  (list :format +format-version+
        :id (library-id library)
        :name (library-name library)
        :created (library-created library)
        :modified (library-modified library)
        :revision (library-revision library)
        :settings (library-settings library)
        :strings (library-strings library)
        :preamble (library-preamble library)
        :collections (mapcar #'%collection->plist (library-collections library))
        :saved-searches (library-saved-searches library)
        :entries (mapcar #'%entry->plist (library-entries library))
        :extra (library-extra library)))

;;; ---------------------------------------------------------------------------
;;; 校验（保存前）
;;; ---------------------------------------------------------------------------

(defun validate-library (library)
  "返回问题列表（字符串）；空列表表示可以保存。"
  (let ((problems '())
        (ids (make-hash-table :test #'equal))
        (keys (make-hash-table :test #'equal))
        (collection-ids (make-hash-table :test #'equal)))
    (dolist (collection (library-collections library))
      (let ((id (collection-id collection)))
        (when (gethash id collection-ids)
          (push (format nil "collection id 重复：~a" id) problems))
        (setf (gethash id collection-ids) collection)))
    (dolist (collection (library-collections library))
      (let ((parent (collection-parent collection)))
        (when (and parent (not (gethash parent collection-ids)))
          (push (format nil "collection ~a 的父 ~a 不存在"
                        (collection-id collection) parent)
                problems))))
    (dolist (entry (library-entries library))
      (let ((id (entry-id entry))
            (key (entry-key entry)))
        (when (gethash id ids)
          (push (format nil "条目 id 重复：~a" id) problems))
        (setf (gethash id ids) entry)
        (when (gethash key keys)
          (push (format nil "条目 key 重复：~a" key) problems))
        (setf (gethash key keys) entry)
        (unless (and (stringp key) (valid-entry-key-p key))
          (push (format nil "非法条目 key：~s" key) problems))
        (unless (and (integerp (entry-rating entry))
                     (<= 0 (entry-rating entry) 5))
          (push (format nil "条目 ~a 的 rating 越界" key) problems))
        (dolist (collection (entry-collections entry))
          (unless (gethash collection collection-ids)
            (push (format nil "条目 ~a 引用了不存在的集合 ~a" key collection)
                  problems)))))
    (nreverse problems)))

;;; ---------------------------------------------------------------------------
;;; 读 / 建 / 存
;;; ---------------------------------------------------------------------------

(defun load-library (path)
  "读 PATH 并构造 LIBRARY（带索引与诊断）。结构错误抛条件。"
  (let ((plist (read-library-data path)))
    (%plist->library plist path)))

(defun recover-library (path &key (from :auto))
  "从 PATH 的备份恢复：`:auto` 先试 `PATH.bak`，再试同目录的 `.NAME.tmp`。

返回 (values LIBRARY SOURCE)，SOURCE 是 :bak/:tmp。恢复出的库指向原来
PATH、清空 disk-revision，下一次 SAVE-LIBRARY 会写回主文件。都失败时抛
NATIVE-FORMAT-ERROR 之外的原错误（调用方能看到具体坏在哪）。"
  (let* ((path (pathname path))
         (directory (uiop:pathname-directory-pathname path))
         (bak (merge-pathnames (format nil "~a.bak" (file-namestring path))
                               directory))
         (tmp (merge-pathnames (format nil ".~a.tmp" (file-namestring path))
                               directory))
         (candidates (ecase from
                       (:auto (list (cons :bak bak) (cons :tmp tmp)))
                       (:bak (list (cons :bak bak)))
                       (:tmp (list (cons :tmp tmp))))))
    (loop for (source . candidate) in candidates
          when (probe-file candidate)
            do (handler-case
                   (let ((library (load-library candidate)))
                     (setf (library-path library) path
                           (library-disk-revision library) nil
                           (library-disk-mtime library) nil)
                     (return-from recover-library (values library source)))
                 (error () nil)))
    (error 'native-error
           :message (format nil "没有可恢复的备份：~a" (namestring path)))))

(defun make-library (&key path name id settings strings preamble collections
                        saved-searches entries extra (read-only-p nil)
                        (transient-p nil))
  "构造一个 library；PATH 可为 NIL（导入时的内存库）。不写盘。"
  (let ((now (%now-iso)))
    (let ((library
            (%make-library
             :path (and path (pathname path))
             :name (or name "Untitled")
             :id (or id (generate-entry-id))
             :format-version +format-version+
             :revision 0
             :created now
             :modified now
             :settings settings
             :strings strings
             :preamble preamble
             :collections collections
             :saved-searches saved-searches
             :extra extra
             :read-only-p read-only-p
             :transient-p transient-p)))
      (setf (library-entries library)
            (mapcar (lambda (entry) (%plist->entry entry library)) entries))
      (%index-library library)
      (setf (library-diagnostics library) (%library-diagnostics library))
      library)))

(defun %create-library (path &key name (id (generate-entry-id)))
  (let ((path (pathname path)))
    (when (probe-file path)
      (error 'native-error :message (format nil "文件已存在：~a" path)))
    (let ((now (%now-iso)))
      (%make-library
       :path path
       :name (or name (pathname-name path))
       :id id
       :format-version +format-version+
       :revision 0
       :created now
       :modified now
       :settings nil
       :strings nil
       :preamble nil
       :collections nil
       :saved-searches nil
       :entries nil
       :extra nil
       :disk-revision nil
       :disk-mtime nil))))

(defun %fsync-directory (directory)
  #+sbcl
  (ignore-errors
    (sb-posix:fsync
     (sb-posix:open (namestring directory) (logior sb-posix:o-rdonly))))
  #-sbcl (declare (ignore directory))
  t)

(defun %fsync-file (path)
  #+sbcl
  (ignore-errors
    (with-open-file (stream path :element-type '(unsigned-byte 8))
      (sb-posix:fsync (sb-sys:fd-stream-fd stream))))
  #-sbcl (declare (ignore path))
  t)

(defun %atomic-write (path plist)
  "先把内容写到同目录 .tmp，再（可选）fsync、复制 .bak、rename。"
  (let* ((path (pathname path))
         (directory (uiop:pathname-directory-pathname path))
         (temporary (merge-pathnames
                     (format nil ".~a.tmp" (file-namestring path))
                     directory)))
    (ensure-directories-exist path)
    (with-open-file (out temporary :direction :output
                                   :if-exists :supersede
                                   :if-does-not-exist :create
                                   :external-format :utf-8)
      (write-library-data plist out)
      (finish-output out))
    (%fsync-file temporary)
    (when (probe-file path)
      (ignore-errors
        (uiop:copy-file path (merge-pathnames
                              (format nil "~a.bak" (file-namestring path))
                              directory))))
    (uiop:rename-file-overwriting-target temporary path)
    (%fsync-directory directory)
    path))

(defun %disk-revision (path)
  (ignore-errors
    (let ((plist (read-library-data path)))
      (getf plist :revision))))

(defun save-library (library &key path force)
  "保存 LIBRARY；PATH 用于另存（只读/临时库必须给）。

覆盖前比对磁盘 revision/mtime，变了且没有 FORCE 抛
NATIVE-EXTERNAL-MODIFICATION-ERROR。只读/临时库不给 PATH 抛
NATIVE-READ-ONLY-ERROR。返回 LIBRARY。"
  (let ((target (or path (library-path library))))
    (unless target
      (error 'native-error :message "库没有路径；保存时给 :path。"))
    (when (and (null path)
               (or (library-read-only-p library)
                   (library-transient-p library)))
      (error 'native-read-only-error :library library))
    (let ((problems (validate-library library)))
      (when problems
        (error 'native-validation-error
               :path (namestring target) :problems problems)))
    (let ((target (pathname target)))
      (when (and (probe-file target)
                 (not force)
                 (library-disk-revision library)
                 (let ((actual (%disk-revision target)))
                   (and actual (/= actual (library-disk-revision library)))))
        (error 'native-external-modification-error
               :path (namestring target)
               :expected (library-disk-revision library)
               :actual (%disk-revision target)))
      ;; revision 先 +1，再写一次磁盘；避免写完再改 revision 导致二次覆盖。
      (setf (library-path library) target
            (library-revision library) (1+ (library-revision library))
            (library-modified library) (%now-iso)
            (library-dirty-p library) nil)
      (handler-case
          (%atomic-write target (library-plist library))
        (error (condition)
          (error 'native-write-error
                 :path (namestring target)
                 :detail (princ-to-string condition))))
      (setf (library-disk-revision library) (library-revision library)
            (library-disk-mtime library) (ignore-errors (file-write-date target)))
      library)))

(defun reload-library (library &key force)
  (declare (ignore force))
  (load-library (library-path library)))
