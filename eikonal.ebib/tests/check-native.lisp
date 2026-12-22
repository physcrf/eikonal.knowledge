;;;; check-native.lisp — NL1.1 native codec/model/save tests (headless).
(cl:defpackage #:ebib.native.tests
  (:use #:common-lisp)
  (:export #:run-native-tests))

(cl:in-package #:ebib.native.tests)

(defvar *checks* 0)
(defvar *failures* 0)

(defun check-true (value control &rest arguments)
  (incf *checks*)
  (unless value
    (incf *failures*)
    (format t "~&FAIL [native] ")
    (apply #'format t control arguments)
    (terpri))
  value)

(defun check-equal (expected actual control &rest arguments)
  (check-true (equal expected actual) control arguments))

(defun native-fixture (name)
  (merge-pathnames (format nil "tests/fixtures/native/~a" name)
                   (asdf:system-source-directory "eikonal.ebib")))

(defun tmp-directory ()
  (let ((dir (merge-pathnames "tests/_test-tmp/native/"
                              (asdf:system-source-directory "eikonal.ebib"))))
    (ensure-directories-exist dir)
    dir))

(defun read-file-bytes (path)
  (with-open-file (in path :element-type '(unsigned-byte 8))
    (let ((bytes (make-array (file-length in) :element-type '(unsigned-byte 8))))
      (read-sequence bytes in)
      bytes)))

(defun text-of (path)
  (uiop:read-file-string path))

(defmacro signals (condition &body body)
  `(handler-case (progn ,@body nil)
     (,condition () t)
     (error (c) (format nil "wrong condition: ~a" c))))

(defun test-normal ()
  (let ((library (ebib.native:load-library (native-fixture "normal.ebib"))))
    (check-equal 2 (length (ebib.native:library-entries library))
                 "normal has two entries")
    (check-equal "Test Library" (ebib.native:library-name library)
                 "library name")
    (let ((knuth (ebib.native:find-entry library "knuth1984")))
      (check-true knuth "find-entry by key")
      (check-equal "Literate Programming"
                   (ebib.native:entry-title knuth) "entry title")
      (check-equal "Knuth, Donald E." (ebib.native:entry-author knuth)
                   "entry author")
      (check-equal "1984" (ebib.native:entry-year knuth) "entry year")
      (check-equal 5 (ebib.native:entry-rating knuth) "entry rating")
      (check-equal '("programming" "classic") (ebib.native:entry-tags knuth)
                   "entry tags")
      (check-equal "files/knuth1984.pdf"
                   (ebib.native:attachment-path
                    (first (ebib.native:entry-attachments knuth)))
                   "attachment path")
      (check-equal 1 (length (ebib.native:entry-attachments knuth))
                   "attachment count")
      (check-equal '("knuth84") (ebib.native:entry-aliases knuth)
                   "aliases")
      (check-true (eq knuth (ebib.native:find-entry library "knuth84"))
                  "find-entry by alias")
      (check-equal "keep-me"
                   (cdr (assoc "x-custom" (ebib.native:entry-extra knuth)
                               :test #'string=))
                   "entry extra preserved"))
    (check-equal '("x-library")
                 (mapcar #'car (ebib.native:library-extra library))
                 "library extra preserved")
    (check-equal 2 (length (ebib.native:library-collections library))
                 "collection tree size")
    (check-equal 1 (length (ebib.native:library-saved-searches library))
                 "saved search")))

(defun test-empty ()
  (let ((library (ebib.native:load-library (native-fixture "empty.ebib"))))
    (check-equal 0 (length (ebib.native:library-entries library))
                 "empty has no entries")
    (check-equal 0 (ebib.native:library-revision library)
                 "empty revision 0")))

(defun test-unicode ()
  (let* ((library (ebib.native:load-library (native-fixture "unicode.ebib")))
         (entry (first (ebib.native:library-entries library))))
    (check-true (search "中文标题" (ebib.native:entry-title entry))
                "unicode title roundtrip")
    (check-true (search "第二行" (ebib.native:entry-notes entry))
                "multiline notes roundtrip")))

(defun test-roundtrip ()
  (let* ((source (native-fixture "normal.ebib"))
         (library (ebib.native:load-library source))
         (dir (tmp-directory))
         (first-path (merge-pathnames "roundtrip-1.ebib" dir))
         (second-path (merge-pathnames "roundtrip-2.ebib" dir)))
    (ebib.native::%atomic-write first-path (ebib.native:library-plist library))
    (ebib.native::%atomic-write second-path (ebib.native:library-plist library))
    (check-true (equalp (read-file-bytes first-path)
                        (read-file-bytes second-path))
                "writer is byte-stable for the same model")
    (let ((reloaded (ebib.native:load-library first-path)))
      (check-equal 2 (length (ebib.native:library-entries reloaded))
                   "roundtrip entry count")
      (check-equal "knuth1984"
                   (ebib.native:entry-key
                    (ebib.native:find-entry reloaded "knuth1984"))
                   "roundtrip key")
      (check-equal "keep-me"
                   (cdr (assoc "x-custom"
                               (ebib.native:entry-extra
                                (ebib.native:find-entry reloaded "knuth1984"))
                               :test #'string=))
                   "roundtrip entry extra")
      (check-equal '("x-library")
                   (mapcar #'car (ebib.native:library-extra reloaded))
                   "roundtrip library extra"))))

(defun test-corrupt ()
  (flet ((fixture (name) (native-fixture (format nil "corrupt/~a" name))))
    (check-true (signals ebib.native:native-format-error
                   (ebib.native:load-library (fixture "truncated.ebib")))
                "truncated signals native-format-error")
    (check-true (signals ebib.native:native-format-error
                   (ebib.native:load-library (fixture "multi-form.ebib")))
                "multi-form signals native-format-error")
    (check-true (signals ebib.native:native-format-error
                   (ebib.native:load-library (fixture "bad-head.ebib")))
                "bad head signals native-format-error")
    (check-true (signals ebib.native:native-unknown-format-error
                   (ebib.native:load-library (fixture "unknown-format.ebib")))
                "unknown format signals native-unknown-format-error")
    (check-true (signals ebib.native:native-format-error
                   (ebib.native:load-library (fixture "read-eval.ebib")))
                "read-eval is refused")
    (check-true (signals ebib.native:native-duplicate-id-error
                   (ebib.native:load-library (fixture "duplicate-id.ebib")))
                "duplicate id signals")
    (check-true (signals ebib.native:native-duplicate-key-error
                   (ebib.native:load-library (fixture "duplicate-key.ebib")))
                "duplicate key signals")))

(defun test-save ()
  (let* ((dir (tmp-directory))
         (path (merge-pathnames "saved.ebib" dir))
         (backup (merge-pathnames "saved.ebib.bak" dir)))
    (ignore-errors (delete-file path))
    (ignore-errors (delete-file backup))
    (let ((library (ebib.native:create-library path :name "Saved")))
      (ebib.native:add-entry library :key "a2026" :type "misc"
                             :fields '(("title" . "A")))
      (ebib.native:save-library library)
      (check-true (probe-file path) "save writes the file")
      (check-equal 1 (ebib.native:library-revision library)
                   "save bumps revision")
      (check-true (not (probe-file backup)) "first save has no .bak")
      (ebib.native:save-library library)
      (check-equal 2 (ebib.native:library-revision library)
                   "second save bumps revision")
      (check-true (probe-file backup) "second save keeps .bak")
      (let ((reloaded (ebib.native:load-library path)))
        (check-equal 1 (length (ebib.native:library-entries reloaded))
                     "reload sees the entry")
        (check-equal "A" (ebib.native:entry-title
                          (ebib.native:find-entry reloaded "a2026"))
                     "reload field value")))
    ;; 外部修改检测
    (let* ((mine (ebib.native:load-library path))
           (other (ebib.native:load-library path)))
      (ebib.native:save-library other)
      (check-true
       (signals ebib.native:native-external-modification-error
         (ebib.native:save-library mine))
       "save refuses after external modification")
      (check-true (progn (ebib.native:save-library mine :force t) t)
                  "force overrides external modification"))
    ;; 只读库
    (let ((library (ebib.native:load-library path)))
      (setf (ebib.native:library-read-only-p library) t)
      (check-true (signals ebib.native:native-read-only-error
                     (ebib.native:save-library library))
                  "read-only library refuses save")
      (let ((copy (merge-pathnames "saved-copy.ebib" dir)))
        (ignore-errors (delete-file copy))
        (ebib.native:save-library library :path copy)
        (check-true (probe-file copy) "read-only library can save-as")))))

(defun test-validation ()
  (let ((library (ebib.native:create-library
                  (merge-pathnames "invalid.ebib" (tmp-directory)))))
    (ebib.native:add-entry library :key "dup" :type "misc")
    (ebib.native:add-entry library :key "other" :type "misc")
    (let ((entry (ebib.native:find-entry library "other")))
      (setf (ebib.native:entry-key entry) "dup"))
    (check-true (signals ebib.native:native-validation-error
                   (ebib.native:save-library library))
                "duplicate key refused at save")))

(defun run-native-tests ()
  (let ((*checks* 0) (*failures* 0))
    (format t "~&eikonal.ebib native tests~%")
    (test-normal)
    (test-empty)
    (test-unicode)
    (test-roundtrip)
    (test-corrupt)
    (test-save)
    (test-validation)
    (format t "~&~d checks, ~d failure~:p~%" *checks* *failures*)
    (zerop *failures*)))
