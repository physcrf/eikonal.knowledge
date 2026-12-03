;;;; eikonal.rag — headless test suite.
;;;;
;;;; Run standalone with:
;;;;   sbcl --non-interactive --load tests/run-tests.lisp
;;;; or through ASDF:
;;;;   (asdf:test-system "eikonal.rag")
(cl:defpackage #:eikonal.rag.tests
  (:use #:common-lisp #:eikonal.rag)
  (:export #:run-tests))

(cl:in-package #:eikonal.rag.tests)

(defvar *checks* 0)
(defvar *failures* 0)
(defvar *current-test* nil)

(defun tests-directory ()
  (merge-pathnames "tests/"
                   (asdf:system-source-directory "eikonal.rag")))

(defun temporary-directory ()
  (let ((directory (merge-pathnames "_test-tmp/" (tests-directory))))
    (ensure-directories-exist directory)
    directory))

(defun check-true (value &optional (control "") &rest arguments)
  (incf *checks*)
  (unless value
    (incf *failures*)
    (format t "~&FAIL [~a] " *current-test*)
    (apply #'format t control arguments)
    (terpri))
  value)

(defun check-equal (expected actual &optional (control "") &rest arguments)
  (incf *checks*)
  (unless (equal expected actual)
    (incf *failures*)
    (format t "~&FAIL [~a] " *current-test*)
    (apply #'format t control arguments)
    (format t "~%  expected: ~s~%  actual:   ~s~%" expected actual))
  (equal expected actual))

(defmacro with-test ((name) &body body)
  `(let ((*current-test* ,name))
     (handler-case (progn ,@body)
       (error (condition)
         (incf *failures*)
         (format t "~&ERROR [~a] ~a~%" ,name condition)))))

(defun chunk (id text &key (source id) (anchor "body") (title id))
  (make-rag-chunk :id id :source source :anchor anchor :title title
                  :text text :ordinal 0))

;;; ---------------------------------------------------------------------------
;;; Tests
;;; ---------------------------------------------------------------------------

(with-test ("tokenizer handles Latin and CJK")
  (check-equal '("hello" "世" "世界" "界")
               (rag-tokenize "Hello, 世界!"))
  (check-equal '("alpha" "1" "beta")
               (rag-tokenize "Alpha-1 beta")))

(with-test ("chunker splits on headings and keeps anchors")
  (let* ((text (format nil "# Intro~%~%Alpha beta paragraph.~%~%# Details~%~%Gamma delta paragraph.~%"))
         (chunks (rag-chunk-document text :source "doc")))
    (check-equal 2 (length chunks))
    (check-equal '("intro" "details")
                 (mapcar #'rag-chunk-anchor chunks))
    (check-true (search "Intro" (rag-chunk-text (first chunks)))
                "first chunk keeps its heading")))

(with-test ("chunker's ATX reader stops at six hashes")
  (check-equal "two" (eikonal.rag::%markdown-heading "## two"))
  (check-equal nil (eikonal.rag::%markdown-heading "####### seven")))

(with-test ("chunker enforces max-chars")
  (let ((chunks (rag-chunk-document (make-string 50 :initial-element #\a)
                                    :source "long" :max-chars 10)))
    (check-true (plusp (length chunks)) "long text is split")
    (check-true (every (lambda (chunk) (<= (length (rag-chunk-text chunk)) 10))
                       chunks)
                "every piece fits the budget")))

(let* ((chunks (list (chunk "a" "alpha beta alpha")
                     (chunk "b" "beta gamma")
                     (chunk "c" "delta epsilon")))
       (index (rag-build-index chunks)))
  (with-test ("BM25 ranks the matching chunk first")
    (let ((hits (rag-search-bm25 index "alpha")))
      (check-true hits "query has hits")
      (check-equal "a" (rag-chunk-id (rag-hit-chunk (first hits)))))
    (let ((hits (rag-search-bm25 index "gamma")))
      (check-equal "b" (rag-chunk-id (rag-hit-chunk (first hits)))))
    (let ((hits (rag-search-bm25 index "delta")))
      (check-equal "c" (rag-chunk-id (rag-hit-chunk (first hits))))))

  (with-test ("vector search uses the supplied embedder")
    (let* ((embedder (make-rag-embedder
                      (lambda (text)
                        (if (search "alpha" text)
                            (vector 1.0d0 0.0d0)
                            (vector 0.0d0 1.0d0)))))
           (vector-index (rag-build-index chunks :embedder embedder))
           (hits (rag-search-vector vector-index embedder "alpha")))
      (check-true hits "vector query has hits")
      (check-equal "a" (rag-chunk-id (rag-hit-chunk (first hits))))
      ;; The fused path must still return the same best chunk.
      (let ((fused (rag-search vector-index "alpha" :embedder embedder)))
        (check-equal "a" (rag-chunk-id (rag-hit-chunk (first fused)))))))

  (with-test ("RRF fuses two rankings")
    (let* ((a (make-rag-hit :chunk (first chunks) :score 1.0))
           (b (make-rag-hit :chunk (second chunks) :score 1.0))
           (fused (rag-rrf (list (list a b) (list b a)))))
      (check-equal 2 (length fused))
      (check-true (every (lambda (hit) (plusp (rag-hit-score hit))) fused)
                  "fused scores are positive")))

  (with-test ("snapshot round-trips chunks and search")
    (let* ((path (merge-pathnames "index.sexp" (temporary-directory)))
           (written (rag-save-index index path))
           (loaded (rag-load-index path)))
      (check-true (probe-file written) "snapshot file exists")
      (check-equal (rag-index-total index) (rag-index-total loaded))
      (let ((hits (rag-search-bm25 loaded "gamma")))
        (check-equal "b" (rag-chunk-id (rag-hit-chunk (first hits)))))))

  (with-test ("context is bounded and citations are stable")
    (let* ((hits (rag-search-bm25 index "alpha"))
           (context (rag-context hits :max-chars 80))
           (citations (rag-citations hits)))
      (check-true (search "[1]" context) "context has a citation marker")
      (check-true (<= (length context) 80) "context fits the budget")
      (check-equal 1 (getf (first citations) :index))
      (check-equal "a" (getf (first citations) :source)))))

(with-test ("rag-ask returns context and citations")
  (let* ((chunks (list (chunk "a" "alpha beta alpha")
                       (chunk "b" "beta gamma")))
         (index (rag-build-index chunks))
         (answer (rag-ask index "alpha" :limit 2)))
    (check-equal "alpha" (getf answer :query))
    (check-true (search "[1]" (getf answer :context)) "context marker")
    (check-true (plusp (length (getf answer :citations))) "citations")
    (let ((metrics (rag-answer-set-metrics (list answer))))
      (check-equal 1 (getf metrics :answers))
      (check-equal 1 (getf metrics :with-citations))
      (check-true (plusp (getf metrics :unique-sources)) "sources counted"))))

(defun run-tests ()
  (format t "~&eikonal.rag: ~d checks" *checks*)
  (if (zerop *failures*)
      (progn (format t ", all passed.~%") t)
      (progn (format t ", ~d failed.~%" *failures*) nil)))
