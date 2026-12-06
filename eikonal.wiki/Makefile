# eikonal.wiki — independent package tests and corpus snapshots.
#
# Q-D3: wiki now depends on eikonal.markdown + eikonal.math, so `make test` goes
# through the eikonal bootstrap (editor/CLIM) instead of being UIOP-only.  `make ocr-index` reads the two OCR READMEs and
# writes the catalog snapshot; the paths can be overridden by environment vars.
SBCL ?= sbcl
SBCL_FLAGS ?=

.PHONY: test ocr-index clean wiki quality dedupe rag-index clean-wiki corpus-check corpus-baseline

test:
	../../eikonal/dev/run-package-tests.sh --repo . --sbcl "$(SBCL)" \
	  --sbcl-arg --no-userinit --mode runner --runner tests/run-tests.lisp

ocr-index:
	$(SBCL) $(SBCL_FLAGS) --no-userinit --non-interactive --disable-debugger \
	  --load tools/build-ocr-index.lisp

clean:
	rm -rf _fasl _test-tmp

wiki:
	$(SBCL) $(SBCL_FLAGS) --no-userinit --non-interactive --disable-debugger \
	  --load tools/build-wiki.lisp

quality:
	$(SBCL) $(SBCL_FLAGS) --no-userinit --non-interactive --disable-debugger \
	  --load tools/check-quality.lisp

dedupe:
	$(SBCL) $(SBCL_FLAGS) --no-userinit --non-interactive --disable-debugger \
	  --load tools/build-dedup.lisp

rag-index:
	$(SBCL) $(SBCL_FLAGS) --no-userinit --non-interactive --disable-debugger \
	  --load tools/build-rag-index.lisp

clean-wiki:
	rm -rf corpus/books corpus/topics corpus/authors corpus/concepts corpus/index.eikon

# 真实语料 smoke（headless，不是门禁）：扫提交的 corpus/，对照
# tools/corpus-baseline.sexp 报告页数/链接/unresolved/锚点漂移；缺 sources/
# 时 396 条证据页链接是预期基线。EIKONAL_CORPUS_STRICT=1 才在漂移时非零退出。
corpus-check:
	$(SBCL) $(SBCL_FLAGS) --no-userinit --non-interactive --disable-debugger \
	  --load tools/check-corpus.lisp

# 重写真实语料基线（先看 corpus-check 的漂移，确认是预期改动再写）。
corpus-baseline:
	EIKONAL_CORPUS_BASELINE_UPDATE=1 \
	  $(SBCL) $(SBCL_FLAGS) --no-userinit --non-interactive --disable-debugger \
	  --load tools/check-corpus.lisp
