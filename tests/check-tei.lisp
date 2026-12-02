;;;; eikonal.rag — TEI client tests with an injected transport.
(cl:defpackage #:eikonal.rag.tei.tests
  (:use #:common-lisp #:eikonal.rag #:eikonal.rag.tei)
  (:export #:run-tests))
(cl:in-package #:eikonal.rag.tei.tests)

(defvar *checks* 0)
(defvar *failures* 0)

(defun check-true (value control &rest arguments)
  (incf *checks*)
  (unless value
    (incf *failures*)
    (format t "~&FAIL ")
    (apply #'format t control arguments)
    (terpri)))

(defun check-equal (expected actual control &rest arguments)
  (incf *checks*)
  (unless (equal expected actual)
    (incf *failures*)
    (format t "~&FAIL " )
    (apply #'format t control arguments)
    (format t "~%  expected: ~s~%  actual:   ~s~%" expected actual)))

(defun mock-embeddings (url body)
  (declare (ignore body))
  (assert (search "/v1/embeddings" url))
  "{\"data\":[{\"embedding\":[0.1,0.2,0.3]}]}")

(defun mock-rerank (url body)
  (declare (ignore body))
  (assert (search "/rerank" url))
  "{\"results\":[{\"index\":0,\"relevance_score\":0.25},{\"index\":1,\"relevance_score\":0.75}]}")

(let ((embedding (tei-embed "http://model" "hello"
                            :transport #'mock-embeddings)))
  (check-equal 3 (length embedding) "embedding length")
  (check-true (< (abs (- (aref embedding 0) 0.1d0)) 1d-6) "first value")
  (check-true (< (abs (- (aref embedding 1) 0.2d0)) 1d-6) "second value"))

(let ((scores (tei-rerank "http://model" "q" '("a" "b")
                          :transport #'mock-rerank)))
  (check-equal '((0 . 0.25) (1 . 0.75)) scores "rerank scores"))

(let* ((chunks (list (make-rag-chunk :id "a" :source "a" :anchor "p-1"
                                     :title "A" :text "alpha" :ordinal 0)
                     (make-rag-chunk :id "b" :source "b" :anchor "p-2"
                                     :title "B" :text "beta" :ordinal 0)))
       (hits (mapcar (lambda (chunk)
                       (make-rag-hit :chunk chunk :score 1.0
                                     :source (rag-chunk-source chunk)
                                     :anchor (rag-chunk-anchor chunk)
                                     :title (rag-chunk-title chunk)))
                     chunks))
       (reranked (rag-rerank-hits hits "q"
                                  (lambda (query texts)
                                    (declare (ignore query texts))
                                    '((0 . 0.2) (1 . 0.9))))))
  (check-equal '("b" "a")
               (mapcar (lambda (hit) (rag-chunk-id (rag-hit-chunk hit)))
                       reranked)
               "rerank order"))

(defun run-tests ()
  (format t "~&eikonal.rag TEI: ~d checks" *checks*)
  (if (zerop *failures*)
      (progn (format t ", all passed.~%") t)
      (progn (format t ", ~d failed.~%" *failures*) nil)))
