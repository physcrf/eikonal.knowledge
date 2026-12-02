;;;; eikonal.wiki — editor command for RAG answers.
;;;;
;;;; This is the optional UI layer: the corpus and retrieval systems stay
;;;; headless.  The answer is a virtual, read-only `.eikon` document; the model
;;;; (if any) owns the prose, while this command owns retrieval and citations.
(cl:defpackage #:eikonal.wiki.ui
  (:use #:common-lisp)
  (:export #:open-rag-answer
           #:rag-ask-page))

(cl:in-package #:eikonal.wiki.ui)

(defvar *answer-index* nil
  "Cached (path . mtime . index) for the default snapshot.")

(defun default-index-path ()
  (merge-pathnames "corpus/rag-index.sexp"
                   (asdf:system-source-directory "eikonal.wiki")))

(defun load-default-index ()
  (let ((path (default-index-path)))
    (unless (probe-file path)
      (error "RAG 索引不存在：~a（先跑 make rag-index）。" path))
    (let ((mtime (file-write-date path)))
      (if (and *answer-index*
               (equal (first *answer-index*) (namestring path))
               (eql (second *answer-index*) mtime))
          (third *answer-index*)
          (let ((index (eikonal.rag:rag-load-index path)))
            (setf *answer-index* (list (namestring path) mtime index))
            index)))))

(defun %corpus-root ()
  (merge-pathnames "corpus/" (asdf:system-source-directory "eikonal.wiki")))

(defun %text-node (text)
  (eikonal.api:make-text-run (or text "")))

(defun %heading-node (title level id)
  (eikonal.api:make-block
   :heading (list (%text-node title))
   :attributes (list :heading-level level :id id)))

(defun %citation-file (path)
  "Resolve a RAG citation path to an `.eikon` file under corpus/.

The flat snapshot is built from `corpus/` (paths start with `sources/`), while a
full-text run may be built from `corpus/sources/` (paths start with the library).
Try both instead of guessing from the string."
  (let* ((root (%corpus-root))
         (suffix (if (and (> (length path) 6)
                          (string-equal ".eikon" path
                                        :start2 (- (length path) 6)))
                     ""
                     ".eikon"))
         (direct (merge-pathnames (format nil "~a~a" path suffix) root))
         (nested (merge-pathnames (format nil "sources/~a~a" path suffix) root)))
    (cond ((probe-file direct) direct)
          ((probe-file nested) nested)
          (t nil))))

(defun answer-nodes (answer)
  "Build document nodes for a `rag-ask` plist.

The virtual page has no path: it is a projection of retrieval results, not a
file, and it is read-only so the citations cannot be edited away.  Citations
are hyperlink nodes when the source file exists; otherwise they fall back to
plain `source#anchor` text."
  (let ((nodes (list (%heading-node "RAG answer" 1 "answer")
                     (%text-node (format nil "Query: ~a" (getf answer :query)))
                     (eikonal.api:make-line-break))))
    (loop for hit in (getf answer :hits)
          for citation in (getf answer :citations)
          do (let* ((index (getf citation :index))
                    (source (getf citation :source))
                    (anchor (or (getf citation :anchor) "body"))
                    (title (or (getf citation :title) source))
                    (path (getf citation :path))
                    (file (and path (%citation-file path)))
                    (label (format nil "~a#~a" source anchor)))
               (setf nodes
                     (nconc nodes
                            (list (%heading-node (format nil "[~d] ~a" index title)
                                                 2 (format nil "hit-~d" index))
                                  (if file
                                      (eikonal.hyperlink:make-hyperlink-node
                                       label
                                       (format nil "~a#~a"
                                               (namestring file) anchor)
                                       :title title)
                                      (%text-node label))
                                  (%text-node (or (eikonal.rag:rag-hit-snippet hit)
                                                  ""))
                                  (eikonal.api:make-line-break))))))
    nodes))

(defun open-rag-answer (query &key index (limit 8))
  "Retrieve QUERY and open the bounded answer page in a new document frame.

Returns the frame, or NIL when QUERY is empty.  INDEX defaults to the saved
`corpus/rag-index.sexp` snapshot."
  (when (or (null query) (zerop (length (string-trim '(#\Space #\Tab) query))))
    (return-from open-rag-answer nil))
  (let* ((answer (eikonal.rag:rag-ask (or index (load-default-index))
                                      query :limit limit))
         (document (eikonal.eikon:make-eikon-document
                    :nodes (answer-nodes answer)
                    :path nil
                    :read-only t
                    :style (eikonal.eikon:find-eikon-style "generic")
                    :style-name "generic"))
         (session (eikonal.editor.api:make-document-session
                   document
                   :mode (eikonal.api:find-mode "eikon-mode")
                   :backend :tree
                   :read-only t)))
    (eikonal.editor.api:open-document-session
     session
     :title (format nil "RAG: ~a" query))))

(eikonal.editor.api:define-user-command
    (rag-ask-page :name "RAG ask page"
                  :command-table eikonal.editor.api:global-table
                  :safety :read
                  :approval :never
                  :agent-callable :yes)
    ()
  "Ask the saved corpus index and open a read-only answer page."
  (handler-case
      (let ((query (eikonal.editor.api:read-minibuffer-line
                    (eikonal.clim:frame-standard-input eikonal.clim:*application-frame*)
                    "RAG query: ")))
        (if (open-rag-answer query)
            (eikonal.editor.api:display-message "RAG answer opened。")
            (eikonal.editor.api:display-message "查询为空。")))
    (error (condition)
      (eikonal.editor.api:display-message "RAG 失败：~a" condition))))
