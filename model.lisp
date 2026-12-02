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
                                      (&key id title level (kind :heading))))
  "One addressable position in a page.

KIND is :heading for a document heading, :page for an OCR page marker
(`#p-N`), or :explicit for a `:id` attribute."
  id title level kind)

(defstruct (wiki-link (:constructor make-wiki-link
                                    (&key raw target anchor label start end)))
  "A semantic link found in a page's text.

TARGET is the page name/path part, ANCHOR the optional fragment, LABEL the
optional display text.  START/END are character offsets in PAGE-TEXT."
  raw target anchor label start end)

(defstruct (wiki-page (:constructor make-wiki-page
                                    (&key id path title aliases anchors links
                                          fields text (format :eikon))))
  "One wiki page.

ID is the canonical lookup key; TITLE is what humans see.  ALIASES are
additional lookup keys (title slug, filename, explicit aliases).  LINKS are
unresolved targets; resolution needs the whole index."
  id path title aliases anchors links fields text format)

(defstruct (wiki-corpus (:constructor make-wiki-corpus
                                      (&key root pages index formats)))
  "A scanned page tree plus its built index."
  root pages index formats)

(defstruct (wiki-index (:constructor make-wiki-index
                                     (&key pages by-id by-alias)))
  "Lookup tables over PAGES.

BY-ID maps canonical ids to pages.  BY-ALIAS maps a lower-cased alias to either
one page or a list of pages (ambiguous aliases are kept, not silently won)."
  pages by-id by-alias)

;;; ---------------------------------------------------------------------------
;;; Paths
;;; ---------------------------------------------------------------------------

(defun wiki-relative-path (root path)
  "Return PATH relative to ROOT as a `/`-separated string.

ROOT and PATH may be pathnames or strings.  A relative PATH is resolved against
ROOT.  The result never starts with a slash."
  (let* ((root (uiop:ensure-directory-pathname
                (if (pathnamep root)
                    root
                    (uiop:parse-native-namestring root))))
         (path (uiop:ensure-absolute-pathname
                (if (pathnamep path)
                    path
                    (uiop:parse-native-namestring path))
                root))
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

(defun wiki-page-plain-text (page)
  "The page text; kept as a function so callers do not reach into the struct."
  (wiki-page-text page))
