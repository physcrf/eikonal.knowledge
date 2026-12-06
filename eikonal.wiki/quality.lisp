;;;; eikonal.wiki — deterministic quality checks for the OCR evidence layer.
;;;;
;;;; P2 starts with structural invariants that need no second source: page
;;;; counts, per-page character distribution, duplicate lines, and LaTeX
;;;; delimiter balance.  Coverage OCR and model triage are separate steps and
;;;; deliberately not guessed here.
(cl:in-package #:eikonal.wiki)

(defstruct (quality-report (:constructor make-quality-report
                                        (&key source title pages expected-pages
                                              min-chars max-chars mean-chars
                                              empty-pages duplicate-line-ratio
                                              latex-balanced-p brace-balanced-p
                                              issues trust)))
  source title pages expected-pages min-chars max-chars mean-chars
  empty-pages duplicate-line-ratio latex-balanced-p brace-balanced-p
  issues trust)

(defparameter *quality-empty-page-chars* 10)
(defparameter *quality-duplicate-threshold* 0.05)
(defparameter *quality-page-delta* 0.10)

(defun %count-substring (needle text)
  (loop with start = 0
        for found = (search needle text :start2 start)
        while found
        count 1
        do (setf start (+ found (length needle)))))

(defun %split-pages (text)
  (let ((pages '())
        (start 0)
        (marker "<--- Page Split --->"))
    (loop for found = (search marker text :start2 start)
          while found
          do (push (subseq text start found) pages)
             (setf start (+ found (length marker))))
    (push (subseq text start) pages)
    (nreverse pages)))

(defun %page-char-counts (pages)
  (mapcar (lambda (page)
            (length (remove-if (lambda (character)
                                 (member character '(#\Space #\Tab #\Newline #\Return)
                                         :test #'char=))
                               page)))
          pages))

(defun %duplicate-line-ratio (text)
  (let* ((lines (remove-if (lambda (line)
                             (< (length (string-trim '(#\Space #\Tab) line)) 20))
                           (uiop:split-string text :separator '(#\Newline))))
         (total (length lines))
         (seen (make-hash-table :test #'equal))
         (duplicates 0))
    (dolist (line lines)
      (let ((key (string-trim '(#\Space #\Tab) line)))
        (if (gethash key seen)
            (incf duplicates)
            (setf (gethash key seen) t))))
    (if (zerop total) 0.0 (/ (float duplicates) total))))

(defun %count-delimiter (text delimiter &key (start 0))
  "Count DELIMITER occurrences, ignoring escaped `\\delimiter`."
  (loop with position = start
        with count = 0
        for found = (search delimiter text :start2 position)
        while found
        do (let ((escaped (and (plusp found)
                               (char= (char text (1- found)) #\\))))
             (unless escaped (incf count))
             (setf position (+ found (length delimiter))))
        finally (return count)))

(defun %latex-balance (text)
  (let ((dollars (loop for character across text
                       for index from 0
                       count (and (char= character #\$)
                                  (or (zerop index)
                                      (not (char= (char text (1- index)) #\\))))))
        (lefts (%count-delimiter text "\\left"))
        (rights (%count-delimiter text "\\right"))
        (begins (%count-delimiter text "\\begin{"))
        (ends (%count-delimiter text "\\end{"))
        (open-braces (%count-delimiter text "{"))
        (close-braces (%count-delimiter text "}")))
    (values (and (evenp dollars)
                 (= lefts rights)
                 (= begins ends))
            (and (= open-braces close-braces)))))

(defun %quality-trust (pages empty-pages duplicate-ratio latex-ok braces-ok
                       expected-pages)
  "Trust tier from structural invariants.

LaTeX/brace imbalance is reported as a diagnostic but does not downgrade a book
on its own: OCR prose contains literal braces and broken `$` runs in nearly every
file, and a boolean would mark the whole corpus suspect.  Page-count mismatch
and duplicate/empty pages are the signals that actually distinguish a bad
conversion.
"
  (let ((severe (or (zerop pages)
                    (and expected-pages
                         (> (abs (- pages expected-pages))
                            (max 5 (round (* expected-pages 0.20))))))))
    (cond (severe :broken)
          ((or (> empty-pages (max 2 (round (* pages 0.02))))
               (> duplicate-ratio 0.20))
           :suspect)
          (t :single-source))))

(defun check-markdown-quality (path &key title expected-pages)
  "Run deterministic structural checks on one OCR Markdown file."
  (let* ((text (uiop:read-file-string path :external-format :utf-8))
         (pages (%split-pages text))
         (counts (%page-char-counts pages))
         (page-count (length pages))
         (empty-pages (count-if (lambda (count)
                                  (< count *quality-empty-page-chars*))
                                counts))
         (duplicate-ratio (%duplicate-line-ratio text))
         (issues '()))
    (multiple-value-bind (latex-ok braces-ok) (%latex-balance text)
      (when (plusp empty-pages)
        (push (format nil "~d nearly empty page(s)" empty-pages) issues))
      (when (> duplicate-ratio *quality-duplicate-threshold*)
        (push (format nil "duplicate line ratio ~,2f" duplicate-ratio) issues))
      (unless latex-ok
        (push "unbalanced LaTeX delimiters" issues))
      (unless braces-ok
        (push "unbalanced braces" issues))
      (when (and expected-pages
                 (> (abs (- page-count expected-pages))
                    (max 5 (round (* expected-pages *quality-page-delta*)))))
        (push (format nil "page count ~d vs expected ~d"
                      page-count expected-pages)
              issues))
      (make-quality-report
       :source path
       :title (or title (file-namestring path))
       :pages page-count
       :expected-pages expected-pages
       :min-chars (if counts (reduce #'min counts) 0)
       :max-chars (if counts (reduce #'max counts) 0)
       :mean-chars (if counts
                       (/ (float (reduce #'+ counts)) (length counts))
                       0.0)
       :empty-pages empty-pages
       :duplicate-line-ratio duplicate-ratio
       :latex-balanced-p latex-ok
       :brace-balanced-p braces-ok
       :issues (nreverse issues)
       :trust (%quality-trust page-count empty-pages duplicate-ratio
                              latex-ok braces-ok expected-pages)))))

(defun check-book-quality (book readme-root)
  "Check one OCR-BOOK against its source file and README page count."
  (let ((source (merge-pathnames (catalog-book-path book) readme-root)))
    (if (probe-file source)
        (check-markdown-quality source
                                :title (catalog-book-title book)
                                :expected-pages (catalog-book-pages book))
        (make-quality-report :source source
                             :title (catalog-book-title book)
                             :pages 0
                             :expected-pages (catalog-book-pages book)
                             :trust :broken
                             :issues (list "source file is missing")))))

(defun check-catalog-index (index &key (limit nil))
  "Check every book in INDEX; return the reports."
  (let ((books (catalog-index-books index))
        (reports '()))
    (when limit (setf books (subseq books 0 (min limit (length books)))))
    (dolist (book books)
      (push (check-book-quality book (catalog-index-root index)) reports))
    (nreverse reports)))

(defun quality-summary (reports)
  "Count reports by trust tier."
  (let ((summary (make-hash-table :test #'equal)))
    (dolist (report reports)
      (incf (gethash (quality-report-trust report) summary 0)))
    summary))

(defun quality-report-sexp (report)
  (list :source (namestring (quality-report-source report))
        :title (quality-report-title report)
        :pages (quality-report-pages report)
        :expected-pages (quality-report-expected-pages report)
        :min-chars (quality-report-min-chars report)
        :max-chars (quality-report-max-chars report)
        :mean-chars (quality-report-mean-chars report)
        :empty-pages (quality-report-empty-pages report)
        :duplicate-line-ratio (quality-report-duplicate-line-ratio report)
        :latex-balanced-p (quality-report-latex-balanced-p report)
        :brace-balanced-p (quality-report-brace-balanced-p report)
        :issues (quality-report-issues report)
        :trust (quality-report-trust report)))

(defun write-quality-report (reports path)
  "Write REPORTS as a format-1 plist snapshot."
  (ensure-directories-exist path)
  (with-open-file (out path :direction :output :if-exists :supersede
                            :if-does-not-exist :create
                            :external-format :utf-8)
    (let ((*print-pretty* t)
          (*print-case* :downcase))
      (prin1 (list :format 1
                   :generated (get-universal-time)
                   :reports (mapcar #'quality-report-sexp reports))
             out)
      (terpri out)))
  path)
