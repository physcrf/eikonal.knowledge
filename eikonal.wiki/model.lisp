;;;; eikonal.wiki — records, slugs, page identity, and path helpers.
;;;;
;;;; Records stay `defstruct`s: the wiki is a navigation projection over pages,
;;;; not a CLOS hierarchy.  Identifiers are stable because they are derived from
;;;; the relative path (or an explicit `eikonal-id` header), never from an
;;;; absolute path.
(cl:in-package #:eikonal.wiki)

;;; ---------------------------------------------------------------------------
;;; Conditions
;;; ---------------------------------------------------------------------------

(define-condition wiki-error (error)
  ((message :initarg :message :reader wiki-error-message))
  (:report (lambda (condition stream)
             (format stream "~a" (wiki-error-message condition)))))

(define-condition wiki-page-error (wiki-error)
  ((path :initarg :path :reader wiki-page-error-path))
  (:report (lambda (condition stream)
             (format stream "~a (~a)"
                     (wiki-error-message condition)
                     (wiki-page-error-path condition)))))

(define-condition wiki-link-error (wiki-error)
  ((target :initarg :target :reader wiki-link-error-target))
  (:report (lambda (condition stream)
             (format stream "~a: ~a"
                     (wiki-error-message condition)
                     (wiki-link-error-target condition)))))

;;; ---------------------------------------------------------------------------
;;; Records
;;; ---------------------------------------------------------------------------

(defstruct (wiki-anchor (:constructor make-wiki-anchor
                                      (&key id title level (kind :heading)
                                        start end)))
  "One addressable position in a page.

KIND is :heading for a document heading, :page for an OCR page marker
(`#p-N`), or :explicit for a `:id` attribute.  START/END are character offsets
in PAGE-TEXT; for a heading they cover the heading title, for a page marker
they are the same offset.  Older pages/anchor records may have NIL."
  id title level kind start end)

(defstruct (wiki-link (:constructor make-wiki-link
                                    (&key raw target anchor label start end)))
  "A semantic link found in a page's text.

TARGET is the page name/path part, ANCHOR the optional fragment, LABEL the
optional display text.  START/END are character offsets in PAGE-TEXT."
  raw target anchor label start end)

(defstruct (wiki-page (:constructor make-wiki-page
                                    (&key id path title aliases anchors links
                                          fields text (format :eikon)
                                          text-truncated-p)))
  "One wiki page.

ID is the canonical lookup key; TITLE is what humans see.  ALIASES are
additional lookup keys (title slug, filename, explicit aliases).  LINKS are
unresolved targets; resolution needs the whole index.  TEXT-TRUNCATED-P is true
when PAGE-TEXT was cut at `*WIKI-PAGE-TEXT-LIMIT*`, so link offsets past the
limit (and snippets there) must not be trusted."
  id path title aliases anchors links fields text format text-truncated-p)

(defstruct (wiki-corpus (:constructor make-wiki-corpus
                                      (&key root pages index formats)))
  "A scanned page tree plus its built index."
  root pages index formats)

(defstruct (wiki-index (:constructor make-wiki-index
                                     (&key pages by-id by-alias graph issues)))
  "Lookup tables over PAGES plus the derived link graph.

BY-ID maps canonical ids to pages.  BY-ALIAS maps a lower-cased alias to either
one page or a list of pages (ambiguous aliases are kept, not silently won).
GRAPH is a WIKI-LINK-GRAPH derived from the pages; it is a cache and can be
rebuilt from PAGES at any time.  ISSUES records indexing problems that used to
be silent: currently `(:kind :slug-collision :requested ID :assigned ID :path
PATH)` when two pages slug to the same id and the later one gets a `-2` suffix.
N3: a collision is reported, not quietly renamed."
  pages by-id by-alias graph issues)

(defstruct (wiki-backlink (:constructor make-wiki-backlink
                                        (&key source-page source-anchor
                                          target-page target-anchor link)))
  "One resolved (or unresolved) link occurrence.

SOURCE-ANCHOR is the anchor containing the link start in the source page (NIL
for page-level).  TARGET-PAGE is NIL for an unresolved target; TARGET-ANCHOR is
the raw `#anchor` string when the link wrote one.  LINK is the original
WIKI-LINK (raw target, label, start/end).  Every occurrence is kept: linking the
same target three times from one page gives three records."
  source-page source-anchor target-page target-anchor link)

(defstruct (wiki-link-graph (:constructor %make-wiki-link-graph
                                          (&key forward reverse reverse-anchor
                                            unresolved)))
  "Derived adjacency tables for a WIKI-INDEX.

FORWARD maps source page id -> list of WIKI-BACKLINK.  REVERSE maps target page
id -> list of WIKI-BACKLINK (page level, including links whose anchor is
missing).  REVERSE-ANCHOR maps (target id . anchor id) -> list.  UNRESOLVED maps
the raw target string -> list of WIKI-BACKLINK with TARGET-PAGE NIL."
  forward reverse reverse-anchor unresolved)

;;; ---------------------------------------------------------------------------
;;; Paths
;;; ---------------------------------------------------------------------------

(defun wiki-relative-path (root path)
  "Return PATH relative to ROOT as a `/`-separated string.

ROOT and PATH may be pathnames or strings.  A relative PATH is resolved against
ROOT.  The result never starts with a slash."
  (let* ((root (uiop:ensure-directory-pathname
                (truename (if (pathnamep root)
                              root
                              (uiop:parse-native-namestring root)))))
         (path (truename (if (pathnamep path)
                             path
                             (uiop:parse-native-namestring path))))
         (enough (uiop:enough-pathname path root))
         (text (substitute #\/ #\\
                           (uiop:native-namestring enough))))
    text))

(defparameter *wiki-page-extensions*
  '("md" "markdown" "eikon" "eik")
  "Extensions the wiki strips when deriving page ids.

A bare dot is not enough: OCR titles often contain `Vol. 1`, and stripping at
that dot silently truncates the id (`...-vol` instead of `...-vol-1`).")

(defun wiki-strip-extension (path)
  "Strip a known page extension from the relative PATH string."
  (let* ((dot (position #\. path :from-end t))
         (slash (position #\/ path :from-end t))
         (extension (and dot (subseq path (1+ dot)))))
    (if (and dot
             (or (null slash) (> dot slash))
             (member (string-downcase extension) *wiki-page-extensions*
                     :test #'string=))
        (subseq path 0 dot)
        path)))

;;; ---------------------------------------------------------------------------
;;; Slugs and ids
;;; ---------------------------------------------------------------------------

(defun wiki-cjk-char-p (character)
  "True for the CJK ranges the corpus actually uses.

SBCL's ALPHA-CHAR-P already covers most of these; the explicit ranges keep the
slug rules stable across Unicode tables."
  (let ((code (char-code character)))
    (or (<= #x3400 code #x4DBF)
        (<= #x4E00 code #x9FFF)
        (<= #xF900 code #xFAFF)
        (<= #x3040 code #x30FF)
        (<= #xAC00 code #xD7AF))))

(defun wiki-slug (text)
  "Turn TEXT into a stable lowercase slug.

Whitespace and punctuation collapse to one `-`; CJK characters are preserved.
An empty result becomes `page` so a page always has an id."
  (let ((out (make-string-output-stream))
        (pending-hyphen nil)
        (started nil))
    (loop for character across (string-downcase (string text))
          do (cond ((or (alphanumericp character)
                        (alpha-char-p character)
                        (wiki-cjk-char-p character))
                    (when (and pending-hyphen started)
                      (write-char #\- out))
                    (write-char character out)
                    (setf pending-hyphen nil
                          started t))
                   (t
                    (when started
                      (setf pending-hyphen t)))))
    (let ((result (get-output-stream-string out)))
      (if (zerop (length result)) "page" result))))

(defun wiki-path-id (relative-path)
  "Canonical page id for RELATIVE-PATH.

The path without its extension is already unique inside one corpus, so it is the
primary key.  Backslashes are normalized and each segment is slugged; `/` is
kept so ids remain readable (`math/calculus/zorich`)."
  (let* ((without-extension (wiki-strip-extension relative-path))
         (segments (uiop:split-string without-extension :separator '(#\/))))
    (format nil "~{~a~^/~}" (mapcar #'wiki-slug segments))))

(defun wiki-path-title (relative-path)
  "Fallback title: the filename without extension."
  (let* ((name (car (last (uiop:split-string relative-path :separator '(#\/)))))
         (base (or (pathname-name (uiop:parse-native-namestring name)) name)))
    (string base)))

(defun wiki-page-anchor (page id)
  "Find anchor ID in PAGE; NIL when absent.  IDs are compared literally."
  (find id (wiki-page-anchors page)
        :key #'wiki-anchor-id :test #'string=))

(defun wiki-anchor-at-offset (page offset)
  "The last anchor in PAGE whose START is <= OFFSET, or NIL.

Anchors are stored in document order; a link belongs to the heading it appears
under.  Anchors without START (old records) never match."
  (when (and page offset)
    (let ((result nil))
      (dolist (anchor (wiki-page-anchors page) result)
        (when (and (wiki-anchor-start anchor)
                   (<= (wiki-anchor-start anchor) offset))
          (setf result anchor))))))

(defun wiki-anchor-before (page offset)
  "The last anchor in PAGE whose START is strictly < OFFSET, or NIL."
  (when (and page offset)
    (let ((result nil))
      (dolist (anchor (wiki-page-anchors page) result)
        (when (and (wiki-anchor-start anchor)
                   (< (wiki-anchor-start anchor) offset))
          (setf result anchor))))))

(defun wiki-page-plain-text (page)
  "The page text; kept as a function so callers do not reach into the struct."
  (wiki-page-text page))
