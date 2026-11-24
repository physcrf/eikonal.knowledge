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

(setf ebib:*default-database*
      (ebib:load-database
       (list (merge-pathnames "tests/fixtures/simple.bib" *ebib-root*))))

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
               (ebib:find-entry ebib:*default-database* "knuth1984")))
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
                      (ebib:entry-field
                       (ebib:find-entry ebib:*default-database* "knuth1984")
                       "title"))))))
(format t "~&~d checks, ~d failures~%" *checks* *failures*)
(finish-output)
(sb-ext:exit :code (if (zerop *failures*) 0 1) :abort t)
