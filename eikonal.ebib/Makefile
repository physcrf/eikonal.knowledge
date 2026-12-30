# eikonal.ebib — 子项目测试入口（源码位于 eikonal.knowledge/eikonal.ebib/）。
#
# 统一契约（2026-12-01）：每个子项目的 `make test` 是探针调用的名字。
# 本包的 core 是 headless 的（只依赖 uiop），所以 `make test` 跑 ASDF
# test-op，不碰 CLIM；page/ui 的离屏检查需要 eikonal checkout（默认位于
# ../../eikonal），放在单独的 test-ui 目标里，不拖累默认测试。
SBCL ?= sbcl
NAME := ebib
VERSION := 1.0.0
SDL_VIDEODRIVER ?= offscreen
EIKONAL_CHAT ?= 0
export SDL_VIDEODRIVER EIKONAL_CHAT
UI_TESTS := $(sort $(wildcard tests/check-ebib-page.lisp tests/check-ebib-ui.lisp))

.PHONY: test test-ui clean dist

test:
	../../eikonal/dev/run-package-tests.sh --repo . --sbcl "$(SBCL)" \
	  --mode asdf --system eikonal.ebib \
	  --bootstrap ../../eikonal/dev/bootstrap.lisp

test-ui:
	@status=0; \
	for test in $(UI_TESTS); do \
	  printf '==> %s\n' "$$test"; \
	  $(SBCL) --non-interactive --disable-debugger --load "$$test" || status=1; \
	done; \
	exit $$status

clean:
	rm -rf dist _fasl _test-tmp _test-state

dist:
	rm -rf dist/$(NAME)-$(VERSION)
	mkdir -p dist/$(NAME)-$(VERSION)
	cp -R eikonal-package.sexp *.asd *.lisp README.md tests page ui bib dist/$(NAME)-$(VERSION)/
	cp ../LICENSE dist/$(NAME)-$(VERSION)/LICENSE
