;;;; eikonal.wiki — OCR catalog reader.
;;;;
;;;; The two OCR trees (Math and Physics) ship a hand-maintained README that is
;;;; already the navigation skeleton: title, path, language, level, line/page
;;;; counts, TOC, preview, authors, topics, and related-file groups.  This file
;;;; turns that README into records; it never opens the book files.
(cl:in-package #:eikonal.wiki)

(defstruct (catalog-book (:constructor make-catalog-book
                                   (&key id title path topic pages size language
                                         level lines toc preview publisher
                                         metadata kind)))
  "One book entry from an OCR README."
  id title path topic pages size language level lines toc preview publisher
  metadata kind)

(defstruct (catalog-author (:constructor make-catalog-author
                                     (&key name count paths)))
  name count paths)

(defstruct (catalog-topic (:constructor make-catalog-topic
                                    (&key name count description)))
  name count description)

(defstruct (catalog-group (:constructor make-catalog-group
                                    (&key name paths)))
  name paths)

(defstruct (catalog-index (:constructor make-catalog-index
                                    (&key format readme root books authors
                                          topics groups metadata)))
  "A parsed OCR catalog."
  format readme root books authors topics groups metadata)

;;; ---------------------------------------------------------------------------
;;; Small parsers
;;; ---------------------------------------------------------------------------

(defun %trim (string)
  (string-trim '(#\Space #\Tab #\Newline #\Return) string))

(defun %strip-backticks (string)
  (%trim (string-trim "`" (%trim string))))

(defun %parse-integer-prefix (text)
  "Parse the leading integer of TEXT, ignoring commas and decorations."
  (let* ((digits (remove-if-not #'digit-char-p text))
         (cleaned (remove #\, digits)))
    (when (plusp (length cleaned))
      (parse-integer cleaned :junk-allowed t))))

(defun %parse-size (text)
  "Parse `1334.2KB`, `168 MB`, or `680813` into bytes."
  (let* ((trimmed (%trim text))
         (upper (string-upcase trimmed))
         (numeric-text (concatenate
                        'string
                        (loop for character across trimmed
                              while (or (digit-char-p character)
                                        (member character '(#\.) :test #'char=))
                              collect character)))
         (number (and (plusp (length numeric-text))
                      (read-from-string numeric-text nil nil)))
         (factor (cond ((search "GB" upper) (expt 1024 3))
                       ((search "MB" upper) (expt 1024 2))
                       ((search "KB" upper) 1024)
                       (t 1))))
    (when (numberp number)
      (round (* number factor)))))

(defun %parse-pages (text)
  (let ((number (%parse-integer-prefix text)))
    (when number (abs number))))

(defun %table-cells (line)
  (let ((trimmed (%trim line)))
    (when (and (plusp (length trimmed))
               (char= (char trimmed 0) #\|))
      (let ((cells (uiop:split-string trimmed :separator '(#\|))))
        (mapcar #'%trim (remove-if (lambda (cell) (zerop (length cell))) cells))))))

(defun %table-separator-p (cells)
  (and cells
       (every (lambda (cell)
                (every (lambda (character)
                         (member character '(#\- #\: #\Space) :test #'char=))
                       cell))
              cells)))

(defun %section-title (line)
  (when (and (>= (length line) 3) (string= "## " line :end1 3 :end2 3))
    (%trim (subseq line 3))))

(defun %subsection-title (line)
  (when (and (>= (length line) 4) (string= "### " line :end1 4 :end2 4))
    (%trim (subseq line 4))))

(defun %entry-line-p (line)
  (let ((trimmed (%trim line)))
    (and (>= (length trimmed) 4)
         (string= "- [" trimmed :end1 3 :end2 3))))

(defun %parse-entry (line)
  "Parse `- [Title](path)` into (values TITLE PATH)."
  (let* ((trimmed (%trim line))
         (open (position #\[ trimmed))
         (close (position #\] trimmed :start (1+ open)))
         (path-open (position #\( trimmed :start (1+ close)))
         ;; Filenames may contain `)`, so the path ends at the last `)` on the
         ;; line, not the first one after `(`.
         (path-close (position #\) trimmed :from-end t)))
    (when (and open close path-open path-close)
      (values (%trim (subseq trimmed (1+ open) close))
              (%trim (subseq trimmed (1+ path-open) path-close))))))

(defun %indented-p (line)
  (and (plusp (length line))
       (member (char line 0) '(#\Space #\Tab) :test #'char=)))

(defun %strip-markdown-extension (title)
  (if (and (> (length title) 3)
           (string-equal ".md" title :start2 (- (length title) 3)))
      (subseq title 0 (- (length title) 3))
      title))

(defun %topic-name (title)
  "Reduce a file-list heading (`algebra/  代数`) to its path token."
  (let* ((trimmed (%trim title))
         (space (position-if (lambda (character)
                               (member character '(#\Space #\Tab)
                                       :test #'char=))
                             trimmed)))
    (string-right-trim "/" (if space (subseq trimmed 0 space) trimmed))))

;;; ---------------------------------------------------------------------------
;;; Math README
;;; ---------------------------------------------------------------------------

(defun %math-section (title)
  (cond ((search "作者名索引" title) :authors)
        ((search "主题关键词索引" title) :topics)
        ((search "关联文件组" title) :groups)
        ((search "完整文件列表" title) :files)
        (t nil)))

(defun %parse-math-metadata-line (book line)
  "Fill BOOK's language/level/lines/size/pages/publisher from a metadata line."
  (let* ((text (%strip-backticks line))
         (raw-parts (uiop:split-string text :separator '(#\|)))
         (parts (if (> (length raw-parts) 1)
                    (mapcar #'%trim raw-parts)
                    (mapcar #'%trim
                            (uiop:split-string text
                                               :separator '(#\Space #\Tab))))))
    (dolist (part parts)
      (cond ((and (>= (length part) 2)
                  (char= (char part 0) #\[)
                  (char= (char part (1- (length part))) #\]))
             (setf (catalog-book-language book) (subseq part 1 (1- (length part)))))
            ((member part '("入门" "中级" "高级" "进阶") :test #'string=)
             (setf (catalog-book-level book) part))
            ((or (search "L" part) (search "l" part))
             (when (and (search "L" part) (not (search "KB" part))
                        (not (search "MB" part)))
               (setf (catalog-book-lines book) (%parse-integer-prefix part))))
            ((or (search "KB" part) (search "MB" part) (search "GB" part))
             (setf (catalog-book-size book) (%parse-size part)))
            ((and (search "p" part) (search "~" part))
             (setf (catalog-book-pages book) (%parse-pages part)))
            ((plusp (length part))
             (setf (catalog-book-publisher book) part))))))

(defun %parse-math-toc-line (book line)
  (let ((text (%trim line)))
    (cond ((search "TOC:" text)
           (setf (catalog-book-toc book) (%trim (subseq text (+ 4 (search "TOC:" text))))))
          ((search "内容:" text)
           (setf (catalog-book-preview book)
                 (%trim (subseq text (+ 3 (search "内容:" text)))))))))

(defun %parse-math-readme (lines readme root)
  (let ((books '())
        (authors '())
        (topics '())
        (groups '())
        (metadata '())
        (section nil)
        (current-topic nil)
        (current-subdirectory nil)
        (current-group nil)
        (index 0)
        (count (length lines)))
    (labels ((push-book (book)
               (push book books))
             (handle-table-row (cells)
               (cond
                 ((null cells) nil)
                 ((eq section :authors)
                  (when (and (>= (length cells) 3)
                             (not (%table-separator-p cells))
                             (not (string-equal (first cells) "作者")))
                    (push (make-catalog-author
                           :name (first cells)
                           :count (%parse-integer-prefix (second cells))
                           :paths (third cells))
                          authors)))
                 ((eq section :topics)
                  (when (and (>= (length cells) 3)
                             (not (%table-separator-p cells))
                             (not (string-equal (first cells) "主题")))
                    (push (make-catalog-topic
                           :name (first cells)
                           :count (%parse-integer-prefix (second cells))
                           :description (third cells))
                          topics))))))
      (loop while (< index count)
            do (let ((line (aref lines index)))
                 (cond
                   ((%section-title line)
                    (setf section (%math-section (%section-title line)))
                    (when (eq section :groups)
                      (setf current-group nil))
                    (incf index))
                   ((and (eq section :groups) (%subsection-title line))
                    (setf current-group
                          (make-catalog-group :name (%subsection-title line)
                                          :paths '()))
                    (push current-group groups)
                    (incf index))
                   ((and (eq section :files) (%subsection-title line))
                    (setf current-topic (%subsection-title line)
                          current-subdirectory nil)
                    (incf index))
                   ((and (eq section :files)
                         (search "- **" (%trim line))
                         (search "**" (%trim line)))
                    (let* ((trimmed (%trim line))
                           (start (+ 4 (search "- **" trimmed)))
                           (end (search "**" trimmed :start2 start)))
                      (setf current-subdirectory
                            (and end (%trim (subseq trimmed start end)))))
                    (incf index))
                   ((and (eq section :groups) (%entry-line-p line))
                    (multiple-value-bind (title path) (%parse-entry line)
                      (declare (ignore title))
                      (when current-group
                        (push path (catalog-group-paths current-group))))
                    (incf index))
                   ((and (eq section :files) (%entry-line-p line))
                    (multiple-value-bind (title path) (%parse-entry line)
                      (let ((book (make-catalog-book
                                   :id (wiki-path-id path)
                                   :title (%strip-markdown-extension title)
                                   :path path
                                   :topic (or current-subdirectory (%topic-name current-topic))
                                   :kind :math)))
                        (let ((close (position #\) line :from-end t)))
                          (when close
                            (let ((tail (subseq line (1+ close))))
                              (when (search "`" tail)
                                (%parse-math-metadata-line book tail)))))
                        (incf index)
                        (loop while (and (< index count)
                                         (%indented-p (aref lines index))
                                         (not (%entry-line-p (aref lines index)))
                                         (not (%subsection-title (aref lines index))))
                              do (let ((meta-line (aref lines index)))
                                   (cond ((search "`" meta-line)
                                          (%parse-math-metadata-line book meta-line))
                                         ((search ">" meta-line)
                                          (%parse-math-toc-line book meta-line)))
                                   (incf index)))
                        (push-book book))))
                   ((and (member section '(:authors :topics))
                         (%table-cells line))
                    (handle-table-row (%table-cells line))
                    (incf index))
                   ((and (null section)
                         (search "total_files:" line))
                    (push (cons :total-files (%parse-integer-prefix line)) metadata)
                    (incf index))
                   ((and (null section)
                         (search "total_pages:" line))
                    (push (cons :total-pages (%parse-integer-prefix line)) metadata)
                    (incf index))
                   ((and (null section)
                         (search "base_path:" line))
                    (push (cons :base-path (%trim (subseq line (+ 10 (search "base_path:" line)))))
                          metadata)
                    (incf index))
                   (t (incf index)))))
      (dolist (group groups)
        (setf (catalog-group-paths group) (nreverse (catalog-group-paths group))))
      (make-catalog-index :format :math
                      :readme readme
                      :root root
                      :books (nreverse books)
                      :authors (nreverse authors)
                      :topics (nreverse topics)
                      :groups (nreverse groups)
                      :metadata (nreverse metadata)))))

;;; ---------------------------------------------------------------------------
;;; Physics README
;;; ---------------------------------------------------------------------------

(defun %parse-physics-book (lines index count readme root)
  "Parse one `### path` FILE INDEX entry; return (values BOOK NEXT-INDEX)."
  (let* ((heading (%subsection-title (aref lines index)))
         (relative heading)
         (book (make-catalog-book :id (wiki-path-id relative)
                              :title (%strip-markdown-extension
                                      (wiki-path-title relative))
                              :path relative
                              :topic (car (uiop:split-string relative
                                                             :separator '(#\/)))
                              :kind :physics))
         (next (1+ index)))
    (loop while (and (< next count)
                     (not (%subsection-title (aref lines next)))
                     (not (%section-title (aref lines next))))
          do (let ((line (%trim (aref lines next))))
               (cond ((search "topic:" line)
                      (setf (catalog-book-topic book)
                            (%trim (subseq line (+ 6 (search "topic:" line))))))
                     ((search "pages:" line)
                      (setf (catalog-book-pages book)
                            (%parse-integer-prefix
                             (subseq line (+ 6 (search "pages:" line))))))
                     ((search "size_bytes:" line)
                      (setf (catalog-book-size book)
                            (%parse-integer-prefix
                             (subseq line (+ 11 (search "size_bytes:" line))))))
                     ((search "path:" line)
                      (let ((path (%trim (subseq line (+ 5 (search "path:" line))))))
                        (setf (catalog-book-metadata book)
                              (list :absolute-path path))))
                     ((search "content_preview:" line)
                      (incf next)
                      (let ((preview '()))
                        (loop while (and (< next count)
                                         (%indented-p (aref lines next))
                                         (not (%subsection-title (aref lines next))))
                              do (push (%trim (aref lines next)) preview)
                                 (incf next))
                        (setf (catalog-book-preview book)
                              (format nil "~{~a~^~%~}" (nreverse preview))))
                      (decf next))))
               (incf next))
    (values book next)))

(defun %parse-physics-topic-line (line)
  "Parse `- \\`topic/\\`: description (N files, M pages)`."
  (let* ((text (%trim line))
         (open (position #\` text))
         (close (and open (position #\` text :start (1+ open))))
         (open-paren (position #\( text :from-end t)))
    (when (and open close)
      (make-catalog-topic
       :name (string-trim "/" (subseq text (1+ open) close))
       :description (and open-paren
                         (string-left-trim '(#\: #\Space #\Tab)
                                           (%trim (subseq text (1+ close)
                                                          open-paren))))
       :count (and open-paren (%parse-integer-prefix (subseq text open-paren)))))))

(defun %parse-physics-readme (lines readme root)
  (let ((books '())
        (topics '())
        (metadata '())
        (section nil)
        (index 0)
        (count (length lines)))
    (loop while (< index count)
          do (let ((line (aref lines index)))
               (cond
                 ((%section-title line)
                  (let ((title (%section-title line)))
                    (setf section (cond ((search "METADATA" title) :metadata)
                                        ((search "TOPIC" title) :topics)
                                        ((search "FILE INDEX" title) :files)
                                        (t nil))))
                  (incf index))
                 ((and (eq section :metadata) (search "total_files:" line))
                  (push (cons :total-files (%parse-integer-prefix line)) metadata)
                  (incf index))
                 ((and (eq section :metadata) (search "total_pages:" line))
                  (push (cons :total-pages (%parse-integer-prefix line)) metadata)
                  (incf index))
                 ((and (eq section :metadata) (search "base_path:" line))
                  (push (cons :base-path
                              (%trim (subseq line (+ 10 (search "base_path:" line)))))
                        metadata)
                  (incf index))
                 ((and (eq section :topics) (search "`" line))
                  (let ((topic (%parse-physics-topic-line line)))
                    (when topic (push topic topics)))
                  (incf index))
                 ((and (eq section :files) (%subsection-title line))
                  (multiple-value-bind (book next)
                      (%parse-physics-book lines index count readme root)
                    (push book books)
                    (setf index next)))
                 (t (incf index)))))
    (make-catalog-index :format :physics
                    :readme readme
                    :root root
                    :books (nreverse books)
                    :authors '()
                    :topics (nreverse topics)
                    :groups '()
                    :metadata (nreverse metadata))))

;;; ---------------------------------------------------------------------------
;;; Public entry points
;;; ---------------------------------------------------------------------------

(defun parse-catalog-readme (path)
  "Parse an OCR README at PATH into an OCR-INDEX.

The format is detected from the section headings: the Math README uses
`## 完整文件列表` and the Physics README uses `## FILE INDEX`."
  (let* ((path (uiop:ensure-absolute-pathname
                (if (pathnamep path) path (uiop:parse-native-namestring path))
                (uiop:getcwd)))
         (text (uiop:read-file-string path :external-format :utf-8))
         (lines (coerce (uiop:split-string text :separator '(#\Newline))
                        'vector))
         (root (uiop:pathname-directory-pathname path)))
    (cond ((search "## 完整文件列表" text)
           (%parse-math-readme lines path root))
          ((search "## FILE INDEX" text)
           (%parse-physics-readme lines path root))
          (t
           (error 'wiki-error :message (format nil "unknown OCR README format: ~a"
                                                path))))))

(defun catalog-index-sexp (index &key (generated (get-universal-time)))
  (list :format 1
        :generated generated
        :format-kind (catalog-index-format index)
        :readme (namestring (catalog-index-readme index))
        :root (namestring (catalog-index-root index))
        :metadata (catalog-index-metadata index)
        :books (mapcar (lambda (book)
                         (list :id (catalog-book-id book)
                               :title (catalog-book-title book)
                               :path (catalog-book-path book)
                               :topic (catalog-book-topic book)
                               :pages (catalog-book-pages book)
                               :size (catalog-book-size book)
                               :language (catalog-book-language book)
                               :level (catalog-book-level book)
                               :lines (catalog-book-lines book)
                               :toc (catalog-book-toc book)
                               :preview (catalog-book-preview book)
                               :publisher (catalog-book-publisher book)
                               :metadata (catalog-book-metadata book)
                               :kind (catalog-book-kind book)))
                       (catalog-index-books index))
        :authors (mapcar (lambda (author)
                           (list :name (catalog-author-name author)
                                 :count (catalog-author-count author)
                                 :paths (catalog-author-paths author)))
                         (catalog-index-authors index))
        :topics (mapcar (lambda (topic)
                          (list :name (catalog-topic-name topic)
                                :count (catalog-topic-count topic)
                                :description (catalog-topic-description topic)))
                        (catalog-index-topics index))
        :groups (mapcar (lambda (group)
                          (list :name (catalog-group-name group)
                                :paths (catalog-group-paths group)))
                        (catalog-index-groups index))))

;;; ---------------------------------------------------------------------------
;;; Snapshots
;;; ---------------------------------------------------------------------------

(defun catalog-book-from-sexp (sexp)
  (make-catalog-book :id (getf sexp :id)
                 :title (getf sexp :title)
                 :path (getf sexp :path)
                 :topic (getf sexp :topic)
                 :pages (getf sexp :pages)
                 :size (getf sexp :size)
                 :language (getf sexp :language)
                 :level (getf sexp :level)
                 :lines (getf sexp :lines)
                 :toc (getf sexp :toc)
                 :preview (getf sexp :preview)
                 :publisher (getf sexp :publisher)
                 :metadata (getf sexp :metadata)
                 :kind (getf sexp :kind)))

(defun catalog-index-write (index path)
  "Write INDEX to PATH as a `read`-able plist tree."
  (ensure-directories-exist path)
  (with-open-file (stream path :direction :output
                               :if-exists :supersede
                               :if-does-not-exist :create
                               :external-format :utf-8)
    (let ((*print-pretty* t)
          (*print-case* :downcase))
      (prin1 (catalog-index-sexp index) stream)
      (terpri stream)))
  path)

(defun catalog-index-from-sexp (sexp)
  (unless (eql (getf sexp :format) 1)
    (error 'wiki-error :message (format nil "unknown OCR index format ~s"
                                         (getf sexp :format))))
  (make-catalog-index
   :format (getf sexp :format-kind)
   :readme (uiop:parse-native-namestring (getf sexp :readme))
   :root (uiop:parse-native-namestring (getf sexp :root))
   :books (mapcar #'catalog-book-from-sexp (getf sexp :books))
   :authors (mapcar (lambda (entry)
                      (make-catalog-author :name (getf entry :name)
                                       :count (getf entry :count)
                                       :paths (getf entry :paths)))
                    (getf sexp :authors))
   :topics (mapcar (lambda (entry)
                     (make-catalog-topic :name (getf entry :name)
                                     :count (getf entry :count)
                                     :description (getf entry :description)))
                   (getf sexp :topics))
   :groups (mapcar (lambda (entry)
                     (make-catalog-group :name (getf entry :name)
                                     :paths (getf entry :paths)))
                   (getf sexp :groups))
   :metadata (getf sexp :metadata)))

(defun catalog-index-read (path)
  "Read a snapshot written by `catalog-index-write`."
  (with-open-file (stream path :direction :input :external-format :utf-8)
    (catalog-index-from-sexp (read stream nil nil))))

(defun catalog-library-sexp (indexes &key (generated (get-universal-time)))
  (list :format 1
        :generated generated
        :libraries (mapcar (lambda (index)
                             (catalog-index-sexp index :generated generated))
                           indexes)))

(defun catalog-library-write (indexes path)
  "Write several OCR indexes into one snapshot."
  (ensure-directories-exist path)
  (with-open-file (stream path :direction :output
                               :if-exists :supersede
                               :if-does-not-exist :create
                               :external-format :utf-8)
    (let ((*print-pretty* t)
          (*print-case* :downcase))
      (prin1 (catalog-library-sexp indexes) stream)
      (terpri stream)))
  path)

(defun catalog-library-read (path)
  "Read a snapshot written by `catalog-library-write`; returns a list of indexes."
  (with-open-file (stream path :direction :input :external-format :utf-8)
    (let* ((sexp (read stream nil nil))
           (format (getf sexp :format)))
      (unless (eql format 1)
        (error 'wiki-error :message (format nil "unknown OCR library format ~s"
                                             format)))
      (mapcar #'catalog-index-from-sexp (getf sexp :libraries)))))
