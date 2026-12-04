;;;; eikonal.wiki — real-corpus shape smoke (N1).
;;;;
;;;; Two layers:
;;;;   * a committed 7-page sample of the `sources/` evidence shape (`.eikon`
;;;;     page-split headings + LaTeX + `[[...]]`, one Markdown OCR page with a
;;;;     `<--- Page Split --->` marker and the sentence artifact, an explicit
;;;;     `eikonal-id` page and an `eikonal-wiki-links: none` page);
;;;;   * the committed 888-page navigation corpus, compared to
;;;;     `tools/corpus-baseline.sexp` (the same numbers `make corpus-check`
;;;;     prints) so a missing evidence layer or a parser regression cannot pass
;;;;     unnoticed.
;;;;
;;;; No mocks: both layers go through the real `SCAN-CORPUS`.
(in-package #:eikonal.wiki.tests)

(defun corpus-fixture-root ()
  (merge-pathnames "fixtures/sources-sample/" (tests-directory)))

(defun real-corpus-root ()
  (merge-pathnames "corpus/" (asdf:system-source-directory "eikonal.wiki")))

(defun read-corpus-baseline ()
  (let ((path (merge-pathnames "tools/corpus-baseline.sexp"
                               (asdf:system-source-directory "eikonal.wiki"))))
    (when (probe-file path)
      (with-open-file (stream path :direction :input :external-format :utf-8)
        (read stream nil nil)))))

;;; ---------------------------------------------------------------------------
;;; Sample evidence pages (sources/ shape)
;;; ---------------------------------------------------------------------------

(let* ((corpus (scan-corpus (corpus-fixture-root)))
       (index (wiki-corpus-index corpus))
       (alpha (wiki-index-page index "sources/math/alpha"))
       (beta (wiki-index-page index "sources/math/beta"))
       (gamma (wiki-index-page index "sources/math/gamma"))
       (delta (wiki-index-page index "sources/physics/delta"))
       (epsilon (wiki-index-page index "sources/math/epsilon-stable"))
       (zeta (wiki-index-page index "sources/math/zeta"))
       (books (wiki-index-page index "books/math/index")))
  (with-test ("sample sources/ tree scans every evidence page")
    (check-equal 7 (length (wiki-corpus-pages corpus))
                 "six .eikon pages + one Markdown page")
    (check-true alpha "alpha indexed by path id")
    (check-true books "navigation target indexed"))

  (with-test ("page-split headings keep ids and text offsets")
    (let ((p1 (and alpha (wiki-page-anchor alpha "p-1")))
          (p2 (and alpha (wiki-page-anchor alpha "p-2"))))
      (check-true (and p1 p2) "converted .eikon pages carry p-N headings")
      (check-equal :heading (wiki-anchor-kind p1))
      (check-equal 6 (wiki-anchor-level p1))
      (check-true (and (integerp (wiki-anchor-start p1))
                       (integerp (wiki-anchor-end p2))
                       (< (wiki-anchor-start p1) (wiki-anchor-start p2)))
                  "p-1 starts before p-2")))

  (with-test ("non-heading :id becomes an :explicit anchor (N4)")
    (let ((figure (wiki-page-anchor alpha "fig-1")))
      (check-true figure "figure block is addressable")
      (check-equal :explicit (wiki-anchor-kind figure))
      (check-true (and (integerp (wiki-anchor-start figure))
                       (integerp (wiki-anchor-end figure))
                       (< (wiki-anchor-start figure) (wiki-anchor-end figure)))
                  "explicit anchor covers the block text")
      (check-true (search "Figure 1"
                          (subseq (wiki-page-text alpha)
                                  (wiki-anchor-start figure)
                                  (wiki-anchor-end figure)))
                  "anchor range is the figure text")
      (check-true (plusp (length (wiki-backlinks-at index alpha "fig-1")))
                  "a link to the :explicit anchor resolves")))

  (with-test ("Markdown evidence keeps :page anchors and strips the OCR artifact")
    (check-true zeta "Markdown page scanned")
    (check-equal :markdown (wiki-page-format zeta))
    (let ((p1 (wiki-page-anchor zeta "p-1")))
      (check-true p1 "page-split marker became a p-1 anchor")
      (check-equal :page (wiki-anchor-kind p1))
      (check-true (null (search "<｜end▁of▁sentence｜>" (wiki-page-text zeta)))
                  "sentence artifact removed from page text"))
    (check-true (wiki-page-anchor zeta "later-heading")
                "Markdown heading still becomes an anchor"))

  (with-test ("LaTeX evidence is text, not rewritten")
    (check-true gamma "links:none page scanned")
    (check-true (search "\\int_0^1" (wiki-page-text alpha))
                "inline formula kept")
    (check-true (search "\\sum_{n=1}" (wiki-page-text gamma))
                "display formula kept"))

  (with-test ("[[...]] and wiki: links extract; links:none opts out")
    (check-equal 0 (length (wiki-page-links gamma))
                 "eikonal-wiki-links: none suppresses extraction")
    (check-true (>= (length (wiki-page-links alpha)) 2)
                "alpha has the nav link and the missing evidence link")
    (check-true (>= (length (wiki-page-links delta)) 1)
                "wiki: URL text extracts as a link")
    (let ((missing (wiki-unresolved-links index)))
      (check-equal 1 (length missing) "the missing physics page is unresolved")
      (check-true (search "missing"
                          (wiki-link-target (wiki-backlink-link (first missing))))))
    (check-equal 2 (length (wiki-broken-links index))
                 "one unresolved page + one missing anchor"))

  (with-test ("explicit eikonal-id and alias survive scanning")
    (check-true epsilon "page indexed by its stable id")
    (check-equal :ok (nth-value 1 (wiki-resolve-reference index "epsilon")))
    (check-equal (wiki-page-id epsilon)
                 (wiki-page-id (wiki-index-page index "epsilon"))))

  (with-test ("key backlinks resolve across evidence and navigation")
    (check-true (plusp (length (wiki-backlink-entries index books)))
                "alpha links back to books/math/index")
    (check-true (plusp (length (wiki-backlinks-at index alpha "p-2")))
                "beta links to alpha#p-2")
    (check-equal 0 (length (wiki-backlinks-at index alpha "p-1"))
                 "no anchor-level edge for an anchor nobody links to")
    (let ((broken (wiki-broken-links index)))
      (check-true (some (lambda (pair)
                          (and (eq (car pair) beta)
                               (search "no-such-anchor"
                                       (wiki-link-raw (cdr pair)))))
                        broken)
                  "bad anchor reported as broken, not dropped"))))

;;; ---------------------------------------------------------------------------
;;; The committed 888-page navigation corpus
;;; ---------------------------------------------------------------------------

(let ((root (real-corpus-root)))
  (when (probe-file root)
    (let* ((corpus (scan-corpus root))
           (index (wiki-corpus-index corpus))
           (baseline (read-corpus-baseline))
           (pages (wiki-corpus-pages corpus))
           (unresolved (wiki-unresolved-links index))
           (unresolved-sources
             (count-if (lambda (backlink)
                         (let ((target (wiki-link-target
                                        (wiki-backlink-link backlink))))
                           (and target (>= (length target) 8)
                                (string-equal "sources/" target :end2 8))))
                       unresolved)))
      (with-test ("committed navigation corpus matches the recorded baseline")
        (check-true baseline "tools/corpus-baseline.sexp is readable")
        (check-equal (getf baseline :pages) (length pages) "page count")
        (check-equal (getf baseline :link-occurrences)
                     (loop for page in pages sum (length (wiki-page-links page)))
                     "link occurrence count")
        (check-equal (getf baseline :unresolved) (length unresolved)
                     "unresolved count")
        (check-equal (getf baseline :unresolved-sources) unresolved-sources
                     "unresolved links into the gitignored sources/ layer")
        (check-equal (getf baseline :missing-anchors)
                     (- (length (wiki-broken-links index)) (length unresolved))
                     "missing-anchor count")
        (check-true (zerop (getf baseline :missing-anchors))
                    "the navigation layer has no missing anchors"))

      (with-test ("key navigation backlinks stay resolvable")
        (dolist (id '("topics/math/calculus"
                      "topics/physics/many-body"))
          (let ((page (wiki-index-page index id)))
            (check-true page (format nil "~a exists" id))
            (check-true (and page (>= (length (wiki-backlink-entries index page)) 10))
                        (format nil "~a keeps its incoming links" id))))
        (let ((page (wiki-index-page index "topics/math/图灵数学-统计学丛书")))
          (check-true (and page (>= (length (wiki-backlink-entries index page)) 30))
                      "the largest topic keeps its outgoing hub"))

      (with-test ("navigation pages have the expected shape")
        (check-true (> (loop for page in pages
                             sum (length (wiki-page-anchors page)))
                       2000)
                    "anchors are present across the tree")
        (check-true (<= (length (wiki-orphans index)) 2)
                    "only the top index (and at most one alias source) is an orphan")
        (check-true (zerop (count-if #'wiki-page-text-truncated-p pages))
                    "navigation pages fit under the page-text limit"))))))
