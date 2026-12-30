# eikonal.knowledge

Knowledge-base monorepo for [eikonal](https://github.com/physcrf/eikonal): the
wiki corpus, retrieval, OCR ingestion and bibliography management.

The repository groups four related projects. Each keeps its original system and
package names from its standalone repository.

English | [简体中文](README.zh-CN.md)

| Component | What it does | Systems |
| :--- | :--- | :--- |
| [`eikonal.wiki`](eikonal.wiki/README.md) | Page identity, anchors, link graph, backlinks, Markdown/`.eikon` page conversion and navigation snapshots | `eikonal.wiki`, `eikonal.wiki/tests`; optional `eikonal.wiki/rag` and `eikonal.wiki/ui` |
| [`eikonal.ingest`](ingest/) | OCR catalog parsing and catalog → `.eikon` conversion | `eikonal.ingest`; sources live under `ingest/` and its checks run through `eikonal.wiki/tests` |
| [`eikonal.rag`](eikonal.rag/README.md) | Tokenization, chunking, BM25 (flat/inverted), optional vectors + RRF and context assembly | `eikonal.rag`, `eikonal.rag/tests`; optional `eikonal.rag/tei` |
| [`eikonal.ebib`](eikonal.ebib/README.md) | BibTeX/BibLaTeX database management: native `.ebib` model/query/store, optional `.bib` import/export, citation objects and UI | `eikonal.ebib`, `eikonal.ebib.bib`, `eikonal.ebib.page`, `eikonal.ebib.ui` |

> **Status:** active development. The headless cores of RAG and ebib are
> implemented, as are the wiki corpus/link graph and navigation. Optional UI,
> TEI and corpus work continue; see the
> [knowledge-base roadmap](eikonal.wiki/docs/knowledge-base-roadmap.md).

## Dependency boundaries

The components are independent in both directions:

- `eikonal.rag` depends only on UIOP and can index any `.eikon` directory. Its
  TEI embedder/reranker system is optional and its transport is injectable.
- `eikonal.wiki` depends on `eikonal.markdown`, `eikonal.math` and
  `eikonal.page`, not on RAG. `eikonal.ingest` builds on wiki, Markdown and math.
- `eikonal.wiki/rag` bridges wiki pages to RAG chunks.
- `eikonal.ebib` has a UIOP-only core and does not depend on wiki or RAG. Its
  `page`/`ui` systems, like `eikonal.wiki/ui`, need the editor checkout.
- `eikonal.ebib` is used by [eikonal.latex](https://github.com/physcrf/eikonal.latex)
  for bibliography and citation handling.

## Quick start

The test runners and the editor integration use the eikonal checkout, so clone
the public repositories side by side:

```sh
mkdir -p ~/quicklisp/local-projects
cd ~/quicklisp/local-projects
git clone https://github.com/physcrf/eikonal.git
git clone https://github.com/physcrf/eikonal.knowledge.git
# for optional ebib UI checks:
git clone https://github.com/physcrf/eikonal.clim.git
cd eikonal.knowledge
make test
```

The root targets forward to the subproject suites:

```sh
make test          # wiki + RAG + ebib headless suites
make test-wiki
make test-rag
make test-ebib
make test-ebib-ui  # optional; needs the editor checkout and SDL3
make test-tei      # mock-transport TEI checks
```

The RAG core is headless and can be used without the editor. The ebib core is
also headless; only the editor-facing systems need `eikonal` and `eikonal.clim`.

## Corpus and generated data

The committed wiki corpus is `eikonal.wiki/corpus/`: `.eikon` pages generated
from the OCR catalog. OCR evidence under `eikonal.wiki/corpus/sources/` is
gitignored and can be large (roughly 500 MB for the local OCR tree). It can be
regenerated with:

```sh
cd eikonal.wiki
EIKONAL_WIKI_CONVERT_SOURCES=1 make wiki
```

Without the sources, `make corpus-check` reports unresolved evidence-page links
instead of hiding them behind fuzzy matching. `eikonal.wiki/tools/corpus-baseline.sexp`
records the expected baseline; it currently records 888 `.eikon` pages, 3,434
link occurrences and 396 unresolved evidence links without the sources.
`make corpus-baseline` rewrites it after a deliberate corpus change.
`make corpus-check` is a report, not a gate.

Other corpus targets run from `eikonal.wiki/`: `ocr-index`, `wiki`, `quality`,
`dedupe` and `rag-index`. The current page/link counts are maintained in the
[wiki README](eikonal.wiki/README.md).

## ASDF and eikonal integration

Systems and package names are unchanged from the standalone repositories.
`eikonal.wiki`, `eikonal.rag` and `eikonal.ebib` each have their own README,
Makefile, `.asd` and tests. `eikonal.ingest` has only its `.asd` and sources
under `ingest/`.

Quicklisp's recursive `local-projects` scan needs no setup; elsewhere register
this repository root as an ASDF tree. The optional `eikonal.wiki/ui` and
`eikonal.ebib.page`/`.ui` systems need the editor checkout
([physcrf/eikonal](https://github.com/physcrf/eikonal)) and, for the UI, the CLIM
checkout ([physcrf/eikonal.clim](https://github.com/physcrf/eikonal.clim)).

The eikonal launch script adds an adjacent `eikonal.knowledge` checkout to its
package search path, so the package system can discover `wiki`, `rag` and
`ebib` by their manifests. Load the packages through the package manager, or
use `EIKONAL_PACKAGE_AUTO_LOAD=all` in a trusted local workspace. The default
auto-load mode is `:selected`.

## Related

- [physcrf/eikonal](https://github.com/physcrf/eikonal) — editor, `.eikon`
  rendering, CLIM UI and `rag-ask-page`. Design roadmap:
  [`eikonal.wiki/docs/knowledge-base-roadmap.md`](eikonal.wiki/docs/knowledge-base-roadmap.md).
- [physcrf/eikonal.clim](https://github.com/physcrf/eikonal.clim) — CLIM/SDL3 GUI.
- [physcrf/eikonal.latex](https://github.com/physcrf/eikonal.latex) — LaTeX
  import/export; consumes `eikonal.ebib`.
- [physcrf/eikonal.pdf](https://github.com/physcrf/eikonal.pdf) — PDF viewing and
  native PDF export.
- [physcrf/eikonal.harness](https://github.com/physcrf/eikonal.harness) — default
  chat/agent runtime for the editor.

## License and support

All systems in this repository are licensed under the BSD 2-Clause License; see
[`LICENSE`](LICENSE). Their ASDF definitions declare `:license "BSD"`.

Issues and pull requests are welcome, but this is a personal project: responses
and merges are not guaranteed. The project is under breaking development;
compatibility with earlier versions is not promised.
