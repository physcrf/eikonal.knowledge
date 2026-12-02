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

(defun wiki-index-add-page (index page)
  "Add PAGE to INDEX and return the (possibly renamed) page.

A path-slug collision gets a `-2` suffix; the original id stays available as an
alias, so old links still resolve when the collision is resolved later."
  (let* ((by-id (wiki-index-by-id index))
         (by-alias (wiki-index-by-alias index))
         (id (%unique-page-id (wiki-page-id page) by-id)))
    (unless (string= id (wiki-page-id page))
      (pushnew (wiki-page-id page) (wiki-page-aliases page)
               :test #'string-equal)
      (setf (wiki-page-id page) id))
    (setf (gethash id by-id) page)
    (push page (wiki-index-pages index))
    (dolist (alias (cons id (wiki-page-aliases page)))
      (when (and alias (plusp (length alias)))
        (%alias-add by-alias (%alias-key alias) page)))
    page))

(defun make-index-from-pages (pages)
  "Build a WIKI-INDEX from PAGES in the order given."
  (let ((index (make-wiki-index :pages '()
                                :by-id (make-hash-table :test #'equal)
                                :by-alias (make-hash-table :test #'equal))))
    (dolist (page pages)
      (wiki-index-add-page index page))
    (setf (wiki-index-pages index) (nreverse (wiki-index-pages index)))
    index))

(defun wiki-index-page (index target)
  "Return the page named TARGET, or NIL.

Exact ids win over aliases.  An ambiguous alias returns its first page; use
`wiki-resolve-link` when the caller needs to know about ambiguity."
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

(defun wiki-resolve-link (index target)
  "Resolve TARGET against INDEX.

Returns (values PAGE STATUS CANDIDATES):
  :OK          one page
  :AMBIGUOUS   several candidates
  :MISSING     none
Exact ids and aliases are tried before a unique substring fallback."
  (let ((target (%trim-link-target (or target ""))))
    (cond
      ((zerop (length target))
       (values nil :missing nil))
      ((gethash target (wiki-index-by-id index))
       (values (gethash target (wiki-index-by-id index)) :ok nil))
      (t
       (let ((entry (gethash (%alias-key target) (wiki-index-by-alias index))))
         (cond
           ((null entry)
            (let ((candidates (%fuzzy-candidates index target)))
              (cond ((null candidates) (values nil :missing nil))
                    ((null (rest candidates))
                     (values (first candidates) :ok nil))
                    (t (values nil :ambiguous candidates)))))
           ((listp entry)
            (values nil :ambiguous entry))
           (t (values entry :ok nil))))))))

(defun wiki-backlinks (index page)
  "Resolved incoming links to PAGE as a list of (SOURCE-PAGE . LINK)."
  (let ((target-id (wiki-page-id page))
        (seen (make-hash-table :test #'equal))
        (result '()))
    (dolist (source (wiki-index-pages index))
      (dolist (link (wiki-page-links source))
        (multiple-value-bind (target status)
            (wiki-resolve-link index (wiki-link-target link))
          (when (and (eq status :ok)
                     (string= (wiki-page-id target) target-id)
                     (not (gethash (wiki-page-id source) seen)))
            (setf (gethash (wiki-page-id source) seen) t)
            (push (cons source link) result)))))
    (nreverse result)))

(defun wiki-broken-links (index)
  "Unresolved outgoing links as a list of (SOURCE-PAGE . LINK)."
  (let ((result '()))
    (dolist (source (wiki-index-pages index))
      (dolist (link (wiki-page-links source))
        (multiple-value-bind (target status)
            (wiki-resolve-link index (wiki-link-target link))
          (declare (ignore target))
          (unless (eq status :ok)
            (push (cons source link) result)))))
    (nreverse result)))

(defun wiki-orphans (index)
  "Pages with no resolved incoming links (the index page is not special-cased)."
  (let ((incoming (make-hash-table :test #'equal)))
    (dolist (source (wiki-index-pages index))
      (dolist (link (wiki-page-links source))
        (multiple-value-bind (target status)
            (wiki-resolve-link index (wiki-link-target link))
          (when (eq status :ok)
            (setf (gethash (wiki-page-id target) incoming) t)))))
    (remove-if (lambda (page) (gethash (wiki-page-id page) incoming))
               (wiki-index-pages index))))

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
