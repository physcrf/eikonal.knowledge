;;;; eikonal.ebib.ui — the entry editor (ebib-entry-mode).
(cl:in-package #:eikonal.ebib.ui)

(defvar ebib-entry-mode)

(defun %entry-value-text (value)
  "Indent continuation lines so the entry editor can tell them from fields."
  (let ((text (or value "")))
    (with-output-to-string (out)
      (loop for character across text
            do (if (char= character #\Newline)
                   (write-string (format nil "~%  ") out)
                   (write-char character out))))))

(defun entry-editor-text (entry)
  (with-output-to-string (out)
    (format out "Key: ~a~%Type: ~a~%~%"
            (core:bib-entry-key entry)
            (core:bib-entry-type entry))
    (dolist (field (core:bib-entry-fields entry))
      (format out "~a: ~a~%"
              (core:bib-field-name field)
              (%entry-value-text (core:bib-field-value field))))))

(defun %entry-lines (text)
  (let ((lines '())
        (start 0))
    (loop
      (let ((newline (position #\Newline text :start start)))
        (push (subseq text start (or newline (length text))) lines)
        (if newline
            (setf start (1+ newline))
            (return))))
    (nreverse lines)))

(defun %field-line-p (line)
  (and (plusp (length line))
       (not (member (char line 0) '(#\Space #\Tab)))))

(defun parse-entry-editor-text (text)
  "Parse the Key/Type/field text used by ebib-entry-mode.

Returns (VALUES KEY TYPE FIELDS), FIELDS being an ordered alist.  A line indented
with whitespace continues the previous field's value, so braced multi-line values
survive a round trip through the editor."
  (let ((key nil)
        (type nil)
        (fields '())
        (current nil))
    (dolist (line (%entry-lines text))
      (cond
        ((zerop (length (string-trim '(#\Space #\Tab) line))) nil)
        ((and (>= (length line) 4)
              (string-equal "Key:" (subseq line 0 4)))
         (setf key (string-trim '(#\Space #\Tab) (subseq line 4))
               current nil))
        ((and (>= (length line) 5)
              (string-equal "Type:" (subseq line 0 5)))
         (setf type (string-trim '(#\Space #\Tab) (subseq line 5))
               current nil))
        ((and current (not (%field-line-p line)))
         (setf (cdr current)
               (concatenate 'string
                            (cdr current)
                            (string #\Newline)
                            (string-left-trim '(#\Space #\Tab) line))))
        (t
         (let ((colon (position #\: line)))
           (when colon
             (let ((name (string-trim '(#\Space #\Tab)
                                      (subseq line 0 colon)))
                   (value (string-trim '(#\Space #\Tab)
                                       (subseq line (1+ colon)))))
               (unless (zerop (length name))
                 (push (cons (string-downcase name) value) fields)
                 (setf current (first fields)))))))))
    (values key (or type "misc") (nreverse fields))))

(defun commit-entry-buffer (buffer)
  "Apply BUFFER's text to its entry, refresh the list, and close the editor."
  (let* ((entry (buffer-local-value buffer :ebib-entry))
         (list-buffer (buffer-local-value buffer :ebib-list-buffer))
         (database (and entry
                        (core:bib-entry-file entry)
                        (core:bib-file-database (core:bib-entry-file entry)))))
    (unless entry
      (mini:display-message "这块缓冲区没有对应的条目")
      (return-from commit-entry-buffer nil))
    (multiple-value-bind (key type fields)
        (parse-entry-editor-text (buffer-text buffer))
      (when (or (null key) (zerop (length key)))
        (mini:display-message "Key 不能为空")
        (return-from commit-entry-buffer nil))
      (when (and (not (string= key (core:bib-entry-key entry)))
                 database
                 (core:find-entry database key :all t))
        (mini:display-message "Key ~a 已存在" key)
        (return-from commit-entry-buffer nil))
      (handler-case
          (progn
            (when (not (string= key (core:bib-entry-key entry)))
              (core:rename-entry-key entry key :database database))
            (core:set-entry-type entry type)
            (core:set-entry-fields entry fields)
            (when list-buffer
              (eikonal.editor.api:show-buffer list-buffer)
              (refresh-ebib-buffer list-buffer))
            (eikonal.editor.api:close-buffer buffer)
            (mini:display-message "已提交条目 ~a" key)
            t)
        (error (condition)
          (mini:display-message "提交失败：~a" condition)
          nil)))))

(defun cancel-entry-buffer (buffer)
  (let ((list-buffer (buffer-local-value buffer :ebib-list-buffer)))
    (when list-buffer
      (eikonal.editor.api:show-buffer list-buffer)
      (refresh-ebib-buffer list-buffer))
    (eikonal.editor.api:close-buffer buffer)
    (mini:display-message "已取消编辑")
    nil))

(defun open-entry-buffer (entry &key list-buffer)
  (let* ((frame clim:*application-frame*)
         (name (eikonal.editor.api:unique-buffer-name
                frame (format nil "*Ebib Entry: ~a*" (core:bib-entry-key entry))))
         (buffer (eikonal.base:make-empty-text-buffer)))
    (setf (utils:name buffer) name)
    (setf (buffer-local-value buffer :ebib-entry) entry
          (buffer-local-value buffer :ebib-list-buffer) list-buffer
          (buffer-local-value buffer :ebib-return-buffer)
          (and list-buffer
               (buffer-local-value list-buffer :ebib-return-buffer)))
    (editor:set-buffer-mode buffer ebib-entry-mode)
    (eikonal.editor.api:show-buffer buffer)
    (set-buffer-text buffer (entry-editor-text entry) :line 3)
    (mini:display-message "编辑 ~a：C-c C-c 提交，C-c C-k 取消"
                          (core:bib-entry-key entry))
    buffer))

(clim:define-command-table ebib-entry-table
  :inherit-from (fundamental-table))

(define-mode ebib-entry-mode
    (:description "Ebib entry"
     :lighter "Ebib-Entry"
     :command-table 'ebib-entry-table
     :comment-syntax "% ")
  nil)
