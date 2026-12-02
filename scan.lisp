;;;; eikonal.wiki — corpus scanning.
;;;;
;;;; A corpus is just a directory tree.  Scanning is deterministic (sorted paths)
;;;; and tolerant (one bad page does not abort the walk); callers get the page
;;;; list and the built index together.
(cl:in-package #:eikonal.wiki)

(defparameter *wiki-ignored-directories*
  '(".git" ".svn" "_fasl" "_eikonal-fasl" "_test-tmp" "_test-state"
    "node_modules" ".cache")
  "Directory names skipped while scanning.  Hidden directories are skipped too.")

(defun %ignored-directory-p (path)
  (let ((name (string-downcase (or (car (last (pathname-directory path))) ""))))
    (or (member name *wiki-ignored-directories* :test #'string=)
        (and (plusp (length name)) (char= (char name 0) #\.)))))

(defun %walk-page-files (directory formats)
  (let ((files '()))
    (dolist (file (uiop:directory-files directory))
      (let ((type (string-downcase (or (pathname-type file) ""))))
        (when (member type formats :test #'string=)
          (push file files))))
    (dolist (subdirectory (uiop:subdirectories directory))
      (unless (%ignored-directory-p subdirectory)
        (setf files (nconc files (%walk-page-files subdirectory formats)))))
    files))

(defun scan-corpus (root &key (formats '("eikon" "md" "markdown")) (full-text nil))
  "Scan ROOT for pages with the given extensions and build a WIKI-CORPUS.

Files are visited in sorted order so repeated scans produce the same ids.
Malformed pages are reported with a warning and skipped; navigation should not
fail because one page in a large corpus is broken."
  (let* ((*wiki-page-text-limit*
           (if full-text nil *wiki-page-text-limit*))
         (root (uiop:ensure-directory-pathname
                (truename (if (pathnamep root)
                              root
                              (uiop:parse-native-namestring root)))))
         (formats (mapcar #'string-downcase formats))
         (files (sort (%walk-page-files root formats) #'string-lessp
                      :key #'namestring))
         (pages '()))
    (dolist (path files)
      (handler-case
          (push (scan-page path :root root) pages)
        (error (condition)
          (warn "wik: skipping ~a: ~a" path condition))))
    (let ((pages (nreverse pages)))
      (make-wiki-corpus :root root
                        :pages pages
                        :index (make-index-from-pages pages)
                        :formats formats))))
