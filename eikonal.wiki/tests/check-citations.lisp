;;;; eikonal.wiki — citation validation tests.
(cl:in-package #:eikonal.wiki.tests)

(let* ((directory (temporary-directory))
       (path (write-file
              (merge-pathnames "citation.eikon" directory)
              (format nil ";;; eikonal-version: 1~%;;; eikonal-requires: ~%;;; eikonal-title: C~%(eikonal.base:document~%  (eikonal.base:make-block-page :heading (list \"p. 1\") :attributes (list :heading-level 6 :id \"p-1\"))~%  \"text\")~%")))
       (citation (list :index 1 :source "c" :anchor "p-1"
                       :path (namestring path)))
       (missing (list :index 2 :source "m" :anchor "p-1"
                      :path (namestring (merge-pathnames "nope.eikon" directory)))))
  (with-test ("citation validation resolves path and anchor")
    (let ((ok (eikonal.wiki.rag:validate-citation citation)))
      (check-equal :ok (getf ok :status))
      (check-true (search "citation.eikon" (getf ok :file)) "file reported"))
    (check-equal :missing-source
                 (getf (eikonal.wiki.rag:validate-citation missing) :status))))
