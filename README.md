# eikonal.knowledge

Monorepo for the eikonal knowledge base.  It holds two independent ASDF systems
that used to live in separate repositories:

| Directory | System | Role |
| --- | --- | --- |
| `eikonal.wiki/` | `eikonal.wiki` | page identity, anchors, link graph, OCR catalog parsing, Markdown → `.eikon` conversion, navigation generation |
| `eikonal.rag/` | `eikonal.rag` | chunking, BM25 (flat and inverted), optional vectors + RRF, context assembly |

The dependency is optional in both directions: the wiki core needs only UIOP,
and the RAG core can index any directory of `.eikon` pages.  The bridge that
turns wiki pages into RAG chunks is `eikonal.wiki/rag` (in
`eikonal.wiki/rag-bridge.lisp`).

Both original histories are preserved as ancestry: the two `Add
'eikonal.wiki/'` / `Add 'eikonal.rag/'` merge commits each join the
corresponding repository's history, so `git log --graph` shows every pre-merge
commit.  Path-limited output such as `git log -- eikonal.wiki/` starts at the
import commit; use `git subtree split --prefix=eikonal.wiki` if you ever need
to export the subproject back to a stand-alone repository.

## Layout

```
eikonal.knowledge/
  eikonal.wiki/      wiki corpus, navigation, and OCR catalog layer
  eikonal.rag/       retrieval, ranking, and context assembly
```

Each subdirectory keeps its own `README.md`, `Makefile`, `.asd` files,
`.gitignore`, and test suite.  Generated data such as
`eikonal.wiki/corpus/sources/` (about 500 MB, produced from the OCR trees) is
gitignored and must be regenerated locally.

## Quick start

```sh
make test        # both headless suites
make test-wiki   # 216 checks
make test-rag    # 39 checks
make test-tei    # 5 mock-transport checks
```

Full corpus commands run from the project subdirectory:

```sh
cd eikonal.wiki && make ocr-index   # parse both OCR READMEs
cd eikonal.wiki && make wiki        # generate the navigation pages
cd eikonal.wiki && make quality
cd eikonal.wiki && make dedupe
cd eikonal.wiki && make rag-index
```

See `eikonal.wiki/README.md` and `eikonal.rag/README.md` for the APIs, the
corpus layout, and the remaining external blockers.

## ASDF

The systems are defined in `eikonal.wiki/eikonal.wiki.asd` and
`eikonal.rag/eikonal.rag.asd`.  Quicklisp's `local-projects` scan is recursive,
so a checkout there needs no extra setup.  Elsewhere, register this repository
root as an ASDF tree:

```lisp
;; ~/.config/common-lisp/source-registry.conf.d/50-eikonal-knowledge.conf
(:tree "/path/to/eikonal.knowledge/")
```

Then `(asdf:load-system "eikonal.wiki")` and
`(asdf:load-system "eikonal.rag")` work as before.  The optional
`eikonal.wiki/ui` system also needs the editor checkout
([physcrf/eikonal](https://github.com/physcrf/eikonal)).

## Related

- [physcrf/eikonal](https://github.com/physcrf/eikonal) — editor, `.eikon`
  rendering, CLIM UI, and the `rag-ask-page` command.
- The design roadmap is in
  `eikonal.wiki/docs/knowledge-base-roadmap.md`.
