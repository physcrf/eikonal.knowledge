;;;; K B1–B5：anchor offsets、forward/reverse graph、occurrence backlinks、
;;;; unresolved 与增量 reindex 的 headless 审计。
;;;;
;;;; 依赖测试宏与夹具函数在 CHECK-WIKI 里定义（同一测试系统先加载它）。
(in-package #:eikonal.wiki.tests)

(defun backlink-index (directory)
  (wiki-corpus-index (scan-corpus directory)))

;;; ---------------------------------------------------------------------------
;;; B1: anchor offsets
;;; ---------------------------------------------------------------------------

(let ((directory (temporary-directory)))
  (write-eikon directory "alpha.eikon" "Alpha"
               (format nil "(eikonal.base:document~%  ~a~%  \"body\"~%  ~a~%  \"tail\")"
                       (heading-form "Top" :level 1 :id "top")
                       (heading-form "Second" :level 2 :id "second")))
  (let* ((index (backlink-index directory))
         (page (wiki-index-page index "alpha"))
         (top (wiki-page-anchor page "top"))
         (second (wiki-page-anchor page "second")))
    (with-test ("anchors record their text offsets")
      (check-true (and top second) "both heading anchors exist")
      (check-true (and (integerp (wiki-anchor-start top))
                       (integerp (wiki-anchor-end top)))
                  "start/end are integers")
      (check-true (< (wiki-anchor-start top) (wiki-anchor-start second))
                  "second heading starts after the first")
      (check-equal "Top" (subseq (wiki-page-text page)
                                 (wiki-anchor-start top)
                                 (wiki-anchor-end top))))
    (with-test ("anchor-at-offset picks the enclosing heading")
      (let ((offset (search "body" (wiki-page-text page))))
        (check-equal "top"
                     (wiki-anchor-id (wiki-anchor-at-offset page offset))
                     "body text still sits under Top"))
      (check-equal "top"
                   (wiki-anchor-id (wiki-anchor-before
                                    page (wiki-anchor-start second)))))))

;;; ---------------------------------------------------------------------------
;;; B2/B3: graph, occurrences, anchor-level queries
;;; ---------------------------------------------------------------------------

(let ((directory (temporary-directory)))
  (write-eikon directory "a.eikon" "A"
               (format nil "(eikonal.base:document~%  ~a~%  ~s)"
                       (heading-form "A")
                       "See [[b]] and [[b]] and [[b]]."))
  (write-eikon directory "b.eikon" "B"
               (format nil "(eikonal.base:document~%  ~a~%  ~s~%  ~a~%  ~s)"
                       (heading-form "B" :id "b")
                       "B body."
                       (heading-form "Part" :level 2 :id "p-3")
                       "Part body."))
  (let* ((index (backlink-index directory))
         (b (wiki-index-page index "b")))
    (with-test ("A->B creates a reverse edge without writing B")
      (let ((entries (wiki-backlink-entries index b)))
        (check-equal 3 (length entries)
                     "three occurrences, not one edge")
        (check-equal "a" (wiki-page-id (wiki-backlink-source-page (first entries))))
        (check-equal "a"
                     (wiki-anchor-id (wiki-backlink-source-anchor (first entries))))
        (check-true (not (search "a.eikon" (wiki-page-text b)))
                    "target page source is untouched")))
    (with-test ("every occurrence is kept; wiki-backlinks still dedups by source")
      (check-equal 3 (length (wiki-backlink-entries index b)))
      (check-equal 3 (wiki-backlink-count index b))
      (check-equal 1 (length (wiki-backlinks index b))))))

(let ((directory (temporary-directory)))
  (write-eikon directory "a.eikon" "A"
               (format nil "(eikonal.base:document~%  ~a~%  ~s)"
                       (heading-form "A")
                       "See [[b#p-3]]."))
  (write-eikon directory "b.eikon" "B"
               (format nil "(eikonal.base:document~%  ~a~%  ~s~%  ~a~%  ~s)"
                       (heading-form "B" :id "b")
                       "B body."
                       (heading-form "Part" :level 2 :id "p-3")
                       "Part body."))
  (let* ((index (backlink-index directory))
         (b (wiki-index-page index "b")))
    (with-test ("anchor-level backlinks")
      (check-equal 1 (length (wiki-backlink-entries index b)))
      (check-equal 1 (length (wiki-backlinks-at index b "p-3")))
      (check-equal "p-3"
                   (wiki-backlink-target-anchor
                    (first (wiki-backlinks-at index b "p-3"))))
      (check-equal 0 (length (wiki-backlinks-at index b "b"))))
    (with-test ("source anchor attribution")
      (let ((entry (first (wiki-backlink-entries index b))))
        (check-equal "a"
                     (wiki-anchor-id (wiki-backlink-source-anchor entry)))))))

(let ((directory (temporary-directory)))
  (write-eikon directory "a.eikon" "A"
               (format nil "(eikonal.base:document~%  ~a~%  ~s)"
                       (heading-form "A")
                       "See [[b#nope]]."))
  (write-eikon directory "b.eikon" "B"
               (format nil "(eikonal.base:document~%  ~a~%  ~s)"
                       (heading-form "B" :id "b")
                       "B body."))
  (let* ((index (backlink-index directory))
         (b (wiki-index-page index "b")))
    (with-test ("missing anchor keeps the page-level edge and is broken")
      (check-equal 1 (length (wiki-backlink-entries index b)))
      (check-equal 0 (length (wiki-backlinks-at index b "nope")))
      (check-true (eq :missing-anchor
                      (nth-value 1 (wiki-resolve-reference
                                    index "b" :anchor "nope")))
                  "resolve-reference reports :missing-anchor")
      (check-equal 1 (length (wiki-broken-links index))))))

;;; ---------------------------------------------------------------------------
;;; B4/B5: unresolved -> resolved -> removed, and incremental reindex
;;; ---------------------------------------------------------------------------

(let ((directory (temporary-directory)))
  (write-eikon directory "a.eikon" "A"
               (format nil "(eikonal.base:document~%  ~a~%  ~s)"
                       (heading-form "A")
                       "See [[missing]]."))
  (let* ((a-page (parse-eikon-page (merge-pathnames "a.eikon" directory)
                                   :root directory))
         (index (make-index-from-pages (list a-page))))
    (with-test ("missing target is unresolved, not silently dropped")
      (check-equal 1 (length (wiki-unresolved-links index)))
      (check-equal 1 (length (wiki-broken-links index)))
      (check-equal 0 (length (wiki-backlink-entries index a-page))))
    (with-test ("adding the target promotes the edge after reindex")
      (write-eikon directory "missing.eikon" "Missing"
                   (format nil "(eikonal.base:document~%  ~a~%  ~s)"
                           (heading-form "Missing") "Now here."))
      (let ((missing (parse-eikon-page
                      (merge-pathnames "missing.eikon" directory)
                      :root directory)))
        (wiki-index-add-page index missing)
        (wiki-link-graph-reindex-page index a-page)
        (check-equal 0 (length (wiki-unresolved-links index)))
        (check-equal 1 (length (wiki-backlink-entries index missing)))
        (with-test ("removing the target turns the edge unresolved again")
          (wiki-link-graph-remove-page index "missing")
          (check-equal 1 (length (wiki-unresolved-links index)))
          (check-equal 1 (length (wiki-broken-links index))))))
    (with-test ("snippet stays inside page text and hides on truncation")
      (let* ((entry (first (wiki-unresolved-links index)))
             (snippet (wiki-backlink-snippet entry :radius 4)))
        (check-true (and snippet (search "missing" snippet))
                    "snippet contains the target text")
        (setf (wiki-page-text-truncated-p (wiki-backlink-source-page entry)) t)
        (check-true (null (wiki-backlink-snippet entry))
                    "truncated page gives NIL")))))

(let ((directory (temporary-directory)))
  (write-eikon directory "a.eikon" "A"
               (format nil "(eikonal.base:document~%  ~a~%  ~s)"
                       (heading-form "A") "See [[b]]."))
  (write-eikon directory "b.eikon" "B"
               (format nil "(eikonal.base:document~%  ~a~%  ~s)"
                       (heading-form "B") "B body."))
  (let* ((index (backlink-index directory))
         (a (wiki-index-page index "a"))
         (b (wiki-index-page index "b")))
    (with-test ("reindex removes old edges and adds new ones")
      (check-equal 1 (length (wiki-backlink-entries index b)))
      (let ((new-link (make-wiki-link :raw "[[c]]" :target "c" :start 0 :end 5
                                      :label nil)))
        (setf (wiki-page-links a) (list new-link))
        (wiki-link-graph-reindex-page index a)
        (check-equal 0 (length (wiki-backlink-entries index b)))
        (check-equal 1 (length (wiki-unresolved-links index)))))))

;;; ---------------------------------------------------------------------------
;;; Parser edges (K §2 的 span/重复/截断)
;;; ---------------------------------------------------------------------------

(let ((links (wiki-extract-links "[[wiki:Alpha]]")))
  (with-test ("[[wiki:Page]] yields one link, not two")
    (check-equal 1 (length links))
    (check-equal "Alpha" (wiki-link-target (first links)))))

(let ((links (wiki-extract-links "[[Alpha|see wiki:Beta]]")))
  (with-test ("wiki: inside a bracket label is not a separate link")
    (check-equal 1 (length links))
    (check-equal "Alpha" (wiki-link-target (first links)))))

(let* ((text "see wiki:Alpha#p-2.")
       (link (first (wiki-extract-links text))))
  (with-test ("URI end excludes trailing punctuation")
    (check-equal "Alpha" (wiki-link-target link))
    (check-equal "p-2" (wiki-link-anchor link))
    (check-equal "wiki:Alpha#p-2"
                 (subseq text (wiki-link-start link) (wiki-link-end link)))))

(let ((directory (temporary-directory)))
  (write-eikon directory "a.eikon" "A"
               (format nil "(eikonal.base:document~%  ~a~%  ~s)"
                       (heading-form "A" :id "intro")
                       "See [[#intro]]."))
  (let* ((index (backlink-index directory))
         (a (wiki-index-page index "a")))
    (with-test ("same-page [[#anchor]] resolves against the source page")
      (check-equal 1 (length (wiki-backlink-entries index a)))
      (check-equal 1 (length (wiki-backlinks-at index a "intro"))))))

(let ((directory (temporary-directory)))
  (let ((path (merge-pathnames "fence.md" directory)))
    (write-file path (format nil "# Real~%```~%## Not a heading~%wiki:Fake~%```~%tail~%"))
    (let ((page (parse-markdown-page path :root directory)))
      (with-test ("fenced code does not create headings or links")
        (check-equal '("real")
                     (mapcar #'wiki-anchor-id (wiki-page-anchors page)))
        (check-equal 0 (length (wiki-page-links page)))))))

;;; ---------------------------------------------------------------------------
;;; B5 save hook / B7 stable id
;;; ---------------------------------------------------------------------------

(let ((directory (temporary-directory)))
  (write-eikon directory "a.eikon" "A"
               (format nil "(eikonal.base:document~%  ~a~%  ~s)"
                       (heading-form "A") "See [[b]]."))
  (write-eikon directory "b.eikon" "B"
               (format nil "(eikonal.base:document~%  ~a~%  ~s)"
                       (heading-form "B") "B body."))
  (let* ((index (backlink-index directory))
         (a (wiki-index-page index "a"))
         (b (wiki-index-page index "b")))
    (with-test ("noting a saved page reindexes only that page")
      (check-equal 1 (length (wiki-backlink-entries index b)))
      (let ((rows (wiki-backlink-summary index b)))
        (check-equal 1 (length rows))
        (check-equal "a" (getf (first rows) :source-id))
        (check-equal "a" (getf (first rows) :source-anchor))
        (check-true (search "b" (or (getf (first rows) :snippet) ""))
                    "snippet points at the link"))
      ;; Simulate the editor saving A with a different target.
      (write-eikon directory "a.eikon" "A"
                   (format nil "(eikonal.base:document~%  ~a~%  ~s)"
                           (heading-form "A") "See [[c]]."))
      (wiki-note-page-saved index (merge-pathnames "a.eikon" directory)
                            :root directory)
      (check-equal 0 (length (wiki-backlink-entries index b)))
      (check-equal 1 (length (wiki-unresolved-links index)))
      (let ((outgoing (wiki-outgoing-links index (wiki-index-page index "a"))))
        (check-equal 1 (length outgoing))
        (check-equal "a"
                     (wiki-anchor-id
                      (wiki-backlink-source-anchor (first outgoing))))))))

(let ((directory (temporary-directory)))
  (write-file (merge-pathnames "stable.eikon" directory)
              (format nil ";;; eikonal-version: 1~%;;; eikonal-requires: ~%;;; eikonal-id: stable-node~%(eikonal.base:document~%  ~a~%  ~s)~%"
                      (heading-form "Stable") "Body."))
  (write-eikon directory "linker.eikon" "Linker"
               (format nil "(eikonal.base:document~%  ~a~%  ~s)"
                       (heading-form "Linker") "See [[stable-node]]."))
  (let* ((index (backlink-index directory))
         (stable (wiki-index-page index "stable-node")))
    (with-test ("explicit eikonal-id is the stable page key")
      (check-true (not (null stable)) "page is indexed by eikonal-id")
      (check-equal "stable-node" (wiki-page-id stable))
      (check-equal 1 (length (wiki-backlink-entries index stable))))
    (with-test ("rename keeps an explicit id-based backlink")
      (rename-file (merge-pathnames "stable.eikon" directory)
                   (merge-pathnames "renamed.eikon" directory))
      (let* ((rescanned (backlink-index directory))
             (moved (wiki-index-page rescanned "stable-node")))
        (check-true (not (null moved)) "id survives the path rename")
        (check-equal "stable-node" (wiki-page-id moved))
        (check-equal 1 (length (wiki-backlink-entries rescanned moved)))))))

;;; ---------------------------------------------------------------------------
;;; Snapshot round-trip keeps the fields the graph needs
;;; ---------------------------------------------------------------------------

(let ((directory (temporary-directory)))
  (write-eikon directory "a.eikon" "A"
               (format nil "(eikonal.base:document~%  ~a~%  ~s)"
                       (heading-form "A" :id "a") "See [[b#anchor-b]]."))
  (write-eikon directory "b.eikon" "B"
               (format nil "(eikonal.base:document~%  ~a~%  ~s)"
                       (heading-form "B" :id "anchor-b") "B body."))
  (let* ((index (backlink-index directory))
         (path (merge-pathnames "index.sexp" directory))
         (a (wiki-index-page index "a"))
         (a-anchor (wiki-page-anchor a "a")))
    (wiki-write-index index path)
    (let* ((loaded (wiki-read-index path))
           (loaded-a (wiki-index-page loaded "a"))
           (loaded-anchor (wiki-page-anchor loaded-a "a"))
           (entries (wiki-backlink-entries loaded (wiki-index-page loaded "b"))))
      (with-test ("snapshot keeps anchor offsets and source anchors")
        (check-equal (wiki-anchor-start a-anchor)
                     (wiki-anchor-start loaded-anchor))
        (check-equal (wiki-anchor-end a-anchor)
                     (wiki-anchor-end loaded-anchor))
        (check-equal 1 (length entries))
        (check-equal "a"
                     (wiki-anchor-id
                      (wiki-backlink-source-anchor (first entries))))))
    (with-test ("snapshot keeps the text-truncated flag")
      (let ((eikonal.wiki::*wiki-page-text-limit* 5))
        (let* ((truncated (parse-eikon-page
                           (merge-pathnames "a.eikon" directory)
                           :root directory))
               (truncated-index (make-index-from-pages (list truncated)))
               (truncated-path (merge-pathnames "truncated.sexp" directory)))
          (wiki-write-index truncated-index truncated-path)
          (let ((loaded (wiki-read-index truncated-path)))
            (check-true (wiki-page-text-truncated-p
                         (wiki-index-page loaded "a")))))))))
