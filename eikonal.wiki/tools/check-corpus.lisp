;;;; eikonal.wiki — real-corpus smoke and baseline probe.
;;;;
;;;; Scans the committed `corpus/` navigation tree (888 pages, no mocks) and
;;;; reports page/link/unresolved/anchor/orphan counts against
;;;; `tools/corpus-baseline.sexp`.  Drift is reported, never silently accepted;
;;;; it is a probe, not a gate, so the exit status stays 0 unless
;;;; EIKONAL_CORPUS_STRICT=1 is set.
;;;;
;;;;   make corpus-check
;;;;   EIKONAL_CORPUS_STRICT=1 make corpus-check     # exit 1 on drift
;;;;   EIKONAL_CORPUS_BASELINE_UPDATE=1 make corpus-check   # rewrite baseline
;;;;
;;;; The evidence layer (`corpus/sources/`, 408 converted books) is gitignored
;;;; generated data.  When it is absent, links to `sources/...` are expected
;;;; unresolved; the baseline records how many so a missing layer cannot be
;;;; mistaken for a parser bug.
(cl:in-package #:cl-user)

(require :asdf)

(defun wiki-call (name &rest arguments)
  (apply (symbol-function (find-symbol name "EIKONAL.WIKI")) arguments))

(defparameter *baseline-name* "tools/corpus-baseline.sexp")

(defun env-true-p (name)
  (let ((value (uiop:getenv name)))
    (and value
         (member (string-downcase (string-trim '(#\Space #\Tab) value))
                 '("1" "t" "true" "yes") :test #'string=))))

(defun count-if* (predicate sequence)
  (count-if predicate sequence))

(defun unresolved-source-p (target)
  (and target
       (>= (length target) 8)
       (string-equal "sources/" target :end2 8)))

(defun corpus-stats (corpus)
  "Return a plist of the numbers the baseline tracks."
  (let* ((index (wiki-call "WIKI-CORPUS-INDEX" corpus))
         (pages (wiki-call "WIKI-INDEX-PAGES" index))
         (link-count (loop for page in pages
                           sum (length (wiki-call "WIKI-PAGE-LINKS" page))))
         (unresolved (wiki-call "WIKI-UNRESOLVED-LINKS" index))
         (broken (wiki-call "WIKI-BROKEN-LINKS" index))
         (unresolved-sources
           (count-if* (lambda (backlink)
                        (unresolved-source-p
                         (wiki-call "WIKI-LINK-TARGET"
                                    (wiki-call "WIKI-BACKLINK-LINK" backlink))))
                      unresolved))
         (anchor-count (loop for page in pages
                             sum (length (wiki-call "WIKI-PAGE-ANCHORS" page)))))
    (list :pages (length pages)
          :link-occurrences link-count
          :resolved (- link-count (length unresolved))
          :unresolved (length unresolved)
          :unresolved-sources unresolved-sources
          :missing-anchors (- (length broken) (length unresolved))
          :anchors anchor-count
          :orphans (length (wiki-call "WIKI-ORPHANS" index))
          :truncated-pages
          (count-if* #'identity
                     (mapcar (lambda (page)
                               (wiki-call "WIKI-PAGE-TEXT-TRUNCATED-P" page))
                             pages)))))

(defun baseline-plist (stats scan-ms)
  (list :format 1
        :generated (get-universal-time)
        :scan-ms scan-ms
        :pages (getf stats :pages)
        :link-occurrences (getf stats :link-occurrences)
        :resolved (getf stats :resolved)
        :unresolved (getf stats :unresolved)
        :unresolved-sources (getf stats :unresolved-sources)
        :missing-anchors (getf stats :missing-anchors)
        :anchors (getf stats :anchors)
        :orphans (getf stats :orphans)
        :truncated-pages (getf stats :truncated-pages)))

(defun read-baseline (path)
  (when (probe-file path)
    (with-open-file (stream path :direction :input :external-format :utf-8)
      (read stream nil nil))))

(defun write-baseline (path plist)
  (ensure-directories-exist path)
  (with-open-file (stream path :direction :output
                               :if-exists :supersede
                               :if-does-not-exist :create
                               :external-format :utf-8)
    (let ((*print-pretty* t)
          (*print-case* :downcase))
      (prin1 plist stream)
      (terpri stream)))
  path)

(defun rss-mb ()
  (ignore-errors
    (with-open-file (in "/proc/self/status")
      (loop for line = (read-line in nil nil)
            while line
            when (search "VmRSS:" line)
              do (return (/ (parse-integer line :junk-allowed t :start 6)
                            1024.0))))))

(defun percentile-us (values p)
  (let* ((sorted (sort (copy-list values) #'<))
         (n (length sorted)))
    (when (plusp n)
      (round (nth (min (1- n) (floor (* p n))) sorted)))))

(defun backlink-query-times (index)
  "Milliseconds for one `wiki-backlink-entries` call per page."
  (let ((times '()))
    (dolist (page (wiki-call "WIKI-INDEX-PAGES" index) (nreverse times))
      (let ((start (get-internal-real-time)))
        (wiki-call "WIKI-BACKLINK-ENTRIES" index page)
        (push (* 1000000.0 (/ (- (get-internal-real-time) start)
                              internal-time-units-per-second))
              times)))))

(defun drift-report (baseline stats)
  "Compare the tracked fields; answer a list of (FIELD EXPECTED ACTUAL DELTA).
Tolerances are deliberately loose: a real corpus edit (a page or a handful of
links) is not drift, but a missing chunk of the tree or a parser regression is."
  (let ((tolerances '((:pages . 0)
                      (:link-occurrences . 40)
                      (:unresolved . 10)
                      (:unresolved-sources . 10)
                      (:missing-anchors . 0)
                      (:anchors . 40)
                      (:orphans . 5))))
    (loop for (field . tolerance) in tolerances
          for expected = (getf baseline field)
          for actual = (getf stats field)
          when (and (numberp expected) (numberp actual)
                    (> (abs (- expected actual)) tolerance))
            collect (list field expected actual (- actual expected)))))

(let* ((root (uiop:pathname-directory-pathname
              (merge-pathnames "../"
                               (or *load-truename* *default-pathname-defaults*))))
       (fasl (merge-pathnames "_fasl/" root)))
  (ensure-directories-exist fasl)
  (asdf:initialize-output-translations
   `(:output-translations (t (,(merge-pathnames "**/*.*" fasl)))
     :ignore-inherited-configuration))
  (load (merge-pathnames "../../eikonal/dev/bootstrap.lisp" root))
  (asdf:load-asd (merge-pathnames "eikonal.wiki.asd" root))
  (asdf:load-system "eikonal.wiki")
  (let* ((corpus-root (merge-pathnames
                       (or (uiop:getenv "EIKONAL_WIKI_CORPUS_ROOT")
                           "corpus/")
                       root))
         (baseline-path (merge-pathnames *baseline-name* root))
         (start (get-internal-real-time))
         (corpus (wiki-call "SCAN-CORPUS" corpus-root))
         (scan-ms
           (round (* 1000.0 (- (get-internal-real-time) start))
                  internal-time-units-per-second))
         (stats (corpus-stats corpus))
         (query-times (backlink-query-times (wiki-call "WIKI-CORPUS-INDEX" corpus)))
         (baseline (read-baseline baseline-path))
         (drift (and baseline (drift-report baseline stats))))
    (format t "~&@@@ EIKON-WIKI-CORPUS ~{~a~^ ~}~%"
            (loop for (key value) on stats by #'cddr
                  collect (format nil "~(~a~)=~a" key value)))
    (format t "~&@@@ EIKON-WIKI-CORPUS-SCAN scan-ms=~d root=~a~%"
            scan-ms (namestring corpus-root))
    (format t "~&@@@ EIKON-WIKI-CORPUS-SCALE rss-mb=~d backlink-p50-us=~d backlink-p95-us=~d backlink-max-us=~d queries=~d~%"
            (round (or (rss-mb) 0))
            (or (percentile-us query-times 0.50) 0)
            (or (percentile-us query-times 0.95) 0)
            (or (percentile-us query-times 1.0) 0)
            (length query-times))
    (if (null baseline)
        (format t "~&@@@ EIKON-WIKI-CORPUS-BASELINE missing=~a~%" (namestring baseline-path))
        (format t "~&@@@ EIKON-WIKI-CORPUS-BASELINE path=~a pages=~a links=~a unresolved=~a~%"
                (namestring baseline-path)
                (getf baseline :pages)
                (getf baseline :link-occurrences)
                (getf baseline :unresolved)))
    (if drift
        (dolist (row drift)
          (format t "~&@@@ EIKON-WIKI-CORPUS-DRIFT field=~(~a~) expected=~a actual=~a delta=~a~%"
                  (first row) (second row) (third row) (fourth row)))
        (format t "~&@@@ EIKON-WIKI-CORPUS-DRIFT none~%"))
    (when (or (env-true-p "EIKONAL_CORPUS_BASELINE_UPDATE")
              (member "--update" (uiop:command-line-arguments)
                      :test #'string=))
      (write-baseline baseline-path (baseline-plist stats scan-ms))
      (format t "~&@@@ EIKON-WIKI-CORPUS-BASELINE-WROTE path=~a~%"
              (namestring baseline-path)))
    (finish-output)
    (uiop:quit (if (and drift (env-true-p "EIKONAL_CORPUS_STRICT")) 1 0))))
