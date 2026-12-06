;;;; eikonal.wiki — build the OCR catalog snapshot.
;;;;
;;;; The OCR trees live outside this checkout.  Their locations can be overridden
;;;; with EIKONAL_OCR_MATH_README / EIKONAL_OCR_PHYSICS_README; missing trees are
;;;; skipped so the tool also works on a machine that only has one library.
(cl:in-package #:cl-user)

(require :asdf)

(defun expand-home (path)
  (if (and (>= (length path) 2) (string= "~/" path :end2 2))
      (namestring (merge-pathnames (subseq path 2) (user-homedir-pathname)))
      path))

(defun wiki-call (name &rest arguments)
  (apply (symbol-function (find-symbol name "EIKONAL.WIKI")) arguments))

(defun ingest-call (name &rest arguments)
  (apply (symbol-function (find-symbol name "EIKONAL.INGEST")) arguments))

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
         (indexes '()))
    (dolist (path (list math-path physics-path))
      (if (probe-file path)
          (let ((index (ingest-call "PARSE-CATALOG-README" path)))
            (push index indexes)
            (format t "~&~a: ~d books, ~d authors, ~d topics, ~d groups~%"
                    path
                    (length (wiki-call "CATALOG-INDEX-BOOKS" index))
                    (length (wiki-call "CATALOG-INDEX-AUTHORS" index))
                    (length (wiki-call "CATALOG-INDEX-TOPICS" index))
                    (length (wiki-call "CATALOG-INDEX-GROUPS" index))))
          (format t "~&~a: not found, skipped~%" path)))
    (when indexes
      (let ((output (merge-pathnames "documentation/catalog-index.sexp" root)))
        (ingest-call "CATALOG-LIBRARY-WRITE" (nreverse indexes) output)
        (format t "~&wrote ~a~%" output)))))
