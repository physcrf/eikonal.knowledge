;;;; migrate.lisp — 目录里的 .bib → 一个原生 .ebib（NL1.3）。
(cl:in-package #:ebib.bib)

(defun migrate-bib-files (source-directory target-path
                          &key (dry-run t) (merge-policy :suffix) (batch nil))
  "把 SOURCE-DIRECTORY 里的 *.bib 迁移到 TARGET-PATH。

DRY-RUN 默认 T：只在内存里构建/校验，不写目标；返回 report。
幂等：靠条目 provenance 的 `:source`/`:source-key` 跳过已导入条目；源 .bib 只读。
MERGE-POLICY 传给 IMPORT-BIBTEX（目标库里已有其它来源的同名 key 时）。"
  (let* ((source-directory (uiop:ensure-directory-pathname source-directory))
         (files (sort (directory (merge-pathnames "*.bib" source-directory))
                      #'string< :key #'namestring))
         (target (if (probe-file target-path)
                     (load-library target-path)
                     (ebib.native::%create-library target-path
                                                   :name (pathname-name target-path))))
         (added 0) (updated 0) (skipped 0) (duplicates 0) (comments 0)
         (diagnostics '())
         (reports '()))
    (dolist (file files)
      (let ((report (import-bibtex nil file
                                   :into target
                                   :merge-policy merge-policy
                                   :batch (or batch "migrate")
                                   :skip-provenance t)))
        (push report reports)
        (incf added (import-report-added report))
        (incf updated (import-report-updated report))
        (incf skipped (import-report-skipped report))
        (incf duplicates (import-report-duplicates report))
        (incf comments (import-report-comments-dropped report))
        (setf diagnostics (append diagnostics (import-report-diagnostics report)))))
    (unless dry-run
      (save-library target))
    (list :added added :updated updated :skipped skipped :duplicates duplicates
          :diagnostics diagnostics :comments-dropped comments
          :files (length files) :library target :target (namestring target-path)
          :dry-run-p (and dry-run t))))
