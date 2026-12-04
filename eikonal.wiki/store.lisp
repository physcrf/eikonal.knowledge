;;;; eikonal.wiki — index snapshots.
;;;;
;;;; The snapshot is a cache and an exchange format for tools that cannot load
;;;; Lisp; the pages on disk remain the truth.  Format 1 is a plain plist tree so
;;;; it can be read with `read` and inspected with `grep`.
(cl:in-package #:eikonal.wiki)

(defun wiki-anchor-sexp (anchor)
  (list :id (wiki-anchor-id anchor)
        :title (wiki-anchor-title anchor)
        :level (wiki-anchor-level anchor)
        :kind (wiki-anchor-kind anchor)
        :start (wiki-anchor-start anchor)
        :end (wiki-anchor-end anchor)))

(defun wiki-link-sexp (link)
  (list :raw (wiki-link-raw link)
        :target (wiki-link-target link)
        :anchor (wiki-link-anchor link)
        :label (wiki-link-label link)
        :start (wiki-link-start link)
        :end (wiki-link-end link)))

(defun wiki-page-sexp (page)
  (list :id (wiki-page-id page)
        :path (wiki-page-path page)
        :title (wiki-page-title page)
        :aliases (wiki-page-aliases page)
        :anchors (mapcar #'wiki-anchor-sexp (wiki-page-anchors page))
        :links (mapcar #'wiki-link-sexp (wiki-page-links page))
        :fields (wiki-page-fields page)
        :text (wiki-page-text page)
        :text-truncated-p (wiki-page-text-truncated-p page)
        :format (wiki-page-format page)))

(defun wiki-index-sexp (index &key (generated (get-universal-time)))
  "Serialize INDEX to a `read`-able plist tree."
  (list :format 1
        :generated generated
        :count (length (wiki-index-pages index))
        :pages (mapcar #'wiki-page-sexp (wiki-index-pages index))))

(defun wiki-anchor-from-sexp (sexp)
  (make-wiki-anchor :id (getf sexp :id)
                    :title (getf sexp :title)
                    :level (getf sexp :level)
                    :kind (or (getf sexp :kind) :heading)
                    :start (getf sexp :start)
                    :end (getf sexp :end)))

(defun wiki-link-from-sexp (sexp)
  (make-wiki-link :raw (getf sexp :raw)
                  :target (getf sexp :target)
                  :anchor (getf sexp :anchor)
                  :label (getf sexp :label)
                  :start (getf sexp :start)
                  :end (getf sexp :end)))

(defun wiki-page-from-sexp (sexp)
  (make-wiki-page :id (getf sexp :id)
                  :path (getf sexp :path)
                  :title (getf sexp :title)
                  :aliases (getf sexp :aliases)
                  :anchors (mapcar #'wiki-anchor-from-sexp
                                   (getf sexp :anchors))
                  :links (mapcar #'wiki-link-from-sexp
                                 (getf sexp :links))
                  :fields (getf sexp :fields)
                  :text (getf sexp :text)
                  :text-truncated-p (getf sexp :text-truncated-p)
                  :format (or (getf sexp :format) :eikon)))

(defun wiki-write-index (index path)
  "Write INDEX to PATH as a format-1 snapshot."
  (ensure-directories-exist path)
  (with-open-file (stream path :direction :output
                               :if-exists :supersede
                               :if-does-not-exist :create
                               :external-format :utf-8)
    (let ((*print-pretty* t)
          (*print-case* :downcase))
      (prin1 (wiki-index-sexp index) stream)
      (terpri stream)))
  path)

(defun wiki-read-index (path)
  "Read a format-1 snapshot from PATH and rebuild a WIKI-INDEX."
  (with-open-file (stream path :direction :input :external-format :utf-8)
    (let* ((sexp (read stream nil nil))
           (format (getf sexp :format)))
      (unless (eql format 1)
        (error 'wiki-error :message (format nil "unknown index format ~s" format)))
      (make-index-from-pages
       (mapcar #'wiki-page-from-sexp (getf sexp :pages))))))
