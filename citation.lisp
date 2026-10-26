;;;; eikonal.ebib — citation requests and pluggable backends.
;;;;
;;;; The core knows nothing about LaTeX.  A backend is a named formatter; the
;;;; LaTeX package registers :LATEX with its own command table, and the UI only
;;;; asks for a formatted string.
(cl:in-package #:ebib)

;;; ---------------------------------------------------------------------------
;;; Requests
;;; ---------------------------------------------------------------------------

(defstruct (citation-request
            (:constructor %make-citation-request
                (&key keys command pre post)))
  (keys nil :type list)
  (command nil)
  (pre nil)
  (post nil))

(defun %normalize-citation-keys (keys)
  (cond
    ((null keys) nil)
    ((stringp keys)
     (loop with start = 0
           for comma = (position #\, keys :start start)
           for end = (or comma (length keys))
           for key = (string-trim '(#\Space #\Tab #\Newline #\Return)
                                  (subseq keys start end))
           unless (zerop (length key)) collect key
           while comma
           do (setf start (1+ comma))))
    ((listp keys)
     (mapcar (lambda (key)
               (string-trim '(#\Space #\Tab #\Newline #\Return)
                            (if (stringp key) key (princ-to-string key))))
             keys))
    (t (list (princ-to-string keys)))))

(defun make-citation-request (&key keys command pre post)
  "Create a citation request.  KEYS may be a list or a comma-separated string."
  (%make-citation-request :keys (%normalize-citation-keys keys)
                          :command command
                          :pre pre
                          :post post))

;;; ---------------------------------------------------------------------------
;;; Backends
;;; ---------------------------------------------------------------------------

(defstruct (citation-backend
            (:constructor make-citation-backend
                (&key name formatter commands default-command)))
  (name :plain :type keyword)
  (formatter nil)
  (commands nil :type list)             ; ((command-name . "\\macro") ...)
  (default-command nil))

(defvar *citation-backends* (make-hash-table :test #'equalp))

(defun %backend-key (name)
  (string-downcase (if (symbolp name) (symbol-name name) (string name))))

(defun %normalize-commands (commands)
  (loop for (command . macro) in commands
        collect (cons (string-downcase (if (symbolp command)
                                           (symbol-name command)
                                           (string command)))
                      (if (symbolp macro) (symbol-name macro) (string macro)))))

(defun make-command-citation-formatter
    (&key (commands nil) (default-command "cite"))
  "Return a formatter producing \\\\command[pre][post]{key1,key2}.

COMMANDS is an alist of (NAME . \"\\\\macro\") such as ((\"cite\" . \"\\\\cite\")).
A command not listed falls back to a backslash plus its name."
  (let ((commands (%normalize-commands commands)))
    (lambda (request)
      (let* ((command (or (citation-request-command request)
                          default-command
                          "cite"))
             (command (string-downcase (if (symbolp command)
                                           (symbol-name command)
                                           (string command))))
             (macro (or (cdr (assoc command commands :test #'string=))
                        (concatenate 'string "\\" command)))
             (pre (citation-request-pre request))
             (post (citation-request-post request))
             (keys (format nil "~{~a~^,~}" (citation-request-keys request))))
        (with-output-to-string (out)
          (write-string macro out)
          (cond
            ((and pre post)
             (format out "[~a][~a]" pre post))
            (post
             (format out "[~a]" post))
            (pre
             (format out "[~a][]" pre)))
          (format out "{~a}" keys))))))

(defun register-citation-backend (name &key formatter commands default-command)
  "Register or replace citation backend NAME.

FORMATTER receives a CITATION-REQUEST and returns a string.  When FORMATTER is
NIL but COMMANDS is supplied, a standard \\command[pre][post]{keys} formatter is
built.  Returns the backend object."
  (let* ((key (%backend-key name))
         (backend (make-citation-backend
                   :name (intern (string-upcase key) :keyword)
                   :commands (%normalize-commands commands)
                   :default-command (and default-command
                                         (string-downcase
                                          (if (symbolp default-command)
                                              (symbol-name default-command)
                                              (string default-command))))
                   :formatter (or formatter
                                  (and commands
                                       (make-command-citation-formatter
                                        :commands commands
                                        :default-command (or default-command
                                                             (caar commands)
                                                             "cite")))))))
    (setf (gethash key *citation-backends*) backend)
    backend))

(defun find-citation-backend (name &key (errorp nil))
  (cond
    ((typep name 'citation-backend) name)
    (t
     (or (gethash (%backend-key name) *citation-backends*)
         (when errorp
           (error 'bib-error
                  :message (format nil "Unknown citation backend: ~a" name)))))))

(defun list-citation-backends ()
  (let ((names '()))
    (maphash (lambda (key backend)
               (declare (ignore key))
               (push (citation-backend-name backend) names))
             *citation-backends*)
    (sort names #'string< :key #'symbol-name)))

(defun remove-citation-backend (name)
  (remhash (%backend-key name) *citation-backends*))

;;; ---------------------------------------------------------------------------
;;; Formatting
;;; ---------------------------------------------------------------------------

(defgeneric format-citation (backend request)
  (:documentation
   "Format REQUEST (a CITATION-REQUEST) with BACKEND (an object or a name).")
  (:method ((backend citation-backend) request)
    (let ((formatter (citation-backend-formatter backend)))
      (unless formatter
        (error 'bib-error
               :message (format nil "Citation backend ~a has no formatter"
                                (citation-backend-name backend))))
      (funcall formatter request)))
  (:method ((backend symbol) request)
    (format-citation (find-citation-backend backend :errorp t) request))
  (:method ((backend string) request)
    (format-citation (find-citation-backend backend :errorp t) request)))

(defun citation-string (request &key (backend :plain))
  "Format REQUEST with BACKEND; the convenience entry point for callers."
  (format-citation backend request))

;;; ---------------------------------------------------------------------------
;;; Default plain backend
;;; ---------------------------------------------------------------------------

(defparameter *plain-citation-backend-name* :plain)

(register-citation-backend
 :plain
 :formatter (lambda (request)
              (format nil "~{~a~^,~}" (citation-request-keys request))))
