;;;; CB1 — citation objects: data, display, page round-trip, placeholders.
;;;;
;;;; Needs the sibling ../eikonal checkout and SDL2 (CLIM is loaded for the
;;;; inline-object protocol); headless otherwise:
;;;;   SDL_VIDEODRIVER=offscreen EIKONAL_CHAT=0 \
;;;;     sbcl --non-interactive --load tests/check-ebib-page.lisp
(cl:in-package #:cl-user)

(defparameter *tmp-directory*
  (uiop:pathname-directory-pathname *load-truename*))
(defparameter *root*
  (uiop:pathname-parent-directory-pathname *tmp-directory*))
(defparameter *eikonal-root*
  (or (let ((from-env (uiop:getenv "EIKONAL_CHECKOUT")))
        (and from-env (uiop:ensure-directory-pathname from-env)))
      (merge-pathnames "../eikonal/" *root*)))

(unless (probe-file (merge-pathnames "dev/bootstrap.lisp" *eikonal-root*))
  (format t "~&skip: no eikonal checkout at ~a~%" *eikonal-root*)
  (uiop:quit 0))

(load (merge-pathnames "dev/bootstrap.lisp" *eikonal-root*))
(asdf:load-asd (merge-pathnames "eikonal.ebib.asd" *root*))
(asdf:load-asd (merge-pathnames "eikonal.ebib.page.asd" *root*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (asdf:load-system "eikonal.ebib.page")
  (asdf:load-system "eikonal.eikon")
  (ql:quickload "eikonal.eikon.generic" :silent t))

;; GT1（2026-11-30）把 dev/audits/audit-support.lisp 下沉成 dev/checks/support.lisp；
;; 先找新路径，旧 checkout 才退回老路径。
(let ((support (merge-pathnames "dev/checks/support.lisp" *eikonal-root*)))
  (load (if (probe-file support)
            support
            (merge-pathnames "dev/audits/audit-support.lisp" *eikonal-root*))))

(defun fixture (name)
  (merge-pathnames (format nil "tests/fixtures/~a" name) *root*))

;;; ---------------------------------------------------------------------------
;;; 环境：一个固定的小数据库
;;; ---------------------------------------------------------------------------

(setf ebib:*default-database*
      (ebib:load-database (list (fixture "simple.bib"))))

;;; ---------------------------------------------------------------------------
;;; 1. 对象数据
;;; ---------------------------------------------------------------------------

(let ((object (eikonal.ebib.page:make-citation :keys "knuth1984, lamport1994")))
  (check "逗号串 key 拆成有序表"
         (equal (eikonal.ebib.page:citation-keys object)
                '("knuth1984" "lamport1994")))
  (check "默认 form 是 :parenthetical"
         (eq (eikonal.ebib.page:citation-form object) :parenthetical))
  (check "默认没有 pre/post"
         (and (null (eikonal.ebib.page:citation-pre object))
              (null (eikonal.ebib.page:citation-post object)))))

(let ((object (eikonal.ebib.page:make-citation
               :keys '("knuth1984" "knuth1984" "lamport1994"))))
  (check "重复 key 只留一个"
         (equal (eikonal.ebib.page:citation-keys object)
                '("knuth1984" "lamport1994"))))

(let ((object (eikonal.ebib.page:make-citation
               :keys '("knuth1984") :pre "  " :post "" :form :textual)))
  (check "空 pre/post 规范成 NIL"
         (and (null (eikonal.ebib.page:citation-pre object))
              (null (eikonal.ebib.page:citation-post object))))
  (check "form 可以是字符串" (eq (eikonal.ebib.page:citation-form object) :textual)))

(handler-case
    (progn (eikonal.ebib.page:make-citation :keys '("k") :form :numeric)
           (check "未知 form 报错" nil))
  (error () (check "未知 form 报错" t)))

(handler-case
    (progn (eikonal.ebib.page:make-citation :keys " , ") (check "空 key 表报错" nil))
  (error () (check "空 key 表报错" t)))

;;; ---------------------------------------------------------------------------
;;; 2. author-year 显示
;;; ---------------------------------------------------------------------------

(defun cite (keys &key pre post (form :parenthetical))
  (eikonal.ebib.page:make-citation :keys keys :pre pre :post post :form form))

(check "单 key 括号式"
       (string= (eikonal.ebib.page:citation-display-text (cite '("knuth1984")))
                "(Knuth 1984)"))

(check "pre/post 放进括号内"
       (string= (eikonal.ebib.page:citation-display-text
                 (cite '("knuth1984") :pre "see" :post "p. 3"))
                "(see Knuth 1984, p. 3)"))

(check "叙述式 author (year)"
       (string= (eikonal.ebib.page:citation-display-text
                 (cite '("knuth1984") :form :textual))
                "Knuth (1984)"))

(check "叙述式 pre/post 放括号外"
       (string= (eikonal.ebib.page:citation-display-text
                 (cite '("knuth1984") :form :textual :pre "see" :post "p. 3"))
                "see Knuth (1984), p. 3"))

(check "多 key 用分号分隔"
       (string= (eikonal.ebib.page:citation-display-text
                 (cite '("knuth1984" "lamport1994")))
                "(Knuth 1984; Lamport 1994)"))

(check "缺 key 显示 [key?]"
       (string= (eikonal.ebib.page:citation-display-text (cite '("nosuch")))
                "[nosuch?]"))

(check "混合缺失保留已解析 key"
       (string= (eikonal.ebib.page:citation-display-text
                 (cite '("knuth1984" "nosuch")))
                "(Knuth 1984; [nosuch?])"))

(check "missing-keys 列出缺失 key"
       (equal (eikonal.ebib.page:citation-missing-keys
               (cite '("knuth1984" "nosuch")))
              '("nosuch")))

(check "resolved-p 区分缺/不缺"
       (and (eikonal.ebib.page:citation-resolved-p (cite '("knuth1984")))
            (not (eikonal.ebib.page:citation-resolved-p (cite '("nosuch"))))))

(check "plain text 与显示文字一致"
       (string= (eikonal.ebib.page:citation-plain-text
                 (cite '("knuth1984") :pre "see"))
                (eikonal.ebib.page:citation-display-text
                 (cite '("knuth1984") :pre "see"))))

(check "author-year 字符下标映射到 key"
       (let ((object (cite '("knuth1984" "lamport1994"))))
         (and (equal (eikonal.ebib.page::citation-key-at-index object 1)
                     "knuth1984")
              (equal (eikonal.ebib.page::citation-key-at-index object 13)
                     "lamport1994")
              (null (eikonal.ebib.page::citation-key-at-index object 0)))))

(check "pre/post 不改变 key 的字符范围"
       (let* ((object (cite '("knuth1984") :pre "see" :post "p. 3"))
              (text (eikonal.ebib.page:citation-display-text object))
              (start (search "Knuth" text)))
         (and start
              (equal (eikonal.ebib.page::citation-key-at-index object start)
                     "knuth1984")
              (null (eikonal.ebib.page::citation-key-at-index object 0)))))

(let ((object (cite '("knuth1984" "lamport1994" "notes"))))
  (setf (eikonal.ebib.page::citation-display-body object) "[15, 16, 17]"
        (eikonal.ebib.page::citation-display-numeric-p object) t)
  (check "numeric 显示保留缓存正文"
         (string= (eikonal.ebib.page:citation-display-text object)
                  "[15, 16, 17]"))
  (check "numeric 数字字符逐位映射到 key（含两位数）"
         (and (equal (eikonal.ebib.page::citation-key-at-index object 1)
                     "knuth1984")
              (equal (eikonal.ebib.page::citation-key-at-index object 2)
                     "knuth1984")
              (equal (eikonal.ebib.page::citation-key-at-index object 5)
                     "lamport1994")
              (equal (eikonal.ebib.page::citation-key-at-index object 10)
                     "notes")))
  (check "numeric 逗号/空格/方括号不属于任何 key"
         (every (lambda (index)
                  (null (eikonal.ebib.page::citation-key-at-index object index)))
                '(0 3 4 7 8 11)))
  (check "盖住 15 的字符时信息指向 knuth1984"
         (let ((info (eikonal.ebib.page::citation-display-info object 2)))
           (and (search "15" info)
                (search "knuth1984" info)
                (search "Literate Programming" info)))))

(let* ((object (cite '("knuth1984")))
       (original eikonal.ebib.page:*citation-text-provider*))
  (unwind-protect
       (progn
         (setf eikonal.ebib.page:*citation-text-provider*
               (lambda (citation document)
                 (declare (ignore citation document))
                 "CUSTOM AY"))
         (multiple-value-bind (body numeric)
             (eikonal.ebib.page::citation-apply-provider object :document)
           (check "provider 单值正文默认 numeric"
                  (and (equal body "CUSTOM AY") (eq numeric t))))
         (setf eikonal.ebib.page:*citation-text-provider*
               (lambda (citation document)
                 (declare (ignore citation document))
                 (values "CUSTOM AY" nil)))
         (eikonal.ebib.page::citation-apply-provider object :document)
         (check "provider 第二值 NIL 走 author-year 正文"
                (and (string= (eikonal.ebib.page:citation-display-text object)
                              "(CUSTOM AY)")
                     (null (eikonal.ebib.page::citation-display-numeric-p
                            object)))))
    (setf eikonal.ebib.page:*citation-text-provider* original)))

(let* ((object (cite '("knuth1984")))
       (document
         (eikonal.eikon:make-eikon-document
          :nodes (list (eikonal.document:make-inline-object object))
          :fields (list (cons "functions"
                              '((:citation-label
                                 (lambda (ctx) "CUSTOM AY")))))
          :style (eikonal.eikon:find-eikon-style "generic")
          :style-name "generic")))
  (eikonal.editor.api:inline-object-typeset-box
   object :document document
          :metrics (eikonal.typesetting:make-fixed-metrics))
  (check "eikonal 作者年 citation-label 经 ebib provider 生效"
         (and (string= (eikonal.ebib.page:citation-display-text object)
                       "(CUSTOM AY)")
              (null (eikonal.ebib.page::citation-display-numeric-p object)))))

(let ((object (cite '("knuth1984"))))
  (setf (eikonal.ebib.page::citation-provider-runs object)
        (list (list "C" '(:bold t)) (list "1" nil)))
  (setf (eikonal.ebib.page::citation-display-body object) "C1"
        (eikonal.ebib.page::citation-display-numeric-p object) t)
  (eikonal.editor.api:inline-object-typeset-box
   object :document nil :metrics (eikonal.typesetting:make-fixed-metrics))
  (let ((runs (eikonal.ebib.page::citation-display-runs object)))
    (check "provider runs 进入 citation 绘制缓存"
           (and runs
                (equal (apply #'concatenate 'string (mapcar #'first runs))
                       "C1")
                (eq t (getf (second (first runs)) :bold))))))

(let* ((object (cite '("knuth1984")))
       (document
         (eikonal.eikon:make-eikon-document
          :nodes (list (eikonal.document:make-inline-object object))
          :fields (list (cons "functions"
                              '((:citation-label
                                 (lambda (ctx)
                                   (list (make-text-run
                                          "C" :attributes '(:bold t))
                                         (make-text-run "1")))))))
          :style (eikonal.eikon:find-eikon-style "numeric")
          :style-name "numeric")))
  (eikonal.editor.api:inline-object-typeset-box
   object :document document
          :metrics (eikonal.typesetting:make-fixed-metrics))
  (let ((runs (eikonal.ebib.page::citation-display-runs object)))
    (check "eikonal 数字 citation label inline 样式进入 runs"
           (and runs
                (equal (apply #'concatenate 'string (mapcar #'first runs))
                       "C1")
                (eq t (getf (second (first runs)) :bold))))))

(check "对象 kind 是 :citation"
       (eq (eikonal.editor.api:document-object-kind (cite '("knuth1984")))
           :citation))

(check "link-target 是第一个 key（hit-test 认它）"
       (string= (eikonal.editor.api:document-object-link-target
                 (cite '("knuth1984" "lamport1994")))
                "knuth1984"))

;;; ---------------------------------------------------------------------------
;;; 3. make-load-form 与页面写读往返
;;; ---------------------------------------------------------------------------

(let* ((object (cite '("knuth1984" "lamport1994") :pre "see" :post "p. 3"
                      :form :textual))
       (form (make-load-form object))
       (plist (rest form)))
  (check "load form 用真正的构造名"
         (eq (first form) 'eikonal.ebib.page:citation))
  (check "load form 的 keys 是 LIST 形式"
         (let ((keys-form (getf plist :keys)))
           (and (eq (first keys-form) 'list)
                (equal (rest keys-form) '("knuth1984" "lamport1994")))))
  (check "load form 带 pre/post/form"
         (and (equal (getf plist :pre) "see")
              (equal (getf plist :post) "p. 3")
              (eq (getf plist :form) :textual))))

(defun write-document-text (document)
  (with-output-to-string (out)
    (eikonal.eikon:write-eikon-document-to-stream document out)))

(defun read-document-text (text)
  (with-input-from-string (in text)
    (eikonal.eikon:eikon-document-from-page
     (eikonal.base:load-document-from-stream in))))

(defun document-of (&rest nodes)
  (eikonal.eikon:make-eikon-document :nodes nodes))

(let* ((document (document-of
                  (eikonal.editor.api:make-inline-object
                   (cite '("knuth1984") :pre "see"))
                  (eikonal.editor.api:make-text-run " and ")
                  (eikonal.editor.api:make-inline-object
                   (cite '("lamport1994" "knuth1984") :form :textual))))
       (text (write-document-text document))
       (loaded (read-document-text text))
       (citations (eikonal.ebib.page:citations-in-document loaded)))
  ;; RF1.5：PF1 写端不再产 `;;;` 头；provider 声明在 (preamble … :requires …) 里。
  (check "写出的导言声明 eikonal.ebib.page"
         (and (eql 0 (search "(preamble" text))
              (search ":requires (\"eikonal.ebib.page\")" text)))
  ;; PF1 正文在页面命名空间里打印：登记过的构造器写短名（`citation'），
  ;; 非操作符仍写全名。两种都算「写了构造名」，只要不是 #<…> 打印形式。
  (check "正文写出 citation 构造名（不是对象打印形式）"
         (and (or (search "(citation " text)
                  (search "(eikonal.ebib.page:citation" text))
              (not (search "#<" text)))
         (format nil "~a" text))
  (check "重开后引用数量不变" (= (length citations) 2))
  (check "重开后 key 不变"
         (equal (getf (first citations) :keys) '("knuth1984"))
         (getf (first citations) :keys))
  (check "重开后第二个引用 keys 不变"
         (equal (getf (second citations) :keys)
                '("lamport1994" "knuth1984"))
         (getf (second citations) :keys))
  (check "重开后 pre/form 不变"
         (let ((objects (mapcar (lambda (entry) (getf entry :object)) citations)))
           (and (equal (eikonal.ebib.page:citation-pre (first objects)) "see")
                (eq (eikonal.ebib.page:citation-form (first objects))
                    :parenthetical)
                (eq (eikonal.ebib.page:citation-form (second objects))
                    :textual)))))

;;; 块内引用：扫描要能找到（TOC/引用汇总不只看顶层节点）。
(let* ((document (document-of
                  (eikonal.editor.api:make-block
                   :paragraph
                   (list (eikonal.editor.api:make-text-run "See ")
                         (eikonal.editor.api:make-inline-object
                          (cite '("lamport1994")))))))
       (loaded (read-document-text (write-document-text document)))
       (citations (eikonal.ebib.page:citations-in-document loaded)))
  (check "块内引用被 citations-in-document 找到" (= (length citations) 1))
  (check "块内引用带节点路径"
         (equal (getf (first citations) :path) '(0 1))))

;;; 缺 provider 的页面：登记过但头部没声明 -> placeholder，保存逐字保留。
(let* ((text (format nil "(preamble :version 1 :requires ())~%
                          (document ~
                          (eikonal.ebib.page:citation ~
                          :keys (list \"knuth1984\")))~%"))
       (loaded (read-document-text text))
       (node (eikonal.editor.api:document-node-at loaded 0))
       (object (eikonal.editor.api:node-object node))
       (saved (write-document-text loaded)))
  (check "未声明 provider 时引用是占位对象"
         (typep object 'eikonal.document:placeholder-object)
         object)
  (check "占位保留原始 source"
         (and (eikonal.document:placeholder-object-source object)
              (search "eikonal.ebib.page:citation"
                      (eikonal.document:placeholder-object-source object))))
  (check "保存逐字保留构造名（对象没有变成正文）"
         (search "eikonal.ebib.page:citation" saved))
  (check "占位 provider 写回 requires"
         (search "eikonal.ebib.page" saved)))

;;; ---------------------------------------------------------------------------
;;; 4. 插入与撤销（headless，用 document session）
;;; ---------------------------------------------------------------------------

(let* ((document (document-of (eikonal.editor.api:make-text-run "before ")))
       (session (eikonal.editor.api:make-document-session
                 document :backend :tree
                 :mode (eikonal.editor.api:find-mode 'eikonal.eikon:eikon-mode)))
       (object (cite '("knuth1984")))
       (count-before (eikonal.editor.api:document-node-count document)))
  (eikonal.ebib.page:insert-citation-into-session session object)
  (check "insert 增加一个节点"
         (= (eikonal.editor.api:document-node-count document)
            (1+ count-before)))
  (check "insert 把引用放在光标处（第 0 个节点）"
         (let ((node (eikonal.editor.api:document-node-at document 0)))
           (and (eq (eikonal.editor.api:node-kind node) :inline-object)
                (eq (eikonal.editor.api:node-object node) object))))
  (let ((before (eikonal.editor.api:document-node-count document)))
    (eikonal.editor.api:session-undo session)
    (check "undo 去掉刚插入的引用"
           (= (eikonal.editor.api:document-node-count document) (1- before)))
    (eikonal.editor.api:session-redo session)
    (check "redo 放回来"
           (= (eikonal.editor.api:document-node-count document) before))))

;;; 只读页面：插入被拒绝（能力检查在事务前）。
(let* ((document (document-of (eikonal.editor.api:make-text-run "read only")))
       (session (eikonal.editor.api:make-document-session
                 document :backend :tree :read-only t
                 :mode (eikonal.editor.api:find-mode 'eikonal.eikon:eikon-mode))))
  (handler-case
      (progn (eikonal.ebib.page:insert-citation-into-session
              session (cite '("knuth1984")))
             (check "只读页面拒绝插入" nil))
    (error () (check "只读页面拒绝插入" t))))

(unless (report-audit :label "页面检查")
  (uiop:quit 1))
