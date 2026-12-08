;;;; check-recovery.lisp — NL1.7 hardening: .bak/.tmp recovery, write errors,
;;;; external modification.
(cl:defpackage #:ebib.recovery-tests
  (:use #:common-lisp)
  (:export #:run-recovery-tests))

(cl:in-package #:ebib.recovery-tests)

(defvar *checks* 0)
(defvar *failures* 0)

(defun check-true (value control &rest arguments)
  (incf *checks*)
  (unless value
    (incf *failures*)
    (format t "~&FAIL [recovery] ")
    (apply #'format t control arguments)
    (terpri))
  value)

(defun check-equal (expected actual control &rest arguments)
  (check-true (equal expected actual) control arguments))

(defun tmp-directory ()
  (let ((dir (merge-pathnames "tests/_test-tmp/recovery/"
                              (asdf:system-source-directory "eikonal.ebib"))))
    (ensure-directories-exist dir)
    dir))

(defun fresh-path (name)
  (merge-pathnames name (tmp-directory)))

(defun add-simple-entry (library key)
  (ebib.native:add-entry library :key key :type "article"
                         :fields (list (cons "title" key)
                                       (cons "year" "2026"))))

(defun test-bak-recovery ()
  (let ((path (fresh-path "recover.ebib")))
    (ignore-errors (delete-file path))
    (ignore-errors (delete-file (merge-pathnames "recover.ebib.bak" path)))
    (let ((library (ebib.native:create-library path :name "Recover")))
      (add-simple-entry library "first")
      (ebib.native:save-library library)
      (add-simple-entry library "second")
      (ebib.native:save-library library))
    (let ((bak (merge-pathnames "recover.ebib.bak" path)))
      (check-true (probe-file bak) "second save leaves a .bak")
      ;; 主文件损坏：显式恢复优先用 .bak
      (with-open-file (out path :direction :output :if-exists :supersede
                                :if-does-not-exist :create)
        (write-string "not a library" out))
      (multiple-value-bind (recovered source)
          (ebib.native:recover-library path)
        (check-equal :bak source "recover chooses .bak")
        (check-equal path (ebib.native:library-path recovered)
                     "recovered library points at the original path")
        (check-equal 1 (length (ebib.native:library-entries recovered))
                     "recovered library has the backup snapshot")
        (check-equal "first"
                     (ebib.native:entry-key
                      (first (ebib.native:library-entries recovered)))
                     "backup content is the earlier revision")
        (ebib.native:save-library recovered)
        (check-equal 1 (length (ebib.native:library-entries
                                (ebib.native:load-library path)))
                     "saving the recovered library repairs the main file")))))

(defun test-stale-tmp ()
  (let* ((path (fresh-path "stale.ebib"))
         (tmp (merge-pathnames ".stale.ebib.tmp"
                               (uiop:pathname-directory-pathname path))))
    (ignore-errors (delete-file path))
    (ignore-errors (delete-file tmp))
    (let ((library (ebib.native:create-library path :name "Stale")))
      (add-simple-entry library "only")
      (ebib.native:save-library library))
    ;; 模拟崩溃留下的 .tmp（完整内容）
    (uiop:copy-file path tmp)
    (check-equal 1 (length (ebib.native:library-entries
                            (ebib.native:load-library path)))
                 "a stale .tmp does not disturb the main file")
    (multiple-value-bind (recovered source)
        (ebib.native:recover-library path :from :tmp)
      (check-equal :tmp source "explicit :from :tmp")
      (check-equal "only"
                   (ebib.native:entry-key
                    (first (ebib.native:library-entries recovered)))
                   "tmp recovery content"))))

(defun test-external-modification ()
  (let ((path (fresh-path "external.ebib")))
    (ignore-errors (delete-file path))
    (ignore-errors (delete-file (merge-pathnames "external.ebib.bak" path)))
    (let ((library (ebib.native:create-library path :name "External")))
      (add-simple-entry library "base")
      (ebib.native:save-library library))
    (let ((first (ebib.native:load-library path))
          (second (ebib.native:load-library path)))
      (add-simple-entry second "other")
      (ebib.native:save-library second)
      (add-simple-entry first "mine")
      (check-true (handler-case
                      (progn (ebib.native:save-library first) nil)
                    (ebib.native:native-external-modification-error () t))
                  "saving over an externally changed file signals")
      (check-true (progn (ebib.native:save-library first :force t) t)
                  ":force t overwrites the external change")
      (check-true (member "mine"
                          (loop for entry in (ebib.native:library-entries
                                              (ebib.native:load-library path))
                                collect (ebib.native:entry-key entry))
                          :test #'string=)
                  "forced save is on disk"))))

(defun root-user-p ()
  (string= "0" (string-trim '(#\Space #\Newline)
                            (with-output-to-string (out)
                              (uiop:run-program '("id" "-u") :output out)))))

(defun test-read-only-directory ()
  (if (root-user-p)
      (format t "~&[recovery] skip read-only-directory as root~%")
      (let* ((dir (merge-pathnames "read-only/" (tmp-directory)))
             (path (merge-pathnames "locked.ebib" dir)))
        (ensure-directories-exist path)
        (ignore-errors (delete-file path))
        (let ((library (ebib.native:make-library :name "Locked")))
          (add-simple-entry library "locked")
          (uiop:run-program (list "chmod" "0555" (namestring dir)))
          (unwind-protect
               (check-true (handler-case
                               (progn (ebib.native:save-library library :path path) nil)
                             (error () t))
                           "writing into a read-only directory signals")
            (uiop:run-program (list "chmod" "0755" (namestring dir))))))))

(defun test-missing-file ()
  (check-true (handler-case
                  (progn (ebib.native:load-library (fresh-path "nope.ebib")) nil)
                (error () t))
              "loading a missing file signals"))

(defun run-recovery-tests ()
  (let ((*checks* 0) (*failures* 0))
    (format t "~&eikonal.ebib recovery tests~%")
    (test-bak-recovery)
    (test-stale-tmp)
    (test-external-modification)
    (test-read-only-directory)
    (test-missing-file)
    (format t "~&~d checks, ~d failure~:p~%" *checks* *failures*)
    (zerop *failures*)))
