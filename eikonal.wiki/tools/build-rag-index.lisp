;;;; eikonal.wiki — build a RAG index from a wiki corpus.
;;;;
;;;; By default this indexes the navigation pages (small).  Set
;;;; EIKONAL_RAG_SOURCES=1 to index the converted evidence pages, which is much
;;;; larger and should be run as a deliberate batch.
(cl:in-package #:cl-user)

(require :asdf)

(defun call (package name &rest arguments)
  (apply (symbol-function (find-symbol name package)) arguments))

(defun env-path (name default)
  (let ((value (funcall (intern "GETENV" "UIOP") name)))
    (if (and value (plusp (length (string-trim '(#\Space #\Tab) value))))
        (string-trim '(#\Space #\Tab) value)
        default)))

(defun env-flag (name &optional default)
  (let ((value (funcall (intern "GETENV" "UIOP") name)))
    (if value
        (member (string-downcase value) '("1" "true" "yes") :test #'string=)
        default)))

(let* ((wiki-root (uiop:pathname-directory-pathname
                   (merge-pathnames "../"
                                    (or *load-truename*
                                        *default-pathname-defaults*))))
       (rag-root (merge-pathnames "../eikonal.rag/" wiki-root))
       (fasl (merge-pathnames "_fasl/" wiki-root)))
  (ensure-directories-exist fasl)
  (asdf:initialize-output-translations
   `(:output-translations (t (,(merge-pathnames "**/*.*" fasl)))
     :ignore-inherited-configuration))
  (asdf:load-asd (merge-pathnames "eikonal.rag.asd" rag-root))
  (asdf:load-asd (merge-pathnames "eikonal.wiki.asd" wiki-root))
  (asdf:load-system "eikonal.wiki/rag")
  (let* ((corpus-root (merge-pathnames
                       (if (env-flag "EIKONAL_RAG_SOURCES" nil)
                           "corpus/sources/"
                           (env-path "EIKONAL_RAG_CORPUS" "corpus/"))
                       wiki-root))
         (output (merge-pathnames (env-path "EIKONAL_RAG_INDEX"
                                            "corpus/rag-index.sexp")
                                  wiki-root))
         (kind (if (env-flag "EIKONAL_RAG_INVERTED" nil) :inverted :flat))
         (dedupe-path (merge-pathnames "documentation/catalog-dedup.sexp" wiki-root))
         (dedupe-map (and (probe-file dedupe-path)
                          (call "EIKONAL.WIKI" "READ-DEDUPE-MAP" dedupe-path)))
         (index (call "EIKONAL.WIKI.RAG" "BUILD-RAG-INDEX-FROM-DIRECTORY"
                      corpus-root
                      :max-chars 1200
                      :full-text (env-flag "EIKONAL_RAG_FULL" nil)
                      :kind kind
                      :dedupe-map dedupe-map)))
    (if (eq kind :flat)
        (call "EIKONAL.RAG" "RAG-SAVE-INDEX" index output)
        (format t "~&inverted index is in-memory only for now~%"))
    (format t "~&corpus ~a~%chunks ~d~@[ -> ~a~]~%"
            corpus-root
            (call "EIKONAL.RAG" "RAG-INDEX-COUNT" index)
            (if (eq kind :flat) output nil))
    (dolist (query '("algebra" "integral" "量子力学"))
      (let ((hits (call "EIKONAL.RAG" "RAG-SEARCH" index query :limit 3)))
        (format t "~&query ~a: ~d hits~%" query (length hits))
        (dolist (hit hits)
          (format t "  ~a#~a ~,3f~%"
                  (call "EIKONAL.RAG" "RAG-HIT-SOURCE" hit)
                  (call "EIKONAL.RAG" "RAG-HIT-ANCHOR" hit)
                  (call "EIKONAL.RAG" "RAG-HIT-SCORE" hit)))))))
