;;;; eikonal.wiki — rename/move a corpus page without breaking backlinks (N3).
;;;;
;;;; A page's identity is its `eikonal-id` header when present, otherwise its
;;;; path-derived slug.  Moving a file changes the path slug, so the tool:
;;;;   1. writes/keeps the old id as `eikonal-id`;
;;;;   2. records the old and new path slugs as `eikonal-alias` values;
;;;;   3. moves the file.
;;;; Old `[[old-id]]` / `wiki:old-id` links keep resolving through the alias,
;;;; and the stable id survives the next rename.  Only `.eikon` pages with a
;;;; `;;;` header are rewritten; Markdown evidence pages are left alone (the
;;;; converter regenerates them).
(cl:in-package #:eikonal.wiki)

(defun %path-relative-string (root path)
  "PATH relative to ROOT as a `/` string; works for a not-yet-existing PATH."
  (let ((root (uiop:ensure-directory-pathname root))
        (path (pathname path)))
    (substitute #\/ #\\
                (uiop:native-namestring (uiop:enough-pathname path root)))))

(defun %header-and-body-lines (text)
  "Split TEXT into (values HEADER-LINES BODY-LINES) at the first non-`;;;` line."
  (let ((lines (uiop:split-string text :separator '(#\Newline)))
        (header '()))
    (loop for line in lines
          while (%header-line-p line)
          do (push line header))
    (values (nreverse header) (nthcdr (length header) lines))))

(defun %header-fields (header)
  (let ((fields '()))
    (dolist (line header)
      (multiple-value-bind (key value) (%parse-header-line line)
        (when key (push (cons key value) fields))))
    (nreverse fields)))

(defun %alias-values (fields)
  (let ((aliases '()))
    (dolist (field '("eikonal-alias" "eikonal-aliases" "aliases"))
      (dolist (alias (%split-aliases (%field-value fields field)))
        (pushnew alias aliases :test #'string-equal)))
    (nreverse aliases)))

(defun %rewrite-header (header page-id extra-aliases)
  "Rebuild HEADER with one `eikonal-id` and one combined `eikonal-alias` line."
  (let* ((fields (%header-fields header))
         (aliases (%alias-values fields))
         (kept (remove-if (lambda (line)
                            (multiple-value-bind (key value)
                                (%parse-header-line line)
                              (declare (ignore value))
                              (member key '("eikonal-id" "eikonal-alias"
                                            "eikonal-aliases" "aliases")
                                      :test #'string=)))
                          header)))
    (dolist (alias extra-aliases)
      (when (and alias (plusp (length alias)))
        (pushnew alias aliases :test #'string-equal)))
    (setf aliases (remove page-id aliases :test #'string-equal))
    (append kept
            (list (format nil ";;; eikonal-id: ~a" page-id))
            (when aliases
              (list (format nil ";;; eikonal-alias: ~{~a~^, ~}" aliases))))))

(defun wiki-rename-page (old-path new-path &key root)
  "Move OLD-PATH to NEW-PATH in ROOT, keeping page identity and old links.

ROOT defaults to OLD-PATH's directory-tree root (the corpus root).  Returns a
plist `(:old-path :new-path :old-id :id :old-path-id :new-path-id :aliases)`.
Signals a `WIKI-ERROR` when OLD-PATH is missing, NEW-PATH exists, or the source
is not a header-carrying `.eikon` page.  Callers should rescan/reindex after a
rename (`M-x wiki-reindex` in the editor).
"
  (let* ((old-path (pathname old-path))
         (new-path (pathname new-path))
         (root (or root (uiop:pathname-directory-pathname old-path))))
    (unless (probe-file old-path)
      (error 'wiki-error :message (format nil "rename: source does not exist: ~a"
                                          old-path)))
    (when (probe-file new-path)
      (error 'wiki-error :message (format nil "rename: destination exists: ~a"
                                          new-path)))
    (unless (string-equal (or (pathname-type old-path) "")
                          (or (pathname-type new-path) ""))
      (error 'wiki-error
             :message "rename: old and new paths must keep the same page type"))
    (unless (string-equal (or (pathname-type old-path) "") "eikon")
      (error 'wiki-error
             :message "rename: only .eikon pages carry a rewritable header"))
    (let* ((old-relative (%path-relative-string root old-path))
           (new-relative (%path-relative-string root new-path))
           (old-path-id (wiki-path-id old-relative))
           (new-path-id (wiki-path-id new-relative))
           (page (parse-eikon-page old-path :root root))
           (old-id (wiki-page-id page))
           (text (uiop:read-file-string old-path :external-format :utf-8)))
      (multiple-value-bind (header body-lines) (%header-and-body-lines text)
        (unless header
          (error 'wiki-error
                 :message (format nil "rename: ~a has no ;;; page header" old-path)))
        (let* ((new-header (%rewrite-header header old-id
                                            (list old-path-id new-path-id)))
               (temporary (merge-pathnames
                           (format nil ".~a.tmp" (file-namestring new-path))
                           (uiop:pathname-directory-pathname new-path)))
               (body (format nil "~{~a~^~%~}" body-lines)))
          (ensure-directories-exist new-path)
          (with-open-file (out temporary :direction :output
                                         :if-exists :supersede
                                         :if-does-not-exist :create
                                         :external-format :utf-8)
            (dolist (line new-header)
              (write-line line out))
            (write-string body out))
          (uiop:rename-file-overwriting-target temporary new-path)
          (delete-file old-path)
          (list :old-path old-path
                :new-path new-path
                :old-id old-id
                :id old-id
                :old-path-id old-path-id
                :new-path-id new-path-id
                :aliases (%alias-values (%header-fields new-header))))))))
