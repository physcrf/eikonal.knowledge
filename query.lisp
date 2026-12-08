;;;; query.lisp — 查询 AST、过滤、排序与保存的搜索（NL1.2）。
(cl:in-package #:ebib.native)

;;; ---------------------------------------------------------------------------
;;; Tokenizer
;;; ---------------------------------------------------------------------------

(defun %space-char-p (char)
  (member char '(#\Space #\Tab #\Newline #\Return #\Page)))

(defun %delimiter-p (char)
  (or (%space-char-p char) (member char '(#\( #\) #\| #\&))))

(defun %tokenize (string)
  "把过滤条拆成 term 字符串 / :LPAREN :RPAREN :OR :AND :NOT。

引号内容作为 (:QUOTED \"...\")；`-` 只在 term 开头算取反。"
  (let ((tokens '())
        (index 0)
        (length (length string)))
    (labels ((peek () (and (< index length) (char string index)))
             (next () (prog1 (char string index) (incf index)))
             (read-bare ()
               (let ((start index))
                 (loop while (and (< index length)
                                  (not (%delimiter-p (char string index))))
                       do (incf index))
                 (subseq string start index))))
      (loop while (< index length)
            for char = (peek)
            do (cond
                 ((%space-char-p char) (next))
                 ((char= char #\() (next) (push :lparen tokens))
                 ((char= char #\)) (next) (push :rparen tokens))
                 ((char= char #\|) (next) (push :or tokens))
                 ((char= char #\&) (next) (push :and tokens))
                 ((char= char #\")
                  (next)
                  (let ((out (make-string-output-stream)))
                    (loop
                      (let ((c (next)))
                        (cond
                          ((null c)
                           (error 'native-error :message "查询里的引号没有闭合。"))
                          ((char= c #\") (return))
                          ((char= c #\\)
                           (let ((escaped (next)))
                             (when escaped (write-char escaped out))))
                          (t (write-char c out)))))
                    (push (list :quoted (get-output-stream-string out)) tokens)))
                 ((char= char #\-)
                  ;; 过滤条里 `-term` 一律取反（负数字段值要写 year:"-1" 这种引号形式）。
                  (next)
                  (push :not tokens))
                 (t (push (read-bare) tokens))))
      (nreverse tokens))))

;;; ---------------------------------------------------------------------------
;;; Parser
;;; ---------------------------------------------------------------------------

(defun %split-operator (text)
  (dolist (pair '((">=" . :ge) ("<=" . :le) ("!=" . :ne)
                  ("=" . :eq) ("~" . :contains)
                  (">" . :gt) ("<" . :lt)))
    (let ((prefix (car pair))
          (op (cdr pair)))
      (when (and (>= (length text) (length prefix))
                 (string= prefix text :end2 (length prefix)))
        (return-from %split-operator
          (values op (subseq text (length prefix)))))))
  (values :contains text))

(defun %parse-term (token)
  (if (and (consp token) (eq (car token) :quoted))
      (list :term :any :contains (second token))
      (let* ((text token)
             (colon (position #\: text)))
        (if (and colon (plusp colon))
            (let ((field (intern (string-upcase (subseq text 0 colon)) :keyword))
                  (rest (subseq text (1+ colon))))
              (multiple-value-bind (op value) (%split-operator rest)
                (list :term field op value)))
            (list :term :any :contains text)))))

(defun %parse-or (tokens)
  (multiple-value-bind (left rest) (%parse-and tokens)
    (let ((nodes (list left)))
      (loop while (and rest (eq (first rest) :or))
            do (multiple-value-bind (right rest2) (%parse-and (rest rest))
                 (push right nodes)
                 (setf rest rest2)))
      (values (if (rest nodes) (list :or (nreverse nodes)) left) rest))))

(defun %parse-and (tokens)
  (multiple-value-bind (left rest) (%parse-unary tokens)
    (let ((nodes (list left)))
      (loop while (and rest (not (member (first rest) '(:or :rparen))))
            do (multiple-value-bind (right rest2) (%parse-unary rest)
                 (push right nodes)
                 (setf rest rest2)))
      (values (if (rest nodes) (list :and (nreverse nodes)) left) rest))))

(defun %parse-unary (tokens)
  (cond
    ((null tokens) (error 'native-error :message "查询意外结束。"))
    ((eq (first tokens) :not)
     (multiple-value-bind (node rest) (%parse-unary (rest tokens))
       (values (list :not node) rest)))
    ((eq (first tokens) :lparen)
     (multiple-value-bind (node rest) (%parse-or (rest tokens))
       (unless (and rest (eq (first rest) :rparen))
         (error 'native-error :message "查询缺少右括号。"))
       (values node (rest rest))))
    ((member (first tokens) '(:rparen :or :and))
     (error 'native-error :message "查询里有多余的括号/运算符。"))
    (t (values (%parse-term (first tokens)) (rest tokens)))))

(defun parse-query (string)
  "解析过滤条为 AST：(:TERM field op value) / (:AND ...) / (:OR ...) / (:NOT ...)。"
  (let ((tokens (%tokenize (or string ""))))
    (when (null tokens)
      (return-from parse-query (list :term :any :contains "")))
    (multiple-value-bind (node rest) (%parse-or tokens)
      (when rest
        (error 'native-error :message "查询有未消费的 token。"))
      node)))

;;; ---------------------------------------------------------------------------
;;; Evaluation
;;; ---------------------------------------------------------------------------

(defun %numeric-compare (actual op value)
  (let ((a (and actual (ignore-errors (parse-integer actual))))
        (b (ignore-errors (parse-integer value))))
    (if (and a b (member op '(:gt :ge :lt :le :eq :ne)))
        (ecase op
          (:gt (> a b)) (:ge (>= a b)) (:lt (< a b)) (:le (<= a b))
          (:eq (= a b)) (:ne (/= a b)))
        (%string-match actual op value))))

(defun %string-match (actual op value)
  (cond
    ((null actual) (eq op :ne))
    (t (case op
         (:contains (not (null (search (string-downcase value)
                                       (string-downcase actual)))))
         (:eq (string-equal actual value))
         (:ne (not (string-equal actual value)))
         (:gt (if (and (ignore-errors (parse-integer actual))
                       (ignore-errors (parse-integer value)))
                  (%numeric-compare actual op value)
                  (string> actual value)))
         (:ge (if (and (ignore-errors (parse-integer actual))
                       (ignore-errors (parse-integer value)))
                  (%numeric-compare actual op value)
                  (string>= actual value)))
         (:lt (if (and (ignore-errors (parse-integer actual))
                       (ignore-errors (parse-integer value)))
                  (%numeric-compare actual op value)
                  (string< actual value)))
         (:le (if (and (ignore-errors (parse-integer actual))
                       (ignore-errors (parse-integer value)))
                  (%numeric-compare actual op value)
                  (string<= actual value)))))))

(defun %entry-in-collection-p (library entry value)
  (or (member value (entry-collections entry) :test #'string=)
      (some (lambda (collection)
              (and (string-equal value (collection-name collection))
                   (member (collection-id collection)
                           (entry-collections entry) :test #'string=)))
            (library-collections library))))

(defun %match-term (library entry node)
  (destructuring-bind (field op value) (rest node)
    (case field
      (:any (%string-match (%text-cache-of library entry) op value))
      (:tag (some (lambda (tag)
                    (%string-match tag (if (eq op :contains) :eq op) value))
                  (entry-tags entry)))
      (:collection (%entry-in-collection-p library entry value))
      (:status (%string-match (entry-status entry)
                              (if (eq op :contains) :eq op) value))
      (:type (%string-match (entry-type entry) op value))
      (:year (%numeric-compare (%entry-year-value entry) op value))
      (:rating (%numeric-compare (princ-to-string (entry-rating entry)) op value))
      (:key (%string-match (entry-key entry) op value))
      (otherwise
       (%string-match (entry-field-value entry (string-downcase (symbol-name field)))
                      op value)))))

(defun %query-match-p (library entry node)
  (case (first node)
    (:and (every (lambda (child) (%query-match-p library entry child))
                 (second node)))
    (:or (some (lambda (child) (%query-match-p library entry child))
               (second node)))
    (:not (not (%query-match-p library entry (second node))))
    (:term (%match-term library entry node))
    (t nil)))

;;; ---------------------------------------------------------------------------
;;; 排序
;;; ---------------------------------------------------------------------------

(defun %sort-specs (sort)
  (mapcar (lambda (spec)
            (etypecase spec
              (keyword (cons spec :asc))
              (symbol (cons (intern (string-upcase (symbol-name spec)) :keyword) :asc))
              (string
               (if (and (plusp (length spec)) (char= (char spec 0) #\-))
                   (cons (intern (string-upcase (subseq spec 1)) :keyword) :desc)
                   (cons (intern (string-upcase spec) :keyword) :asc)))
              (cons (cons (intern (string-upcase (string (car spec))) :keyword)
                          (or (cdr spec) :asc)))))
          sort))

(defun %sort-value (entry key)
  (case key
    (:author (or (entry-author entry) (entry-field-value entry "editor")))
    (:year (let ((year (entry-year entry)))
             (and year (ignore-errors (parse-integer year)))))
    (:title (entry-title entry))
    (:added (entry-added entry))
    (:modified (entry-modified entry))
    (:key (entry-key entry))
    (:rating (entry-rating entry))
    (otherwise (entry-field-value entry (string-downcase (symbol-name key))))))

(defun %compare-values (a b)
  (cond
    ((and (numberp a) (numberp b))
     (cond ((< a b) -1) ((> a b) 1) (t 0)))
    ((and (stringp a) (stringp b))
     (cond ((string-lessp a b) -1) ((string-lessp b a) 1) (t 0)))
    ((equal a b) 0)
    (t 0)))

(defun %lessp-spec (left right spec)
  (let ((a (%sort-value left (car spec)))
        (b (%sort-value right (car spec))))
    (cond
      ((and (null a) (null b)) nil)
      ((null a) nil)
      ((null b) t)
      (t (let ((order (%compare-values a b)))
           (if (eq (cdr spec) :desc)
               (= order 1)
               (= order -1)))))))

(defun sort-entries (entries sort)
  "多键稳定排序；空值排最后（不随升降序翻）。SORT 是字符串/关键字列表。"
  (if (null sort)
      entries
      (let ((specs (%sort-specs sort)))
        (stable-sort (copy-list entries)
                     (lambda (left right)
                       (loop for spec in specs
                             for less = (%lessp-spec left right spec)
                             for greater = (%lessp-spec right left spec)
                             do (cond (less (return t))
                                      (greater (return nil))
                                      (t nil))
                             finally (return nil)))))))

;;; ---------------------------------------------------------------------------
;;; find-entries / 保存的搜索
;;; ---------------------------------------------------------------------------

(defun %collection-id-for (library value)
  "查询里的 collection 值可能是 id 或显示名；返回 id 列表。"
  (let ((ids (list value)))
    (dolist (collection (library-collections library))
      (when (string-equal value (collection-name collection))
        (pushnew (collection-id collection) ids :test #'string=)))
    ids))

(defun find-entries-candidates (library &key tag collection status type year)
  "简单过滤键优先走索引（tag/collection/status/type/year）；没有过滤键时返回全表。

返回顺序仍按 library 的条目顺序，便于无排序时稳定。"
  (let ((sets '()))
    (labels ((add (bucket) (when bucket (push bucket sets))))
      (when tag
        (add (gethash (string-downcase tag) (library-tag-index library))))
      (when collection
        (dolist (id (%collection-id-for library collection))
          (add (gethash id (library-collection-index library)))))
      (when status
        (add (gethash (normalize-key status) (library-status-index library))))
      (when type
        (add (gethash (normalize-key type) (library-type-index library))))
      (when year
        (add (gethash year (library-year-index library)))))
    (if (null sets)
        (library-entries library)
        (let ((allowed (make-hash-table :test #'eq))
              (candidates (reduce #'intersection sets)))
          (dolist (entry candidates) (setf (gethash entry allowed) t))
          (remove-if-not (lambda (entry) (gethash entry allowed))
                         (library-entries library))))))

(defun find-entries (database-or-library
                     &key query tag collection status type year library sort all)
  "按简单过滤键 + QUERY（字符串或 PARSE-QUERY 的 AST）筛条目，再排序。"
  (let* ((libraries (if (database-p database-or-library)
                        (%candidate-libraries database-or-library nil all library)
                        (list database-or-library)))
         (ast (cond ((null query) nil)
                    ((stringp query) (parse-query query))
                    (t query)))
         (result
           (loop for lib in libraries
                 append
                 (loop for entry in (find-entries-candidates
                                     lib :tag tag :collection collection
                                         :status status :type type :year year)
                       when (and (not (entry-deleted-p entry))
                                 (or (null ast)
                                     (%query-match-p lib entry ast)))
                       collect entry))))
    (sort-entries result sort)))

(defun run-query (database-or-library query &key sort all library)
  (find-entries database-or-library :query query :sort sort :all all
                                     :library library))

(defun saved-searches (library)
  (library-saved-searches library))

(defun save-search (library name query &key sort)
  (let ((entry (list :name name :query query :sort sort)))
    (setf (library-saved-searches library)
          (append (remove name (library-saved-searches library)
                         :key (lambda (item) (getf item :name))
                         :test #'string=)
                  (list entry))
          (library-dirty-p library) t)
    entry))

(defun delete-search (library name)
  (let ((before (library-saved-searches library)))
    (setf (library-saved-searches library)
          (remove name before :key (lambda (item) (getf item :name))
                              :test #'string=))
    (when (/= (length before) (length (library-saved-searches library)))
      (setf (library-dirty-p library) t)
      t)))
