# eikonal.knowledge

Monorepo for the eikonal knowledge base: wiki, retrieval, OCR ingestion, and
bibliography management.

- `eikonal.wiki` — page identity, anchors, link graph, Markdown → `.eikon` conversion, navigation
- `eikonal.ingest` — OCR catalog parsing and catalog → `.eikon` conversion
- `eikonal.rag` — chunking, BM25 (flat/inverted), optional vectors + RRF, context assembly
- `eikonal.ebib` — BibTeX/BibLaTeX database management: native `.ebib` model/query/store,
  optional `.bib` import/export, citation objects and UI

Dependencies are optional both ways: RAG depends only on UIOP and can index any
`.eikon` directory; wiki depends on `eikonal.markdown` and `eikonal.math`, not
RAG. The wiki's `rag` system bridges pages to chunks. The ebib core depends only
on UIOP and does not depend on wiki/RAG; its `page`/`ui` systems (like
`eikonal.wiki/ui`) need the editor checkout. Systems and package names are
unchanged from the standalone repositories.

`eikonal.wiki`, `eikonal.rag` and `eikonal.ebib` each have their own README,
Makefile, `.asd` and tests; `eikonal.ingest` has only its `.asd` and sources under
`ingest/`, and its checks run through `eikonal.wiki/tests`. The generated
`corpus/sources/` directory under
`eikonal.wiki/` (~500 MB from OCR trees) is gitignored; without it the committed
corpus expects **396 unresolved links** to evidence pages (baseline
`eikonal.wiki/tools/corpus-baseline.sexp`).
`corpus-check` reports that number rather than hiding it behind a fuzzy match.

## Quick start

```sh
make test        # wiki + RAG + ebib suites
make test-wiki
make test-rag
make test-ebib
make test-ebib-ui # optional, needs the editor checkout + SDL3
make test-tei    # mock-transport TEI checks
```

Full corpus targets run from `eikonal.wiki/`: `ocr-index`, `wiki`, `quality`,
`dedupe`, `rag-index` and `corpus-check` (baseline report, not a gate).

## ASDF

Systems `eikonal.wiki`, `eikonal.rag`, `eikonal.ingest` and
`eikonal.ebib{.bib,.page,.ui}` live in their subdirectories, with the same
system names as before the merge. Quicklisp's recursive `local-projects` scan
needs no setup; elsewhere register this repository root as an ASDF tree. The
optional `eikonal.wiki/ui` and `eikonal.ebib.page`/`.ui` systems need the editor
checkout
([physcrf/eikonal](https://github.com/physcrf/eikonal)).

## Related

[physcrf/eikonal](https://github.com/physcrf/eikonal) — editor, `.eikon`
rendering, CLIM UI and `rag-ask-page`. Design roadmap:
`eikonal.wiki/docs/knowledge-base-roadmap.md`.
