;;;; eikonal.rag — chunks and document chunking.
;;;;
;;;; A chunk is a retrieval unit with a stable citation: SOURCE plus ANCHOR plus
;;;; an ordinal.  Chunking is deliberately simple (paragraphs and Markdown
;;;; headings); the corpus layer can pass explicit anchors when it has better
;;;; structure.
(cl:in-package #:eikonal.rag)

(defstruct (rag-chunk (:constructor make-rag-chunk
                                    (&key id source title anchor text ordinal
                                          metadata)))
  "One retrieval unit.

SOURCE is the document identity (a page id or path), ANCHOR the nearest heading
or page anchor, ORDINAL the position inside the source."
  id source title anchor text ordinal metadata)

(defun %slug (text)
  (let ((out (make-string-output-stream))
        (pending nil)
        (started nil))
    (loop for character across (string-downcase (string text))
          do (cond ((or (alphanumericp character)
                        (alpha-char-p character)
                        (%cjk-char-p character))
                    (when (and pending started)
                      (write-char #\- out))
                    (write-char character out)
                    (setf pending nil
                          started t))
                   (t
                    (when started (setf pending t)))))
    (let ((result (get-output-stream-string out)))
      (if (zerop (length result)) "section" result))))

(defun %markdown-heading (line)
  "Return the heading title when LINE is an ATX heading.

CommonMark allows one to six `#' characters; seven or more is plain text."
  (let ((level 0))
    (loop while (and (< level (length line))
                     (char= (char line level) #\#))
          do (incf level))
    (when (and (plusp level) (<= level 6)
               (< level (length line))
               (member (char line level) '(#\Space #\Tab) :test #'char=))
      (string-trim '(#\Space #\Tab) (subseq line level)))))

(defun %split-paragraphs (text)
  "Split TEXT on blank lines, keeping each paragraph as one string."
  (let ((paragraphs '())
        (current '()))
    (labels ((flush ()
               (when current
                 (push (format nil "~{~a~^~%~}" (nreverse current)) paragraphs)
                 (setf current '()))))
      (dolist (line (uiop:split-string text :separator '(#\Newline)))
        (if (zerop (length (string-trim '(#\Space #\Tab #\Return) line)))
            (flush)
            (push line current)))
      (flush))
    (nreverse paragraphs)))

(defun %split-long (text max-chars)
  "Hard-split TEXT into pieces of at most MAX-CHARS characters."
  (if (<= (length text) max-chars)
      (list text)
      (loop for start from 0 below (length text) by max-chars
            collect (subseq text start (min (length text) (+ start max-chars))))))

(defun rag-chunk-document (text &key source (title source) anchor
                                  (max-chars 1200) metadata)
  "Split TEXT into RAG-CHUNKs.

Markdown headings update the anchor of following paragraphs.  Paragraphs longer
than MAX-CHARS are hard-split so every chunk fits the embedding budget."
  (let ((chunks '())
        (ordinal 0)
        (current-anchor (or anchor "body"))
        (current-title title)
        (current-text (make-string-output-stream)))
    (labels ((emit ()
               (let ((body (string-trim '(#\Space #\Tab #\Newline)
                                        (get-output-stream-string
                                         current-text))))
                 (unless (zerop (length body))
                   (dolist (piece (%split-long body max-chars))
                     (let ((piece (string-trim '(#\Space #\Tab #\Newline)
                                               piece)))
                       (unless (zerop (length piece))
                         (push (make-rag-chunk
                                :id (format nil "~a#~d" (or source "document")
                                            ordinal)
                                :source (or source "document")
                                :title current-title
                                :anchor current-anchor
                                :text piece
                                :ordinal ordinal
                                :metadata metadata)
                               chunks)
                         (incf ordinal))))))))
      (dolist (paragraph (%split-paragraphs text))
        (let ((heading (%markdown-heading paragraph)))
          (when heading
            ;; Flush the previous section before the heading changes the
            ;; citation identity of the following text.
            (emit)
            (setf current-anchor (%slug heading)
                  current-title heading)))
        (write-string paragraph current-text)
        (terpri current-text))
      (emit))
    (nreverse chunks)))
