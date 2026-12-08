;;;; Optional offscreen UI check for eikonal.ebib.ui.
;;;;
;;;; Requires the sibling ../eikonal checkout and SDL2:
;;;;   SDL_VIDEODRIVER=offscreen EIKONAL_CHAT=0 \
;;;;     sbcl --non-interactive --load tests/check-ebib-ui.lisp
(cl:in-package #:cl-user)

(defparameter *ebib-root*
  (merge-pathnames "../" (or *load-truename* *default-pathname-defaults*)))
(defparameter *eikonal-root*
  (or (let ((from-env (uiop:getenv "EIKONAL_CHECKOUT")))
        (and from-env (uiop:ensure-directory-pathname from-env)))
      (merge-pathnames "../eikonal/" *ebib-root*)))

(unless (probe-file (merge-pathnames "dev/bootstrap.lisp" *eikonal-root*))
  (format t "~&skip: no eikonal checkout at ~a~%" *eikonal-root*)
  (uiop:quit 0))

(load (merge-pathnames "dev/bootstrap.lisp" *eikonal-root*))
(setf (uiop:getenv "EIKONAL_STATE_DIR")
      (namestring (merge-pathnames "_test-state/" *ebib-root*)))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.eikon" :silent t)
  (ql:quickload "eikonal.ebib.ui" :silent t))

(defparameter *frame* nil)
(eikonal.clim.sys:make-process
 (lambda ()
   (setf *frame* (eikonal.editor.api:make-editor-frame))
   (eikonal.clim:run-frame-top-level *frame*))
 :name "ebib-ui-check")

(defun wait-until (predicate &key (seconds 30))
  (loop repeat (round (* seconds 200))
        until (funcall predicate)
        do (sleep 0.01))
  (funcall predicate))

(unless (wait-until (lambda () (typep *frame* 'eikonal.clim:application-frame)))
  (format t "~&skip: eikonal frame did not start~%")
  (uiop:quit 0))
(sleep 1)

(defvar *checks* 0)
(defvar *failures* 0)

(defmacro check (name form)
  `(progn
     (incf *checks*)
     (let ((ok ,form))
       (unless ok (incf *failures*))
       (format t "~&@@@ ~:[FAIL~;PASS~] ~a~%" ok ,name)
       (finish-output))))

(ensure-directories-exist (merge-pathnames "_test-state/" *ebib-root*))
(setf eikonal.ebib.ui:*ebib-database* (ebib.native:make-database))
(eikonal.ebib.ui::ebib-load-file
 (merge-pathnames "tests/fixtures/simple.bib" *ebib-root*))

;; M-x 只列 :USER 命令（DEFINE-COMMAND 默认 :INTERNAL）；入口命令必须显式登记，
;; 否则包加载了、函数也在，M-x 里却找不到 ebib。
(check "commands visible in M-x"
       (let ((names (eikonal.editor.api:command-line-names-of-table
                     (eikonal.clim:find-command-table
                      'eikonal.editor.base::global-table))))
         (and (eikonal.editor.base:command-visible-p 'eikonal.ebib.ui:ebib)
              (eikonal.editor.base:command-visible-p 'eikonal.ebib.ui:ebib-open)
              (member "ebib" names :test #'string=)
              (member "ebib-insert-citation" names :test #'string=))))

(let ((eikonal.clim:*application-frame* *frame*))
  (let ((buffer (eikonal.ebib.ui:ebib)))
    (check "ebib buffer" (not (null buffer)))
    (check "list text" (and buffer
                            (search "knuth1984" (eikonal.editor.api:buffer-text buffer))))
    (check "list read-only" (eikonal.editor.api:buffer-read-only-p buffer))
    (check "list mode" (eq (eikonal.editor.api:buffer-mode buffer)
                           eikonal.ebib.ui:ebib-mode))
    ;; EBIB 刚打开时点可能在 0 行（缓冲区还没被 show/refresh 定到第一条）；
    ;; 先按当前排序刷新一次，再读当前条目。
    (eikonal.ebib.ui:refresh-ebib-buffer buffer)
    (check "current entry"
           (eq (eikonal.ebib.ui:current-ebib-entry buffer)
               (ebib.native:find-entry eikonal.ebib.ui:*ebib-database*
                                       "knuth1984" :all t)))
    (setf (eikonal.editor.api:buffer-local-value buffer :ebib-sort) :year)
    (eikonal.ebib.ui:refresh-ebib-buffer buffer)
    (check "sort refresh" (search "knuth1984" (eikonal.editor.api:buffer-text buffer)))
    (setf (eikonal.editor.api:buffer-local-value buffer :ebib-sort) :file)
    (eikonal.ebib.ui:refresh-ebib-buffer buffer)
    (let* ((entry (eikonal.ebib.ui:current-ebib-entry buffer))
           (edit (eikonal.ebib.ui::open-entry-buffer entry :list-buffer buffer)))
      (check "entry mode" (eq (eikonal.editor.api:buffer-mode edit)
                              eikonal.ebib.ui:ebib-entry-mode))
      (check "entry text" (search "Key: knuth1984"
                                  (eikonal.editor.api:buffer-text edit)))
      (eikonal.ebib.ui::set-buffer-text
       edit
       (cl-ppcre:regex-replace
        "title: Literate Programming"
        (eikonal.editor.api:buffer-text edit)
        "title: Literate Programming (edited)")
       :line 3)
      (eikonal.ebib.ui::commit-entry-buffer edit)
      (check "field edited"
             (string= "Literate Programming (edited)"
                      (ebib.native:entry-field
                       (ebib.native:find-entry eikonal.ebib.ui:*ebib-database*
                                               "knuth1984" :all t)
                       "title"))))))
;;; ---------------------------------------------------------------------------
;;; NL1.4：filter 与 .ebib 打开
;;; ---------------------------------------------------------------------------

(let ((eikonal.clim:*application-frame* *frame*))
  (let ((buffer (eikonal.ebib.ui:ebib)))
    (setf (eikonal.editor.api:buffer-local-value buffer :ebib-filter) "author:knuth")
    (eikonal.ebib.ui:refresh-ebib-buffer buffer)
    (let ((text (eikonal.editor.api:buffer-text buffer)))
      (check "filter: author:knuth keeps knuth1984"
             (search "knuth1984" text))
      (check "filter: author:knuth hides lamport1994"
             (not (search "lamport1994" text))))
    (setf (eikonal.editor.api:buffer-local-value buffer :ebib-filter) nil)
    (eikonal.ebib.ui:refresh-ebib-buffer buffer)
    (check "filter: clearing restores both entries"
           (and (search "knuth1984" (eikonal.editor.api:buffer-text buffer))
                (search "lamport1994" (eikonal.editor.api:buffer-text buffer))))
    ;; 打开原生 .ebib（normal.ebib）：列表里出现 vaswani2017，且库可切换
    (check "ebib: open .ebib library"
           (not (null (eikonal.ebib.ui::ebib-load-file
                       (merge-pathnames "tests/fixtures/native/normal.ebib"
                                        *ebib-root*)))))
    (eikonal.ebib.ui:refresh-ebib-buffer buffer)
    (check "ebib: .ebib entries appear in the list"
           (search "vaswani2017" (eikonal.editor.api:buffer-text buffer)))
    (check "ebib: database now has two libraries"
           (= 2 (length (ebib.native:database-libraries
                         eikonal.ebib.ui:*ebib-database*))))))

;;; ---------------------------------------------------------------------------
;;; NL1.5：标记 / 批量元数据 / 虚拟库 / 列
;;; ---------------------------------------------------------------------------

(let ((eikonal.clim:*application-frame* *frame*))
  (let ((buffer (eikonal.ebib.ui:ebib)))
    (eikonal.ebib.ui:refresh-ebib-buffer buffer)
    (let ((first-entry (eikonal.ebib.ui:current-ebib-entry buffer)))
      (eikonal.ebib.ui::ebib-toggle-mark buffer)
      (eikonal.ebib.ui::ebib-move-list-cursor buffer 2)
      (let ((second-entry (eikonal.ebib.ui:current-ebib-entry buffer)))
        (eikonal.ebib.ui::ebib-toggle-mark buffer)
        (let ((marked (eikonal.ebib.ui::ebib-marked-entries buffer)))
          (check "marks: two entries marked" (= 2 (length marked)))
          (check "marks: marked entries are the first two"
                 (and (member first-entry marked :test #'eq)
                      (member second-entry marked :test #'eq)))
          (check "batch tag"
                 (progn (eikonal.ebib.ui::ebib-batch-add-tag "batch-tag")
                        (every (lambda (entry)
                                 (member "batch-tag" (ebib.native:entry-tags entry)
                                         :test #'string=))
                               marked)))
          (check "batch status"
                 (progn (eikonal.ebib.ui::ebib-batch-set-status "reading")
                        (every (lambda (entry)
                                 (string= "reading" (ebib.native:entry-status entry)))
                               marked)))
          (check "batch rating"
                 (progn (eikonal.ebib.ui::ebib-batch-set-rating 4)
                        (every (lambda (entry)
                                 (= 4 (ebib.native:entry-rating entry)))
                               marked)))
          (check "batch notes"
                 (progn (eikonal.ebib.ui::ebib-batch-set-notes "batch note")
                        (every (lambda (entry)
                                 (string= "batch note" (ebib.native:entry-notes entry)))
                               marked)))
          (let ((attachment (merge-pathnames "_test-state/batch-attachment.txt"
                                             *ebib-root*)))
            (with-open-file (out attachment :direction :output
                                          :if-exists :supersede)
              (write-string "attachment" out))
            (check "batch attachment"
                   (progn (eikonal.ebib.ui::ebib-batch-add-attachment attachment)
                          (every (lambda (entry)
                                   (find (namestring attachment)
                                         (ebib.native:entry-attachments entry)
                                         :key (lambda (attachment)
                                                (namestring
                                                 (ebib.native:attachment-path
                                                  attachment)))
                                         :test #'string=))
                                 marked))))
          ;; 虚拟库：保存当前筛选（标记的两条）并应用
          (eikonal.ebib.ui::ebib-save-virtual-library "batch-view" "tag:batch-tag"
                                                      :sort '("year"))
          (check "virtual library saved"
                 (member "batch-view" (eikonal.ebib.ui::ebib-virtual-libraries)
                         :test #'string=))
          (eikonal.ebib.ui::ebib-apply-virtual-library "batch-view" buffer)
          (check "virtual library applies filter"
                 (string= "tag:batch-tag"
                          (eikonal.editor.api:buffer-local-value buffer :ebib-filter)))
          (check "virtual library applies sort"
                 (eq :year (eikonal.editor.api:buffer-local-value buffer :ebib-sort)))
          (check "virtual library list has the two marked entries"
                 (and (search (ebib.native:entry-key first-entry)
                              (eikonal.editor.api:buffer-text buffer))
                      (search (ebib.native:entry-key second-entry)
                              (eikonal.editor.api:buffer-text buffer))))
          ;; 列配置
          (check "columns: key + title"
                 (progn (eikonal.ebib.ui::ebib-set-columns '(:key :title) buffer)
                        (let ((text (eikonal.editor.api:buffer-text buffer)))
                          (and (search "Key" text)
                               (search "Title" text)
                               (not (search "Type" text))))))
          (check "columns persist in library settings"
                 (equal '("key" "title")
                        (getf (ebib.native:library-settings
                               (eikonal.ebib.ui::ebib-current-library))
                              :columns)))
          (check "clear marks"
                 (progn (eikonal.ebib.ui::ebib-clear-marks buffer)
                        (zerop (hash-table-count
                                (eikonal.editor.api:buffer-local-value
                                 buffer :ebib-marks)))))
          (setf (eikonal.editor.api:buffer-local-value buffer :ebib-filter) nil)
          (setf (eikonal.editor.api:buffer-local-value buffer :ebib-columns) nil)
          (eikonal.ebib.ui:refresh-ebib-buffer buffer))))))

;;; ---------------------------------------------------------------------------
;;; CB1：真实 frame 里的引用对象（插入 → 保存 → 重开 → 打开条目）
;;; ---------------------------------------------------------------------------

(defun write-test-page (path &optional (body "Hello "))
  (with-open-file (out path :direction :output :if-exists :supersede
                            :if-does-not-exist :create)
    ;; RF1.5：PF1 四段格式，不再是 `;;;` 头。
    (format out "(preamble :version 1 :requires ())~%(document ~s)~%" body))
  path)

(defun frame-page-session (path)
  "Open PATH in the running frame; return its session once it is current."
  (eikonal.editor.api:open-path (namestring path))
  (wait-until (lambda ()
                (let ((session (ignore-errors
                                 (eikonal.editor.api:current-document-session))))
                  (and session
                       (typep (eikonal.editor.api:session-document session)
                              'eikonal.eikon:eikon-document)
                       (let ((document (eikonal.editor.api:session-document session)))
                         (equal (namestring (eikonal.base:tree-document-path
                                             document))
                                (namestring path))))))
              :seconds 15)
  (eikonal.editor.api:current-document-session))

(let ((eikonal.clim:*application-frame* *frame*))
  (let* ((path (merge-pathnames "_test-state/citation-roundtrip.eikon" *ebib-root*))
         (session (frame-page-session (write-test-page path)))
         (document (eikonal.editor.api:session-document session))
         (state (eikonal.editor.api:session-view-state session)))
    (check "citation: page opens as eikon document" (not (null document)))
    ;; 光标放到末尾，引用应该插在正文之后。
    (setf (eikonal.editor.api:view-state-caret state)
          (eikonal.editor.api:make-document-position
           (eikonal.editor.api:document-node-count document) 0))
    (let ((object (eikonal.ebib.page:make-citation
                   :keys '("knuth1984") :pre "see")))
      (eikonal.ebib.page:insert-citation-into-session session object)
      (check "citation: object inserted at caret"
             (let* ((citations (eikonal.ebib.page:citations-in-document document)))
               (and (= (length citations) 1)
                    (equal (getf (first citations) :keys) '("knuth1984")))))
      (check "citation: document becomes modified"
             (eikonal.base:tree-document-modified-p document))
      (check "citation: display text resolves against the ebib session"
             (string= (eikonal.ebib.page:citation-display-text object)
                      "(see Knuth 1984)"))
      (eikonal.editor.api:session-undo session)
      (check "citation: undo removes the object"
             (null (eikonal.ebib.page:citations-in-document document)))
      (eikonal.editor.api:session-redo session)
      (check "citation: redo brings it back"
             (= (length (eikonal.ebib.page:citations-in-document document)) 1))
      (eikonal.eikon:eikon-document-save document path)
      (check "citation: save writes the constructor and requires"
             (with-open-file (in path)
               (let ((text (make-string (file-length in))))
                 (read-sequence text in)
                 ;; PF1：provider 在 preamble 的 :requires 里，正文可能写短名。
                 (and (search "(preamble :version 1" text)
                      (search ":requires (\"eikonal.ebib.page\")" text)
                      (or (search "(citation " text)
                          (search "(eikonal.ebib.page:citation" text))))))
      (let* ((reopened (eikonal.eikon:eikon-document-load path))
             (citations (eikonal.ebib.page:citations-in-document reopened)))
        (check "citation: reopen keeps keys/pre"
               (and (= (length citations) 1)
                    (equal (getf (first citations) :keys) '("knuth1984"))
                    (equal (eikonal.ebib.page:citation-pre
                            (getf (first citations) :object))
                           "see"))))
      ;; C-c C-o 走 OPEN-CITATION：打开 *Ebib* 并定位到条目。
      (eikonal.ebib.page:open-citation object)
      (check "citation: open shows the ebib list"
             (not (null (eikonal.ebib.ui::find-ebib-buffer))))
      (check "citation: open positions the first key's entry"
             (eq (eikonal.ebib.ui:current-ebib-entry
                  (eikonal.ebib.ui::find-ebib-buffer))
                 (ebib.native:find-entry eikonal.ebib.ui:*ebib-database*
                                         "knuth1984" :all t))))))

;;; ebib 列表按 c：目标是 tree document 时插结构化引用并回到页面。
(let ((eikonal.clim:*application-frame* *frame*))
  (let* ((path (merge-pathnames "_test-state/citation-list-insert.eikon" *ebib-root*))
         (session (frame-page-session (write-test-page path "List insert "))))
    (eikonal.ebib.ui::ebib-insert-citation)
    (let ((buffer (eikonal.ebib.ui::find-ebib-buffer)))
      (check "citation-list: insertion target is the page session"
             (eq (eikonal.editor.api:buffer-local-value
                  buffer :ebib-return-session)
                 session)))
    (eikonal.ebib.ui:refresh-ebib-buffer)
    (eikonal.ebib.ui::ebib-insert-citation-for-entry
     (eikonal.ebib.ui:current-ebib-entry (eikonal.ebib.ui::find-ebib-buffer)))
    (let ((citations (eikonal.ebib.page:citations-in-document
                      (eikonal.editor.api:session-document session))))
      (check "citation-list: c inserts a structured citation"
             (and (= (length citations) 1)
                  (equal (getf (first citations) :keys) '("knuth1984")))))
    (check "citation-list: c returns to the page"
           (eq (eikonal.editor.api:current-document-session) session))))

(format t "~&~d checks, ~d failures~%" *checks* *failures*)
(finish-output)
(sb-ext:exit :code (if (zerop *failures*) 0 1) :abort t)
