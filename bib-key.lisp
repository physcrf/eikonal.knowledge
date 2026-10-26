;;;; eikonal.ebib — citation key generation.
(cl:in-package #:ebib)

(defparameter *bib-key-template* "~a~a~a"
  "Format string for automatic keys: author, year, first title word.

The default produces keys such as knuth1984literate.  It can be changed by an
init file; all three arguments are already ASCII/lower-case or one of the
fallbacks anon / nd.")

(defun %ascii-lowercase-alnum (string)
  (with-output-to-string (out)
    (loop for character across string
          for code = (char-code character)
          do (cond
               ((<= (char-code #\A) code (char-code #\Z))
                (write-char (code-char (+ code 32)) out))
               ((or (<= (char-code #\a) code (char-code #\z))
                    (<= (char-code #\0) code (char-code #\9)))
                (write-char character out))))))

(defun %first-title-word (title)
  (let ((cleaned (%strip-braces-and-tex (or title ""))))
    (let ((start (position-if #'alphanumericp cleaned)))
      (if start
          (let ((end (or (position-if-not #'alphanumericp cleaned :start start)
                         (length cleaned))))
            (subseq cleaned start end))
          ""))))

(defun %year-component (entry database)
  (let ((year (entry-year entry :database database)))
    (if year
        (let ((digits (remove-if-not #'digit-char-p year)))
          (if (plusp (length digits))
              (subseq digits 0 (min 4 (length digits)))
              "nd"))
        "nd")))

(defun %key-components (entry database)
  (let* ((authors (entry-authors entry :database database))
         (author (and authors (%author-last-name (first authors))))
         (author (if (and author (plusp (length author)))
                     (%ascii-lowercase-alnum author)
                     "anon"))
         (year (%year-component entry database))
         (title (%ascii-lowercase-alnum
                 (%first-title-word (entry-title entry :database database)))))
    (values (if (zerop (length author)) "anon" author)
            year
            title)))

(defun %letters-for-number (number)
  "0 -> a, 25 -> z, 26 -> aa, ..."
  (let ((characters '()))
    (loop
      (multiple-value-bind (quotient remainder) (floor number 26)
        (push (code-char (+ (char-code #\a) remainder)) characters)
        (setf number (1- quotient))
        (when (minusp number) (return))))
    (coerce characters 'string)))

(defun unique-key (database key &key except)
  "Return KEY, or KEY with the first free a/b/c... suffix when it is taken.

EXCEPT is an entry (or list of entries) that may keep the key, used when renaming
an entry in place.  A NIL database means KEY is returned unchanged."
  (if (null database)
      key
      (let* ((excluded (if (listp except) except (list except)))
             (taken-p
               (lambda (candidate)
                 (let ((entries (gethash candidate (bib-database-index database))))
                   (and (remove-if (lambda (entry)
                                     (member entry excluded :test #'eq))
                                   entries)
                        t)))))
        (if (not (funcall taken-p key))
            key
            (loop for suffix from 0
                  for candidate = (concatenate 'string key
                                               (%letters-for-number suffix))
                  unless (funcall taken-p candidate)
                    return candidate)))))

(defun generate-key (entry &key database (template *bib-key-template*))
  "Generate a citation key for ENTRY and make it unique in DATABASE.

The default shape is <first-author-last-name><year><first-title-word>; missing
authors/year become anon/nd.  TEMPLATE is a format string (or a function of the
three components), so simple customisation does not need a new parser."
  (multiple-value-bind (author year title) (%key-components entry database)
    (let ((base (cond
                  ((functionp template)
                   (funcall template author year title))
                  ((stringp template)
                   (format nil template author year title))
                  (t (format nil "~a~a~a" author year title)))))
      (when (zerop (length base))
        (setf base "entry"))
      (unique-key database base :except entry))))
