# eikonal.knowledge

[English](README.md) | 简体中文

[eikonal](https://github.com/physcrf/eikonal) 的知识库 monorepo：wiki 语料、
检索、OCR 导入与文献管理。

本仓库集中了四个相关项目，并保留它们各自独立仓库中的系统名与包名。

| 组件 | 作用 | 系统 |
| :--- | :--- | :--- |
| [`eikonal.wiki`](eikonal.wiki/README.md) | 页面身份、锚点、链接图、反链、Markdown/`.eikon` 页面转换与导航快照 | `eikonal.wiki`、`eikonal.wiki/tests`；可选 `eikonal.wiki/rag` 与 `eikonal.wiki/ui` |
| [`eikonal.ingest`](ingest/) | OCR 目录解析与目录 → `.eikon` 转换 | `eikonal.ingest`；源码在 `ingest/` 下，检查通过 `eikonal.wiki/tests` 运行 |
| [`eikonal.rag`](eikonal.rag/README.md) | tokenizer、分块、BM25（flat/inverted）、可选向量 + RRF、上下文装配 | `eikonal.rag`、`eikonal.rag/tests`；可选 `eikonal.rag/tei` |
| [`eikonal.ebib`](eikonal.ebib/README.md) | BibTeX/BibLaTeX 数据库管理：原生 `.ebib` 模型/查询/存储、可选 `.bib` 导入导出、citation 对象与 UI | `eikonal.ebib`、`eikonal.ebib.bib`、`eikonal.ebib.page`、`eikonal.ebib.ui` |

> **状态：** 活跃开发中。RAG 与 ebib 的 headless 核心、wiki 的语料/链接图与导航
> 已实现；可选的 UI、TEI 与语料工作仍在进行。见
> [知识库路线图](eikonal.wiki/docs/knowledge-base-roadmap.md)。

## 依赖边界

各组件在两个方向上相互独立：

- `eikonal.rag` 只依赖 UIOP，可以索引任何 `.eikon` 目录；TEI embedder/reranker
  系统是可选的，传输层可注入。
- `eikonal.wiki` 依赖 `eikonal.markdown` 与 `eikonal.math`，不依赖 RAG。
  `eikonal.ingest` 建立在 wiki、Markdown 与 math 之上。
- `eikonal.wiki/rag` 把 wiki 页面桥接到 RAG chunk。
- `eikonal.ebib` 的核心只依赖 UIOP，不依赖 wiki 或 RAG；它的 `page`/`ui` 系统与
  `eikonal.wiki/ui` 一样需要编辑器 checkout。
- [eikonal.latex](https://github.com/physcrf/eikonal.latex) 使用
  `eikonal.ebib` 处理文献与引用。

## 快速开始

测试 runner 与编辑器集成都使用 eikonal checkout，因此公开仓库要按同级目录放置：

```sh
mkdir -p ~/quicklisp/local-projects
cd ~/quicklisp/local-projects
git clone https://github.com/physcrf/eikonal.git
git clone https://github.com/physcrf/eikonal.knowledge.git
# 可选 ebib UI 检查需要：
git clone https://github.com/physcrf/eikonal.clim.git
cd eikonal.knowledge
make test
```

根 Makefile 的目标转发到各子项目：

```sh
make test          # wiki + RAG + ebib 的 headless 套件
make test-wiki
make test-rag
make test-ebib
make test-ebib-ui  # 可选；需要编辑器 checkout 与 SDL3
make test-tei      # mock 传输的 TEI 检查
```

RAG 核心是 headless 的，不需要编辑器即可使用；ebib 核心也是 headless 的，只有
面向编辑器的系统需要 `eikonal` 与 `eikonal.clim`。

## 语料与生成数据

已提交的 wiki 语料是 `eikonal.wiki/corpus/`：由 OCR 目录生成的 `.eikon` 页面。
`eikonal.wiki/corpus/sources/` 下的 OCR 证据底稿被 gitignore，体积可能较大
（本机 OCR 树约 500 MB）。可用以下方式重新生成：

```sh
cd eikonal.wiki
EIKONAL_WIKI_CONVERT_SOURCES=1 make wiki
```

没有 sources 时，`make corpus-check` 会报告未解析的证据页链接，而不是用模糊匹配
把它们藏起来。`eikonal.wiki/tools/corpus-baseline.sexp` 记录预期基线；
当前基线记录 888 个 `.eikon` 页面、3,434 次链接出现，没有 sources 时有 396 条
证据页链接未解析。`make corpus-baseline` 在确认语料改动后重写它。
`make corpus-check` 是报告，不是门禁。

其他语料目标在 `eikonal.wiki/` 下运行：`ocr-index`、`wiki`、`quality`、`dedupe`
和 `rag-index`。当前页面/链接数量维护在
[wiki README](eikonal.wiki/README.md) 中。

## ASDF 与 eikonal 集成

系统名与包名与各独立仓库保持一致。`eikonal.wiki`、`eikonal.rag` 和
`eikonal.ebib` 各自有 README、Makefile、`.asd` 与测试；`eikonal.ingest` 只有
`.asd` 与 `ingest/` 下的源码。

Quicklisp 对 `local-projects` 的递归扫描无需设置；在其他位置使用时，把本仓库根
注册为 ASDF tree。可选的 `eikonal.wiki/ui` 与 `eikonal.ebib.page`/`.ui` 系统需要
编辑器 checkout（[physcrf/eikonal](https://github.com/physcrf/eikonal)），UI 还需要
CLIM checkout（[physcrf/eikonal.clim](https://github.com/physcrf/eikonal.clim)）。

eikonal 启动脚本会把相邻的 `eikonal.knowledge` checkout 加入包搜索路径，因此包
系统能按清单发现 `wiki`、`rag` 和 `ebib`。可以通过包管理器加载所需包，或在可信
本地工作区使用 `EIKONAL_PACKAGE_AUTO_LOAD=all`。默认自动加载模式是 `:selected`。

## 相关仓库

- [physcrf/eikonal](https://github.com/physcrf/eikonal) —— 编辑器、`.eikon` 渲染、
  CLIM UI 与 `rag-ask-page`。设计路线图见
  [`eikonal.wiki/docs/knowledge-base-roadmap.md`](eikonal.wiki/docs/knowledge-base-roadmap.md)。
- [physcrf/eikonal.clim](https://github.com/physcrf/eikonal.clim) —— CLIM/SDL3 GUI。
- [physcrf/eikonal.latex](https://github.com/physcrf/eikonal.latex) —— LaTeX
  导入/导出，使用 `eikonal.ebib`。
- [physcrf/eikonal.pdf](https://github.com/physcrf/eikonal.pdf) —— PDF 查看与原生
  PDF 导出。
- [physcrf/eikonal.harness](https://github.com/physcrf/eikonal.harness) —— 编辑器
  默认的聊天/agent 运行时。

## 许可与支持

本仓库各系统采用 BSD 2-Clause 许可；见 [`LICENSE`](LICENSE)。ASDF 定义中声明
`:license "BSD"`。

欢迎提交 issue 和 pull request，但这是个人项目：回复与合并没有保证。项目仍在
破坏性开发中，不承诺与旧版本兼容。
