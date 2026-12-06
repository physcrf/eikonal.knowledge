;;;; eikonal.wiki — generated navigation pages.
;;;;
;;;; P0 of the knowledge-base roadmap is a navigation skeleton: one index page,
;;;; one page per topic, one page per author, one card per book, and a full book
;;;; list.  The cards point at the converted evidence pages (P1) through `wiki:`
;;;; links; the evidence pages themselves are produced by CONVERT.LISP.
(cl:in-package #:eikonal.wiki)

(defparameter *navigation-toc-limit* 2000)
(defparameter *navigation-preview-limit* 1200)

(defun %form (object)
  (with-output-to-string (out) (prin1 object out)))

(defun %text (string)
  (%form (or string "")))

(defun %heading (title level id)
  (format nil "(eikonal.base:block-page :heading (list ~s) :attributes (list :heading-level ~d :id ~s))"
          (or title "") level id))

(defun %link (label target)
  "A `.eikon` hyperlink object, not a `[[...]]` string.

The page stores the link as an inline object; `eikonal.hyperlink` renders the
label and owns the target.  The scanner reads the object back through
`%walk-form`, so the link graph no longer depends on rendering syntax."
  (format nil "(eikonal.hyperlink:hyperlink ~s ~s)" label target))

(defun %truncate (string limit)
  (cond ((null string) "")
        ((<= (length string) limit) string)
        (t (concatenate 'string (subseq string 0 limit) "…"))))

(defun %write-page (path title elements)
  (ensure-directories-exist path)
  (with-open-file (out path :direction :output :if-exists :supersede
                            :if-does-not-exist :create
                            :external-format :utf-8)
    (format out ";;; eikonal-version: 1~%")
    (format out ";;; eikonal-requires: eikonal.hyperlink~%")
    (format out ";;; eikonal-title: ~a~%" title)
    (format out ";;; eikonal-style: generic~%")
    (format out ";;; eikonal-wiki-generated: navigation~%")
    (format out "(eikonal.base:document~%")
    (dolist (element elements)
      (format out "  ~a~%" element))
    (format out ")~%"))
  path)

(defun %library-name (index)
  (string-downcase (symbol-name (catalog-index-format index))))

(defun %book-page-path (output-root library book)
  (merge-pathnames (format nil "books/~a/~a.eikon" library (catalog-book-id book))
                   output-root))

(defun %topic-page-path (output-root library topic)
  (merge-pathnames (format nil "topics/~a/~a.eikon"
                           library (wiki-slug (catalog-topic-name topic)))
                   output-root))

(defun %concept-page-path (output-root library topic)
  (merge-pathnames (format nil "concepts/~a/~a.eikon"
                           library (wiki-slug (catalog-topic-name topic)))
                   output-root))

(defun %author-page-path (output-root library author)
  (merge-pathnames (format nil "authors/~a/~a.eikon"
                           library (wiki-slug (catalog-author-name author)))
                   output-root))

(defun %source-link (library book)
  (let ((relative (format nil "sources/~a/~a"
                          library (wiki-strip-extension (catalog-book-path book)))))
    (%link "Source" (format nil "wiki:~a#p-1" (wiki-path-id relative)))))

(defun %topic-link (library book)
  (when (and (catalog-book-topic book) (plusp (length (catalog-book-topic book))))
    (%link "Topic page" (format nil "wiki:topics/~a/~a" library
                               (wiki-slug (catalog-book-topic book))))))

(defun %edition-name-p (name)
  (or (null name)
      (zerop (length name))
      (let ((trimmed (%trim name)))
        (or (search "第" trimmed)
            (search "Vol" trimmed)
            (search "Volume" trimmed)
            (search "英文版" trimmed)
            (search "中文版" trimmed)
            (search "双语版" trimmed)
            (search "版" trimmed)))))

(defun %books-for-author (books author)
  (let ((needle (string-downcase (catalog-author-name author))))
    (remove-if-not (lambda (book)
                     (search needle (string-downcase (catalog-book-title book))))
                   books)))

(defun %book-card-elements (library book authors)
  (let ((elements (list (%heading (catalog-book-title book) 1
                                  (wiki-slug (catalog-book-title book))))))
    (labels ((add (string) (push (%text string) elements))
             (add-form (form) (push form elements))
             (line () (push ":line" elements)))
      (add (format nil "Topic: ~a" (or (catalog-book-topic book) "—")))
      (when (catalog-book-language book)
        (add (format nil "Language: ~a" (catalog-book-language book))))
      (when (catalog-book-level book)
        (add (format nil "Level: ~a" (catalog-book-level book))))
      (when (catalog-book-lines book)
        (add (format nil "Lines: ~d" (catalog-book-lines book))))
      (when (catalog-book-pages book)
        (add (format nil "Pages: ~d" (catalog-book-pages book))))
      (when (catalog-book-size book)
        (add (format nil "Size: ~d bytes" (catalog-book-size book))))
      (when (catalog-book-publisher book)
        (add (format nil "Publisher: ~a" (catalog-book-publisher book))))
      (line)
      (add "Source")
      (add-form (%source-link library book))
      (line)
      (let ((book-authors (remove-if-not
                            (lambda (author)
                              (and (not (%edition-name-p (catalog-author-name author)))
                                   (search (string-downcase (catalog-author-name author))
                                           (string-downcase (catalog-book-title book)))))
                            authors)))
        (when book-authors
          (push (%heading "Authors" 2 "authors") elements)
          (dolist (author book-authors)
            (add-form (%link (catalog-author-name author)
                             (format nil "wiki:authors/~a/~a"
                                     library (wiki-slug (catalog-author-name author))))))
          (line)))
      (let ((topic-link (%topic-link library book)))
        (when topic-link
          (add-form topic-link)
          (line)))
      (when (catalog-book-toc book)
        (push (%heading "TOC" 2 "toc") elements)
        (add (%truncate (catalog-book-toc book) *navigation-toc-limit*))
        (line))
      (when (catalog-book-preview book)
        (push (%heading "Preview" 2 "preview") elements)
        (add (%truncate (catalog-book-preview book) *navigation-preview-limit*))
        (line)))
    (nreverse elements)))

(defun %write-book-cards (output-root library books authors)
  (let ((paths '()))
    (dolist (book books)
      (let ((path (%book-page-path output-root library book)))
        (push (%write-page path (catalog-book-title book)
                           (%book-card-elements library book authors))
              paths)))
    (nreverse paths)))

(defun %all-topics (books topics)
  "README keyword topics plus the directory topics used by the books."
  (let ((seen (make-hash-table :test #'equal))
        (result '()))
    (dolist (topic topics)
      (setf (gethash (wiki-slug (catalog-topic-name topic)) seen) t)
      (push topic result))
    (dolist (book books)
      (let ((name (catalog-book-topic book)))
        (when (and name (plusp (length name)))
          (let ((slug (wiki-slug name)))
            (unless (gethash slug seen)
              (setf (gethash slug seen) t)
              (push (make-catalog-topic :name name :count nil) result))))))
    (nreverse result)))

(defun %book-matches-topic-p (book topic)
  (let ((slug (wiki-slug (catalog-topic-name topic))))
    (or (and (catalog-book-topic book)
             (string= (wiki-slug (catalog-book-topic book)) slug))
        ;; README keyword topics also search the TOC/preview, not just the
        ;; directory; a directory topic wins when both exist.
        (when (and (catalog-topic-count topic) (plusp (catalog-topic-count topic)))
          (let ((needle (string-downcase (catalog-topic-name topic))))
            (or (and (catalog-book-toc book)
                     (search needle (string-downcase (catalog-book-toc book))))
                (and (catalog-book-preview book)
                     (search needle (string-downcase (catalog-book-preview book))))
                (search needle (string-downcase (catalog-book-title book)))))))))

(defun %write-topic-pages (output-root library books topics)
  (let ((paths '()))
    (dolist (topic topics)
      (let* ((slug (wiki-slug (catalog-topic-name topic)))
             (topic-books (remove-if-not
                           (lambda (book) (%book-matches-topic-p book topic))
                           books))
             (elements (list (%heading (catalog-topic-name topic) 1 slug))))
        (labels ((add (string) (push (%text string) elements))
                 (add-form (form) (push form elements))
                 (line () (push ":line" elements)))
          (when (catalog-topic-description topic)
            (add (catalog-topic-description topic))
            (line))
          (add-form (%link "Concept page"
                           (format nil "wiki:concepts/~a/~a" library slug)))
          (line)
          (add (format nil "Books: ~d" (length topic-books)))
          (line)
          (dolist (book topic-books)
            (add-form (%link (catalog-book-title book)
                             (format nil "wiki:books/~a/~a"
                                     library (catalog-book-id book))))
            (line)))
        (push (%write-page (%topic-page-path output-root library topic)
                           (catalog-topic-name topic)
                           (nreverse elements))
              paths)))
    (nreverse paths)))

(defun %write-author-pages (output-root library books authors)
  (let ((paths '()))
    (dolist (author authors)
      (unless (%edition-name-p (catalog-author-name author))
        (let* ((author-books (%books-for-author books author))
               (elements (list (%heading (catalog-author-name author) 1
                                         (wiki-slug (catalog-author-name author))))))
          (labels ((add (string) (push (%text string) elements))
                   (add-form (form) (push form elements))
                   (line () (push ":line" elements)))
            (add (format nil "Books: ~d" (length author-books)))
            (line)
            (dolist (book author-books)
              (add-form (%link (catalog-book-title book)
                               (format nil "wiki:books/~a/~a"
                                       library (catalog-book-id book))))
              (line)))
          (push (%write-page (%author-page-path output-root library author)
                             (catalog-author-name author)
                             (nreverse elements))
                paths))))
    (nreverse paths)))

(defun %topic-excerpt (topic books &key (limit 240))
  "Find a short excerpt mentioning TOPIC in a book's TOC/preview.

Returns (values TEXT BOOK) or (values NIL NIL).  This keeps the P5 seed
grounded in the evidence layer instead of inventing prose."
  (let ((needle (string-downcase (catalog-topic-name topic))))
    (loop for book in books
          for text = (or (catalog-book-preview book) (catalog-book-toc book))
          for found = (and text (search needle (string-downcase text)))
          when found
            return (values (subseq text
                                   (max 0 (- found 80))
                                   (min (length text) (+ found limit)))
                           book))))

(defun %write-concept-pages (output-root library topics books)
  "P5 seed pages: definition/properties/related/sources, deterministic placeholders.

The seed is intentionally not a generated essay: it gives the topic a stable
page and a citation skeleton, which a local model and the author can fill in.
"
  (let ((paths '()))
    (dolist (topic topics)
      (let* ((slug (wiki-slug (catalog-topic-name topic)))
             (topic-books (remove-if-not
                           (lambda (book) (%book-matches-topic-p book topic))
                           books))
             (elements (list (%heading (catalog-topic-name topic) 1 slug))))
        (labels ((add (string) (push (%text string) elements))
                 (add-form (form) (push form elements))
                 (line () (push ":line" elements)))
          (push (%heading "定义" 2 "definition") elements)
          (multiple-value-bind (excerpt source-book)
              (%topic-excerpt topic topic-books)
            (add (or (catalog-topic-description topic) excerpt "（待补充）"))
            (line)
            (when (and excerpt (null (catalog-topic-description topic)) source-book)
              (add "摘录自 ")
              (add-form (%link (catalog-book-title source-book)
                               (format nil "wiki:books/~a/~a"
                                       library (catalog-book-id source-book))))
              (line)))
          (push (%heading "性质" 2 "properties") elements)
          (let ((used 0))
            (dolist (book topic-books)
              (when (< used 3)
                (let ((text (or (catalog-book-preview book) (catalog-book-toc book))))
                  (when (and text
                             (search (string-downcase (catalog-topic-name topic))
                                     (string-downcase text)))
                    (add (%truncate text 200))
                    (line)
                    (incf used)))))
            (when (zerop used)
              (add "（待补充）")
              (line)))
          (push (%heading "相关" 2 "related") elements)
          (add-form (%link "Topic page"
                           (format nil "wiki:topics/~a/~a" library slug)))
          (line)
          (push (%heading "出处" 2 "sources") elements)
          (dolist (book (subseq topic-books 0 (min 10 (length topic-books))))
            (add-form (%link (catalog-book-title book)
                             (format nil "wiki:books/~a/~a"
                                     library (catalog-book-id book))))
            (line)))
        (push (%write-page (%concept-page-path output-root library topic)
                           (catalog-topic-name topic)
                           (nreverse elements))
              paths)))
    (nreverse paths)))

(defun %write-author-index (output-root library authors)
  (let ((path (merge-pathnames (format nil "authors/~a/index.eikon" library)
                               output-root))
        (elements (list (%heading (format nil "~a authors" library) 1 "index"))))
    (labels ((add (string) (push (%text string) elements))
             (add-form (form) (push form elements))
             (line () (push ":line" elements)))
      (dolist (author authors)
        (unless (%edition-name-p (catalog-author-name author))
          (add-form (%link (catalog-author-name author)
                           (format nil "wiki:authors/~a/~a"
                                   library (wiki-slug (catalog-author-name author)))))
          (add (format nil " (~d)" (or (catalog-author-count author) 0)))
          (line))))
    (%write-page path (format nil "~a authors" library) (nreverse elements))))

(defun %write-library-book-index (output-root library books)
  (let ((path (merge-pathnames (format nil "books/~a/index.eikon" library)
                               output-root))
        (elements (list (%heading (format nil "~a books" library) 1 "index"))))
    (labels ((add (string) (push (%text string) elements))
             (add-form (form) (push form elements))
             (line () (push ":line" elements)))
      (add (format nil "Total: ~d" (length books)))
      (line)
      (dolist (book books)
        (add-form (%link (catalog-book-title book)
                         (format nil "wiki:books/~a/~a"
                                 library (catalog-book-id book))))
        (line)))
    (%write-page path (format nil "~a books" library) (nreverse elements))))

(defun %write-topic-index (output-root library topics)
  (let ((path (merge-pathnames (format nil "topics/~a/index.eikon" library)
                               output-root))
        (elements (list (%heading (format nil "~a topics" library) 1 "index"))))
    (labels ((add (string) (push (%text string) elements))
             (add-form (form) (push form elements))
             (line () (push ":line" elements)))
      (dolist (topic topics)
        (add-form (%link (catalog-topic-name topic)
                         (format nil "wiki:topics/~a/~a"
                                 library (wiki-slug (catalog-topic-name topic)))))
        (add (format nil " (~d)" (or (catalog-topic-count topic) 0)))
        (line)))
    (%write-page path (format nil "~a topics" library) (nreverse elements))))

(defun generate-navigation (indexes output-root &key (authors t) (topics t)
                                                  (concepts t) (dedupe-map nil))
  "Generate the P0 navigation skeleton for INDEXES under OUTPUT-ROOT.

Returns a plist of the generated path lists."
  (let ((all-paths '())
        (library-sections '()))
    (dolist (index indexes)
      (let* ((library (%library-name index))
             (books (if dedupe-map
                        (remove-if (lambda (book)
                                     (dedupe-alias-p dedupe-map
                                                      (catalog-book-path book)))
                                   (catalog-index-books index))
                        (catalog-index-books index)))
             (topics (%all-topics (catalog-index-books index)
                                  (catalog-index-topics index)))
             (authors (catalog-index-authors index)))
        (setf all-paths (nconc all-paths (%write-book-cards output-root library books authors)))
        (setf all-paths (nconc all-paths
                               (list (%write-library-book-index output-root library books))))
        (when topics
          (setf all-paths (nconc all-paths
                                 (%write-topic-pages output-root library books topics)))
          (setf all-paths (nconc all-paths
                                 (list (%write-topic-index output-root library topics))))
          (when concepts
            (setf all-paths (nconc all-paths
                                   (%write-concept-pages output-root library
                                                         topics books)))))
        (when (and authors)
          (setf all-paths (nconc all-paths
                                 (%write-author-pages output-root library books authors)))
          (setf all-paths (nconc all-paths
                                 (list (%write-author-index output-root library authors)))))
        (push (list :library library
                    :books (length books)
                    :topics (length topics)
                    :authors (length authors))
              library-sections)))
    (let ((index-path (merge-pathnames "index.eikon" output-root))
          (elements (list (%heading "Eikonal knowledge base" 1 "index"))))
      (labels ((add (string) (push (%text string) elements))
               (add-form (form) (push form elements))
               (line () (push ":line" elements)))
        (dolist (section (nreverse library-sections))
          (push (%heading (getf section :library) 2 (getf section :library))
                elements)
          (add (format nil "Books: ~d, topics: ~d, authors: ~d"
                       (getf section :books)
                       (getf section :topics)
                       (getf section :authors)))
          (line)
          (add-form (%link "All books"
                           (format nil "wiki:books/~a/index" (getf section :library))))
          (line)
          (add-form (%link "All topics"
                           (format nil "wiki:topics/~a/index" (getf section :library))))
          (line)
          (when (plusp (getf section :authors))
            (add-form (%link "All authors"
                             (format nil "wiki:authors/~a/index" (getf section :library))))
            (line)))
        (add "Generated from the OCR README catalogs.")
        (line))
      (%write-page index-path "Eikonal knowledge base" (nreverse elements))
      (setf all-paths (nconc all-paths (list index-path))))
    (nreverse all-paths)))
