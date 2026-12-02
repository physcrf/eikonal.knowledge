;;;; eikonal.wiki — standalone test entry point.
;;;;
;;;; Keeps compilation output inside this checkout and avoids the user init file,
;;;; so the headless package can be tested without Quicklisp or the editor.
(cl:in-package #:cl-user)

(require :asdf)

(let* ((root (uiop:pathname-directory-pathname
              (merge-pathnames "../"
                               (or *load-truename* *default-pathname-defaults*))))
       (fasl (merge-pathnames "_fasl/" root)))
  (ensure-directories-exist fasl)
  (asdf:initialize-output-translations
   `(:output-translations
     (t (,(merge-pathnames "**/*.*" fasl)))
     :ignore-inherited-configuration))
  (asdf:load-asd (merge-pathnames "eikonal.wiki.asd" root))
  (asdf:test-system "eikonal.wiki"))
