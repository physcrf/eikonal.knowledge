# eikonal.knowledge

Monorepo for the eikonal knowledge base: wiki, retrieval, and OCR ingestion.

- `eikonal.wiki` — page identity, anchors, link graph, Markdown → `.eikon` conversion, navigation
- `eikonal.ingest` — OCR catalog parsing and catalog → `.eikon` conversion
- `eikonal.rag` — chunking, BM25 (flat/inverted), optional vectors + RRF, context assembly

Dependencies are optional both ways: RAG depends only on UIOP and can index any
`.eikon` directory; wiki depends on `eikonal.markdown` and `eikonal.math`, not
RAG. The wiki's `rag` system bridges pages to chunks.

`eikonal.wiki` and `eikonal.rag` each have their own README, Makefile, `.asd` and
tests; `eikonal.ingest` has only its `.asd` and sources under `ingest/`, and its
checks run through `eikonal.wiki/tests`. The generated `corpus/sources/` directory under
`eikonal.wiki/` (~500 MB from OCR trees) is gitignored; without it the committed
corpus expects **396 unresolved links** to evidence pages (baseline
`eikonal.wiki/tools/corpus-baseline.sexp`).
`corpus-check` reports that number rather than hiding it behind a fuzzy match.

## Quick start

```sh
make test        # wiki + RAG suites
make test-wiki
make test-rag
make test-tei    # mock-transport TEI checks
```

Full corpus targets run from `eikonal.wiki/`: `ocr-index`, `wiki`, `quality`,
`dedupe`, `rag-index` and `corpus-check` (baseline report, not a gate).

## ASDF

Systems `eikonal.wiki`, `eikonal.rag` and `eikonal.ingest` live in their
subdirectories. Quicklisp's recursive `local-projects` scan needs no setup;
elsewhere register this repository root as an ASDF tree. The optional `ui`
system of `eikonal.wiki` needs the editor checkout
([physcrf/eikonal](https://github.com/physcrf/eikonal)).

## Related

[physcrf/eikonal](https://github.com/physcrf/eikonal) — editor, `.eikon`
rendering, CLIM UI and `rag-ask-page`. Design roadmap:
`eikonal.wiki/docs/knowledge-base-roadmap.md`.
