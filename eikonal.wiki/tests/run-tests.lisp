;;;; eikonal.wiki — standalone test entry point.
;;;;
;;;; Q-D3: wiki now depends on eikonal.markdown + eikonal.math, which pull the
;;;; editor/CLIM stack.  The runner therefore goes through the shared eikonal
;;;; bootstrap (source registry + workspace) instead of being UIOP-only.
(cl:in-package #:cl-user)

(require :asdf)

(let* ((root (uiop:pathname-directory-pathname
              (merge-pathnames "../"
                               (or *load-truename* *default-pathname-defaults*))))
       (bootstrap (merge-pathnames "../../eikonal/dev/bootstrap.lisp" root)))
  (load bootstrap)
  (asdf:load-asd (merge-pathnames "eikonal.wiki.asd" root))
  (let ((rag-asd (merge-pathnames "../eikonal.rag/eikonal.rag.asd" root)))
    (when (probe-file rag-asd)
      (asdf:load-asd rag-asd)))
  (asdf:test-system "eikonal.wiki"))
