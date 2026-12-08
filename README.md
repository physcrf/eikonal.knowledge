# eikonal.ebib

BibTeX/BibLaTeX bibliography manager for [eikonal](../eikonal/), inspired by
Emacs ebib. 七个可安装包之一；版本/API/系统见
[eikonal 包索引](../eikonal/documentation/package-index.md)。

Status: **2.0.0 (API 14)** — native `.ebib` library (NL1.0–1.7), UI, importer,
and the v1 `.bib` compatibility bridge are loadable and tested.  Reference
formatting (BibTeX styles, `.bbl` generation) is deliberately out of scope;
`eikonal.latex` owns it.

Native library redesign (v2): NL1.0 froze the `.ebib` format, API and fixtures
([docs/native-format.md](docs/native-format.md),
[docs/native-api.md](docs/native-api.md)); NL1.1 added the native model, the
format-1 codec (read/validate/write) and atomic save with `.bak`/revision checks
in the transitional `EBIB.NATIVE` package.  NL1.2 added the multi-library
database, incremental indexes, the query AST/sort and the library-store
protocol (10k: open 281ms, save 163ms, substring 9ms).  NL1.3 added the optional
`eikonal.ebib.bib` system: tolerant import (@string/preamble/crossref/annote/
keywords/file), export and idempotent `.bib` directory migration.  NL1.4 moved
the Ebib UI (list, entry editor, filter/sort, save, citation insertion) onto
the native model: `.ebib` opens directly, `.bib` opens as a transient library
that saves as `.ebib`.  NL1.5 added metadata/batch commands (tags, status,
rating, notes, attachments on marked entries), virtual libraries (saved
filters) and configurable list columns.  NL1.6 bridges `.ebib` into the v1
`EBIB` API as a read-only BIB-FILE view: `ebib:load-file` accepts `.ebib`, so
LaTeX/Eikon read native libraries without code changes (resource resolution
prefers `.ebib`), while `ebib:save-file` refuses to overwrite a native file.
NL1.7 added recovery/hardening (`.bak`/`.tmp` via `recover-library`, explicit
write errors, read-only directories, external-modification prompt in the UI),
re-ran the 10k budget (open 254ms, save 149ms, substring 11ms), and packaged
2.0.0 / API 14.

## Systems

| System | Purpose |
| --- | --- |
| `eikonal.ebib` | pure data layer: native `.ebib` model/database/query/store plus the v1 `.bib` parser/writer and citation backends |
| `eikonal.ebib.bib` | optional `.bib` import/export/migration on top of the native model |
| `eikonal.ebib.page` | citations as `.eikon` inline objects: data, author-year display, page constructor, document commands |
| `eikonal.ebib.ui` | `ebib-mode` database list, `ebib-entry-mode` editor, `bibtex-mode`, commands |

Dependency direction:

```text
eikonal.latex    ──→ eikonal.ebib                 (core only)
eikonal.eikon    ──→ (page operator, no ebib dependency)
eikonal.ebib.page ──→ eikonal.ebib + eikonal.api + editor runtime
eikonal.ebib.ui  ──→ eikonal.ebib.page + eikonal.ebib + eikonal.api
```

The core has no editor/CLIM dependency and runs in a plain SBCL image.

## Loading

```lisp
(asdf:load-system "eikonal.ebib")      ; headless
(asdf:load-system "eikonal.ebib.ui")   ; inside eikonal
```

The package manifest is [`eikonal-package.sexp`](eikonal-package.sexp); the UI is
the entry system, so loading the `ebib` package also brings in the core.

## Commands and keys

| Context | Key | Action |
| --- | --- | --- |
| anywhere | `M-x ebib` | open `*Ebib*` (asks for a `.ebib`/`.bib` if none is loaded) |
| anywhere | `M-x ebib-open` | load another `.ebib` (or import `.bib`) |
| anywhere | `M-x ebib-insert-citation` | open `*Ebib*` with the current buffer/`.eikon` page as insertion target |
| `.eikon` page | `M-x citation-insert` | insert a structured citation at point (key completion from the session database) |
| `.eikon` page | `M-x citation-edit` | edit keys/pre/post/form of the citation under point (one undo step) |
| `.eikon` page | `C-c C-o` | open the cited entry in `*Ebib*` |
| list | `RET` | edit the entry under point |
| list | `c` | insert a citation for the entry under point |
| list | `a` | add an entry |
| list | `d` | delete the entry (asks `yes`) |
| list | `s` / `S` | save current file / all files |
| list | `g` | reload from disk |
| list | `/` | filter (native query: `tag:`, `author:`, `year:`, `-tag:` …) |
| list | `o` | sort by `file`, `key`, `type`, `year`, `author`, `title` |
| list | `m` / `M` | mark/unmark entry, clear marks |
| list | `+` / `-` | add/remove tag on marked (or current) entries |
| list | `!` / `#` | set status / rating |
| list | `N` / `A` | notes / attachment |
| list | `v` / `V` | save / apply virtual library (saved filter) |
| list | `C` | choose list columns |
| list | `n` / `p` | next / previous entry |
| list | `q` | close the list |
| entry editor | `C-c C-c` | commit changes |
| entry editor | `C-c C-k` | cancel |

`bibtex-mode` is the ordinary text view for `.bib` files; the entry list is a
database view, not a replacement for editing the source.

## Core API

```lisp
(defvar *db* (ebib:load-database '("refs.bib")))

(ebib:find-entry *db* "knuth1984")
(ebib:entry-field entry "title")                  ; crossref-aware
(ebib:set-entry-field entry "year" "1984")
(ebib:add-entry *db* file :type "article"
                :fields '(("author" . "Doe, Jane")))
(ebib:generate-key entry :database *db*)
(ebib:save-file *db* file)
```

Notable guarantees:

- loading and saving an unedited file is byte-identical;
- untouched entries keep their raw source; only dirty entries are rebuilt by the
  canonical writer;
- `@string`, `@preamble`, `@comment`, text between entries and unknown fields are
  preserved;
- duplicate keys across files are kept (first in load order wins for lookup) and
  reported as `:duplicate-key`;
- malformed input yields diagnostics and recovers what it can;
- `crossref` is inherited for missing fields and cycle-checked;
- `entry-field` uses the last local field with that name (BibTeX's rule).

### Citation backends

The core knows nothing about LaTeX:

```lisp
(ebib:register-citation-backend
 :latex
 :commands '(("cite" . "\\cite")
             ("citep" . "\\citep")
             ("autocite" . "\\autocite"))
 :default-command "cite")

(ebib:citation-string
 (ebib:make-citation-request :keys '("knuth1984") :command "citep"
                             :pre "see" :post "p.~1")
 :backend :latex)
;; => "\\citep[see][p.~1]{knuth1984}"
```

`:plain` is registered by default and inserts `key1,key2`.  `eikonal.latex` is
expected to register `:latex`; the core never depends on it.

## Tests

Core tests use only SBCL/UIOP:

```sh
sbcl --non-interactive --load tests/run-tests.lisp
```

or through ASDF:

```lisp
(asdf:test-system "eikonal.ebib")
```

Fixtures cover simple files, `@string`/`@preamble`, comments, crossref and
cycles, biblatex fields, duplicates, malformed input and empty files.  The suite
asserts byte-exact round trips, editing only the target entry, key generation,
citation formatting and diagnostics.

An optional offscreen UI check (requires the sibling `../eikonal` checkout and
SDL2) lives in [`tests/check-ebib-ui.lisp`](tests/check-ebib-ui.lisp):

```sh
SDL_VIDEODRIVER=offscreen EIKONAL_CHAT=0 \
  sbcl --non-interactive --load tests/check-ebib-ui.lisp
```

Citation objects (CB1) have a headless page check that covers data, author-year
rendering, `.eikon` round trips and placeholder degradation:

```sh
SDL_VIDEODRIVER=offscreen EIKONAL_CHAT=0 \
  sbcl --non-interactive --load tests/check-ebib-page.lisp
```

Numeric citation bodies are a derived projection installed by eikon through
`*CITATION-TEXT-PROVIDER*`; page keeps only the cached body plus a numeric flag
and must clear both when the provider answers NIL (style switch). Missing keys
keep `[key?]` and are not numbered.

## Scope

Implemented: `.bib` parsing/writing, multi-file database, queries, editing,
crossref, automatic keys, citation backend protocol, database list and entry
editor, `bibtex-mode`, citation insertion (text backends for buffers, structured
citation objects for `.eikon` tree documents).

Explicitly not implemented: `bibtex`/`biber` execution, `.bbl` generation,
BibTeX style processing, CSL/Zotero/DOI, network access, full BibLaTeX data
model, or reference-list formatting.  `.bbl` belongs to `eikonal.latex`.

See [docs/design.md](docs/design.md) for the contract and implementation notes.
