# eikonal.wiki

Wiki corpus and navigation layer for
[eikonal](https://github.com/physcrf/eikonal): page identity, the link graph,
Markdown page conversion and generated navigation pages. OCR catalog parsing
and catalog → `.eikon` conversion are in `eikonal.ingest`. Pages remain `.eikon`
files; no new document format is introduced, and git is the version history.

Core, navigation, link graph/backlinks and the offline corpus phases are
implemented; remaining work is in the roadmap. The checkout has **888** pages
and **3,434** link occurrences. `corpus/sources/` is gitignored, so 396 links to
evidence pages are reported **unresolved** instead of being hidden by a fuzzy
match; with the sources present they become reverse edges.
`tools/corpus-baseline.sexp` records the baseline; `make corpus-check` reports
drift (a probe, not a gate). Roadmap:
[`docs/knowledge-base-roadmap.md`](docs/knowledge-base-roadmap.md).

Systems: `eikonal.wiki` (corpus/navigation), `eikonal.wiki/tests`, the optional
`eikonal.wiki/rag` bridge to `eikonal.rag`, and the optional `eikonal.wiki/ui`
system with `M-x rag-ask-page` and `M-x wiki-show-backlinks` (read-only virtual
pages). The core depends on `eikonal.markdown`, `eikonal.math` and
`eikonal.page`; pages carry an eikonal v1 `(preamble …)` and tests run through
the eikonal bootstrap.

## Core API

```lisp
(asdf:load-system "eikonal.wiki")
(let* ((corpus (eikonal.wiki:scan-corpus "corpus/"))
       (index  (eikonal.wiki:wiki-corpus-index corpus)))
  (eikonal.wiki:wiki-index-page index "topics/math/algebra")
  (eikonal.wiki:wiki-backlinks index page)
  (eikonal.wiki:wiki-broken-links index))
```

`wiki-backlinks` is per source, `wiki-backlink-entries` keeps every occurrence,
`wiki-backlinks-at` is anchor-level, and `wiki-fuzzy-links` is diagnostics only.
`.eikon` navigation pages store links as hyperlink objects, e.g.
`(link "All books" "wiki:books/math/index")`; the scanner reads those objects
directly. Legacy Markdown/text pages may contain `wiki:Page#anchor` or
`[[Page#anchor|label]]`, which the scanner also extracts for migration/evidence.
The `ui` system registers the `wiki:` scheme handler (page id/alias + anchor);
the core stays independent of the editor.

## Corpus and commands

Corpus layout: `index.eikon`; `books/<library>/<id>.eikon` (one card per book)
and `books/<library>/index.eikon`; `topics/<library>/*.eikon`;
`authors/<library>/*.eikon`; gitignored `sources/<library>/...` evidence pages.
Regenerate evidence with `EIKONAL_WIKI_CONVERT_SOURCES=1 make wiki`; the
generator writes a stable preamble `:id`
(`sources/<library>/<path-slug>`) so file moves keep IDs and old links resolve.

Targets: `make test` (incl. real corpus + sources fixture), `make corpus-check`
(compare `tools/corpus-baseline.sexp`), `make corpus-baseline` (rewrite after a
deliberate corpus change), `make ocr-index` (both OCR READMEs →
`documentation/catalog-index.sexp`), `make wiki` (`EIKONAL_WIKI_CONVERT_SOURCES=1`
also converts every book), `make quality` (P2 structural report), `make dedupe`
(P3 related-group map), `make rag-index` (navigation pages → RAG chunks), and
`M-x rag-ask-page` inside eikonal.

OCR roots default to the Nutstore Math and Physics OCR READMEs; override with
`EIKONAL_OCR_MATH_README` / `EIKONAL_OCR_PHYSICS_README`.

## Boundaries

No new page format, second ASDF tree or vector store. The OCR Markdown remains
the evidence; `.eikon` pages are a projection. The OCR Markdown keeps its
LaTeX source; generated evidence `.eikon` pages already contain formula
objects (conversion passes `:math-formatter #'eikonal.math:latex-string->node`,
and a parse failure falls back to the original text with a diagnostic).
Concept pages may use real formula objects later. UI commands and link
rendering live in the optional `ui` system, outside the core.
