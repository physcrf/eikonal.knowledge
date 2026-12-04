;;;; eikonal.wiki — bridge from wiki pages to RAG chunks.
;;;;
;;;; This is an optional system: the wiki core stays independent of retrieval.
;;;; A page becomes a sequence of section chunks, each carrying the page id and
;;;; the nearest page/heading anchor as its citation.
(cl:defpackage #:eikonal.wiki.rag
  (:use #:common-lisp #:eikonal.wiki #:eikonal.rag)
  (:export
   #:wiki-page-sections
   #:wiki-page->rag-chunks
   #:wiki-corpus->rag-index
   #:build-rag-index-from-directory
   #:rag-answer-elements
   #:rag-answer-eikon-string
   #:rag-answer-metrics
   #:citation-file
   #:validate-citation
   #:validate-answer-citations
   #:default-rag-index-path
   #:rag-index-status))

(cl:in-package #:eikonal.wiki.rag)

(defun %section-anchors (page)
  "Page anchors in order, or the first heading, or a synthetic body anchor."
  (let ((pages (remove-if-not
                (lambda (anchor)
                  (or (eq (wiki-anchor-kind anchor) :page)
                      (eql (wiki-anchor-level anchor) 6)))
                (wiki-page-anchors page))))
    (cond (pages pages)
          ((wiki-page-anchors page) (list (first (wiki-page-anchors page))))
          (t (list (make-wiki-anchor :id "body" :title "body"
                                     :level nil :kind :page))))))

(defun wiki-page-sections (page)
  "Split PAGE text at its page anchors; return (ANCHOR . TEXT) pairs.

The converter emits a visible `p. N` heading at each page boundary, so the
anchor title can be located sequentially in the text without extra offsets."
  (let* ((text (wiki-page-text page))
         (anchors (%section-anchors page))
         (starts '())
         (position 0))
    (dolist (anchor anchors)
      (let ((found (search (or (wiki-anchor-title anchor) "")
                           text :start2 position)))
        (when found
          (push (cons anchor found) starts)
          (setf position found))))
    (setf starts (nreverse starts))
    (if (null starts)
        (list (cons (first anchors) text))
        (loop for tail on starts
              for (anchor . start) = (car tail)
              for next = (cadr tail)
              collect (cons anchor
                            (subseq text start
                                    (if next (cdr next) (length text))))))))

(defun wiki-page->rag-chunks (page &key (max-chars 1200))
  "Turn PAGE into RAG-CHUNKs, one section at a time."
  (let ((chunks '()))
    (dolist (section (wiki-page-sections page))
      (dolist (chunk (rag-chunk-document
                      (cdr section)
                      :source (wiki-page-id page)
                      :title (wiki-page-title page)
                      :anchor (wiki-anchor-id (car section))
                      :metadata (list :path (wiki-page-path page))
                      :max-chars max-chars))
        (setf (rag-chunk-anchor chunk) (wiki-anchor-id (car section)))
        (push chunk chunks)))
    (nreverse chunks)))

(defun %source-book-path (page)
  "Page path with the `sources/<library>/` prefix removed, or NIL."
  (let ((path (wiki-page-path page)))
    (when (and (search "sources/" path)
               (plusp (length path)))
      (let* ((rest (subseq path (length "sources/")))
             (slash (position #\/ rest)))
        (if slash (subseq rest (1+ slash)) rest)))))

(defun %alias-page-p (page dedupe-map)
  (when dedupe-map
    (let ((path (%source-book-path page)))
      (when path
        (dedupe-alias-p dedupe-map
                        (format nil "~a.md"
                                (wiki-strip-extension path)))))))

(defun wiki-corpus->rag-chunks (corpus &key (max-chars 1200) (dedupe-map nil))
  "All RAG chunks for CORPUS, in page order.

DEDUPE-MAP excludes alias books, so the index does not return two copies of the
same edition."
  (let ((chunks '()))
    (dolist (page (wiki-corpus-pages corpus))
      (unless (%alias-page-p page dedupe-map)
        (setf chunks (nconc chunks (wiki-page->rag-chunks
                                    page :max-chars max-chars)))))
    chunks))

(defun wiki-corpus->rag-index (corpus &key (max-chars 1200) embedder
                                         (dedupe-map nil))
  "Build a flat RAG-INDEX over every page in CORPUS."
  (rag-build-index (wiki-corpus->rag-chunks corpus :max-chars max-chars
                                                  :dedupe-map dedupe-map)
                   :embedder embedder))

(defun wiki-corpus->rag-inverted-index (corpus &key (max-chars 1200) embedder
                                                 (dedupe-map nil))
  "Build a postings-based RAG-INVERTED-INDEX over every page in CORPUS."
  (rag-build-inverted-index (wiki-corpus->rag-chunks corpus
                                                    :max-chars max-chars
                                                    :dedupe-map dedupe-map)
                            :embedder embedder))

(defun build-rag-index-from-directory (directory &key (max-chars 1200)
                                                  (formats '("eikon"))
                                                  (full-text nil)
                                                  (kind :flat)
                                                  (dedupe-map nil)
                                                  embedder)
  "Scan DIRECTORY as a wiki corpus and build its RAG index.

FULL-TEXT disables the navigation text limit; KIND is :flat or :inverted."
  (let* ((corpus (scan-corpus directory :formats formats
                                         :full-text full-text))
         (chunks (wiki-corpus->rag-chunks corpus :max-chars max-chars
                                                :dedupe-map dedupe-map)))
    (if (eq kind :inverted)
        (rag-build-inverted-index chunks :embedder embedder)
        (rag-build-index chunks :embedder embedder))))


;;; ---------------------------------------------------------------------------
;;; P6: virtual answer pages and metrics
;;; ---------------------------------------------------------------------------

(defun %form (object)
  (with-output-to-string (out) (prin1 object out)))

(defun %answer-heading (title level id)
  (format nil "(eikonal.base:block-page :heading (list ~s) :attributes (list :heading-level ~d :id ~s))"
          title level id))

(defun rag-answer-elements (answer)
  "Build `.eikon` page elements for ANSWER (a `rag-ask` plist).

The result is a read-only virtual page: query, hits with snippets, and one
hyperlink object per citation (`wiki:source#anchor`).  It contains no generated
prose, so it can be shown before/without a model answer."
  (let ((elements (list (%answer-heading "RAG answer" 1 "answer")
                        (%form (format nil "Query: ~a" (getf answer :query)))
                        :line)))
    (dolist (citation (getf answer :citations))
      (let* ((index (getf citation :index))
             (title (or (getf citation :title) (getf citation :source)))
             (source (getf citation :source))
             (anchor (or (getf citation :anchor) "body")))
        (push (%answer-heading (format nil "[~d] ~a" index title)
                               2 (format nil "hit-~d" index))
              elements)
        (push (format nil "(eikonal.hyperlink:hyperlink ~s ~s)"
                      "Source" (format nil "wiki:~a#~a" source anchor))
              elements)
        (push :line elements)))
    (nreverse elements)))

(defun rag-answer-eikon-string (answer)
  "Render ANSWER as a complete v1 `.eikon` page string."
  (with-output-to-string (out)
    (format out ";;; eikonal-version: 1~%")
    (format out ";;; eikonal-requires: eikonal.hyperlink~%")
    (format out ";;; eikonal-title: RAG: ~a~%" (getf answer :query))
    (format out ";;; eikonal-style: generic~%")
    (format out ";;; eikonal-read-only: t~%")
    (format out "(eikonal.base:document~%")
    (dolist (element (rag-answer-elements answer))
      (format out "  ~a~%" element))
    (format out ")~%")))

(defun rag-answer-metrics (answer)
  "Small P6 metrics plist for one answer."
  (let* ((hits (getf answer :hits))
         (citations (getf answer :citations))
         (sources (remove-duplicates
                   (mapcar (lambda (citation) (getf citation :source))
                           citations)
                   :test #'equal)))
    (list :query (getf answer :query)
          :hits (length hits)
          :citations (length citations)
          :sources (length sources)
          :context-chars (length (or (getf answer :context) ""))
          :has-context-p (plusp (length (or (getf answer :context) ""))))))


;;; ---------------------------------------------------------------------------
;;; N2: default index precondition / scope
;;; ---------------------------------------------------------------------------

(defun default-rag-index-path ()
  "The saved index `M-x rag-ask-page` loads: `<wiki>/corpus/rag-index.sexp`."
  (merge-pathnames "corpus/rag-index.sexp"
                   (asdf:system-source-directory "eikonal.wiki")))

(defun rag-index-status (&key path (load-p nil))
  "Describe the saved index at PATH (default: CORPUS/RAG-INDEX.SEXP).

Answers a plist with :PATH :EXISTS-P :SIZE :CHUNKS :SOURCE-CHUNKS :SCOPE
(:navigation / :sources / :mixed), :STALE-P (index older than the corpus
directory), :INDEX-MTIME and, when LOAD-P is true, :INDEX.  The UI uses it to
report *why* a query cannot run (no index vs stale navigation-only index)
instead of returning empty hits."
  (let* ((path (or path (default-rag-index-path)))
         (corpus-root (merge-pathnames
                       "corpus/"
                       (asdf:system-source-directory "eikonal.wiki")))
         (exists-p (and (probe-file path) t))
         (index-mtime (and exists-p (ignore-errors (file-write-date path))))
         (corpus-mtime (and (probe-file corpus-root)
                            (ignore-errors (file-write-date corpus-root))))
         (size (and exists-p
                    (with-open-file (in path :element-type '(unsigned-byte 8))
                      (file-length in))))
         (index (and exists-p (ignore-errors (rag-load-index path))))
         (chunks (and index (rag-index-count index)))
         (source-chunks
           (and index
                (count-if (lambda (chunk)
                            (let ((source (rag-chunk-source chunk)))
                              (and source
                                   (>= (length source) 8)
                                   (string-equal "sources/" source :end2 8))))
                          (rag-index-chunks index)))))
    (list :path path
          :exists-p exists-p
          :size size
          :index-mtime index-mtime
          :corpus-mtime corpus-mtime
          :stale-p (and exists-p index-mtime corpus-mtime
                        (< index-mtime corpus-mtime))
          :chunks chunks
          :source-chunks source-chunks
          :scope (cond ((null index) nil)
                       ((zerop (or source-chunks 0)) :navigation)
                       ((= source-chunks chunks) :sources)
                       (t :mixed))
          :index (and load-p index))))

;;; ---------------------------------------------------------------------------
;;; Citation validation
;;; ---------------------------------------------------------------------------

(defun citation-file (path)
  "Resolve a citation path to an `.eikon` file under corpus/."
  (let* ((root (merge-pathnames "corpus/"
                                (asdf:system-source-directory "eikonal.wiki")))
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

(defun validate-citation (citation)
  "Check that CITATION's source file and anchor exist.

Returns a plist with :index, :source, :anchor, :status (:ok / :missing-source /
:missing-anchor), and :file when found."
  (let* ((source (getf citation :source))
         (anchor (or (getf citation :anchor) "body"))
         (file (and (getf citation :path)
                    (citation-file (getf citation :path)))))
    (cond
      ((null file)
       (list :index (getf citation :index) :source source :anchor anchor
             :status :missing-source))
      ((ignore-errors
         (wiki-page-anchor (parse-eikon-page file) anchor))
       (list :index (getf citation :index) :source source :anchor anchor
             :status :ok :file (namestring file)))
      (t
       (list :index (getf citation :index) :source source :anchor anchor
             :status :missing-anchor :file (namestring file))))))

(defun validate-answer-citations (answer)
  "Validate every citation in ANSWER; returns a list of status plists."
  (mapcar #'validate-citation (getf answer :citations)))
