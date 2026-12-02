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
   #:build-rag-index-from-directory))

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
                      :max-chars max-chars))
        (setf (rag-chunk-anchor chunk) (wiki-anchor-id (car section)))
        (push chunk chunks)))
    (nreverse chunks)))

(defun wiki-corpus->rag-index (corpus &key (max-chars 1200) embedder)
  "Build a RAG-INDEX over every page in CORPUS."
  (let ((chunks '()))
    (dolist (page (wiki-corpus-pages corpus))
      (setf chunks (nconc chunks (wiki-page->rag-chunks
                                  page :max-chars max-chars))))
    (rag-build-index chunks :embedder embedder)))

(defun build-rag-index-from-directory (directory &key (max-chars 1200)
                                                  (formats '("eikon"))
                                                  embedder)
  "Scan DIRECTORY as a wiki corpus and build its RAG index."
  (wiki-corpus->rag-index (scan-corpus directory :formats formats)
                          :max-chars max-chars
                          :embedder embedder))
