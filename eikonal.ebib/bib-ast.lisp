;;;; eikonal.ebib — data model.
;;;;
;;;; The model keeps two representations of every piece of a .bib file:
;;;   * the value parsed for display / queries (`value`);
;;;   * the exact source text (`raw`, plus START/END offsets) used for writing.
;;; A file that nobody edited writes its original source back byte for byte;
;;;; only dirty entries are rebuilt by the canonical writer.
(cl:in-package #:ebib)

;;; ---------------------------------------------------------------------------
;;; Conditions
;;; ---------------------------------------------------------------------------

(define-condition bib-error (error)
  ((message :initarg :message :reader bib-error-message :initform "ebib error"))
  (:report (lambda (condition stream)
             (write-string (bib-error-message condition) stream))))

(define-condition bib-parse-error (bib-error)
  ((position :initarg :position :reader bib-parse-error-position :initform 0))
  (:report (lambda (condition stream)
             (format stream "~a (at offset ~d)"
                     (bib-error-message condition)
                     (bib-parse-error-position condition)))))

(define-condition bib-duplicate-key-error (bib-error)
  ((key :initarg :key :reader bib-duplicate-key-error-key))
  (:report (lambda (condition stream)
             (format stream "~a: ~s"
                     (bib-error-message condition)
                     (bib-duplicate-key-error-key condition)))))

(define-condition bib-undefined-file-error (bib-error)
  ((path :initarg :path :reader bib-undefined-file-error-path))
  (:report (lambda (condition stream)
             (format stream "~a: ~a"
                     (bib-error-message condition)
                     (bib-undefined-file-error-path condition)))))

;;; ---------------------------------------------------------------------------
;;; Diagnostics
;;; ---------------------------------------------------------------------------

(defstruct (bib-diagnostic
            (:constructor make-bib-diagnostic
                (&key severity code message file entry-key start end line column)))
  (severity :warning :type (member :warning :error))
  (code nil :type symbol)
  (message "" :type string)
  file
  entry-key
  (start 0 :type integer)
  (end 0 :type integer)
  (line 1 :type integer)
  (column 1 :type integer))

(defun %line-column (source position)
  "Return 1-based line and column of POSITION in SOURCE."
  (let ((line 1)
        (column 1)
        (limit (min (max position 0) (length source))))
    (loop for index below limit
          do (if (char= (char source index) #\Newline)
                 (progn (incf line) (setf column 1))
                 (incf column)))
    (values line column)))

;;; ---------------------------------------------------------------------------
;;; Source items
;;; ---------------------------------------------------------------------------
;;;
;;; A file is an ordered list of top-level items.  Text, @comment, @preamble and
;;; @string items are kept verbatim; an entry item points at a BIB-ENTRY whose
;;; own RAW is the exact @... block.
(defstruct (bib-source-item
            (:constructor make-bib-source-item
                (&key kind raw start end object)))
  (kind :text :type keyword)
  (raw "" :type string)
  (start 0 :type integer)
  (end 0 :type integer)
  object)

;;; ---------------------------------------------------------------------------
;;; Strings
;;; ---------------------------------------------------------------------------

(defstruct (bib-string
            (:constructor make-bib-string
                (&key name value raw start end terms)))
  (name "" :type string)
  (value "" :type string)
  (raw "" :type string)
  (start 0 :type integer)
  (end 0 :type integer)
  ;; Internal: list of parsed value atoms, used to expand macros after the whole
  ;; file has been read (@string may refer to a later @string).
  terms)

;;; ---------------------------------------------------------------------------
;;; Fields
;;; ---------------------------------------------------------------------------

(defstruct (bib-field
            (:constructor make-bib-field
                (&key name value raw style start end dirty-p terms)))
  (name "" :type string)                ; normalized to lower case
  (value "" :type string)               ; expanded value, for display/query
  (raw "" :type string)                 ; exact value source, delimiters included
  (style :braced :type keyword)         ; :braced :quoted :number :macro :concat
  (start 0 :type integer)
  (end 0 :type integer)
  (dirty-p nil)
  ;; Internal: parsed atoms before @string expansion.
  terms)

;;; ---------------------------------------------------------------------------
;;; Entries
;;; ---------------------------------------------------------------------------

(defstruct (bib-entry
            (:constructor make-bib-entry
                (&key key type fields raw start end dirty-p crossref file
                      deleted-p)))
  (key "" :type string)
  (type "misc" :type string)
  (fields nil :type list)               ; ordered BIB-FIELD list
  (raw "" :type string)                 ; exact @... source block
  (start 0 :type integer)
  (end 0 :type integer)
  (dirty-p nil)
  (crossref nil)                        ; cached parent BIB-ENTRY
  (file nil)
  (deleted-p nil))

;;; ---------------------------------------------------------------------------
;;; Files
;;; ---------------------------------------------------------------------------

(defstruct (bib-file
            (:constructor make-bib-file
                (&key path source entries strings preamble comments diagnostics
                      dirty-p items database native-library)))
  path
  (source "" :type string)
  (entries nil :type list)
  (strings (make-hash-table :test #'equalp) :type hash-table)
  (preamble nil :type list)             ; exact @preamble blocks
  (comments nil :type list)             ; text / @comment items, in file order
  (diagnostics nil :type list)
  (dirty-p nil)
  (items nil :type list)                ; ordered BIB-SOURCE-ITEM list
  database
  ;; NL1.6: set when this BIB-FILE is a read-only view of a native .ebib
  ;; library; the v1 writer must never overwrite a native file.
  native-library)

(defun add-diagnostic (file severity code message
                       &key entry-key (start 0) (end start))
  "Add and return a diagnostic to FILE, dropping exact repeats.

Re-indexing a database repeatedly must not multiply duplicate-key warnings, so
identical `(code message start entry-key)' records are kept once."
  (let* ((source (if file (bib-file-source file) ""))
         (source (or source ""))
         (start (min (max start 0) (length source)))
         (end (min (max end start) (length source))))
    (when (and file
               (some (lambda (diagnostic)
                       (and (eq (bib-diagnostic-code diagnostic) code)
                            (eq (bib-diagnostic-severity diagnostic) severity)
                            (string= (bib-diagnostic-message diagnostic) message)
                            (equal (bib-diagnostic-entry-key diagnostic) entry-key)
                            (= (bib-diagnostic-start diagnostic) start)))
                     (bib-file-diagnostics file)))
      (return-from add-diagnostic nil))
    (multiple-value-bind (line column) (%line-column source start)
      (let ((diagnostic (make-bib-diagnostic
                         :severity severity
                         :code code
                         :message message
                         :file file
                         :entry-key entry-key
                         :start start
                         :end end
                         :line line
                         :column column)))
        (when file
          (push diagnostic (bib-file-diagnostics file)))
        diagnostic))))

(defun bib-file-string-value (file name &optional default)
  "Expanded value of @string NAME in FILE; DEFAULT when undefined."
  (let ((string (gethash (string-downcase name) (bib-file-strings file))))
    (if string (bib-string-value string) default)))

(defun file-dirty-p (file)
  "True when FILE has pending edits or newly added/deleted entries."
  (and file
       (or (bib-file-dirty-p file)
           (some (lambda (entry)
                   (or (bib-entry-dirty-p entry)
                       (bib-entry-deleted-p entry)
                       (null (bib-entry-raw entry))
                       (zerop (length (bib-entry-raw entry)))))
                 (bib-file-entries file)))))

;;; ---------------------------------------------------------------------------
;;; Database
;;; ---------------------------------------------------------------------------

(defstruct (bib-database
            (:constructor make-bib-database
                (&key files index file-index dirty-p)))
  (files nil :type list)
  (index (make-hash-table :test #'equal) :type hash-table) ; key -> entries
  (file-index (make-hash-table :test #'equal) :type hash-table) ; path -> file
  (dirty-p nil))

(defvar *default-database* nil
  "The database UI commands operate on when no explicit one is supplied.")
