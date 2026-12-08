;;;; store.lisp — library-store 协议与 :sexp-file 实现（NL1.2）。
;;;;
;;;; 第一版只有单文件 S-expression store；协议从第一天存在，模型/UI 只依赖它。
;;;; 将来目录/分片（cl-naive-store 风格）或 SQLite 后端只加实现，不改模型/API。
(cl:in-package #:ebib.native)

(defgeneric store-load (store path)
  (:documentation "读 PATH 为一个 library。"))

(defgeneric store-save-library (store library &key path force)
  (:documentation "保存整个 library；PATH 用于另存。"))

(defgeneric store-save-entry (store library entry)
  (:documentation "保存一条 entry。单文件 store 仍整库重写（v1 接受）。"))

(defgeneric store-delete-entry (store library entry)
  (:documentation "删除一条 entry 并持久化。"))

(defclass sexp-file-store ()
  ()
  (:documentation "单文件 `.ebib`：load-library / save-library。"))

(defmethod store-load ((store sexp-file-store) path)
  (declare (ignore store))
  (load-library path))

(defmethod store-save-library ((store sexp-file-store) library &key path force)
  (declare (ignore store))
  (save-library library :path path :force force))

(defmethod store-save-entry ((store sexp-file-store) library entry)
  (declare (ignore store entry))
  ;; 单文件：没有按条目写；整库原子写已经是可接受的（1 万条 < 500ms 预算）。
  (save-library library))

(defmethod store-delete-entry ((store sexp-file-store) library entry)
  (declare (ignore store entry))
  (save-library library))

(defvar *default-store* (make-instance 'sexp-file-store)
  "默认 store；将来多后端时按 library 的 store 槽分派。")

(defun library-store (&optional (store *default-store*))
  store)
