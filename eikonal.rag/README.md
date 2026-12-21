# eikonal.rag

Retrieval and context layer for the eikonal knowledge base: consumes text
sources, chunks them with citations, ranks by BM25 (optionally vectors) and
assembles a bounded context block. It does not own the corpus model; any
`.eikon` directory works.

Status: **headless core implemented** (tokenizer, chunker, flat/inverted BM25,
optional vectors + RRF, snapshots, context, `rag-ask`). The core depends only on
UIOP. Remaining corpus work:
[`../eikonal.wiki/docs/knowledge-base-roadmap.md`](../eikonal.wiki/docs/knowledge-base-roadmap.md).

Systems: `eikonal.rag` (headless retrieval) and `eikonal.rag/tests` (no
editor/CLIM).

## Core API

```lisp
(asdf:load-system "eikonal.rag")
(let* ((chunks (eikonal.rag:rag-chunk-document text :source "calculus/zorich"))
       (index  (eikonal.rag:rag-build-index chunks)))
  (eikonal.rag:rag-search index "uniform convergence" :limit 5)
  (eikonal.rag:rag-context hits :max-chars 6000))
```

Hits carry `source` and `anchor`; `rag-context` writes `[n]` markers matching
`rag-citations`. Optional vectors use `make-rag-embedder` and `:embedder` on
build/search; BM25 and vector rankings fuse with reciprocal rank fusion, never
added across spaces.

`rag-build-index` is flat (TF table per chunk, small corpora);
`rag-build-inverted-index` stores postings per token for the full corpus
(~410k chunks); `rag-search` dispatches on index type. Tokens: Latin/digit runs;
CJK unigrams and bigrams; no stopword list by default.

## Wiki bridge and sizing

The `rag` system in `eikonal.wiki` converts `.eikon` pages to chunks with page
anchors; `eikonal.wiki/tools/build-rag-index.lisp` builds the first index. It is
optional (the RAG core has no wiki dependency). The committed checkout indexes
only navigation pages (910 chunks / ~0.9 MB from 888 pages); larger indexes
include the gitignored evidence corpus. Set `EIKONAL_RAG_CORPUS`,
`EIKONAL_RAG_SOURCES=1`, `EIKONAL_RAG_FULL=1` and `EIKONAL_RAG_INDEX` (separate
file for sources) to avoid overwriting `rag-index.sexp`.

## TEI and commands

Optional `eikonal.rag/tei` system: `make-tei-embedder` wraps `/v1/embeddings`,
`tei-rerank`/`make-tei-reranker` wrap `/rerank`, and `rag-rerank-hits` reorders
BM25 hits. Transport is injectable and JSON self-contained, so `make tei-test`
needs no GPU/network; real bge-m3/reranker runs need the host GPU stack.

```sh
make test       # headless suite
make tei-test   # mock-transport TEI checks
```

No model is required for BM25; the embedder is a function-backed seam and
TEI/HTTP clients are optional systems. Snapshots are caches (chunks are the
truth); the core does no model answer generation (`rag-ask` only assembles hits,
context and citations; the harness/UI supplies the model).
