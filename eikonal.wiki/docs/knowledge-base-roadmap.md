# 知识库路线图（wiki + RAG）

> 状态：current。范围：monorepo `eikonal.knowledge` 中的 `eikonal.wiki`（语料/导航）、
> `eikonal.rag`（检索/上下文）与 `eikonal.ingest`（OCR 解析/转换）。能力事实以本文和
> 两个系统的 `make test` 为准；OCR 原始 README 是索引真源。同仓的 `eikonal.ebib`
> （文献库）保持独立系统与依赖方向，不在本路线图范围内。

## 0. 一句话

把 Math + Physics 两棵 OCR 树变成可导航、可引用、可检索的个人 wiki：页面仍是
`.eikon`，不引入新格式；导航与检索分层，wiki 可以没有 RAG，RAG 也能索引任意
`.eikon` 目录。

## 1. 当前语料

- OCR：Math 298 个 `.md`、Physics 143 个 `.md`；README 共收录 **408 本**
  （Math 266 + Physics 142），其余是关联组/重复/README 自身；约 183,762 页。
- 快照：`eikonal.wiki/documentation/catalog-index.sexp`（408 条书目）。
- 导航：`eikonal.wiki/corpus/` 共 **888** 个 `.eikon` 页面（408 条书目去重后
  396 张书卡）、**3,434** link occurrences。当前 checkout 没有 `corpus/sources/`，
  396 条证据链接为预期 **unresolved**；
  `eikonal.wiki/tools/corpus-baseline.sexp` 记录基线，`make corpus-check`
  报告漂移，不是门禁。
- 证据层：`corpus/sources/`（408 本，约 500MB，gitignore）由
  `EIKONAL_WIKI_CONVERT_SOURCES=1 make wiki` 生成；有证据层时全量约 1,296 页、
  0 断链；证据页只作出链目标。
- 信任分级：`verified / single-source / suspect / broken`；当前 `single-source`
  400 / `suspect` 8 / `broken` 0、`verified` 0——`verified` 需要第二个独立来源，
  当前没有。

## 2. 分层

`eikonal.wiki`（含 `eikonal.ingest`）负责页面身份、锚点、链接图、反链/断链与导航
生成，不拥有编辑器模式；`eikonal.rag` 负责分块、BM25、可选向量、RRF、引用与上下文
装配，不拥有语料模型；UI 层放命令、虚拟页、补全、scheme 与 `rag-ask`，不进核心。
`wiki:`/`[[Page#anchor|label]]` 由 wiki 解析，渲染/点击在 UI；RAG 不依赖 wiki。

## 3. 阶段与状态

- **P0 盘点与索引** ✅：解析两种 OCR README，生成 `catalog-index.sexp` 与导航页。
- **P1 md → `.eikon`** ✅：408 本证据页；按 `<--- Page Split --->` 切页并生成锚点/
  标题/元数据；公式转为 formula 对象（解析失败回退原文并记 diagnostic；OCR
  Markdown 层保留 LaTeX）。
- **P2 质量门禁** 🟡：结构检查（页数/字符分布/重复行/LaTeX 与括号平衡）已完成；
  覆盖率 OCR、文本层比对、本地 14B 分诊待做（无配套 PDF）。TOC 只在 OCR 书目解析
  时采集并渲染到导航页，没有质量校验。
- **P3 去重** ✅：10 个关联组映射在 `catalog-dedup.sexp`；导航只生成主版本；
  alias 证据页保留但不进导航/索引。
- **P4 RAG 索引** 🟡：导航层 flat 索引 910 chunks / ~0.9MB；全量 BM25/倒排约
  41 万 chunks；TEI embedder/reranker 与引用校验已接；待真实 GPU 向量/重排验收与
  `suspect` 降权。
- **P5 概念页蒸馏** 🟡：152 个概念种子页；待本地 14B 起草正文与人定稿。
- **P6 问答与度量** ✅：`rag-ask`、只读虚拟页、`M-x rag-ask-page`、citation
  hyperlink 与 `rag-answer-metrics`；远端只出最终答案，批量/敏感走本地。

## 4. 验证

```sh
cd eikonal.wiki && make test
cd eikonal.rag  && make test
cd eikonal.rag  && make tei-test
cd eikonal.wiki && make corpus-check
cd eikonal.wiki && make ocr-index
cd eikonal.wiki && make wiki
cd eikonal.wiki && make quality
cd eikonal.wiki && make dedupe
cd eikonal.wiki && make rag-index
```

全量索引 408 本（约 41 万 chunks）需要外部 OCR 树与 32GB 级堆。

## 5. 阻塞

离线软件与测试已完成，剩余项需外部资源：

1. **P2**：OCR 目录无配套 PDF，无法做文本层比对；需提供 PDF 路径。
2. **P4/P5**：模型栈需 NVIDIA 驱动，本会话沙箱没有；TEI/mock 测试已完成，真实
   embedding/rerank/概念蒸馏须在宿主机跑。

解除方式：提供 PDF；或在宿主机启动 serve 下的 `embed.sh`/`rerank.sh`/`chat.sh` 后
重跑 make 目标。

## 6. 已知边界

- README 收录 408 本，两棵树 `.md` 总数为 441；差额是关联组/重复/README 自身，由
  P3 处理。
- 导航页链接是 `eikonal.hyperlink` 对象（target 为 `wiki:Page#anchor`）；`ui` 系统
  注册 `wiki:` scheme handler。Markdown/旧页面的 `[[...]]` / `wiki:` 文本仍由扫描器
  读取。
- 证据页公式已转为 `eikonal.math` formula 对象；解析失败时保留 LaTeX 原文并记
  diagnostic（OCR Markdown 源文件始终保留 LaTeX）。
- backlinks 从正向 hyperlink 派生、不写回目标页：`wiki-backlinks` 按 source 去重，
  `wiki-backlink-entries` 保留每次 occurrence，`wiki-backlinks-at` 给 anchor 级，
  `wiki-broken-links` 报缺失页/anchor，`wiki-fuzzy-links` 只做诊断；
  `M-x wiki-show-backlinks` 打开只读面板。
