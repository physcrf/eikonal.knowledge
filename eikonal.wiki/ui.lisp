;;;; eikonal.wiki — editor command for RAG answers.
;;;;
;;;; This is the optional UI layer: the corpus and retrieval systems stay
;;;; headless.  The answer is a virtual, read-only `.eikon` document; the model
;;;; (if any) owns the prose, while this command owns retrieval and citations.
(cl:defpackage #:eikonal.wiki.ui
  (:use #:common-lisp)
  (:export #:open-rag-answer
           #:rag-ask-page
           #:open-wiki-backlinks
           #:wiki-show-backlinks
           #:backlink-nodes
           #:current-wiki-page))

(cl:in-package #:eikonal.wiki.ui)

(defvar *answer-index* nil
  "Cached (path-name mtime index) for the default snapshot; the mtime is enough
to notice a rebuilt index without parsing 18MB on every query.")

(defun default-index-path ()
  (eikonal.wiki.rag:default-rag-index-path))

(defun load-default-index ()
  "Load the saved corpus index, refusing with a precise reason when it cannot.

N2: a missing index, a stale index (older than corpus/) and a navigation-only
index are reported as preconditions; the caller never gets silent empty hits.
The default index scope is the 888 committed navigation pages — sources/ is
gitignored generated evidence and must be indexed explicitly with
EIKONAL_RAG_SOURCES=1 (and ideally EIKONAL_RAG_INDEX=... to keep the main index).
"
  (let* ((path (default-index-path))
         (mtime (and (probe-file path) (file-write-date path))))
    (if (and mtime *answer-index*
             (equal (first *answer-index*) (namestring path))
             (eql (second *answer-index*) mtime))
        (third *answer-index*)
        (let ((status (eikonal.wiki.rag:rag-index-status :load-p t)))
          (unless (getf status :exists-p)
            (error "RAG 索引不存在：~a。先跑 `make rag-index`（在 eikonal.wiki/ 下）；默认索引范围是 corpus/ 的 888 张导航页，证据页要 EIKONAL_RAG_SOURCES=1。"
                   path))
          (when (getf status :stale-p)
            (eikonal.editor.api:display-message
             "RAG 索引比 corpus/ 旧（~a）；外部改动后请重跑 make rag-index。" path))
          (when (and (eq (getf status :scope) :navigation)
                     (probe-file (merge-pathnames
                                  "corpus/sources/"
                                  (asdf:system-source-directory "eikonal.wiki"))))
            (eikonal.editor.api:display-message
             "提示：当前 RAG 索引只含 888 张导航页（~d chunks），没有 sources/ 证据页；证据层检索要 EIKONAL_RAG_SOURCES=1 另建索引。"
             (getf status :chunks)))
          (let ((index (or (getf status :index)
                           (error "RAG 索引无法读取：~a" path))))
            (setf *answer-index* (list (namestring path) mtime index))
            index)))))

(defun %corpus-root ()
  (merge-pathnames "corpus/" (asdf:system-source-directory "eikonal.wiki")))
(defvar *wiki-link-index* nil
  "Cached (ROOT STAMP INDEX) for clickable `wiki:` links.

The corpus root's directory write date is enough for add/remove invalidation;
editing a page keeps the same page id/path, which is all the opener needs.
External edits do not change the directory mtime: run `M-x wiki-reindex`
(WIKI-REINDEX-CORPUS) instead of pretending the cache is live.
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

(defun wiki-reindex-corpus ()
  "Force a full rescan of `corpus/` and replace the cached click index.

External edits do not change the corpus directory mtime, so `wiki-link-index`
deliberately does not pretend to be live; this is the explicit reindex path
(N6).  Returns a plist with :pages :links :unresolved and the fresh :index.
"
  (let* ((start (get-internal-real-time))
         (index (wiki-link-index :force t))
         (pages (eikonal.wiki:wiki-index-pages index)))
    (list :index index
          :pages (length pages)
          :links (loop for page in pages
                       sum (length (eikonal.wiki:wiki-page-links page)))
          :unresolved (length (eikonal.wiki:wiki-unresolved-links index))
          :scan-ms (round (* 1000.0 (- (get-internal-real-time) start))
                          internal-time-units-per-second))))

(eikonal.editor.api:define-user-command
    (wiki-reindex :name "Wiki reindex"
                  :command-table eikonal.editor.api:global-table
                  :safety :read
                  :approval :never
                  :agent-callable :yes)
    ()
  "Rescan corpus/ and rebuild the wiki link index (after external edits)."
  (handler-case
      (let ((result (wiki-reindex-corpus)))
        (eikonal.editor.api:display-message
         "wiki 索引重扫：~d 页、~d 条链接、~d 条 unresolved（~dms）。"
         (getf result :pages) (getf result :links)
         (getf result :unresolved) (getf result :scan-ms)))
    (error (condition)
      (eikonal.editor.api:display-message "wiki reindex 失败：~a" condition))))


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

;;; ---------------------------------------------------------------------------
;;; K B6：backlinks 面板（页面级，先做列表；anchor 过滤留给命令参数）
;;; ---------------------------------------------------------------------------

(defun backlink-nodes (index page)
  "Build the read-only document nodes for PAGE's incoming links.

Rows come from `WIKI-BACKLINK-SUMMARY`; each row is a temporary hyperlink to
`wiki:source#anchor`, so clicking reuses the same scheme handler.  The target
page is never modified."
  (let* ((rows (eikonal.wiki:wiki-backlink-summary index page))
         (nodes (list (%heading-node
                       (format nil "Backlinks: ~a" (eikonal.wiki:wiki-page-title page))
                       1 "backlinks")
                      (%text-node
                       (format nil "~d 条入链（每次 occurrence 一行）。" (length rows)))
                      (eikonal.api:make-line-break))))
    (if (null rows)
        (nconc nodes (list (%text-node "没有入链。")))
        (dolist (row rows nodes)
          (let* ((source-id (getf row :source-id))
                 (source-anchor (getf row :source-anchor))
                 (url (format nil "wiki:~a~@[#~a~]" source-id source-anchor))
                 (label (format nil "~a~@[ · ~a~]"
                                (getf row :source-title) source-id)))
            (setf nodes
                  (nconc nodes
                         (list (eikonal.hyperlink:make-hyperlink-node label url)
                               (%text-node (or (getf row :snippet) ""))
                               (eikonal.api:make-line-break)))))))))

(defun current-wiki-page (index)
  "The indexed page for the editor's current tree document, or NIL.

Matches by relative path first (explicit `eikonal-id` pages have a non-path id),
then by path-derived id."
  (let* ((session (ignore-errors (eikonal.editor.api:current-document-session)))
         (document (and session (eikonal.editor.api:session-document session)))
         (path (and document (ignore-errors
                              (eikonal.editor.api:tree-document-path document)))))
    (when path
      (let* ((root (%corpus-root))
             (relative (ignore-errors
                        (eikonal.wiki:wiki-relative-path root path))))
        (when relative
          (or (find relative (eikonal.wiki:wiki-index-pages index)
                    :key #'eikonal.wiki:wiki-page-path :test #'string=)
              (eikonal.wiki:wiki-index-page
               index (eikonal.wiki:wiki-path-id relative))))))))

(defun open-wiki-backlinks (&key index (anchor nil))
  "Open a read-only backlinks page for the current wiki page.

Returns the frame, or NIL with a message when the current document is not a
corpus page.  ANCHOR filters to one target anchor when given."
  (let* ((index (or index (wiki-link-index)))
         (page (current-wiki-page index)))
    (if (null page)
        (progn
          (eikonal.editor.api:display-message
           "当前文档不是 corpus 页面（或不在 eikonal.wiki/corpus 下），没有 backlinks。")
          nil)
        (let* ((document (eikonal.eikon:make-eikon-document
                          :nodes (backlink-nodes index page)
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
           :title (format nil "Backlinks: ~a" (eikonal.wiki:wiki-page-title page)))))))

(eikonal.editor.api:define-user-command
    (wiki-show-backlinks :name "Wiki show backlinks"
                         :command-table eikonal.editor.api:global-table
                         :safety :read
                         :approval :never
                         :agent-callable :yes)
    ()
  "Show incoming links for the current corpus page (read-only panel)."
  (handler-case
      (if (open-wiki-backlinks)
          (eikonal.editor.api:display-message "Backlinks 面板已打开。")
          nil)
    (error (condition)
      (eikonal.editor.api:display-message "Backlinks 失败：~a" condition))))

;; B5：编辑器保存成功后只重索引这一页；保存失败不会走到这里。
(defun wiki-after-save (buffer path)
  (declare (ignore buffer))
  (when (and path *wiki-link-index*
             (ignore-errors (uiop:subpathp path (%corpus-root))))
    (handler-case
        (eikonal.wiki:wiki-note-page-saved (third *wiki-link-index*) path
                                          :root (%corpus-root))
      (error () nil))))

(eikonal.editor.api:add-hook 'eikonal.editor.api:after-save-hook #'wiki-after-save)
