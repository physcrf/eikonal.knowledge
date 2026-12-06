;;;; eikonal.wiki — deterministic quality checks.
(cl:in-package #:eikonal.wiki.tests)

(let* ((directory (temporary-directory))
       (good (write-file
              (merge-pathnames "good.md" directory)
              (format nil "# Good~%Text $a+b$ with {braces}.~%<--- Page Split --->~%## Next~%More text $c$.~%")))
       (bad (write-file
             (merge-pathnames "bad.md" directory)
             (format nil "Repeated line that is long enough to count.~%Repeated line that is long enough to count.~%$unclosed~%{{{<--- Page Split --->")))
       (good-report (check-markdown-quality good :title "Good"))
       (bad-report (check-markdown-quality bad :title "Bad")))
  (with-test ("clean Markdown is single-source")
    (check-equal 2 (quality-report-pages good-report))
    (check-equal :single-source (quality-report-trust good-report))
    (check-true (quality-report-latex-balanced-p good-report)
                "dollars balanced")
    (check-true (quality-report-brace-balanced-p good-report)
                "braces balanced"))

  (with-test ("broken Markdown is flagged")
    (check-true (member (quality-report-trust bad-report) '(:suspect :broken))
                "bad page is not trusted")
    (check-true (plusp (quality-report-empty-pages bad-report))
                "empty page counted")
    (check-true (plusp (length (quality-report-issues bad-report)))
                "issues are reported"))

  (with-test ("missing book source is broken")
    (let ((book (make-catalog-book :id "missing" :title "Missing"
                               :path "nope.md" :pages 10)))
      (let ((report (check-book-quality book directory)))
        (check-equal :broken (quality-report-trust report))
        (check-true (search "missing" (first (quality-report-issues report)))
                    "missing source listed"))))

  (with-test ("quality report writes a snapshot")
    (let* ((path (merge-pathnames "quality.sexp" directory))
           (written (write-quality-report (list good-report bad-report) path)))
      (check-true (probe-file written) "quality snapshot exists"))))

(with-test ("quality summary counts tiers")
  (let ((summary (quality-summary
                  (list (make-quality-report :trust :single-source)
                        (make-quality-report :trust :suspect)
                        (make-quality-report :trust :suspect)))))
    (check-equal 1 (gethash :single-source summary))
    (check-equal 2 (gethash :suspect summary))))
