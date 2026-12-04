;;;; eikonal.wiki — index construction, link resolution, and graph queries.
;;;;
;;;; The index is a projection: pages are the source of truth, lookup tables are
;;;; rebuilt from them.  Ambiguous aliases are preserved as lists so callers can
;;;; report ambiguity instead of silently opening the first match.
(cl:in-package #:eikonal.wiki)

(defun %alias-key (string)
  (string-downcase (string string)))

(defun %alias-add (table key page)
  (let ((existing (gethash key table)))
    (cond ((null existing)
           (setf (gethash key table) page))
          ((eq existing page))
          ((listp existing)
           (pushnew page existing :test #'eq)
           (setf (gethash key table) existing))
          (t
           (setf (gethash key table) (list existing page))))))

(defun %unique-page-id (id by-id)
  (if (null (gethash id by-id))
      id
      (loop for index from 2
            for candidate = (format nil "~a-~d" id index)
            unless (gethash candidate by-id)
              return candidate)))

(defun wiki-index-page (index target)
  "Return the page named TARGET, or NIL.

Exact ids win over aliases.  An ambiguous alias returns its first page; use
`wiki-resolve-reference` when the caller needs to know about ambiguity."
  (or (gethash target (wiki-index-by-id index))
      (let ((entry (gethash (%alias-key target) (wiki-index-by-alias index))))
        (cond ((null entry) nil)
              ((listp entry) (first entry))
              (t entry)))))

(defun %fuzzy-candidates (index target)
  (let ((needle (%alias-key target)))
    (remove-if-not
     (lambda (page)
       (or (search needle (%alias-key (wiki-page-id page)))
           (search needle (%alias-key (wiki-page-title page)))
           (some (lambda (alias) (search needle (%alias-key alias)))
                 (wiki-page-aliases page))))
     (wiki-index-pages index))))

(defun wiki-resolve-reference (index target &key fuzzy anchor)
  "Resolve TARGET against INDEX.

Returns (values PAGE STATUS CANDIDATES):
  :OK             exact id or one alias
  :AMBIGUOUS      several alias candidates
  :FUZZY          one unique substring match (only when FUZZY is true)
  :MISSING        none
  :MISSING-ANCHOR page resolved, ANCHOR not found in it

Fuzzy is opt-in for diagnostics; graph edges and UI clicks never use it."
  (let ((target (%trim-link-target (or target ""))))
    (labels ((finish (page status candidates)
               (if (and page anchor
                        (null (wiki-page-anchor page anchor)))
                   (values page :missing-anchor candidates)
                   (values page status candidates))))
      (cond
        ((zerop (length target))
         (values nil :missing nil))
        ((gethash target (wiki-index-by-id index))
         (finish (gethash target (wiki-index-by-id index)) :ok nil))
        (t
         (let ((entry (gethash (%alias-key target) (wiki-index-by-alias index))))
           (cond
             ((null entry)
              (if fuzzy
                  (let ((candidates (%fuzzy-candidates index target)))
                    (cond ((null candidates) (values nil :missing nil))
                          ((null (rest candidates))
                           (finish (first candidates) :fuzzy nil))
                          (t (values nil :ambiguous candidates))))
                  (values nil :missing nil)))
             ((listp entry)
              (values nil :ambiguous entry))
             (t
              (finish entry :ok nil)))))))))

(defun wiki-resolve-link (index target)
  "Exact/alias resolution used by graph building and `wiki:` clicks.

Unlike `wiki-resolve-reference` it never falls back to fuzzy matching, so a
typo is reported as :missing instead of silently opening a prefix match."
  (wiki-resolve-reference index target :fuzzy nil))

;;; ---------------------------------------------------------------------------
;;; Link graph
;;; ---------------------------------------------------------------------------

(declaim (ftype (function (t t) t) wiki-link-graph-reindex-page)
         (ftype (function (t t) t) wiki-index-add-page))

(defun %empty-link-graph ()
  (%make-wiki-link-graph :forward (make-hash-table :test #'equal)
                         :reverse (make-hash-table :test #'equal)
                         :reverse-anchor (make-hash-table :test #'equal)
                         :unresolved (make-hash-table :test #'equal)))

(defun %graph-remove-from-list (table key item)
  (let ((items (gethash key table)))
    (when items
      (let ((remaining (remove item items :test #'eq)))
        (if remaining
            (setf (gethash key table) remaining)
            (remhash key table))))))

(defun %graph-add-backlink (graph backlink)
  (let* ((source (wiki-backlink-source-page backlink))
         (target (wiki-backlink-target-page backlink))
         (link (wiki-backlink-link backlink))
         (source-id (wiki-page-id source)))
    (push backlink (gethash source-id (wiki-link-graph-forward graph)))
    (if target
        (let ((target-id (wiki-page-id target))
              (anchor (wiki-backlink-target-anchor backlink)))
          (push backlink (gethash target-id
                                  (wiki-link-graph-reverse graph)))
          (when (and anchor (wiki-page-anchor target anchor))
            (push backlink
                  (gethash (cons target-id anchor)
                           (wiki-link-graph-reverse-anchor graph)))))
        (push backlink
              (gethash (or (wiki-link-target link) "")
                       (wiki-link-graph-unresolved graph))))
    backlink))

(defun %backlink-for-link (index source link)
  "Build one occurrence record for LINK in SOURCE.

An empty target (`[[#intro]]`) is the source page itself; an unresolved target
keeps TARGET-PAGE NIL and lands in the unresolved table."
  (let* ((target-text (or (wiki-link-target link) ""))
         (self-p (zerop (length target-text)))
         (target (if self-p
                     source
                     (nth-value 0 (wiki-resolve-link index target-text))))
         (source-anchor (wiki-anchor-at-offset source
                                               (wiki-link-start link))))
    (make-wiki-backlink :source-page source
                        :source-anchor source-anchor
                        :target-page target
                        :target-anchor (wiki-link-anchor link)
                        :link link)))

(defun make-wiki-link-graph (index)
  "Build the forward/reverse/anchor/unresolved tables from INDEX's pages.

Targets resolve exact/alias only; missing targets stay unresolved.  Every link
occurrence is kept (one target linked three times gives three backlinks)."
  (let ((graph (%empty-link-graph)))
    (dolist (page (wiki-index-pages index))
      (dolist (link (wiki-page-links page))
        (%graph-add-backlink graph (%backlink-for-link index page link))))
    graph))

(defun %index-graph (index)
  (or (wiki-index-graph index)
      (setf (wiki-index-graph index) (make-wiki-link-graph index))))

(defun wiki-link-graph-reindex-page (index page)
  "Replace PAGE's outgoing edges in INDEX's graph; return PAGE.

Used after a page edit/save.  Target lists are updated in place, so an existing
query result object sees the new edges."
  (let ((graph (%index-graph index))
        (source-id (wiki-page-id page)))
    (dolist (backlink (gethash source-id (wiki-link-graph-forward graph)))
      (let ((target (wiki-backlink-target-page backlink)))
        (if target
            (let ((target-id (wiki-page-id target))
                  (anchor (wiki-backlink-target-anchor backlink)))
              (%graph-remove-from-list (wiki-link-graph-reverse graph)
                                       target-id backlink)
              (when anchor
                (%graph-remove-from-list
                 (wiki-link-graph-reverse-anchor graph)
                 (cons target-id anchor) backlink)))
            (%graph-remove-from-list
             (wiki-link-graph-unresolved graph)
             (or (wiki-link-target (wiki-backlink-link backlink)) "")
             backlink))))
    (remhash source-id (wiki-link-graph-forward graph))
    (dolist (link (wiki-page-links page))
      (%graph-add-backlink graph (%backlink-for-link index page link)))
    page))

(defun %index-remove-page (index page)
  "Remove PAGE from INDEX's lookup tables; return PAGE."
  (let ((id (wiki-page-id page))
        (by-id (wiki-index-by-id index))
        (by-alias (wiki-index-by-alias index)))
    (remhash id by-id)
    (setf (wiki-index-pages index)
          (remove page (wiki-index-pages index) :test #'eq))
    (let ((keys '()))
      (maphash (lambda (key entry)
                 (when (or (eq entry page)
                           (and (listp entry) (member page entry :test #'eq)))
                   (push key keys)))
               by-alias)
      (dolist (key keys)
        (let ((entry (gethash key by-alias)))
          (cond ((eq entry page) (remhash key by-alias))
                ((listp entry)
                 (let ((rest (remove page entry :test #'eq)))
                   (if rest
                       (setf (gethash key by-alias) rest)
                       (remhash key by-alias))))))))
    page))

(defun wiki-link-graph-remove-page (index page-or-id)
  "Remove PAGE-OR-ID from INDEX: outgoing edges go, incoming edges become unresolved.

Returns the removed page id, or NIL when it was not indexed."
  (let* ((page (if (typep page-or-id 'wiki-page)
                   page-or-id
                   (gethash (string page-or-id) (wiki-index-by-id index))))
         (id (if page (wiki-page-id page) (string page-or-id)))
         (graph (%index-graph index)))
    (unless page
      (return-from wiki-link-graph-remove-page nil))
    ;; Outgoing edges.
    (dolist (backlink (gethash id (wiki-link-graph-forward graph)))
      (let ((target (wiki-backlink-target-page backlink)))
        (if target
            (let ((target-id (wiki-page-id target))
                  (anchor (wiki-backlink-target-anchor backlink)))
              (%graph-remove-from-list (wiki-link-graph-reverse graph)
                                       target-id backlink)
              (when anchor
                (%graph-remove-from-list
                 (wiki-link-graph-reverse-anchor graph)
                 (cons target-id anchor) backlink)))
            (%graph-remove-from-list
             (wiki-link-graph-unresolved graph)
             (or (wiki-link-target (wiki-backlink-link backlink)) "")
             backlink))))
    (remhash id (wiki-link-graph-forward graph))
    ;; Incoming edges: the target page is gone, so they become unresolved but
    ;; stay in the source page's forward list (mutation is shared).
    (dolist (backlink (gethash id (wiki-link-graph-reverse graph)))
      (setf (wiki-backlink-target-page backlink) nil)
      (let ((anchor (wiki-backlink-target-anchor backlink)))
        (when anchor
          (%graph-remove-from-list
           (wiki-link-graph-reverse-anchor graph)
           (cons id anchor) backlink)))
      (push backlink
            (gethash (or (wiki-link-target (wiki-backlink-link backlink)) "")
                     (wiki-link-graph-unresolved graph))))
    (remhash id (wiki-link-graph-reverse graph))
    (let ((anchors '()))
      (maphash (lambda (key value)
                 (declare (ignore value))
                 (when (and (consp key) (equal (car key) id))
                   (push key anchors)))
               (wiki-link-graph-reverse-anchor graph))
      (dolist (key anchors)
        (remhash key (wiki-link-graph-reverse-anchor graph))))
    (%index-remove-page index page)
    id))

(defun make-index-from-pages (pages)
  "Build a WIKI-INDEX from PAGES in the order given.

The link graph is built once after all pages are indexed, so targets that come
later in the list already resolve."
  (let ((index (make-wiki-index :pages '()
                                :by-id (make-hash-table :test #'equal)
                                :by-alias (make-hash-table :test #'equal)
                                :issues '())))
    (dolist (page pages)
      (wiki-index-add-page index page))
    (setf (wiki-index-pages index) (nreverse (wiki-index-pages index)))
    (setf (wiki-index-graph index) (make-wiki-link-graph index))
    index))

(defun wiki-index-add-page (index page)
  "Add PAGE to INDEX and return the (possibly renamed) page.

A path-slug collision gets a `-2` suffix; the original id stays available as an
alias, so old links still resolve when the collision is resolved later."
  (let* ((by-id (wiki-index-by-id index))
         (by-alias (wiki-index-by-alias index))
         (requested (wiki-page-id page))
         (id (%unique-page-id requested by-id)))
    (unless (string= id requested)
      ;; N3：slug 冲突不再静默 -2；记一条 issue，原 id 仍作 alias 保留。
      (push (list :kind :slug-collision
                  :requested requested
                  :assigned id
                  :path (wiki-page-path page))
            (wiki-index-issues index))
      (pushnew requested (wiki-page-aliases page) :test #'string-equal)
      (setf (wiki-page-id page) id))
    (setf (gethash id by-id) page)
    (push page (wiki-index-pages index))
    (dolist (alias (cons id (wiki-page-aliases page)))
      (when (and alias (plusp (length alias)))
        (%alias-add by-alias (%alias-key alias) page)))
    (when (wiki-index-graph index)
      (wiki-link-graph-reindex-page index page))
    page))

;;; ---------------------------------------------------------------------------
;;; Graph queries
;;; ---------------------------------------------------------------------------

(defun wiki-outgoing-links (index page)
  "Every link occurrence authored by PAGE, as WIKI-BACKLINK records."
  (copy-list (gethash (wiki-page-id page)
                      (wiki-link-graph-forward (%index-graph index)))))

(defun wiki-backlink-entries (index page &key anchor)
  "Incoming occurrences for PAGE, newest first, optionally filtered by ANCHOR.

Unlike `wiki-backlinks` this keeps every occurrence (same source three times
gives three records)."
  (let ((entries (copy-list
                  (gethash (wiki-page-id page)
                           (wiki-link-graph-reverse (%index-graph index))))))
    (if anchor
        (remove-if-not (lambda (backlink)
                         (equal anchor
                                (wiki-backlink-target-anchor backlink)))
                       entries)
        entries)))

(defun wiki-backlinks (index page)
  "Resolved incoming links to PAGE as a list of (SOURCE-PAGE . LINK).

Compatibility shape: one entry per source page.  Use
`wiki-backlink-entries` for every occurrence."
  (let ((seen (make-hash-table :test #'equal))
        (result '()))
    (dolist (backlink (wiki-backlink-entries index page))
      (let ((source (wiki-backlink-source-page backlink)))
        (unless (gethash (wiki-page-id source) seen)
          (setf (gethash (wiki-page-id source) seen) t)
          (push (cons source (wiki-backlink-link backlink)) result))))
    result))

(defun wiki-backlinks-at (index page anchor)
  "Occurrences that point at PAGE#ANCHOR (valid anchors only)."
  (copy-list (gethash (cons (wiki-page-id page) anchor)
                      (wiki-link-graph-reverse-anchor
                       (%index-graph index)))))

(defun wiki-backlink-count (index page &key anchor)
  (if anchor
      (length (wiki-backlinks-at index page anchor))
      (length (wiki-backlink-entries index page))))

(defun wiki-backlink-snippet (backlink &key (radius 80))
  "Context around BACKLINK's link in its source page, or NIL.

Never returns a wrong fragment: if the source text was truncated at
`*WIKI-PAGE-TEXT-LIMIT*` or the offsets fall outside PAGE-TEXT, the answer is
NIL rather than a silently clipped string."
  (let* ((page (wiki-backlink-source-page backlink))
         (link (wiki-backlink-link backlink))
         (text (and page (wiki-page-text page)))
         (start (and link (wiki-link-start link)))
         (end (and link (wiki-link-end link))))
    (when (and text start end
               (not (wiki-page-text-truncated-p page))
               (<= 0 start) (<= start end) (<= end (length text)))
      (subseq text (max 0 (- start radius))
              (min (length text) (+ end radius))))))

(defun wiki-unresolved-links (index)
  "Every backlink whose target page is missing, as WIKI-BACKLINK records."
  (let ((result '()))
    (maphash (lambda (target entries)
               (declare (ignore target))
               (dolist (backlink entries)
                 (push backlink result)))
             (wiki-link-graph-unresolved (%index-graph index)))
    (nreverse result)))

(defun wiki-broken-links (index)
  "Unresolved links plus links whose target page exists but anchor does not.

Returns (SOURCE-PAGE . LINK) pairs.  Fuzzy matches are *not* broken here; they
are reported by `wiki-fuzzy-links` so a typo cannot inflate or hide the count."
  (let ((result '()))
    (dolist (source (wiki-index-pages index))
      (dolist (link (wiki-page-links source))
        (let* ((target-text (or (wiki-link-target link) ""))
               (self-p (zerop (length target-text)))
               (target (if self-p
                           source
                           (nth-value 0 (wiki-resolve-link index target-text))))
               (anchor (wiki-link-anchor link))
               (missing-anchor (and target anchor
                                    (null (wiki-page-anchor target anchor)))))
          (when (or (null target) missing-anchor)
            (push (cons source link) result)))))
    (nreverse result)))

(defun wiki-fuzzy-links (index)
  "Links that resolve only by unique substring match, as (SOURCE . LINK) pairs.

These are diagnostics, not graph edges; `wiki-broken-links` does not count them.
"
  (let ((result '()))
    (dolist (source (wiki-index-pages index))
      (dolist (link (wiki-page-links source))
        (when (plusp (length (or (wiki-link-target link) "")))
          (multiple-value-bind (page status)
              (wiki-resolve-reference index (wiki-link-target link) :fuzzy t)
            (declare (ignore page))
            (when (eq status :fuzzy)
              (push (cons source link) result))))))
    (nreverse result)))

(defun wiki-orphans (index)
  "Pages with no resolved incoming links (self-links count as incoming)."
  (let ((incoming (make-hash-table :test #'equal))
        (graph (%index-graph index)))
    (maphash (lambda (target-id entries)
               (when entries
                 (setf (gethash target-id incoming) t)))
             (wiki-link-graph-reverse graph))
    (remove-if (lambda (page)
                 (gethash (wiki-page-id page) incoming))
               (wiki-index-pages index))))

(defun %alias-remove-page (table page)
  "Remove PAGE from every alias entry in TABLE; return TABLE."
  (let ((keys '()))
    (maphash (lambda (key entry)
               (when (or (eq entry page)
                         (and (listp entry) (member page entry :test #'eq)))
                 (push key keys)))
             table)
    (dolist (key keys)
      (let ((entry (gethash key table)))
        (cond ((eq entry page) (remhash key table))
              ((listp entry)
               (let ((rest (remove page entry :test #'eq)))
                 (if rest
                     (setf (gethash key table) rest)
                     (remhash key table)))))))
    table))

(defun wiki-index-replace-page (index page)
  "Replace the indexed page with the same id by PAGE.

Incoming edges are retargeted to the new page object, aliases are rebuilt, and
only this page's outgoing edges are reindexed.  A page that was not indexed is
added; in that case the graph is rebuilt once so existing unresolved links whose
target now exists are promoted."
  (let* ((id (wiki-page-id page))
         (old (gethash id (wiki-index-by-id index))))
    (if (null old)
        (progn
          (wiki-index-add-page index page)
          (setf (wiki-index-graph index) (make-wiki-link-graph index))
          page)
        (let ((by-id (wiki-index-by-id index))
              (by-alias (wiki-index-by-alias index)))
          (setf (wiki-index-pages index)
                (mapcar (lambda (candidate)
                          (if (eq candidate old) page candidate))
                        (wiki-index-pages index)))
          (setf (gethash id by-id) page)
          (%alias-remove-page by-alias old)
          (dolist (alias (cons id (wiki-page-aliases page)))
            (when (and alias (plusp (length alias)))
              (%alias-add by-alias (%alias-key alias) page)))
          ;; Backlinks that target this page now point at the fresh object.
          (dolist (backlink (gethash id (wiki-link-graph-reverse
                                         (%index-graph index))))
            (setf (wiki-backlink-target-page backlink) page))
          (wiki-link-graph-reindex-page index page)
          page))))

(defun wiki-note-page-saved (index path &key root)
  "Rescan PATH after a successful save and replace its page in INDEX.

Callers are responsible for not calling this when the save failed; a parse error
still leaves INDEX unchanged (the condition propagates before the replace)."
  (let* ((path (pathname path))
         (root (or root (uiop:pathname-directory-pathname path)))
         (page (scan-page path :root root)))
    (wiki-index-replace-page index page)))

(defun wiki-backlink-summary (index page &key anchor)
  "Rows for UI rendering: source id/title/anchor/label/snippet per occurrence.

Pure data (no CLIM), so the command's list can be tested headless."
  (loop for backlink in (wiki-backlink-entries index page :anchor anchor)
        for source = (wiki-backlink-source-page backlink)
        for link = (wiki-backlink-link backlink)
        collect (list :source-id (wiki-page-id source)
                      :source-title (wiki-page-title source)
                      :source-anchor
                      (let ((source-anchor (wiki-backlink-source-anchor backlink)))
                        (and source-anchor (wiki-anchor-id source-anchor)))
                      :target-anchor (wiki-backlink-target-anchor backlink)
                      :label (wiki-link-label link)
                      :snippet (wiki-backlink-snippet backlink))))

;;; ---------------------------------------------------------------------------
;;; Text search
;;; ---------------------------------------------------------------------------

(defun %page-match-score (page query)
  (let ((needle (%alias-key query))
        (score 0))
    (when (search needle (%alias-key (wiki-page-title page)))
      (incf score 3))
    (when (search needle (%alias-key (wiki-page-id page)))
      (incf score 2))
    (when (some (lambda (alias)
                  (search needle (%alias-key alias)))
                (wiki-page-aliases page))
      (incf score 2))
    (when (search needle (%alias-key (wiki-page-text page)))
      (incf score 1))
    score))

(defun wiki-search-pages (index query &key (limit 20))
  "Case-insensitive substring search over title, id, aliases, and text.

Returns pages by descending score.  An empty query returns the first LIMIT pages."
  (let* ((pages (wiki-index-pages index))
         (ranked (if (or (null query) (zerop (length (string-trim '(#\Space #\Tab) query))))
                     (mapcar (lambda (page) (cons 0 page)) pages)
                     (let ((scored '()))
                       (dolist (page pages)
                         (let ((score (%page-match-score page query)))
                           (when (plusp score)
                             (push (cons score page) scored))))
                       (nreverse scored)))))
    (mapcar #'cdr
            (subseq (sort ranked
                          (lambda (left right)
                            (if (= (car left) (car right))
                                (string-lessp (wiki-page-title (cdr left))
                                              (wiki-page-title (cdr right)))
                                (> (car left) (car right)))))
                    0 (min limit (length ranked))))))
