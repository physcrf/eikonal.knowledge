;;;; eikonal.wiki — related-group deduplication.
;;;;
;;;; The OCR READMEs already group alternate editions/translations/solution
;;;; manuals.  P3 picks one primary per group (largest page count, then line
;;;; count) and records the rest as aliases; the navigation and RAG layers can
;;;; then index one version instead of every duplicate.
(cl:in-package #:eikonal.wiki)

(defstruct (dedupe-group (:constructor make-dedupe-group
                                       (&key name primary aliases)))
  name primary aliases)

(defstruct (dedupe-map (:constructor make-dedupe-map
                                     (&key groups by-path)))
  groups by-path)

(defun %book-size-score (book)
  (+ (* 1000000 (or (catalog-book-pages book) 0))
     (or (catalog-book-lines book) 0)))

(defun %better-primary-p (candidate current)
  (> (%book-size-score candidate) (%book-size-score current)))

(defun dedupe-index (index)
  "Build a DEDUPE-MAP from the related-file groups in INDEX.

Books not present in a group are not touched.  A group whose paths do not
match any parsed book is ignored."
  (let* ((by-path (make-hash-table :test #'equal))
         (groups '()))
    (dolist (group (catalog-index-groups index))
      (let ((books '()))
        (dolist (path (catalog-group-paths group))
          (let ((book (find path (catalog-index-books index)
                            :key #'catalog-book-path :test #'string=)))
            (when book (push book books))))
        (when books
          (setf books (nreverse books))
          (let ((primary (first books)))
            (dolist (book (rest books))
              (when (%better-primary-p book primary)
                (setf primary book)))
            (let ((record (make-dedupe-group
                           :name (catalog-group-name group)
                           :primary primary
                           :aliases (remove primary books :test #'eq))))
              (push record groups)
              (dolist (book books)
                (setf (gethash (catalog-book-path book) by-path)
                      (catalog-book-path primary))))))))
    (make-dedupe-map :groups (nreverse groups) :by-path by-path)))

(defun dedupe-primary-path (map path)
  "The primary path for PATH, or PATH when it is not an alias."
  (or (gethash path (dedupe-map-by-path map)) path))

(defun dedupe-alias-p (map path)
  (let ((primary (gethash path (dedupe-map-by-path map))))
    (and primary (not (string= primary path)))))

(defun dedupe-map-sexp (map &key (generated (get-universal-time)))
  (list :format 1
        :generated generated
        :groups (mapcar (lambda (group)
                          (list :name (dedupe-group-name group)
                                :primary (catalog-book-path
                                          (dedupe-group-primary group))
                                :aliases (mapcar #'catalog-book-path
                                                 (dedupe-group-aliases group))))
                        (dedupe-map-groups map))))

(defun write-dedupe-map (map path)
  "Write MAP as a format-1 plist snapshot."
  (ensure-directories-exist path)
  (with-open-file (out path :direction :output :if-exists :supersede
                            :if-does-not-exist :create
                            :external-format :utf-8)
    (let ((*print-pretty* t)
          (*print-case* :downcase))
      (prin1 (dedupe-map-sexp map) out)
      (terpri out)))
  path)

(defun read-dedupe-map (path)
  "Read a snapshot written by `write-dedupe-map`."
  (with-open-file (in path :direction :input :external-format :utf-8)
    (let* ((sexp (read in nil nil))
           (format (getf sexp :format)))
      (unless (eql format 1)
        (error 'wiki-error :message (format nil "unknown dedupe format ~s"
                                             format)))
      (let ((groups '())
            (by-path (make-hash-table :test #'equal)))
        (dolist (entry (getf sexp :groups))
          (let* ((primary-path (getf entry :primary))
                 (alias-paths (getf entry :aliases))
                 (primary (make-catalog-book :id primary-path :title primary-path
                                         :path primary-path))
                 (aliases (mapcar (lambda (path)
                                    (make-catalog-book :id path :title path
                                                   :path path))
                                  alias-paths)))
            (push (make-dedupe-group :name (getf entry :name)
                                     :primary primary
                                     :aliases aliases)
                  groups)
            (dolist (alias aliases)
              (setf (gethash (catalog-book-path alias) by-path) primary-path))))
        (make-dedupe-map :groups (nreverse groups) :by-path by-path)))))
