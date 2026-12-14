# eikonal.ebib

BibTeX/BibLaTeX 文献数据库管理包（受 Emacs ebib 启发），提供原生 `.ebib` 库、
UI、导入器与 v1 `.bib` 兼容桥。版本 2.0.0 / API 14；四个可安装包之一。

## 系统

| 系统 | 作用 |
| --- | --- |
| `eikonal.ebib` | 纯数据层：原生 `.ebib` 模型/数据库/查询/存储 + v1 `.bib` 解析/写回与 citation 后端 |
| `eikonal.ebib.bib` | 可选 `.bib` 导入/导出/迁移 |
| `eikonal.ebib.page` | citation 作为 `.eikon` 行内对象：数据、作者-年份显示、页面构造器、document 命令 |
| `eikonal.ebib.ui` | `ebib-mode` 数据库列表、`ebib-entry-mode` 编辑、`bibtex-mode`、命令 |

依赖方向：`eikonal.latex -> eikonal.ebib`；`eikonal.ebib.page` 依赖
`eikonal.ebib` + editor runtime；`eikonal.ebib.ui` 依赖 page/core。数据层不依赖
editor/CLIM。

## 常用命令

- `M-x ebib` 打开 `*Ebib*`；`ebib-open` 打开另一个 `.ebib`（或导入 `.bib`）；
  `ebib-insert-citation` 以当前 buffer/`.eikon` 页为插入目标。
- `.eikon` 页：`citation-insert`、`citation-edit`、`C-c C-o` 打开所引条目。
- 列表：`RET` 编辑、`c` 插入引用、`a` 新增、`d` 删除、`s`/`S` 保存、`g` 从磁盘
  重载、`/` 按 native query 过滤（`tag:`、`author:`、`year:`、`-tag:` 等）。

## 文件与测试

- 源码：`bib-*.lisp`、`sexp.lisp`、`entry.lisp`、`database.lisp`、`index.lisp`、
  `query.lisp`、`store.lisp`、`library.lisp`、`citation.lisp`、`native-packages.lisp`
- 构建清单：`eikonal.ebib*.asd`、`eikonal-package.sexp`、`Makefile`
- 测试：在仓库根运行 `make test`；离屏 UI 检查可按 Makefile 目标运行

本仓库只保留本 README 一页简报；旧 docs/native-*、docs/design 与归档文档已清理。
