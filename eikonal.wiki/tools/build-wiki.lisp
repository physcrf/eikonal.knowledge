;;;; eikonal.wiki — build the navigation corpus (and optionally convert sources).
;;;;
;;;; P0: parse the two OCR READMEs and generate index/topic/author/book pages.
;;;; P1: with EIKONAL_WIKI_CONVERT_SOURCES=1, also convert every Markdown book
;;;; into `sources/` as `.eikon`.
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

(defun env-flag (name &optional default)
  (let ((value (funcall (intern "GETENV" "UIOP") name)))
    (if value
        (member (string-downcase value) '("1" "true" "yes") :test #'string=)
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
         (output (merge-pathnames (env-path "EIKONAL_WIKI_CORPUS"
                                            "corpus/")
                                  root))
         (indexes '()))
    (dolist (path (list math-path physics-path))
      (when (probe-file path)
        (push (ingest-call "PARSE-CATALOG-README" path) indexes)))
    (setf indexes (nreverse indexes))
    (when (null indexes)
      (error "no OCR README found"))
    (ensure-directories-exist output)
    (let* ((dedupe (find "MATH" indexes
                         :key (lambda (index)
                                (symbol-name (wiki-call "CATALOG-INDEX-FORMAT" index)))
                         :test #'string=))
           (dedupe-map (and dedupe (wiki-call "DEDUPE-INDEX" dedupe)))
           (paths (wiki-call "GENERATE-NAVIGATION" indexes output
                             :dedupe-map dedupe-map)))
      (format t "~&navigation: ~d pages under ~a~%" (length paths) output))
    (when (env-flag "EIKONAL_WIKI_CONVERT_SOURCES" nil)
      (let ((limit (let ((value (funcall (intern "GETENV" "UIOP")
                                         "EIKONAL_WIKI_CONVERT_LIMIT")))
                     (and value (plusp (length value))
                          (parse-integer value :junk-allowed t)))))
        (dolist (index indexes)
          (let* ((library (string-downcase
                           (symbol-name (wiki-call "CATALOG-INDEX-FORMAT" index))))
                 (sources (merge-pathnames
                           (format nil "sources/~a/" library) output))
                 (results (ingest-call "CONVERT-CATALOG-INDEX" index sources
                                     :limit limit)))
            (format t "~&sources ~a: ~d books~%"
                    library (length results))))))))
