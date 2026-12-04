# eikonal.rag

Retrieval and context layer for the eikonal knowledge base.  It consumes text
sources, chunks them with citations, ranks chunks with BM25 (and optionally
vectors), and assembles a bounded context block.  It does **not** own the
corpus model; the wiki can be one source, but any `.eikon` directory works.

Status: **headless core implemented** (tokenizer, chunker, flat and inverted
BM25, optional vectors + RRF, snapshots, context, `rag-ask`).  See
[`../eikonal.wiki/docs/knowledge-base-roadmap.md`](../eikonal.wiki/docs/knowledge-base-roadmap.md)
for the corpus-side phases.

## Systems

| System | Purpose |
| --- | --- |
| `eikonal.rag` | headless retrieval: tokenize, chunk, index, search, context |
| `eikonal.rag/tests` | headless tests; no editor/CLIM dependency |

The core depends only on UIOP.  A corpus index can be built and queried in a
plain SBCL image; the editor integration is a later UI system.

## Core API

```lisp
(asdf:load-system "eikonal.rag")

(let* ((chunks (eikonal.rag:rag-chunk-document
                text :source "calculus/zorich" :title "Zorich"))
       (index  (eikonal.rag:rag-build-index chunks)))
  (eikonal.rag:rag-search index "uniform convergence" :limit 5)
  (eikonal.rag:rag-context hits :max-chars 6000)
  (eikonal.rag:rag-citations hits))
```

Each hit carries `source` and `anchor`; `rag-context` writes `[n]` markers that
match `rag-citations`, so an answer can link back to a page/anchor.

Optional vectors:

```lisp
(let* ((embedder (eikonal.rag:make-rag-embedder #'my-embed-function))
       (index (eikonal.rag:rag-build-index chunks :embedder embedder)))
  (eikonal.rag:rag-search index query :embedder embedder))
```

BM25 and vector rankings are fused with reciprocal rank fusion; scores are never
added across the two spaces.

## Inverted index

The flat index stores a TF table per chunk and is convenient for small corpora.
`rag-build-inverted-index` stores one postings list per token and is the path for
the full 408-book corpus (419,617 chunks in the current run).  `rag-search`
dispatches on the index type, so callers do not need two query APIs.

## Tokenizer

- Latin/digit runs are one token.
- CJK text is indexed as unigrams **and** bigrams, so single-character queries
  work and phrases still discriminate.
- No stopword list by default: formulas and identifiers matter in this corpus.

## Wiki bridge

`eikonal.wiki/rag` (in the wiki checkout) turns `.eikon` pages into chunks with
page anchors; `eikonal.wiki/tools/build-rag-index.lisp` builds the first index.
The bridge is optional: the RAG core does not depend on the wiki.

Index sizes are scope-dependent: the committed checkout has only the 888
navigation pages (910 chunks, ~0.9 MB after the `rag-index` target); the 11,634-chunk
small index and the ~419,617-chunk full index include the gitignored
`corpus/sources/` evidence layer.  Set `EIKONAL_RAG_CORPUS`,
`EIKONAL_RAG_SOURCES=1`, `EIKONAL_RAG_FULL=1`, and `EIKONAL_RAG_INDEX` (point a
sources build at a separate file) to avoid overwriting `corpus/rag-index.sexp`.

## TEI / local model stack

`eikonal.rag/tei` is an optional system for the local model stack:

- `make-tei-embedder` wraps `/v1/embeddings`;
- `tei-rerank` / `make-tei-reranker` wrap `/rerank`;
- `rag-rerank-hits` re-orders BM25 hits with a reranker.

The transport is injectable and the JSON reader is self-contained, so
`make tei-test` runs without a GPU or network.  Actual bge-m3/reranker runs need
the host GPU stack (`~/.local-models/serve/embed.sh`, `rerank.sh`).

## Commands

```sh
make test       # 39 checks
make tei-test   # 5 mock-transport checks
```

## Boundaries

- No model is required for the BM25 path.
- The embedder is a function-backed seam; TEI/HTTP clients are optional systems.
- Snapshots are caches/exchange formats; chunks are the truth.
- No answer generation in the core: `rag-ask` belongs to the harness/UI layer.
