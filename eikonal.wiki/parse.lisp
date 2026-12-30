;;;; eikonal.wiki — page readers for `.eikon` and Markdown.
;;;;
;;;; The scanner is deliberately tolerant: a page that the editor would open
;;;; read-only still contributes its headings, anchors, and links to navigation.
;;;; `.eikon` bodies are read with `*read-eval*` off and an explicit package
;;;; stub, so scanning never executes page code.
(cl:in-package #:eikonal.wiki)

;;; ---------------------------------------------------------------------------
;;; Header fields
;;; ---------------------------------------------------------------------------

(defun %header-line-p (line)
  (and (>= (length line) 3) (string= ";;;" line :end1 3 :end2 3)))

(defun %parse-header-line (line)
  "Split `;;; key: value` into (values key value); NIL when malformed."
  (let* ((text (subseq line 3))
         (colon (position #\: text)))
    (when colon
      (values (string-downcase (string-trim '(#\Space #\Tab)
                                            (subseq text 0 colon)))
              (string-trim '(#\Space #\Tab)
                           (subseq text (1+ colon)))))))

(defun %field-value (fields name &optional default)
  (let ((entry (assoc name fields :test #'string=)))
    (if entry (cdr entry) default)))

(defun %split-aliases (value)
  "Split a header alias value on commas, semicolons, and whitespace."
  (when (and value (plusp (length value)))
    (remove-if (lambda (item) (zerop (length item)))
               (uiop:split-string value
                                  :separator '(#\, #\; #\Space #\Tab)))))

(defun %normalize-header-key (key)
  "Normalize an old `eikonal-*` or new preamble field name to the common key.

The reader accepts both the old `;;;` page header and the v1 `(preamble …)`
form while the corpus is in transition.  Callers should see one spelling.
"
  (let ((key (string-downcase key)))
    (if (and (>= (length key) 8) (string= "eikonal-" key :end2 8))
        (subseq key 8)
        key)))

(defun %field-value-string (value)
  "Represent one header/preamble field VALUE as the string the page API stores."
  (cond ((stringp value) value)
        ((null value) "")
        ((symbolp value) (string-downcase (symbol-name value)))
        ((integerp value) (princ-to-string value))
        ((listp value)
         (format nil "~{~a~^ ~}" (mapcar #'%field-value-string value)))
        (t (princ-to-string value))))

(defun %legacy-header-p (text)
  "True when TEXT starts with a `;;;` page header line."
  (let ((newline (position #\Newline text)))
    (%header-line-p (if newline (subseq text 0 newline) text))))

(defun %read-legacy-header (text)
  "Read the leading `;;;` header from TEXT.

Returns (values FIELDS BODY); field keys are normalized by
`%normalize-header-key`."
  (let ((lines (uiop:split-string text :separator '(#\Newline)))
        (fields '())
        (body-lines '())
        (in-header t))
    (dolist (line lines)
      (cond ((and in-header (%header-line-p line))
             (multiple-value-bind (key value) (%parse-header-line line)
               (when key
                 (push (cons (%normalize-header-key key) value) fields))))
            (t
             (setf in-header nil)
             (push line body-lines))))
    (values (nreverse fields)
            (format nil "~{~a~^~%~}" (nreverse body-lines)))))

(defun %reader-package ()
  "The scratch package the tolerant page reader interns body symbols in."
  (or (find-package "EIKONAL.WIKI.READER")
      (make-package "EIKONAL.WIKI.READER" :use '("CL"))))

(defun %preamble-form-p (form)
  "True when FORM is the page preamble form."
  (and (consp form)
       (symbolp (first form))
       (string-equal "PREAMBLE" (symbol-name (first form)))))

(defun %skip-page-whitespace (text index)
  "Move INDEX past whitespace and comments in TEXT."
  (let ((length (length text)))
    (loop
      (when (>= index length) (return index))
      (let ((char (char text index)))
        (cond ((member char '(#\Space #\Tab #\Newline #\Return #\Page))
               (incf index))
              ((char= char #\;)
               (let ((newline (position #\Newline text :start index)))
                 (setf index (if newline (1+ newline) length))))
              ((and (char= char #\#)
                    (< (1+ index) length)
                    (char= (char text (1+ index)) #\|))
               (let ((close (search "|#" text :start2 (+ index 2))))
                 (setf index (if close (+ close 2) length))))
              (t (return index)))))))

(defun %leading-preamble-p (text)
  "True when the first top-level form in TEXT is `(preamble …)`."
  (let ((index (%skip-page-whitespace text 0)))
    (when (and (< index (length text))
               (char= (char text index) #\())
      (let* ((start (1+ index))
             (end (loop for i from start
                        while (and (< i (length text))
                                   (not (member (char text i)
                                                '(#\Space #\Tab #\Newline #\Return
                                                  #\Page #\( #\)))))
                        finally (return i)))
             (token (subseq text start end))
             (colon (position #\: token :from-end t)))
        (string-equal (if colon (subseq token (1+ colon)) token)
                      "preamble")))))

(defun %read-preamble-form (text)
  "Return (values FORM END) for a leading v1 preamble, or NIL."
  (when (%leading-preamble-p text)
    (with-input-from-string (in text)
      (let ((*read-eval* nil)
            ;; EIKONAL.PAGE:READ-PAGE-PREAMBLE matches the preamble symbol by
            ;; package identity, so read the first form in that package.
            (*package* (or (find-package "EIKONAL.PAGE") (%reader-package))))
        (handler-case
            (let ((form (read in nil :eof)))
              (when (and (consp form) (%preamble-form-p form))
                (values form (file-position in))))
          (error () (values nil nil)))))))

(defun %body-after-form (text end)
  "Return TEXT after END, dropping one line break between preamble and body."
  (let ((length (length text)))
    (cond ((>= end length) "")
          ((char= (char text end) #\Newline) (subseq text (1+ end)))
          ((and (char= (char text end) #\Return)
                (< (1+ end) length)
                (char= (char text (1+ end)) #\Newline))
           (subseq text (+ end 2)))
          (t (subseq text end)))))

(defun %preamble-field-alist (form)
  "Read FORM through EIKONAL.PAGE and return its fields as an alist.

Values are normalized to strings so callers that predate the preamble keep the
same field view.
"
  (let ((preamble (handler-case (eikonal.page:read-page-preamble form)
                    (error () nil))))
    (when preamble
      (loop for (key . value) in (eikonal.page:page-preamble-fields preamble)
            collect (cons key (%field-value-string value))))))

(defun read-page-header (text)
  "Read the leading page preamble or legacy `;;;` header from TEXT.

Returns (values FIELDS BODY).  FIELDS is an alist of normalized lower-case
string keys to string values, in file order.  BODY is TEXT after the preamble
or header.  A `(preamble …)` is read and validated through EIKONAL.PAGE; the
old `;;;` form stays readable while knowledge pages are migrated.
"
  (cond
    ((%legacy-header-p text)
     (%read-legacy-header text))
    (t
     (multiple-value-bind (form end) (%read-preamble-form text)
       (if form
           (values (%preamble-field-alist form)
                   (%body-after-form text end))
           (values nil text))))))

;;; ---------------------------------------------------------------------------
;;; Text builder
;;; ---------------------------------------------------------------------------

(defstruct (%builder (:constructor %make-builder) (:conc-name builder-))
  (chunks '())
  (length 0))

(defun %emit (builder string)
  (when (plusp (length string))
    (push string (builder-chunks builder))
    (incf (builder-length builder) (length string))))

(defun %emit-newline (builder)
  (%emit builder (string #\Newline)))

(defun %builder-string (builder)
  (with-output-to-string (out)
    (dolist (chunk (nreverse (builder-chunks builder)))
      (write-string chunk out))))

(defstruct (%state (:constructor %make-state) (:conc-name state-))
  (anchors '())
  (links '()))

;;; ---------------------------------------------------------------------------
;;; Anchors
;;; ---------------------------------------------------------------------------

(defun %unique-anchor-id (id anchors)
  "Return ID, or ID-2/ID-3/... when it is already taken."
  (if (null (find id anchors :key #'wiki-anchor-id :test #'string=))
      id
      (loop for index from 2
            for candidate = (format nil "~a-~d" id index)
            unless (find candidate anchors :key #'wiki-anchor-id :test #'string=)
              return candidate)))

(defun %add-anchor (anchors id title level kind start &optional end)
  (let ((anchor (make-wiki-anchor :id (%unique-anchor-id id anchors)
                                  :title title
                                  :level level
                                  :kind kind
                                  :start start
                                  :end end)))
    (cons anchor anchors)))

;;; ---------------------------------------------------------------------------
;;; Link extraction
;;; ---------------------------------------------------------------------------

(defun %link-target-char-p (character)
  (or (alphanumericp character)
      (alpha-char-p character)
      (wiki-cjk-char-p character)
      (member character '(#\- #\_ #\. #\/ #\# #\% #\:) :test #'char=)))

(defun %trim-link-target (target)
  (string-trim '(#\Space #\Tab #\Newline #\Return
                 #\, #\; #\. #\: #\) #\] #\> #\" #\' #\。
                 #\， #\； #\： #\） #\】 #\》)
               target))

(defun %parse-link-target (target raw start end label)
  "Build a WIKI-LINK from TARGET (possibly with `#anchor`).

A leading `wiki:` scheme is accepted (bracket syntax may write it); a target
that is only `#anchor` keeps an empty page so the graph can resolve it against
the source page."
  (let* ((target (%trim-link-target target))
         (target (if (and (>= (length target) 5)
                          (string-equal "wiki:" target :end2 5))
                     (subseq target 5)
                     target))
         (hash (position #\# target))
         (page (if hash (subseq target 0 hash) target))
         (anchor (and hash (subseq target (1+ hash)))))
    (when (or (plusp (length page)) (plusp (length (or anchor ""))))
      (make-wiki-link :raw raw
                      :target page
                      :anchor (and anchor (plusp (length anchor)) anchor)
                      :label label
                      :start start
                      :end end))))

(defun %wiki-uri-links (text offset)
  "Find `wiki:Page#anchor` URIs in TEXT; return WIKI-LINK records.

The link END excludes trailing punctuation: the target is trimmed first and the
end is recomputed from the trimmed length, so `wiki:Alpha.` does not make the
period clickable."
  (let ((links '())
        (position 0)
        (needle "wiki:"))
    (loop
      for found = (search needle text :start2 position :test #'char-equal)
      while found
      do (let* ((target-start (+ found (length needle)))
                (raw-end (loop for index from target-start
                               while (and (< index (length text))
                                          (%link-target-char-p (char text index)))
                               finally (return index)))
                (raw-target (subseq text target-start raw-end))
                (target (%trim-link-target raw-target))
                (end (+ target-start (length target))))
           (when (and (plusp (length target))
                      (> end target-start))
             (let ((link (%parse-link-target target
                                             (subseq text found end)
                                             (+ offset found)
                                             (+ offset end)
                                             nil)))
               (when link (push link links))))
           (setf position (max (1+ found) raw-end))))
    (nreverse links)))

(defun %bracket-links (text offset)
  "Find `[[Page#anchor|label]]` links in TEXT."
  (let ((links '())
        (position 0))
    (loop
      (let ((open (search "[[" text :start2 position)))
        (unless open (return))
        (let ((close (search "]]" text :start2 (+ open 2))))
          (if (null close)
              (return)
              (progn
                (let* ((content (subseq text (+ open 2) close))
                       (bar (position #\| content))
                       (target (if bar (subseq content 0 bar) content))
                       (label (and bar (subseq content (1+ bar))))
                       (link (%parse-link-target target
                                                 (subseq text open (+ close 2))
                                                 (+ offset open)
                                                 (+ offset close 2)
                                                 label)))
                  (when link (push link links)))
                (setf position (+ close 2)))))))
    (nreverse links)))

(defun wiki-extract-links (text &key (offset 0))
  "Extract semantic links from TEXT.

Offsets in the returned records are relative to the page, so OFFSET shifts them.
`[[Page]]` and `wiki:Page` are both accepted; duplicates created by overlapping
syntax are removed."
  (let* ((brackets (%bracket-links text offset))
         ;; A `wiki:` inside `[[...]]` (target or label) is display text of the
         ;; bracket link, not a second link.  Drop URI records that fall inside a
         ;; bracket span before deduping.
         (uris (remove-if
                (lambda (uri)
                  (some (lambda (bracket)
                          (and (<= (wiki-link-start bracket)
                                   (wiki-link-start uri))
                               (< (wiki-link-start uri)
                                  (wiki-link-end bracket))))
                        brackets))
                (%wiki-uri-links text offset)))
         (sorted (sort (append brackets uris) #'< :key #'wiki-link-start))
         (unique '()))
    (dolist (link sorted)
      (unless (some (lambda (previous)
                      (and (= (wiki-link-start previous) (wiki-link-start link))
                           (string= (wiki-link-target previous)
                                    (wiki-link-target link))))
                    unique)
        (push link unique)))
    (nreverse unique)))

;;; ---------------------------------------------------------------------------
;;; Safe `.eikon` reading
;;; ---------------------------------------------------------------------------

(defun %strip-package-prefixes (text)
  "Remove `pkg:` prefixes from symbols outside strings and comments.

The wiki scanner does not need the provider packages to exist, and creating stubs
would still require every exported symbol.  A lexical rewrite lets `read` intern
`document` and `block` in the reader package while keywords (`:heading`)
keep their meaning."
  (let ((out (make-string-output-stream))
        (length (length text))
        (index 0)
        (in-string nil)
        (escaped nil)
        (in-comment nil))
    (loop while (< index length)
          do (let ((character (char text index)))
               (cond
                 (in-string
                  (write-char character out)
                  (cond (escaped (setf escaped nil))
                        ((char= character #\\) (setf escaped t))
                        ((char= character #\") (setf in-string nil)))
                  (incf index))
                 (in-comment
                  (write-char character out)
                  (when (char= character #\Newline)
                    (setf in-comment nil))
                  (incf index))
                 ((char= character #\;) (setf in-comment t)
                  (write-char character out)
                  (incf index))
                 ((char= character #\") (setf in-string t)
                  (write-char character out)
                  (incf index))
                 ((and (or (alpha-char-p character)
                           (char= character #\_))
                       (or (zerop index)
                           (not (char= (char text (1- index)) #\#))))
                  (let ((end index))
                    (loop while (and (< end length)
                                     (let ((next (char text end)))
                                       (or (alphanumericp next)
                                           (member next '(#\. #\- #\+ #\_)
                                                   :test #'char=))))
                          do (incf end))
                    (if (and (< end length)
                             (char= (char text end) #\:)
                             (or (= (1+ end) length)
                                 (not (char= (char text (1+ end)) #\:))))
                        (setf index (1+ end))
                        (progn
                          (write-string text out :start index :end end)
                          (setf index end)))))
                 (t (write-char character out)
                    (incf index)))))
    (get-output-stream-string out)))

(defun %read-forms (text)
  "Read top-level forms from TEXT without evaluating them."
  (let ((*read-eval* nil)
        (*package* (or (find-package "EIKONAL.WIKI.READER")
                       (make-package "EIKONAL.WIKI.READER" :use '("CL"))))
        (stream (make-string-input-stream (%strip-package-prefixes text)))
        (forms '()))
    (loop for form = (read stream nil :eof)
          until (eq form :eof)
          do (push form forms))
    (nreverse forms)))

(defun %quoted-value (form)
  "Evaluate the tiny constructor forms used for attributes."
  (cond ((and (consp form) (eq (first form) 'quote))
         (second form))
        ((and (consp form) (string-equal (symbol-name (first form)) "LIST"))
         (rest form))
        (t form)))

(defun %plist-value (plist key &optional default)
  (let ((value (getf plist key :eikonal-wiki-missing)))
    (if (eq value :eikonal-wiki-missing) default value)))

(defun %symbol-name-is (form name)
  (and (symbolp form) (string-equal (symbol-name form) name)))

(defun %hyperlink-form-p (form)
  "True when FORM is a `.eikon` hyperlink object constructor.

The page generator writes `(link LABEL URL)`; the package prefix is stripped
before READ, so the symbol name is enough here."
  (and (consp form)
       (symbolp (first form))
       (string-equal (symbol-name (first form)) "LINK")))

(defun %wiki-url-target (url)
  "Return the page#anchor part of a `wiki:` URL, or NIL for another scheme."
  (when (and (stringp url)
             (>= (length url) 5)
             (string-equal "wiki:" url :end2 5))
    (subseq url 5)))

(defun %collect-strings (form)
  "Concatenate the string leaves of FORM; used for heading titles.

A hyperlink object contributes its label, never its URL: the URL is link
metadata (and may contain `#`/punctuation), not page text."
  (cond ((stringp form) form)
        ((%hyperlink-form-p form) (%collect-strings (second form)))
        ((consp form) (format nil "~{~a~}" (mapcar #'%collect-strings form)))
        (t "")))

(defun %block-page-form-p (form)
  "FORM 是不是块页面元素构造器。

当前方言写 `BLOCK`；生成器也只写短名。"
  (and (consp form)
       (%symbol-name-is (first form) "BLOCK")))

(defun %walk-form (form builder state)
  "Append FORM's text to BUILDER and collect anchors/links.

ATTRS like `(list :heading-level 1 :id \"x\")` are read as data, never eval'd."
  (cond
    ((stringp form)
     (let ((offset (builder-length builder)))
       (%emit builder form)
       (dolist (link (wiki-extract-links form :offset offset))
         (push link (state-links state)))))
    ((eq form :line) (%emit-newline builder))
    ((symbolp form) nil)
    ((consp form)
     (cond
       ((%hyperlink-form-p form)
        (let* ((label (%collect-strings (second form)))
               (url (third form))
               (offset (builder-length builder)))
          (%emit builder label)
          (let ((target (%wiki-url-target url)))
            (when target
              (let ((link (%parse-link-target target (or url "")
                                              offset (+ offset (length label))
                                              label)))
                (when link (push link (state-links state))))))))
       ((%block-page-form-p form)
        (let* ((kind (second form))
               (children (third form))
               (attributes (%quoted-value
                            (%plist-value (cdddr form) :attributes nil)))
               (attrs (if (listp attributes) attributes '())))
          (cond
            ((and (symbolp kind) (string-equal (symbol-name kind) "HEADING"))
             (let* ((title (%collect-strings children))
                    (level (or (%plist-value attrs :heading-level 1) 1))
                    (explicit (%plist-value attrs :id nil))
                    (id (or explicit
                            (wiki-slug (if (plusp (length title))
                                           title "heading")))))
               (let ((offset (builder-length builder)))
                 (setf (state-anchors state)
                       (%add-anchor (state-anchors state) id title level :heading
                                    offset (+ offset (length title))))
                 (%emit builder title)
                 (%emit-newline builder)
                 (dolist (link (wiki-extract-links title :offset offset))
                   (push link (state-links state))))))
            (t
             (let ((start (builder-length builder))
                   (explicit (%plist-value attrs :id nil)))
               (%walk-form children builder state)
               (let ((end (builder-length builder)))
                 (%emit-newline builder)
                 ;; N4：非 heading 块上的 `:id` 也是可寻址 anchor（kind
                 ;; :explicit，范围覆盖块文字）。以前文档说有、解析器不产，
                 ;; 链接会静默变成 missing-anchor。
                 (when explicit
                   (let ((title (%collect-strings children)))
                     (setf (state-anchors state)
                           (%add-anchor (state-anchors state)
                                        (princ-to-string explicit)
                                        (if (plusp (length title))
                                            title
                                            (princ-to-string explicit))
                                        nil :explicit start end))))))))))
       ((%symbol-name-is (first form) "DOCUMENT")
        (dolist (child (rest form))
          (%walk-form child builder state)))
       (t
        (dolist (child form)
          (%walk-form child builder state)))))
    (t nil)))

;;; ---------------------------------------------------------------------------
;;; Page constructors
;;; ---------------------------------------------------------------------------

(defun string-replace-all (needle replacement text)
  "Replace every occurrence of NEEDLE in TEXT."
  (let ((position 0)
        (out (make-string-output-stream)))
    (loop for found = (search needle text :start2 position)
          while found
          do (write-string text out :start position :end found)
             (write-string replacement out)
             (setf position (+ found (length needle))))
    (write-string text out :start position)
    (get-output-stream-string out)))

(defun %page-aliases (fields title relative-path)
  (let ((aliases '()))
    (labels ((add (value)
               (when (and value (plusp (length value)))
                 (pushnew value aliases :test #'string-equal))))
      (add title)
      (add (wiki-slug title))
      (add (wiki-path-title relative-path))
      (add (wiki-slug (wiki-path-title relative-path)))
      (dolist (field '("alias" "aliases"))
        (dolist (alias (%split-aliases (%field-value fields field)))
          (add alias))))
    (nreverse aliases)))

(defparameter *wiki-page-text-limit* 20000
  "Maximum characters of body text kept in a page record.

Navigation and link extraction need anchors and links, not whole books; the file
on disk remains the full text.  Keeping 500MB of OCR text in the index would
make a full scan need several gigabytes of heap for no navigation benefit.")

(defun %limit-text (text)
  (if (and *wiki-page-text-limit*
           (> (length text) *wiki-page-text-limit*))
      (subseq text 0 *wiki-page-text-limit*)
      text))

(defun %make-page (relative-path fields title anchors links text format)
  (let* ((explicit-id (%field-value fields "id"))
         (id (or explicit-id (wiki-path-id relative-path)))
         (page-title (or title
                         (%field-value fields "title")
                         (wiki-path-title relative-path))))
    (let* ((limited (%limit-text text))
           (truncated-p (and (stringp text) (stringp limited)
                             (/= (length text) (length limited)))))
      (make-wiki-page :id id
                      :path relative-path
                      :title page-title
                      :aliases (%page-aliases fields page-title relative-path)
                      :anchors anchors
                      :links links
                      :fields fields
                      :text limited
                      :text-truncated-p truncated-p
                      :format format))))

(defun parse-eikon-page (path &key root)
  "Parse a `.eikon` file at PATH.

ROOT is the corpus root used for the relative path; when NIL the file's
directory is used.  Returns a WIKI-PAGE.  Page code is read, never evaluated."
  (let* ((text (uiop:read-file-string path :external-format :utf-8))
         (relative (if root (wiki-relative-path root path)
                       (file-namestring path))))
    (multiple-value-bind (fields body) (read-page-header text)
      (let ((builder (%make-builder))
            (state (%make-state)))
        (handler-case
            (let ((*read-eval* nil)
                  (*package* (%reader-package)))
              (dolist (form (%read-forms body))
                (%walk-form form builder state)))
          (error ()
            ;; A malformed body still has searchable text; drop the parse and
            ;; keep the raw body, so navigation never fails on one bad page.
            (setf state (%make-state)
                  builder (%make-builder))
            (%emit builder body)))
        (when (and (%field-value fields "wiki-links")
                   (string-equal (%field-value fields "wiki-links")
                                 "none"))
          ;; Converted evidence pages keep LaTeX; `[[...]]` there is math, not
          ;; a wiki link.  The header opts out of link extraction.
          (setf (state-links state) '()))
        (let* ((page-text (%builder-string builder))
               (anchors (nreverse (state-anchors state)))
               (first-heading (or (find-if (lambda (anchor)
                                             (and (eq (wiki-anchor-kind anchor)
                                                      :heading)
                                                  (or (null (wiki-anchor-level anchor))
                                                      (< (wiki-anchor-level anchor) 6))))
                                           anchors)
                                  (find :heading anchors :key #'wiki-anchor-kind))))
          (%make-page relative fields
                      (and first-heading (wiki-anchor-title first-heading))
                      anchors
                      (nreverse (state-links state))
                      page-text
                      :eikon))))))

(defun %markdown-heading (line)
  "Return (values LEVEL TITLE) when LINE is an ATX heading.

CommonMark allows one to six `#' characters; seven or more is plain text.
This used to accept any count, so the wiki turned lines the markdown package
treated as text into headings."
  (let ((level 0))
    (loop while (and (< level (length line))
                     (char= (char line level) #\#))
          do (incf level))
    (if (and (plusp level) (<= level 6)
             (< level (length line))
             (member (char line level) '(#\Space #\Tab) :test #'char=))
        (values level (string-trim '(#\Space #\Tab)
                                    (subseq line level)))
        (values nil nil))))

(defun %markdown-fence-marker (line)
  "Return the ```` ``` ```` / `~~~` fence marker on LINE, or NIL.

Used to skip headings/links inside fenced code blocks."
  (let ((trimmed (string-trim '(#\Space #\Tab) line)))
    (when (and (>= (length trimmed) 3)
               (or (string= "```" trimmed :end2 3)
                   (string= "~~~" trimmed :end2 3)))
      (subseq trimmed 0 3))))

(defun parse-markdown-page (path &key root)
  "Parse a Markdown page (the OCR evidence layer) into a WIKI-PAGE.

Headings become anchors; `<--- Page Split --->` markers become `#p-N` page
anchors; OCR sentence artifacts are removed.  Links use the same `wiki:` and
`[[...]]` syntax as `.eikon`."
  (let* ((text (uiop:read-file-string path :external-format :utf-8))
         (relative (if root (wiki-relative-path root path)
                       (file-namestring path)))
         (lines (uiop:split-string text :separator '(#\Newline)))
         (builder (%make-builder))
         (anchors '())
         (links '())
         (page-number 0)
         (fence nil))
    (dolist (line lines)
      (setf line (string-replace-all "<｜end▁of▁sentence｜>" "" line))
      (let ((marker (%markdown-fence-marker line)))
        (cond
          ;; Code fences are display text: headings/links inside them are not
          ;; graph edges (`##` in a shell snippet used to become a heading).
          (marker
           (setf fence (if fence nil marker))
           (%emit builder line)
           (%emit-newline builder))
          (fence
           (%emit builder line)
           (%emit-newline builder))
          ((search "<--- Page Split --->" line)
           (incf page-number)
           (let ((offset (builder-length builder)))
             (setf anchors (cons (make-wiki-anchor :id (format nil "p-~d" page-number)
                                                   :title (format nil "page ~d"
                                                                  page-number)
                                                   :level nil
                                                   :kind :page
                                                   :start offset
                                                   :end offset)
                                 anchors)))
           (%emit-newline builder))
          (t
           (multiple-value-bind (level title) (%markdown-heading line)
             (if level
                 (let* ((id (wiki-slug title))
                        (unique (%unique-anchor-id id anchors))
                        (offset (builder-length builder)))
                   (setf anchors (cons (make-wiki-anchor :id unique
                                                         :title title
                                                         :level level
                                                         :kind :heading
                                                         :start offset
                                                         :end (+ offset (length title)))
                                       anchors))
                   (%emit builder title)
                   (%emit-newline builder)
                   (dolist (link (wiki-extract-links title :offset offset))
                     (push link links)))
                 (let ((offset (builder-length builder)))
                   (%emit builder line)
                   (%emit-newline builder)
                   (dolist (link (wiki-extract-links line :offset offset))
                     (push link links)))))))))
    (let* ((anchors (nreverse anchors))
           (first-heading (find :heading anchors :key #'wiki-anchor-kind)))
      (%make-page relative nil
                  (and first-heading (wiki-anchor-title first-heading))
                  anchors
                  (nreverse links)
                  (%builder-string builder)
                  :markdown))))

(defun scan-page (path &key root)
  "Parse PATH as an `.eikon` page or, when the extension says so, Markdown."
  (let ((type (string-downcase (or (pathname-type path) ""))))
    (cond ((string= type "eikon") (parse-eikon-page path :root root))
          ((member type '("md" "markdown") :test #'string=)
           (parse-markdown-page path :root root))
          (t (error 'wiki-page-error
                    :path (namestring path)
                    :message "not a wiki page type")))))
