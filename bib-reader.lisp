;;;; eikonal.ebib — .bib reader.
;;;;
;;;; A hand-written scanner rather than a regular-expression parser: BibTeX's
;;;; braces, quotes, #-concatenation and @string macros need a small state
;;;; machine, and we need exact source offsets so an untouched file can be
;;;; written back byte for byte.
(cl:in-package #:ebib)

;;; ---------------------------------------------------------------------------
;;; Character helpers
;;; ---------------------------------------------------------------------------

(defun %bib-whitespace-p (character)
  (member character '(#\Space #\Tab #\Newline #\Return #\Page) :test #'char=))

(defun %skip-whitespace (source index)
  (let ((length (length source)))
    (loop while (and (< index length)
                     (%bib-whitespace-p (char source index)))
          do (incf index))
    index))

(defun %identifier-character-p (character)
  (or (alphanumericp character)
      (member character '(#\_ #\- #\: #\.) :test #'char=)))

(defun %read-identifier (source index)
  "Return (VALUES TOKEN NEXT-INDEX) for a BibTeX type / macro name."
  (let ((length (length source))
        (start index))
    (loop while (and (< index length)
                     (%identifier-character-p (char source index)))
          do (incf index))
    (values (subseq source start index) index)))

;;; ---------------------------------------------------------------------------
;;; Balanced delimiters
;;; ---------------------------------------------------------------------------

(defun %find-brace-close (source open)
  "Index of the } matching the { at OPEN, or NIL.  Backslash escapes a brace."
  (let ((length (length source))
        (depth 0)
        (index open))
    (loop while (< index length)
          do (let ((character (char source index)))
               (cond
                 ((char= character #\\)
                  (incf index 2))
                 ((char= character #\{)
                  (incf depth)
                  (incf index))
                 ((char= character #\})
                  (decf depth)
                  (if (zerop depth)
                      (return index)
                      (incf index)))
                 (t (incf index)))))))

(defun %find-quote-close (source open)
  "Index of the \" matching the quote at OPEN, or NIL.

Braces inside a quoted value protect a quote (BibTeX's own rule); a backslash
escapes the following character."
  (let ((length (length source))
        (depth 0)
        (index (1+ open)))
    (loop while (< index length)
          do (let ((character (char source index)))
               (cond
                 ((char= character #\\)
                  (incf index 2))
                 ((char= character #\{)
                  (incf depth)
                  (incf index))
                 ((char= character #\})
                  (when (plusp depth) (decf depth))
                  (incf index))
                 ((and (char= character #\") (zerop depth))
                  (return index))
                 (t (incf index)))))))

(defun %find-matching-delimiter (source open open-character close-character)
  "Find the delimiter matching OPEN, for @comment blocks.

For parenthesized blocks both parentheses and braces are tracked, so a ')' inside
{...} does not close the block.  Quotes are skipped only in parenthesized mode."
  (let ((length (length source))
        (depth 0)
        (brace-depth 0)
        (index open))
    (loop while (< index length)
          do (let ((character (char source index)))
               (cond
                 ((char= character #\\)
                  (incf index 2))
                 ((and (char= open-character #\()
                       (char= character #\{))
                  (incf brace-depth)
                  (incf index))
                 ((and (char= open-character #\()
                       (char= character #\}))
                  (when (plusp brace-depth) (decf brace-depth))
                  (incf index))
                 ((and (char= open-character #\()
                       (char= character #\")
                       (zerop brace-depth))
                  (let ((close (%find-quote-close source index)))
                    (setf index (if close (1+ close) length))))
                 ((char= character open-character)
                  (incf depth)
                  (incf index))
                 ((char= character close-character)
                  (decf depth)
                  (if (zerop depth)
                      (return index)
                      (incf index)))
                 (t (incf index)))))))

(defun %skip-to-field-separator (source index close-character)
  "Skip malformed field text up to a top-level comma or CLOSE-CHARACTER."
  (let ((length (length source))
        (brace-depth 0)
        (quoted nil))
    (loop while (< index length)
          do (let ((character (char source index)))
               (cond
                 ((char= character #\\)
                  (incf index 2))
                 (quoted
                  (progn
                    (if (char= character #\")
                        (setf quoted nil)
                        (progn
                          (when (char= character #\{) (incf brace-depth))
                          (when (char= character #\}) (decf brace-depth))))
                    (incf index)))
                 ((char= character #\")
                  (setf quoted t)
                  (incf index))
                 ((char= character #\{)
                  (incf brace-depth)
                  (incf index))
                 ((char= character #\})
                  (if (plusp brace-depth)
                      (progn (decf brace-depth) (incf index))
                      (return index)))
                 ((and (zerop brace-depth)
                       (or (char= character #\,)
                           (char= character close-character)))
                  (return index))
                 (t (incf index)))))
    index))

;;; ---------------------------------------------------------------------------
;;; Values
;;; ---------------------------------------------------------------------------

(defun %parse-value-atom (source index close-character file entry-key)
  "Parse one value atom.

Returns (VALUES TEXT TERM NEXT STYLE).  TERM is a plist used later to expand
@string macros; TEXT is the literal text with outer delimiters removed."
  (let ((length (length source)))
    (when (>= index length)
      (add-diagnostic file :error :missing-value "Missing field value"
                      :entry-key entry-key :start index)
      (return-from %parse-value-atom
        (values "" (list :style :macro :value "" :raw "") index :macro)))
    (let ((character (char source index)))
      (cond
        ;; {braced value}
        ((char= character #\{)
         (let ((close (%find-brace-close source index)))
           (cond
             (close
              (let ((text (subseq source (1+ index) close))
                    (raw (subseq source index (1+ close))))
                (values text
                        (list :style :braced :value text :raw raw :start index)
                        (1+ close)
                        :braced)))
             (t
              (add-diagnostic file :error :unclosed-value
                              "Unclosed braced value" :entry-key entry-key
                              :start index)
              (let ((text (subseq source (1+ index)))
                    (raw (subseq source index)))
                (values text
                        (list :style :braced :value text :raw raw :start index)
                        length
                        :braced))))))
        ;; "quoted value"
        ((char= character #\")
         (let ((close (%find-quote-close source index)))
           (cond
             (close
              (let ((text (subseq source (1+ index) close))
                    (raw (subseq source index (1+ close))))
                (values text
                        (list :style :quoted :value text :raw raw :start index)
                        (1+ close)
                        :quoted)))
             (t
              (add-diagnostic file :error :unclosed-value
                              "Unclosed quoted value" :entry-key entry-key
                              :start index)
              (let ((text (subseq source (1+ index)))
                    (raw (subseq source index)))
                (values text
                        (list :style :quoted :value text :raw raw :start index)
                        length
                        :quoted))))))
        ;; number or @string macro
        (t
         (let ((start index))
           (loop while (and (< index length)
                            (not (%bib-whitespace-p (char source index)))
                            (not (char= (char source index) #\#))
                            (not (char= (char source index) #\,))
                            (not (char= (char source index) close-character)))
                 do (incf index))
           (let* ((raw (subseq source start index))
                  (style (if (and (plusp (length raw))
                                  (every #'digit-char-p raw))
                             :number
                             :macro)))
             (when (zerop (length raw))
               (add-diagnostic file :error :missing-value
                               "Missing field value" :entry-key entry-key
                               :start start)
               (return-from %parse-value-atom
                 (values "" (list :style :macro :value "" :raw "") index :macro)))
             (values raw
                     (list :style style :value raw :raw raw :start start)
                     index
                     style))))))))

(defun %parse-value-expression (source index close-character file entry-key)
  "Parse ATOM (# ATOM)*.

Returns (VALUES TEXT TERMS NEXT STYLE).  TEXT has macros unexpanded."
  (let ((terms '())
        (pieces '())
        (style nil))
    (multiple-value-bind (text term next atom-style)
        (progn
          (setf index (%skip-whitespace source index))
          (%parse-value-atom source index close-character file entry-key))
      (push text pieces)
      (push term terms)
      (setf style atom-style)
      (setf index next)
      ;; # concatenation
      (loop
        (let ((after-space (%skip-whitespace source index)))
          (if (and (< after-space (length source))
                   (char= (char source after-space) #\#))
              (progn
                (setf index (%skip-whitespace source (1+ after-space)))
                (multiple-value-bind (next-text next-term next-index next-style)
                    (%parse-value-atom source index close-character file entry-key)
                  (declare (ignore next-style))
                  (push next-text pieces)
                  (push next-term terms)
                  (setf index next-index
                        style :concat)))
              (return))))
      (values (apply #'concatenate 'string (nreverse pieces))
              (nreverse terms)
              index
              (or style :macro)))))

;;; ---------------------------------------------------------------------------
;;; Blocks
;;; ---------------------------------------------------------------------------

(defun %entry-item (source at type open close file)
  "Parse a normal @type{key, field = value, ...} block.

Recovery policy: keep whatever fields parsed, keep the exact source text, and
report diagnostics.  A malformed entry must never make the whole file vanish."
  (let ((length (length source))
        (index (1+ open))
        (fields '())
        (end nil)
        (key ""))
    (labels ((finish (position)
               (make-bib-source-item
                :kind :entry
                :raw (subseq source at position)
                :start at :end position
                :object (make-bib-entry
                         :key key
                         :type type
                         :fields (nreverse fields)
                         :raw (subseq source at position)
                         :start at
                         :end position
                         :file file)))
             (end-with-diagnostic (message code &key (severity :error))
               (add-diagnostic file severity code message
                               :entry-key key :start at)
               (setf end length)
               (return-from %entry-item (finish length))))
      (setf index (%skip-whitespace source index))
      (when (>= index length)
        (end-with-diagnostic (format nil "Unclosed @~a block" type)
                             :unclosed-entry))
      (when (char= (char source index) close)
        (add-diagnostic file :error :missing-key
                        (format nil "@~a has no citation key" type)
                        :start at)
        (return-from %entry-item (finish (1+ index))))
      ;; Key: up to comma, closing delimiter or whitespace.
      (let ((key-start index))
        (loop while (and (< index length)
                         (not (member (char source index)
                                      (list #\, close #\Space #\Tab
                                            #\Newline #\Return)
                                      :test #'char=)))
              do (incf index))
        (setf key (string-trim '(#\Space #\Tab #\Newline #\Return)
                               (subseq source key-start index))))
      (when (zerop (length key))
        (add-diagnostic file :error :missing-key
                        (format nil "@~a has an empty citation key" type)
                        :start at))
      (setf index (%skip-whitespace source index))
      (when (>= index length)
        (end-with-diagnostic (format nil "Unclosed @~a block" type)
                             :unclosed-entry))
      (when (char= (char source index) close)
        (return-from %entry-item (finish (1+ index))))
      (when (char= (char source index) #\,)
        (incf index))
      ;; Fields.
      (loop
        (setf index (%skip-whitespace source index))
        (loop while (and (< index length)
                         (char= (char source index) #\,))
              do (incf index)
                 (setf index (%skip-whitespace source index)))
        (cond
          ((>= index length)
           (end-with-diagnostic (format nil "Unclosed @~a block" type)
                                :unclosed-entry))
          ((char= (char source index) close)
           (setf end (1+ index))
           (return)))
        (let* ((field-start index)
               (name-start index))
          (loop while (and (< index length)
                           (not (member (char source index)
                                        (list #\= #\, close #\Space #\Tab
                                              #\Newline #\Return)
                                        :test #'char=)))
                do (incf index))
          (let ((name (string-downcase
                       (string-trim '(#\Space #\Tab #\Newline #\Return)
                                    (subseq source name-start index)))))
            (setf index (%skip-whitespace source index))
            (cond
              ((zerop (length name))
               (add-diagnostic file :error :malformed-field
                               "Empty field name" :entry-key key
                               :start field-start)
               (incf index))
              ((>= index length)
               (end-with-diagnostic (format nil "Unclosed @~a block" type)
                                    :unclosed-entry))
              ((char= (char source index) close)
               (add-diagnostic file :warning :malformed-field
                               (format nil "Field ~a has no value" name)
                               :entry-key key :start field-start)
               (setf end (1+ index))
               (return))
              ((not (char= (char source index) #\=))
               (add-diagnostic file :error :malformed-field
                               (format nil "Expected = after field ~a" name)
                               :entry-key key :start field-start)
               (setf index (%skip-to-field-separator source index close))
               (when (and (< index length)
                          (char= (char source index) close))
                 (setf end (1+ index))
                 (return)))
              (t
               (incf index)
               (setf index (%skip-whitespace source index))
               (multiple-value-bind (value terms value-end style)
                   (%parse-value-expression source index close file key)
                 (push (make-bib-field
                        :name name
                        :value value
                        :raw (subseq source index value-end)
                        :style style
                        :start field-start
                        :end value-end
                        :terms terms)
                       fields)
                 (setf index (%skip-whitespace source value-end))
                 (cond
                   ((>= index length)
                    (end-with-diagnostic
                     (format nil "Unclosed @~a block" type)
                     :unclosed-entry))
                   ((char= (char source index) close)
                    (setf end (1+ index))
                    (return))
                   ((char= (char source index) #\,)
                    (incf index))
                   (t
                    ;; BibTeX technically requires a comma; tolerate its
                    ;; absence when the next token starts another field.
                    (add-diagnostic file :warning :missing-comma
                                    (format nil "Missing comma before field ~a"
                                            name)
                                    :entry-key key :start index)
                    (setf index
                          (%skip-to-field-separator source index close))))))))))
      (finish (or end length)))))

(defun %string-block (source at type open close file)
  (declare (ignore type))
  (let ((length (length source))
        (index (1+ open))
        (strings '())
        (end nil))
    (labels ((finish (position)
               (make-bib-source-item :kind :string
                                     :raw (subseq source at position)
                                     :start at :end position
                                     :object (reverse strings))))
      (loop
        (setf index (%skip-whitespace source index))
        (loop while (and (< index length)
                         (char= (char source index) #\,))
              do (incf index)
                 (setf index (%skip-whitespace source index)))
        (cond
          ((>= index length)
           (add-diagnostic file :error :unclosed-entry
                           "@string block is not closed" :start at)
           (setf end length)
           (return))
          ((char= (char source index) close)
           (setf end (1+ index))
           (return)))
        (let ((name-start index))
          (loop while (and (< index length)
                           (not (member (char source index)
                                        (list #\= #\, close #\Space #\Tab
                                              #\Newline #\Return)
                                        :test #'char=)))
                do (incf index))
          (let ((name (string-trim '(#\Space #\Tab #\Newline #\Return)
                                   (subseq source name-start index))))
            (setf index (%skip-whitespace source index))
            (cond
              ((zerop (length name))
               (add-diagnostic file :error :malformed-string
                               "Empty @string name" :start name-start)
               (incf index))
              ((>= index length)
               (add-diagnostic file :error :unclosed-entry
                               "@string block is not closed" :start at)
               (setf end length)
               (return))
              ((char= (char source index) close)
               (add-diagnostic file :warning :malformed-string
                               (format nil "@string ~a has no value" name)
                               :start name-start)
               (setf end (1+ index))
               (return))
              ((not (char= (char source index) #\=))
               (add-diagnostic file :error :malformed-string
                               (format nil "Expected = after @string name ~a" name)
                               :start name-start)
               (setf index (%skip-to-field-separator source index close))
               (when (and (< index length)
                          (char= (char source index) close))
                 (setf end (1+ index))
                 (return)))
              (t
               (incf index)
               (setf index (%skip-whitespace source index))
               (multiple-value-bind (value terms value-end)
                   (%parse-value-expression source index close file name)
                 (push (make-bib-string
                        :name (string-downcase name)
                        :value value
                        :raw (subseq source name-start value-end)
                        :start name-start
                        :end value-end
                        :terms terms)
                       strings)
                 (setf index (%skip-whitespace source value-end))
                 (cond
                   ((>= index length)
                    (add-diagnostic file :error :unclosed-entry
                                    "@string block is not closed" :start at)
                    (setf end length)
                    (return))
                   ((char= (char source index) close)
                    (setf end (1+ index))
                    (return))
                   ((char= (char source index) #\,)
                    (incf index))
                   (t
                    (add-diagnostic file :warning :missing-comma
                                    "Missing comma in @string block"
                                    :start index)
                    (setf index (%skip-to-field-separator source index close))))))))))
      (finish (or end length)))))

(defun %preamble-block (source at type open close file)
  (declare (ignore type))
  (let* ((length (length source))
         (index (%skip-whitespace source (1+ open))))
    (multiple-value-bind (value terms value-end)
        (%parse-value-expression source index close file nil)
      (declare (ignore value terms))
      (let ((end (%skip-whitespace source value-end)))
        (when (and (< end length)
                   (char= (char source end) #\,))
          (setf end (%skip-whitespace source (1+ end))))
        (if (and (< end length)
                 (char= (char source end) close))
            (incf end)
            (progn
              (add-diagnostic file :error :unclosed-preamble
                              "@preamble block is not closed" :start at)
              (setf end length)))
        (make-bib-source-item :kind :preamble
                              :raw (subseq source at end)
                              :start at :end end
                              :object (subseq source at end))))))


(defun %comment-block (source at type open close file)
  (declare (ignore type))
  (let* ((length (length source))
         (end (%find-matching-delimiter source open
                                        (char source open) close)))
    (if end
        (make-bib-source-item :kind :comment
                              :raw (subseq source at (1+ end))
                              :start at :end (1+ end))
        (progn
          (add-diagnostic file :error :unclosed-comment
                          "@comment block is not closed" :start at)
          (make-bib-source-item :kind :comment
                                :raw (subseq source at)
                                :start at :end length)))))

(defun %parse-at (source at file)
  "Parse the construct at AT.  Returns (VALUES ITEM NEXT), or NIL AT+1."
  (let* ((length (length source))
         (index (%skip-whitespace source (1+ at)))
         (type-start index))
    (multiple-value-bind (type next) (%read-identifier source index)
      (declare (ignore next))
      (setf index (+ type-start (length type)))
      (when (zerop (length type))
        (add-diagnostic file :error :malformed-entry
                        "Expected an entry type after @" :start at)
        (return-from %parse-at (values nil (1+ at))))
      (setf index (%skip-whitespace source index))
      (when (>= index length)
        (add-diagnostic file :error :malformed-entry
                        (format nil "@~a has no body" type) :start at)
        (return-from %parse-at (values nil (1+ at))))
      (let ((open (char source index)))
        (unless (member open '(#\{ #\() :test #'char=)
          (add-diagnostic file :error :malformed-entry
                          (format nil "Expected { or ( after @~a" type)
                          :start at)
          (return-from %parse-at (values nil (1+ at))))
        (let ((close (if (char= open #\{) #\} #\)))
              (type (string-downcase type)))
          (cond
            ((string= type "comment")
             (let ((item (%comment-block source at type index close file)))
               (values item (bib-source-item-end item))))
            ((string= type "string")
             (let ((item (%string-block source at type index close file)))
               (values item (bib-source-item-end item))))
            ((string= type "preamble")
             (let ((item (%preamble-block source at type index close file)))
               (values item (bib-source-item-end item))))
            (t
             (let ((item (%entry-item source at type index close file)))
               (values item (bib-source-item-end item))))))))))

;;; ---------------------------------------------------------------------------
;;; @string expansion
;;; ---------------------------------------------------------------------------

(defun %term-style (term) (getf term :style))
(defun %term-value (term) (getf term :value))

(defun %expand-term (term strings file entry-key stack)
  (case (%term-style term)
    ((:braced :quoted :number)
     (%term-value term))
    (t
     (let* ((name (string-downcase (%term-value term)))
            (string (gethash name strings)))
       (cond
         ((null string)
          (add-diagnostic file :warning :undefined-string
                          (format nil "Undefined @string macro ~a" name)
                          :entry-key entry-key
                          :start (or (getf term :start) 0))
          (%term-value term))
         ((member name stack :test #'string=)
          (add-diagnostic file :error :string-cycle
                          (format nil "Cyclic @string definition: ~a" name)
                          :entry-key entry-key
                          :start (bib-string-start string))
          (%term-value term))
         (t
          (let ((value (%expand-terms (bib-string-terms string) strings file
                                      entry-key (cons name stack))))
            (setf (bib-string-value string) value)
            value)))))))

(defun %expand-terms (terms strings file entry-key stack)
  (with-output-to-string (out)
    (dolist (term terms)
      (write-string (%expand-term term strings file entry-key stack) out))))

(defun %expand-file (file)
  (let ((strings (bib-file-strings file)))
    ;; Expand every @string declaration once (recursion resolves forward
    ;; references), then every field.
    (maphash (lambda (name string)
               (declare (ignore name))
               (setf (bib-string-value string)
                     (%expand-terms (bib-string-terms string) strings file nil
                                    (list (bib-string-name string)))))
             strings)
    (dolist (entry (bib-file-entries file))
      (dolist (field (bib-entry-fields entry))
        (setf (bib-field-value field)
              (%expand-terms (bib-field-terms field) strings file
                             (bib-entry-key entry) nil))
        (setf (bib-field-terms field) nil)))
    (dolist (string (loop for value being the hash-values of strings collect value))
      (setf (bib-string-terms string) nil)))
  file)

;;; ---------------------------------------------------------------------------
;;; Entry point
;;; ---------------------------------------------------------------------------

(defun parse-bib-text (source &key path)
  "Parse SOURCE into a BIB-FILE.

The function is total for arbitrary text: malformed constructs yield diagnostics
and are preserved as text rather than signalled.  Only a non-string argument
signals."
  (check-type source string)
  (let ((file (make-bib-file :path path :source source))
        (items '())
        (index 0)
        (length (length source)))
    (labels ((add-item (item)
               (push item items)
               (case (bib-source-item-kind item)
                 (:entry
                  (let ((entry (bib-source-item-object item)))
                    (setf (bib-entry-file entry) file
                          (bib-entry-start entry) (bib-source-item-start item)
                          (bib-entry-end entry) (bib-source-item-end item))
                    (push entry (bib-file-entries file))))
                 (:string
                  (dolist (string (bib-source-item-object item))
                    (setf (gethash (bib-string-name string)
                                   (bib-file-strings file))
                          string)))
                 (:preamble
                  (push (bib-source-item-raw item) (bib-file-preamble file)))
                 (:comment
                  (push item (bib-file-comments file)))
                 (:text
                  (push item (bib-file-comments file)))))
             (add-text (start end)
               (when (< start end)
                 (let ((item (make-bib-source-item
                              :kind :text :raw (subseq source start end)
                              :start start :end end)))
                   (push item items)
                   (push item (bib-file-comments file))))))
      (loop
        (when (>= index length) (return))
        (let ((at (position #\@ source :start index)))
          (cond
            ((null at)
             (add-text index length)
             (setf index length))
            (t
             (when (> at index)
               (add-text index at))
             (multiple-value-bind (item next) (%parse-at source at file)
               (if item
                   (progn (add-item item)
                          (setf index next))
                   (progn
                     (add-text at (min (1+ at) length))
                     (setf index (min (1+ at) length))))))))))
    (setf (bib-file-items file) (nreverse items)
          (bib-file-entries file) (nreverse (bib-file-entries file))
          (bib-file-preamble file) (nreverse (bib-file-preamble file))
          (bib-file-comments file) (nreverse (bib-file-comments file))
          (bib-file-diagnostics file) (nreverse (bib-file-diagnostics file)))
    (%expand-file file)
    (setf (bib-file-diagnostics file) (nreverse (bib-file-diagnostics file)))
    file))

(defun read-bib-file (path)
  "Read PATH as UTF-8 and parse it.  Signals BIB-UNDEFINED-FILE-ERROR if missing."
  (let ((pathname (uiop:parse-native-namestring (namestring path))))
    (unless (probe-file pathname)
      (error 'bib-undefined-file-error
             :message "BibTeX file does not exist"
             :path (namestring pathname)))
    (parse-bib-text (uiop:read-file-string pathname :external-format :utf-8)
                    :path pathname)))
