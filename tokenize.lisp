;;;; eikonal.rag — tokenizer.
;;;;
;;;; Latin text splits on non-alphanumerics.  CJK text is indexed as both
;;;; unigrams and bigrams: bigrams give useful phrase discrimination without a
;;;; dictionary, and unigrams keep single-character queries usable.
(cl:in-package #:eikonal.rag)

(define-condition rag-error (error)
  ((message :initarg :message :reader rag-error-message))
  (:report (lambda (condition stream)
             (format stream "~a" (rag-error-message condition)))))

(defun %cjk-char-p (character)
  (let ((code (char-code character)))
    (or (<= #x3400 code #x4DBF)
        (<= #x4E00 code #x9FFF)
        (<= #xF900 code #xFAFF)
        (<= #x3040 code #x30FF)
        (<= #xAC00 code #xD7AF))))

(defun %latin-char-p (character)
  (and (not (%cjk-char-p character))
       (or (alphanumericp character)
           (alpha-char-p character))))

(defun rag-tokenize (text)
  "Tokenize TEXT into a list of lowercase tokens.

Latin/digit runs become one token.  Each CJK character becomes a unigram and,
when it is followed by another CJK character, a bigram.  Punctuation and
whitespace are separators."
  (let ((tokens '())
        (length (length text))
        (index 0))
    (loop while (< index length)
          do (let ((character (char text index)))
               (cond
                 ((%latin-char-p character)
                  (let ((end index))
                    (loop while (and (< end length)
                                     (%latin-char-p (char text end)))
                          do (incf end))
                    (push (string-downcase (subseq text index end)) tokens)
                    (setf index end)))
                 ((%cjk-char-p character)
                  (push (string character) tokens)
                  (when (and (< (1+ index) length)
                             (%cjk-char-p (char text (1+ index))))
                    (push (subseq text index (+ index 2)) tokens))
                  (incf index))
                 (t
                  (incf index)))))
    (nreverse tokens)))
