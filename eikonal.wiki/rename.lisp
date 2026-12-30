;;;; eikonal.wiki — rename/move a corpus page without breaking backlinks (N3).
;;;;
;;;; A page's identity is its preamble `:id` when present, otherwise its
;;;; path-derived slug.  Moving a file changes the path slug, so the tool:
;;;;   1. writes/keeps the old id as preamble `:id`;
;;;;   2. records the old and new path slugs as preamble `:alias` values;
;;;;   3. moves the file.
;;;; Old `[[old-id]]` / `wiki:old-id` links keep resolving through the alias,
;;;; and the stable id survives the next rename.  Only `.eikon` pages with a
;;;; preamble (or a legacy `;;;` header, which is converted to a preamble) are
;;;; rewritten; Markdown evidence pages are left alone (the converter regenerates
;;;; them).
(cl:in-package #:eikonal.wiki)

(defun %path-relative-string (root path)
  "PATH relative to ROOT as a `/` string; works for a not-yet-existing PATH."
  (let ((root (uiop:ensure-directory-pathname root))
        (path (pathname path)))
    (substitute #\/ #\\
                (uiop:native-namestring (uiop:enough-pathname path root)))))

(defun %split-requires (value)
  (when (and value (plusp (length value)))
    (remove-if (lambda (item) (zerop (length item)))
               (uiop:split-string value :separator '(#\Space #\Tab)))))

(defun %read-only-field-p (value)
  (and (stringp value)
       (member (string-downcase value) '("t" "true" "yes" "1") :test #'string=)
       t))

(defun %preamble-parts (text)
  "Return (values FIELDS REQUIRES READ-ONLY-P BODY) for TEXT's leading preamble.

FIELDS is a plist suitable for EIKONAL.PAGE:WRITE-PAGE-PREAMBLE; a legacy
`;;;` header is converted to the same representation.
"
  (cond
    ((%legacy-header-p text)
     (multiple-value-bind (fields body) (%read-legacy-header text)
       (let ((requires (%split-requires (%field-value fields "requires")))
             (read-only-p (%read-only-field-p (%field-value fields "read-only")))
             (plist '()))
         (dolist (entry fields)
           (let ((key (car entry))
                 (value (cdr entry)))
             (unless (member key '("version" "requires" "read-only") :test #'string=)
               (setf plist
                     (append plist
                             (list (intern (string-upcase key) :keyword)
                                   (if (string= key "style")
                                       (intern (string-upcase value) :keyword)
                                       value)))))))
         (values plist requires read-only-p body))))
    ((%leading-preamble-p text)
     (multiple-value-bind (form end) (%read-preamble-form text)
       (unless form
         (error 'wiki-error :message "rename: invalid page preamble"))
       (let ((preamble (rest form))
             (fields '()))
         (loop for (key value) on preamble by #'cddr
               unless (member key '(:version :requires :read-only) :test #'eq)
                 do (setf fields (append fields (list key value))))
         (values fields
                 (getf preamble :requires '())
                 (getf preamble :read-only nil)
                 (%body-after-form text end)))))
    (t (values nil nil nil nil))))

(defun %alias-values (fields)
  (let ((aliases '()))
    (dolist (key '(:alias :aliases))
      (let ((value (getf fields key)))
        (dolist (alias (%split-aliases (%field-value-string value)))
          (pushnew alias aliases :test #'string-equal))))
    (nreverse aliases)))

(defun %remove-fields (fields keys)
  (let ((kept '()))
    (loop for (key value) on fields by #'cddr
          unless (member key keys :test #'eq)
            do (setf kept (append kept (list key value))))
    kept))

(defun wiki-rename-page (old-path new-path &key root)
  "Move OLD-PATH to NEW-PATH in ROOT, keeping page identity and old links.

ROOT defaults to OLD-PATH's directory-tree root (the corpus root).  Returns a
plist `(:old-path :new-path :old-id :id :old-path-id :new-path-id :aliases)`.
Signals a `WIKI-ERROR` when OLD-PATH is missing, NEW-PATH exists, or the source
is not a preamble-carrying `.eikon` page.  Callers should rescan/reindex after a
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
      (unless (or (%legacy-header-p text) (%leading-preamble-p text))
        (error 'wiki-error
               :message (format nil "rename: ~a has no page preamble" old-path)))
      (multiple-value-bind (fields requires read-only-p body)
          (%preamble-parts text)
        (let* ((aliases (%alias-values fields))
               (kept (%remove-fields fields '(:id :alias :aliases)))
               (temporary (merge-pathnames
                           (format nil ".~a.tmp" (file-namestring new-path))
                           (uiop:pathname-directory-pathname new-path))))
          (dolist (alias (list old-path-id new-path-id))
            (when (and alias (plusp (length alias)))
              (pushnew alias aliases :test #'string-equal)))
          (setf aliases (remove old-id aliases :test #'string-equal))
          (setf kept (append kept (list :id old-id)))
          (when aliases
            (setf kept
                  (append kept
                          (list :alias (format nil "~{~a~^, ~}" aliases)))))
          (ensure-directories-exist new-path)
          (with-open-file (out temporary :direction :output
                                         :if-exists :supersede
                                         :if-does-not-exist :create
                                         :external-format :utf-8)
            (let ((*print-case* :downcase))
              (eikonal.page:write-page-preamble
               out
               :requires requires
               :fields kept
               :read-only-p read-only-p))
            (write-string body out))
          (uiop:rename-file-overwriting-target temporary new-path)
          (delete-file old-path)
          (list :old-path old-path
                :new-path new-path
                :old-id old-id
                :id old-id
                :old-path-id old-path-id
                :new-path-id new-path-id
                :aliases aliases))))))
