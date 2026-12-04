# eikonal.wiki

Wiki corpus and navigation layer for [eikonal](https://github.com/physcrf/eikonal).
It owns page identity, the link graph, OCR catalog parsing, and the generated
navigation pages.  It does **not** introduce a new document format: pages are `.eikon`
files, and git is the version history.

Status: **core + P0–P6 (offline scope)**.  The current corpus scan is 1,296
pages (396 book cards, 888 navigation pages, 408 source pages, 152 concept
seeds) with 0 broken links; the flat RAG index has 11,634 chunks and the full
inverted index covers the 408 books.  The roadmap and numbers are in
[`docs/knowledge-base-roadmap.md`](docs/knowledge-base-roadmap.md).

## Systems

| System | Purpose |
| --- | --- |
| `eikonal.wiki` | headless corpus: page identity, anchors, links, backlinks, OCR catalog parser, Markdown → `.eikon` converter, navigation generator |
| `eikonal.wiki/tests` | headless tests; no editor/CLIM dependency |
| `eikonal.wiki/rag` | optional bridge to `eikonal.rag` chunks and snapshots |
| `eikonal.wiki/ui` | optional editor command `M-x rag-ask-page`; opens a read-only virtual answer page |

The core depends only on UIOP, so it can be loaded in a plain SBCL image and run
over the OCR corpus without starting the editor.

## Core API

```lisp
(asdf:load-system "eikonal.wiki")

;; Scan a page tree and build the link graph.
(let* ((corpus (eikonal.wiki:scan-corpus "corpus/"))
       (index  (eikonal.wiki:wiki-corpus-index corpus)))
  (eikonal.wiki:wiki-index-page index "topics/math/algebra")
  (eikonal.wiki:wiki-backlinks index page)
  (eikonal.wiki:wiki-broken-links index)
  (eikonal.wiki:wiki-search-pages index "integral"))

;; Parse an OCR README and build navigation pages.
(let ((library (eikonal.wiki:parse-ocr-readme
                "~/Nutstore/Math/OCR/README.md")))
  (eikonal.wiki:generate-navigation (list library) "corpus/")
  (eikonal.wiki:convert-ocr-index library "corpus/sources/"))
```

`.eikon` navigation pages store links as hyperlink objects:

```lisp
(eikonal.hyperlink:hyperlink "All books" "wiki:books/math/index")
```

The scanner reads those objects directly, so the link graph does not depend on
the display syntax and the URL never becomes page text.  Legacy Markdown and
old text pages may still contain `wiki:Page#anchor` or
`[[Page#anchor|label]]`; the scanner extracts both for migration/evidence.
`eikonal.wiki.ui` registers the `wiki:` scheme handler (exact page id/alias +
anchor); the core stays UIOP-only.  Load `(asdf:load-system "eikonal.wiki/ui")`
in the editor session to make the links clickable; without it the hyperlink
objects still render, but their `wiki:` target has no opener.

## Corpus layout

```
corpus/
  index.eikon                 generated entry page
  books/<library>/<id>.eikon  one card per book
  books/<library>/index.eikon all books
  topics/<library>/*.eikon    topic pages
  authors/<library>/*.eikon   author pages
  sources/<library>/...       P1 evidence pages (Markdown → .eikon)
```

`corpus/sources/` is generated data and is gitignored; the navigation pages are
small enough to keep in the repository.

## Commands

```sh
make test        # headless tests
make ocr-index   # parse both OCR READMEs → documentation/ocr-index.sexp
make wiki        # generate corpus/ navigation
EIKONAL_WIKI_CONVERT_SOURCES=1 make wiki   # also convert every book
# Full-text inverted index (about 410k chunks after dedupe, in memory):
EIKONAL_RAG_CORPUS=corpus/sources/ EIKONAL_RAG_FULL=1 \
EIKONAL_RAG_INVERTED=1 make rag-index SBCL_FLAGS="--dynamic-space-size 32768"
make quality     # P2 structural report
make dedupe      # P3 related-group map
make rag-index   # P4 flat index (nav + truncated sources)
make test        # citation validation is part of the 128 checks
M-x rag-ask-page # inside eikonal: retrieve and open a read-only answer page
```

The OCR roots default to `~/Nutstore/Math/OCR/README.md` and
`~/Nutstore/Physics/OCR/README.md`; override them with
`EIKONAL_OCR_MATH_README` / `EIKONAL_OCR_PHYSICS_README`.

## Boundaries

- No new page format, no second ASDF tree, no vector store.
- The OCR Markdown remains the evidence; `.eikon` pages are a projection.
- Formulas are kept as LaTeX text in the evidence layer; concept pages can use
  real formula objects later.
- UI commands and link rendering belong to a later `eikonal.wiki.ui` system.
