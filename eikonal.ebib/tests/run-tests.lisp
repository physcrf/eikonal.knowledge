;;;; Standalone entry point for the eikonal.ebib test suite.
;;;;
;;;; Compilation output is redirected into this checkout's _fasl/ so the tests
;;;; work in the same sandbox as the rest of the workspace.
(cl:in-package #:cl-user)

(require :asdf)
(let* ((root (merge-pathnames "../" (or *load-truename*
                                        *default-pathname-defaults*)))
       (fasl (merge-pathnames "_fasl/" root)))
  (ensure-directories-exist fasl)
  (setf asdf:*user-cache* (merge-pathnames "user-cache/" fasl))
  (asdf:initialize-output-translations
   `(:output-translations
     (,(merge-pathnames "**/*.*" root) ,(merge-pathnames "**/*.*" fasl))
     :inherit-configuration))
  (asdf:load-asd (merge-pathnames "eikonal.ebib.asd" root))
  (asdf:load-asd (merge-pathnames "eikonal.ebib.bib.asd" root))
  (asdf:load-system "eikonal.ebib")
  (asdf:load-system "eikonal.ebib/tests"))
(unless (ebib.tests:run-tests)
  (uiop:quit 1))
