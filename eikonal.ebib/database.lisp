;;;; database.lisp — 多库容器（NL1.2）。
(cl:in-package #:ebib.native)

(defstruct (database (:constructor make-database
                         (&key (libraries nil) (default-library nil))))
  (libraries nil)
  (library-index (make-hash-table :test #'equal))
  default-library)

(defun %library-key (path)
  (let ((truename (ignore-errors (truename path))))
    (namestring (or truename path))))

(defun %library-registry-key (library)
  "内存库没有路径：用它自己的 id 造一个注册键（导入/新建后先编辑、后另存）。"
  (if (library-path library)
      (%library-key (library-path library))
      (format nil "memory:~a" (library-id library))))

(defun default-library (database)
  (database-default-library database))

(defun database-find-library (database path)
  (gethash (%library-key path) (database-library-index database)))

(defun %register-library (database library)
  (let ((key (%library-registry-key library)))
    (setf (library-database library) database)
    (setf (gethash key (database-library-index database)) library)
    (unless (member library (database-libraries database) :test #'eq)
      (setf (database-libraries database)
            (append (database-libraries database) (list library))))
    (unless (database-default-library database)
      (setf (database-default-library database) library))
    library))

(defun register-library (database library)
  "把已构造的 library 注册进 DATABASE（导入/打开后调用）。"
  (%register-library database library))

(defun create-library (first &rest rest)
  "两种入口：`(create-library database path &key name id)`（注册进 DATABASE）或
`(create-library path &key name id)`（只建对象，兼容 NL1.1）。"
  (if (database-p first)
      (destructuring-bind (path &key name id) rest
        (%register-library first (%create-library path :name name :id id)))
      (apply #'%create-library first rest)))

(defun open-library (database path &key (if-loaded :reuse))
  "打开 PATH 并注册进 DATABASE；扩展名分派留给 NL1.3 的 .bib 导入器。

IF-LOADED：`:reuse`（默认）返回已开的库，`:reload` 重读，`:error` 报错。"
  (let* ((key (%library-key path))
         (existing (gethash key (database-library-index database))))
    (when existing
      (ecase if-loaded
        (:reuse (return-from open-library existing))
        (:reload
         (let ((fresh (load-library (library-path existing))))
           (setf (database-libraries database)
                 (mapcar (lambda (library)
                           (if (eq library existing) fresh library))
                         (database-libraries database)))
           (setf (gethash key (database-library-index database)) fresh)
           (when (eq (database-default-library database) existing)
             (setf (database-default-library database) fresh))
           (setf (library-database fresh) database)
           (return-from open-library fresh)))
        (:error
         (error 'native-error :message (format nil "库已经打开：~a" path)))))
    (%register-library database (load-library path))))

(defun close-library (library &key save)
  (when save (save-library library))
  (let ((database (library-database library)))
    (when database
      (setf (database-libraries database)
            (remove library (database-libraries database) :test #'eq))
      (remhash (%library-registry-key library)
               (database-library-index database))
      (when (eq (database-default-library database) library)
        (setf (database-default-library database)
              (first (database-libraries database))))
      (setf (library-database library) nil))
    t))

(defun save-all (database)
  (let ((saved '()) (failed '()))
    (dolist (library (database-libraries database))
      (handler-case
          (progn (save-library library) (push library saved))
        (error () (push library failed))))
    (values (nreverse saved) (nreverse failed))))

(defun %candidate-libraries (database-or-library key all library)
  (typecase database-or-library
    (library (list database-or-library))
    (database
     (cond
       (library (list library))
       (all (database-libraries database-or-library))
       (t (let ((default (database-default-library database-or-library)))
            (if default
                (list default)
                (database-libraries database-or-library))))))
    (t (error 'native-error :message "需要 library 或 database。"))))

(defun find-entry (database-or-library key &key library all)
  "按 key/alias 查找；给 DATABASE 时先默认库、再按加载顺序（ALL 时全库）。"
  (typecase database-or-library
    (library
     (and key (gethash key (library-key-index database-or-library))))
    (database
     (loop for lib in (%candidate-libraries database-or-library key all library)
           for entry = (and key (gethash key (library-key-index lib)))
           when entry return entry))
    (t (error 'native-error :message "FIND-ENTRY 需要 library 或 database。"))))

(defun all-entries (database-or-library &key library all)
  "给 DATABASE 时默认库；ALL 时所有库；给 LIBRARY 时就是它自己。"
  (let ((libraries (if (database-p database-or-library)
                       (%candidate-libraries database-or-library nil all library)
                       (list database-or-library))))
    (loop for lib in libraries
          append (remove-if #'entry-deleted-p (library-entries lib)))))

(defun find-entry-by-id (database-or-library id &key all)
  (let ((libraries (if (database-p database-or-library)
                       (%candidate-libraries database-or-library nil all nil)
                       (list database-or-library))))
    (loop for lib in libraries
          for entry = (and id (gethash id (library-entry-index lib)))
          when entry return entry)))

(defun database-diagnostics (database)
  "把每个库的读入诊断加上跨库重复 key 的 warning 汇总。"
  (let ((diagnostics '())
        (seen (make-hash-table :test #'equal)))
    (dolist (library (database-libraries database))
      (dolist (diagnostic (library-diagnostics library))
        (push (append diagnostic (list :library (library-name library)))
              diagnostics))
      (dolist (entry (library-entries library))
        (let ((key (entry-key entry)))
          (if (gethash key seen)
              (push (list :severity :warning :code :duplicate-key-across-libraries
                          :message (format nil "key ~a 同时出现在 ~a 和 ~a"
                                           key (getf (gethash key seen) :library)
                                           (library-name library))
                          :entry key
                          :library (library-name library))
                    diagnostics)
              (setf (gethash key seen)
                    (list :library (library-name library)))))))
    (nreverse diagnostics)))
