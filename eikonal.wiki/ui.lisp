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
(defvar *wiki-link-index* nil
  "Cached (ROOT STAMP INDEX) for clickable `wiki:` links.

The corpus root's directory write date is enough for add/remove invalidation;
editing a page keeps the same page id/path, which is all the opener needs.
")

(defun wiki-link-index (&key force)
  "The corpus index used by the `wiki:` scheme handler.

Builds once from `corpus/` and reuses it until the corpus directory changes or
FORCE is true.  This is deliberately the exact page-id/alias lookup, not the
fuzzy resolver: a click should never open a page that merely shares a prefix
with the target."
  (let* ((root (%corpus-root))
         (stamp (ignore-errors (file-write-date root))))
    (if (and (not force)
             *wiki-link-index*
             (equal (first *wiki-link-index*) root)
             (eql (second *wiki-link-index*) stamp))
        (third *wiki-link-index*)
        (let ((index (eikonal.wiki:wiki-corpus-index
                      (eikonal.wiki:scan-corpus root))))
          (setf *wiki-link-index* (list root stamp index))
          index))))

(defun %wiki-url-page-and-anchor (url)
  "Split `wiki:Page#anchor` into (values PAGE ANCHOR); non-wiki URL -> NIL."
  (when (and (stringp url)
             (>= (length url) 5)
             (string-equal "wiki:" url :end2 5))
    (let* ((body (subseq url 5))
           (hash (position #\# body))
           (page (string-trim '(#\Space #\Tab) (if hash (subseq body 0 hash) body)))
           (anchor (and hash (string-trim '(#\Space #\Tab)
                                          (subseq body (1+ hash))))))
      (values (and (plusp (length page)) page)
              (and anchor (plusp (length anchor)) anchor)))))

(defun %wiki-click-page (index page-id)
  "Resolve PAGE-ID by exact id or alias; signal ambiguity instead of guessing."
  (or (gethash page-id (eikonal.wiki:wiki-index-by-id index))
      (gethash (string-downcase page-id)
               (eikonal.wiki:wiki-index-by-id index))
      (let ((entry (gethash (string-downcase page-id)
                            (eikonal.wiki:wiki-index-by-alias index))))
        (cond ((null entry) nil)
              ((listp entry)
               (eikonal.editor.api:display-message
                "wiki 链接有歧义：~a（候选 ~d 个）" page-id (length entry))
               nil)
              (t entry)))))

(defun open-wiki-link (url)
  "Open `wiki:Page#anchor` from a hyperlink object.

Exact ids/aliases only; a missing page or anchor is reported, not fuzzy-matched.
Returns true when a page was opened."
  (multiple-value-bind (page-id anchor) (%wiki-url-page-and-anchor url)
    (cond
      ((null page-id)
       (eikonal.editor.api:display-message "坏的 wiki 链接：~a" url)
       nil)
      (t
       (let* ((index (wiki-link-index))
              (page (%wiki-click-page index page-id)))
         ;; A page generated after the cache was built will not be in the old
         ;; index; retry once against a fresh scan before reporting a miss.
         (unless page
           (setf index (wiki-link-index :force t)
                 page (%wiki-click-page index page-id)))
         (cond
           ((null page)
            (eikonal.editor.api:display-message "找不到 wiki 页面：~a" page-id)
            nil)
           (t
            (let ((path (merge-pathnames (eikonal.wiki:wiki-page-path page)
                                         (%corpus-root))))
              (unless (probe-file path)
                (eikonal.editor.api:display-message "wiki 页面文件不存在：~a" (namestring path))
                (return-from open-wiki-link nil))
              (eikonal.editor.api:open-path (namestring path))
              (when anchor
                ;; The eikon anchor opener resolves the absolute `.eikon` path
                ;; and jumps after `open-path` has selected the session.
                (eikonal.editor.api:open-link
                 (format nil "~a#~a" (namestring path) anchor)))
              t))))))))

(eikonal.editor.api:register-link-scheme "wiki" #'open-wiki-link)

(defun %text-node (text)
  (eikonal.api:make-text-run (or text "")))

(defun %heading-node (title level id)
  (eikonal.api:make-block
   :heading (list (%text-node title))
   :attributes (list :heading-level level :id id)))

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
                    (file (and path (eikonal.wiki.rag:citation-file path)))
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
