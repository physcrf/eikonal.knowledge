;;;; import.lisp — .bib → native library（NL1.3）。
(cl:in-package #:ebib.bib)

(defun %split-tags (value)
  (when value
    (remove "" (mapcar (lambda (tag)
                         (string-trim '(#\Space #\Tab #\Newline #\Return) tag))
                       (uiop:split-string value :separator '(#\, #\;)))
            :test #'string=)))

(defun %attachment-from-file-field (item)
  "BibTeX file 字段的一项：`label:path:type`、`label:path` 或 `path`。"
  (let* ((item (string-trim '(#\Space #\Tab #\Newline) item))
         (parts (uiop:split-string item :separator '(#\:))))
    (cond
      ((null parts) nil)
      ((= (length parts) 1)
       (let ((path (first parts)))
         (and (plusp (length path))
              (list :kind (or (pathname-type path) "file") :path path :label nil))))
      ((= (length parts) 2)
       (list :kind "file" :path (second parts) :label (first parts)))
      (t
       (list :kind (third parts) :path (second parts) :label (first parts))))))

(defun %attachments-from-file (value)
  (when value
    (loop for item in (uiop:split-string value :separator '(#\;))
          for attachment = (%attachment-from-file-field item)
          when (and attachment (getf attachment :path))
            collect attachment)))

(defun %split-fields (fields)
  "分出普通字段与要映射成元数据的字段。"
  (let ((normal '())
        (crossref nil) (annote nil) (keywords nil) (file nil))
    (dolist (pair fields)
      (let ((name (car pair)))
        (cond ((string= name "crossref") (setf crossref (cdr pair)))
              ((string= name "annote") (setf annote (cdr pair)))
              ((string= name "keywords") (setf keywords (cdr pair)))
              ((string= name "file") (setf file (cdr pair)))
              (t (push pair normal)))))
    (values (nreverse normal) crossref annote keywords file)))

(defun %unique-key (library key)
  (if (null (find-entry library key))
      key
      (loop for index from 2
            for candidate = (format nil "~a-~d" key index)
            unless (find-entry library candidate)
              return candidate)))

(defun %existing-by-provenance (library source source-key)
  (find-if (lambda (entry)
             (let ((provenance (entry-provenance entry)))
               (and provenance
                    (string= (or (getf provenance :source) "") source)
                    (string= (or (getf provenance :source-key) "") source-key))))
           (library-entries library)))

(defun %report (&key added updated skipped duplicates diagnostics comments
                     library dry-run-p)
  (list :added added :updated updated :skipped skipped :duplicates duplicates
        :diagnostics diagnostics :comments-dropped comments
        :library library :dry-run dry-run-p))

(defun import-report-added (report) (getf report :added))
(defun import-report-updated (report) (getf report :updated))
(defun import-report-skipped (report) (getf report :skipped))
(defun import-report-duplicates (report) (getf report :duplicates))
(defun import-report-diagnostics (report) (getf report :diagnostics))
(defun import-report-comments-dropped (report) (getf report :comments-dropped))
(defun import-report-library (report) (getf report :library))
(defun import-report-dry-run-p (report) (getf report :dry-run))

(defun %entry-from-bibtex (library bib-entry source-name batch merge-policy
                           skip-provenance)
  "把一条 bib 条目加入 LIBRARY。

返回 (values entry action key)，ACTION 是 :add/:update/:skip；:skip 时 entry/key 为 NIL。"
  (let* ((key (bibtex-entry-key bib-entry))
         (type (bibtex-entry-type bib-entry)))
    (when (and skip-provenance
               (%existing-by-provenance library source-name key))
      (return-from %entry-from-bibtex (values nil :skip key)))
    (let ((existing (find-entry library key)))
      (multiple-value-bind (normal crossref annote keywords file)
          (%split-fields (copy-list (bibtex-entry-fields bib-entry)))
        (declare (ignore crossref))
        (let ((action (cond ((null existing) :add)
                            ((eq merge-policy :skip) :skip)
                            ((eq merge-policy :replace) :update)
                            (t :add))))
          (when (eq action :skip)
            (return-from %entry-from-bibtex (values nil :skip key)))
          (let ((new-key (if (eq action :add)
                             (%unique-key library key)
                             key)))
            (when (eq action :update)
              (delete-entry existing))
            (let ((entry (add-entry
                          library
                          :key new-key
                          :type (or type "misc")
                          :fields normal
                          :tags (%split-tags keywords)
                          :notes annote
                          :provenance (list :source source-name
                                            :source-key key
                                            :imported (ebib.native::%now-iso)
                                            :batch batch))))
              (dolist (attachment (%attachments-from-file file))
                (add-attachment entry (getf attachment :path)
                                :kind (or (getf attachment :kind) "file")
                                :label (getf attachment :label)))
              (values entry action key))))))))

(defun import-bibtex (database path &key into (merge-policy :suffix) dry-run
                                      (batch "import") skip-provenance)
  "把 PATH 导入 DATABASE（或 INTO），返回 report plist。

MERGE-POLICY：`:suffix`（默认）/`:skip`/`:replace`。
DRY-RUN 只解析并在内存库构建，不改 DATABASE/INTO。
SKIP-PROVENANCE 为真时按 `(:source :source-key)` 跳过已导入条目（迁移幂等）。"
  (check-type merge-policy (member :suffix :skip :replace))
  (let* ((path (pathname path))
         (source-name (file-namestring path))
         (document (parse-bibtex (uiop:read-file-string path
                                                        :external-format :utf-8)))
         (library (if dry-run
                      (make-library :name (pathname-name path))
                      (or into (make-library :name (pathname-name path)))))
         (added 0) (updated 0) (skipped 0) (duplicates 0)
         (diagnostics (copy-list (bibtex-document-diagnostics document)))
         (by-key (make-hash-table :test #'equal)))
    (dolist (bib-entry (bibtex-document-entries document))
      (multiple-value-bind (entry action key)
          (%entry-from-bibtex library bib-entry source-name batch
                              merge-policy skip-provenance)
        (ecase action
          (:skip (incf skipped) (incf duplicates))
          (:add (incf added))
          (:update (incf updated)))
        (when entry
          (setf (gethash key by-key) entry))))
    ;; crossref → 关系；目标不存在时保留字段 + 诊断
    (dolist (bib-entry (bibtex-document-entries document))
      (let* ((key (bibtex-entry-key bib-entry))
             (source-entry (gethash key by-key))
             (crossref (cdr (assoc "crossref" (bibtex-entry-fields bib-entry)
                                   :test #'string=))))
        (when (and source-entry crossref)
          (let ((target (gethash crossref by-key)))
            (if target
                (add-relation source-entry "crossref" (entry-id target))
                (progn
                  (set-entry-field source-entry "crossref" crossref)
                  (push (make-bibtex-diagnostic
                         :warning :missing-crossref-target
                         (format nil "条目 ~a 的 crossref 目标 ~a 不存在；保留字段"
                                 key crossref)
                         :entry-key key)
                        diagnostics)))))))
    (when (and (not dry-run) (null into))
      (ebib.native::%register-library database library))
    (%report :added added :updated updated :skipped skipped
             :duplicates duplicates :diagnostics (nreverse diagnostics)
             :comments (bibtex-document-comments document)
             :library library :dry-run-p (and dry-run t))))

(defun import-bibtex-files (database paths &key into (merge-policy :suffix) dry-run
                                           (batch "import") skip-provenance)
  "批量导入 PATHS；同一目标库合并，返回汇总 report。"
  (let ((library (unless dry-run (or into (make-library :name "Imported"))))
        (added 0) (updated 0) (skipped 0) (duplicates 0) (comments 0)
        (diagnostics '())
        (last-library nil))
    (dolist (path paths)
      (let ((report (import-bibtex database path
                                   :into library
                                   :merge-policy merge-policy
                                   :dry-run dry-run
                                   :batch batch
                                   :skip-provenance skip-provenance)))
        (incf added (import-report-added report))
        (incf updated (import-report-updated report))
        (incf skipped (import-report-skipped report))
        (incf duplicates (import-report-duplicates report))
        (incf comments (import-report-comments-dropped report))
        (setf diagnostics (append diagnostics
                                  (import-report-diagnostics report))
              last-library (import-report-library report))
        (unless dry-run (setf library last-library))))
    (unless (or dry-run into)
      (ebib.native::%register-library database library))
    (%report :added added :updated updated :skipped skipped
             :duplicates duplicates :diagnostics diagnostics :comments comments
             :library (if dry-run last-library library)
             :dry-run-p (and dry-run t))))
