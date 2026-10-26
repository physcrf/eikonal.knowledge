# eikonal.ebib

BibTeX/BibLaTeX bibliography manager for [eikonal](../eikonal/), inspired by
Emacs ebib.

Status: **design only** — decisions are locked in [docs/design.md](docs/design.md);
implementation has not started, so no system is loadable yet.

Planned shape:

- package name: `ebib`
- core system: `eikonal.ebib` — parser, database, entries, citation protocol
- UI system: `eikonal.ebib.ui` — database/entry buffers, modes, commands
- LaTeX integration: `eikonal.latex` consumes the core, not the UI
- manage `.bib` files; insert citation keys; no BibTeX style processing
- no `bibtex` / `biber` execution in ebib; the LaTeX exporter writes `.bbl`
- no CSL / citation style engine

It is a normal eikonal package: it will ship with an `eikonal-package.sexp` and
be installable from a local archive.
