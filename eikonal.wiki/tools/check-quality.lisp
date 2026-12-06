;;;; eikonal.wiki — run deterministic quality checks over the OCR corpus.
(cl:in-package #:cl-user)

(require :asdf)

(defun wiki-call (name &rest arguments)
  (apply (symbol-function (find-symbol name "EIKONAL.WIKI")) arguments))

(defun ingest-call (name &rest arguments)
  (apply (symbol-function (find-symbol name "EIKONAL.INGEST")) arguments))

(defun expand-home (path)
  (if (and (>= (length path) 2) (string= "~/" path :end2 2))
      (namestring (merge-pathnames (subseq path 2) (user-homedir-pathname)))
      path))

(defun env-path (name default)
  (let ((value (funcall (intern "GETENV" "UIOP") name)))
    (if (and value (plusp (length (string-trim '(#\Space #\Tab) value))))
        (string-trim '(#\Space #\Tab) value)
        default)))

(let* ((root (uiop:pathname-directory-pathname
              (merge-pathnames "../"
                               (or *load-truename* *default-pathname-defaults*))))
       (fasl (merge-pathnames "_fasl/" root)))
  (ensure-directories-exist fasl)
  (asdf:initialize-output-translations
   `(:output-translations (t (,(merge-pathnames "**/*.*" fasl)))
     :ignore-inherited-configuration))
  (load (merge-pathnames "../../eikonal/dev/bootstrap.lisp" root))
  (asdf:load-asd (merge-pathnames "eikonal.wiki.asd" root))
  (asdf:load-system "eikonal.wiki")
  (asdf:load-asd (merge-pathnames "../ingest/eikonal.ingest.asd" root))
  (asdf:load-system "eikonal.ingest")
  (let* ((math-path (expand-home
                     (env-path "EIKONAL_OCR_MATH_README"
                               "~/Nutstore/Math/OCR/README.md")))
         (physics-path (expand-home
                        (env-path "EIKONAL_OCR_PHYSICS_README"
                                  "~/Nutstore/Physics/OCR/README.md")))
         (reports '()))
    (dolist (path (list math-path physics-path))
      (when (probe-file path)
        (let* ((index (ingest-call "PARSE-CATALOG-README" path))
               (library-reports (wiki-call "CHECK-CATALOG-INDEX" index)))
          (format t "~&~a: ~d reports~%" path (length library-reports))
          (setf reports (nconc reports library-reports)))))
    (let ((output (merge-pathnames "documentation/catalog-quality.sexp" root)))
      (wiki-call "WRITE-QUALITY-REPORT" reports output)
      (format t "~&wrote ~a~%" output))
    (let ((summary (wiki-call "QUALITY-SUMMARY" reports)))
      (format t "~&trust summary:~%")
      (loop for key being the hash-keys of summary
            using (hash-value value)
            do (format t "  ~a: ~d~%" key value)))))
