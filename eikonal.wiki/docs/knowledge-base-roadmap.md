# 知识库路线图（wiki + RAG）

> 状态：current；最后核对：2026-12-04。
> 来源：2026-12-02 关于 441 个 OCR 文件、18.4 万页的知识库设计。
> 同一 monorepo（`eikonal.knowledge`）下的两个系统：`eikonal.wiki/`（语料/导航）与 `eikonal.rag/`（检索/上下文）。
> 能力事实以本文和两个系统的 `make test` 为准；OCR 原始 README 仍是索引的真源。

## 0. 一句话

把 Math + Physics 两棵 OCR 树变成**可导航、可引用、可检索**的个人wiki：页面仍是
`.eikon`，不引入新格式；导航层和检索层分开，wiki 可以没有 RAG，RAG 也可以索引任意
`.eikon` 目录。

## 1. 语料事实（2026-12-02 实测）

| 项 | 数值 |
| :--- | :--- |
| Math OCR 文件 | 298 个 `.md`（README 的完整文件列表收录 266 本） |
| Physics OCR 文件 | 143 个 `.md`（README 的 FILE INDEX 收录 142 本） |
| 目录收录 | **408 本**（Math 266 + Physics 142） |
| 已转换证据页 | **408 本**（`corpus/sources/`，约 500MB） |
| 其余 `.md` | 关联组/重复版本/README 自身；由 P3 去重处理 |
| 页数 | Math 约 117k + Physics 66,710 ≈ **183,762 页** |
| 公式 | LaTeX（约 76 万行 display、270 万处 inline），不重写 |
| 标题 | OCR 把层级压平成 `##`，靠 README TOC 重建 |
| 信任 | 约一半 PDF 无文本层，分级 `verified / single-source / suspect / broken` |

`documentation/ocr-index.sexp` 是两棵 README 的解析快照（408 条书目），
`corpus/` 是生成的导航骨架（888 个 `.eikon` 页面，含 396 张书卡、152 个概念
种子），`corpus/sources/` 是 P1 证据页（408 本，生成数据，gitignore）。全量扫描
**1,296 页、0 断链**（有 `corpus/sources/` 时）。**当前 checkout 只有导航层**：
888 页、3,434 link occurrences（3,038 解析 / **396 unresolved**，全部指向
`corpus/sources/`）、2,245 anchors、1 个孤儿（顶层 index）；扫描+建图约 199ms、
RSS 101MB。这 396 条不是解析 bug，是证据层缺失的预期基线
（`tools/corpus-baseline.sexp`）。

**带证据层的复现（2026-12-04）**：本地 OCR 树用
`EIKONAL_WIKI_CONVERT_SOURCES=1 make wiki` 重建 408 本 / 504MB / 33s；再扫全量
**1,296 页、3,434 link、0 unresolved / 0 missing-anchor、13 孤儿（12 个 alias
源页 + index）、289,624 anchors**，扫描 41.8s、RSS 314MB（页面正文按 20k 截断，
所以 408 页标 truncated）。证据页是 `eikonal-wiki-links: none`，只做出链目标，
不产生出链；所以 total link 数与导航层相同。

## 2. 分层

| 层 | 仓库/系统 | 职责 | 不做什么 |
| :--- | :--- | :--- | :--- |
| 语料/导航 | `eikonal.wiki` | 页面身份、锚点、链接图、反链、断链、书目解析、P0 页面、P1 转换 | 不拥有编辑器模式 |
| 检索/上下文 | `eikonal.rag` | 分块、BM25、可选向量、RRF、引用、上下文装配 | 不拥有语料模型 |
| UI（后续） | `eikonal.wiki.ui` / `eikonal.rag.ui` | 命令、虚拟页、补全、链接 scheme、`rag-ask` | 不进核心 |

`wiki:` 链接（`wiki:Page#anchor`）和 `[[Page#anchor|label]]` 都由 wiki 解析；
渲染/点击是 UI 层的事。RAG 不依赖 wiki：它只消费“文档源”。

## 3. 阶段与状态

### P0 盘点与索引 — ✅ 2026-12-02

- 解析 Math README（作者索引、主题索引、关联文件组、完整文件列表、TOC、预览、
  语言/难度/行数/页数/大小）。
- 解析 Physics README（METADATA、TOPIC KEYWORDS MAP、FILE INDEX、preview）。
- 生成 `documentation/ocr-index.sexp`（408 本，443KB）。
- 生成导航页：`corpus/index.eikon`、`books/<lib>/<id>.eikon`（408 张书卡）、
  `books/<lib>/index.eikon`、`topics/<lib>/*.eikon`、`authors/math/*.eikon`。
- 实测：747 个导航页；`make test` 覆盖两种 README 形状与快照往返。

**验收：** `make ocr-index` 输出 Math 266 / Physics 142；`make wiki` 输出 747 页；
`scan-corpus` 能读出 1,311 页、0 断链（408 个 `sources/...` 全部可解析）。

### P1 md → `.eikon` — ✅ 2026-12-02（首版）

- 按 `<--- Page Split --->` 切页，每页一个 `#p-N` 标题锚点（level 6，可见
  “p. N”）。
- `##` 标题重建为 heading block，`wiki-slug` 生成锚点，重复加 `-2`。
- 清除 `<｜end▁of▁sentence｜>` artifact；公式保留 LaTeX 文本。
- 页头：`eikonal-title`、`eikonal-wiki-source`、`eikonal-wiki-pages`、
  `eikonal-wiki-trust`。
- 输出 `corpus/sources/<library>/<原路径>.eikon`；路径镜像源树。
- 实测：Zorich I 598 页 / 1.6MB / 0.44s；**408 本全部转换完成**（`corpus/sources`
  约 500MB），全量扫描 1,311 页、0 断链。

**验收：** 408/408 本有证据页；抽查 20 本 `#p-N` 与源页数一致；锚点可解析；
文本投影包含首末页。

### P2 质量门禁 — 🟡 结构检查已完成，覆盖率 OCR 待做

- 结构自检：页数对齐、每页字符分布、重复行、LaTeX 平衡（`\left/\right`、
  `\begin/\end`、花括号、`$` 配对）、TOC 匹配、印刷页码串。
- 覆盖率 OCR（Tesseract）只对纯图页；文本层比对只对有文本层的 PDF。
- 本地 14B 只对 warn 页分诊，不改写正文。
- 输出 `verified / single-source / suspect / broken`；RAG 对 `suspect` 降权、
  `broken` 不索引。
- **已完成（2026-12-02）**：页数/字符分布/重复行/LaTeX 平衡/括号平衡/
  TOC 页数差异；`documentation/ocr-quality.sexp`；结果 **400 single-source /
  8 suspect / 0 broken**（LaTeX/括号不平衡只记诊断，不单独降级——OCR 几乎每本
  都有断公式，布尔值会把全库打成 suspect）。
- 待做：覆盖率 OCR（Tesseract）、文本层比对、本地 14B 分诊；`verified` 需要
  第二个独立来源，当前没有。**环境限制**：OCR 目录里没有配套 PDF，覆盖率 OCR/
  文本层比对无法在当前离线语料上跑；需要先补齐 PDF 路径。

**验收：** 每本有 trust 分级；`suspect/broken` 可列；原文 PDF 页可回指。

### P3 去重 — ✅ 映射、导航、RAG 已消费

- 按 README「关联文件组」选主版本；其余 alias 不进索引。
- 同一本书的中/英文版、不同版次、习题解答分组；主版本规则写死在
  `corpus/dedup.sexp`，不靠猜。
- 导航页只列主版本；alias 在书卡上注明。

- **已完成（2026-12-02/03）**：10 个关联组 → `documentation/ocr-dedup.sexp`；
  主版本按页数/行数选最大，其余 alias。
- 导航页只生成主版本（396 张书卡，alias 不再生成书卡/主题入口）；
  `make rag-index` 读取 dedupe 映射，建索引时跳过 alias 源页。
- alias 的 `.eikon` 证据页仍留在 `corpus/sources/`（保留证据），但不进导航/索引。

**验收：** 关联组内的书只保留一个主版本；重复检索结果合并。

### P4 RAG 索引 — 🟡 全量 BM25 已建，向量/重排待做

- 核心：Latin/CJK tokenizer、heading-aware chunker、BM25（flat + inverted）、
  可选向量 + RRF、快照、context/citations；`eikonal.rag` 测试 32 项。
- 桥：`eikonal.wiki/rag` 把页面按 `#p-N` 切成 section，chunk 带 page/anchor。
- **已完成（2026-12-02）**：
  - 小索引：`make rag-index` → 11,634 chunks / 18MB（**含 `corpus/sources/`
    截断正文**；当前 checkout 只有导航层，实测 910 chunks / ~0.9MB，见 §1/§4），
    已按 dedupe 跳过 alias；
    正文按导航需要截到 20k。
  - **全量索引**：`EIKONAL_RAG_CORPUS=corpus/sources/ EIKONAL_RAG_FULL=1
    EIKONAL_RAG_INVERTED=1 make rag-index SBCL_FLAGS="--dynamic-space-size 32768"`
    → 408 本全量 chunk（去掉 alias 后约 41 万，命令会自动读 dedupe 映射）
    全文；`algebra` / `integral` / `量子力学` 都能回到 `source#p-N`。
  - 倒排索引按 token postings 存储，查询只扫 query term 的 postings。
- **可选向量/重排（2026-12-03）**：`eikonal.rag/tei` 提供 TEI/OpenAI 兼容的
  embedder/reranker 与 `rag-rerank-hits`；JSON 读取自带、transport 可注入，
  `eikonal.rag` 的 `tei-test` 目标 5 项 mock 通过。实际 bge-m3/reranker 运行需要宿主机 GPU
  栈（`~/.local-models/serve/`），本会话沙箱看不到 NVIDIA 驱动。
- **引用校验（2026-12-03）**：`validate-citation` / `validate-answer-citations`
  检查 citation 的 `.eikon` 文件与 `#anchor` 是否存在，状态
  `:ok / :missing-source / :missing-anchor`。
- 待做：真实 GPU 向量/重排验收、`suspect` 降权；倒排索引快照已支持
  `rag-save-inverted-index`（全量快照体积大，按需写）。


**验收：** 10 个真实问题能回到原书页；引用有效率 ≥ 90%；BM25 查询 p95 ≤ 50ms
（热索引，按当前语料规模）。

### P5 概念页蒸馏 — 🟡 种子页已生成，内容待起草

- 从 README 主题播种；每页四段（定义/性质/相关/出处）。
- **已完成（2026-12-02）**：152 个概念种子页，`concepts/<lib>/<topic>.eikon`；
  定义取 README 主题描述或书目 preview/TOC 摘录，性质取最多 3 条摘录，
  相关/出处链接到主题页和最多 10 本书。摘录带原书链接，不编造正文。
- 待做：本地 14B 起草定义/性质正文，人定稿；引用 `suspect` 页时提示 OCR 疑点。
- 概念页仍是 `.eikon`，链接到主题页/书页。

**验收：** 主题页有概念页入口；引用块能回指书页/PDF 页。

### P6 问答与度量 — ✅ 虚拟页/度量/命令已完成（引用点击可 later）

- **已完成（2026-12-02）**：`eikonal.rag:rag-ask` 返回
  `(:query :hits :context :citations)`；`rag-context` 带 `[n]` 标记，
  `rag-citations` 给 `source#anchor`，可直接装配给模型或 UI。
- **虚拟页（2026-12-02）**：`eikonal.wiki.rag:rag-answer-eikon-string` 把
  `rag-ask` 结果渲染成只读 v1 `.eikon` 页（query、`[n]`、`source#anchor`），
  `rag-answer-metrics` 给出 hits/citations/sources/context 大小。
- **编辑器入口（2026-12-03）**：`eikonal.wiki/ui` 的 `M-x rag-ask-page`
  读取 query，调用 `rag-ask`，用 `make-eikon-document`（`:path` NIL、只读）
  在 document frame 里打开虚拟页；`answer-nodes` 已做无窗口验证。
- **引用可点（2026-12-03）**：citation 带 `:path`，UI 生成 hyperlink node，
  URL 是 `sources/...eikon#p-N` 的绝对路径；eikon 的 anchor opener 负责打开
  源页并跳锚点。文件不存在时退回纯文本。
- **度量（2026-12-03）**：`rag-answer-metrics`（单条：hits/citations/sources/
  context）与 `rag-answer-set-metrics`（citation coverage / unique sources /
  hits / context）已实现；孤儿概念与无引用回答率仍是后续统计项。
- 远端只做最终答案；批量/敏感走本地。

**验收：** 问答页在缓冲区里可读、引用可点；无引用回答被标记。

## 4. 当前验证

```sh
# 在 monorepo 根目录执行
cd eikonal.wiki && make test           # 304 checks（含 888 页真实语料与 sources 夹具）
cd eikonal.rag  && make test           # 39 checks
cd eikonal.rag  && make tei-test       # 5 mock TEI checks
cd eikonal.wiki && make corpus-check   # 对照 tools/corpus-baseline.sexp，报告漂移
cd eikonal.wiki && make ocr-index      # 408 books
cd eikonal.wiki && make wiki           # 888 navigation pages
cd eikonal.wiki && make quality        # 400 single-source / 8 suspect
cd eikonal.wiki && make dedupe         # 10 related groups
cd eikonal.wiki && make rag-index      # 当前 checkout（导航层）：910 chunks / ~0.9MB
```

11,634 chunks 是 roadmap 早期记录的**含 `corpus/sources/` 截断正文**规模；2026-12-04
用本轮 408 本语料复现为 **10,993 chunks / 18.3MB / 46s**（4GB 堆，dedupe 已跳过
alias，页面正文 20k 截断）。当前 checkout 没有 sources，`make rag-index` 只索引
888 张导航页（910 chunks / 0.9MB，<1s）。全量 408 本不截断约 41 万 chunks、需要
外部 OCR 树与 32GB 级堆。

## 6. 阻塞（2026-12-03）

离线软件与测试已完成；剩余两项依赖本会话拿不到的外部资源：

1. **P2 覆盖率 OCR / 文本层比对**：两个 OCR 目录下没有配套 PDF
   （`find .../OCR -name '*.pdf'` 为空），无法做页级第二来源比对。
   需要先把 PDF 放到可访问路径，或提供 PDF 路径清单。
2. **P4/P5 真实模型验收**：`~/.local-models/serve/` 有 bge-m3、Qwen3-Reranker、
   27B 生成栈的启动脚本与权重，但本会话沙箱看不到 NVIDIA 驱动
   （`nvidia-smi` 失败，`/dev/nvidia*` 不存在）。TEI 客户端与 mock 测试已完成，
   真实 embedding/rerank/概念蒸馏必须在宿主机跑。

解除方式：提供 PDF 路径；或在宿主机启动 `serve/embed.sh`、`serve/rerank.sh`、
`serve/chat.sh` 后重跑对应的 make 目标。

## 5. 已知边界

- README 收录 408 本，但两棵树的 `.md` 总数是 441；差额是关联组/重复/README 自身，
  由 P3 处理，不在 P0 里硬凑数。
- Math 的少量条目元数据在行内（`` `[EN] 17,255L` ``），解析器两种形状都吃。
- 作者索引里的“第8版/Vol. N”等不是作者，生成作者页时过滤。
- 导航页里的链接是 `eikonal.hyperlink` 对象（target 为 `wiki:Page#anchor`）；
  `eikonal.wiki.ui` 注册 `wiki:` scheme handler。Markdown/旧页面里的
  `[[...]]` / `wiki:` 文本仍由扫描器读取，供证据层/迁移使用。
- 证据页公式是 LaTeX 文本；要变成 formula 对象是 P5/后续，不在 P1 里偷偷改。
- 双向链接（2026-12-04）：页面只写正向 hyperlink；backlinks 是 `eikonal.wiki`
  从页面派生的 graph（forward/reverse/reverse-anchor/unresolved），不写回目标页。
  `wiki-backlinks` 按 source 去重保持兼容，`wiki-backlink-entries` 保留每次
  occurrence，`wiki-backlinks-at` 给 anchor 级，`wiki-broken-links` 同时报缺失页
  与缺失 anchor，fuzzy 只由 `wiki-fuzzy-links` 诊断。`M-x wiki-show-backlinks`
  打开只读面板。当前 checkout 里 `corpus/sources/` 不在，396 条证据页链接是
  真实 unresolved；有 sources 时会转成反向边。
