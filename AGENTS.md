# 做题本解答与题图核查工作流（Agent 执行手册）

本仓库（`d:\Work\Problem-Solving-Book-solution`）承担两项核心任务：

1. **搬运与求解**：读取源仓库 `d:\Work\Problem-Solving-Book` 中的做题本，搬运至本仓库（**一本书一个独立文件夹**），逐题编写严谨、完整的详细解答过程，并编译生成 `main.pdf`。
2. **题图核查与修复**：检查源做题本是否存在**漏图**（题干提及插图但未插入）或**绘制错误**（几何关系、受力/坐标标注、符号或排版有误）的情况；如发现问题，读取原书 PDF 或 `ocr/` 产物进行核对与修改。

所有源码与文档统一使用 **UTF-8** 编码。

## 1. 环境与工具

- **Python 3.12+**（配合 `PyMuPDF` / `fitz` 提取原书 PDF 页面、核对题干与题图、渲染抽检 PNG）
- **xelatex**（TeX Live）：双遍编译生成最终 `main.pdf`
- **TikZ 渲染抽检**：修改或补绘 TikZ 题图后，应编译为 PDF/PNG 确认无重叠、越界、箭头错向或标签缺失
- **临时文件**：所有中间提取、渲染抽检 PNG 放在 `_work/<book>/` 下，避免污染正式做题本目录

## 2. 目录结构约定

本仓库每个做题本文件夹 `<PROJECT_NAME>/` 保持与源仓库一致的命名，标准结构如下：

```text
<PROJECT_NAME>/
├── main.tex          # 主文档（封面标明“解答版”/“详细解答”、目录、分章 \input）
├── preamble.tex      # 导言区（沿用源做题本宏包、\everymath{\displaystyle} 与 TikZ 样式，新增 solution 环境）
├── main.pdf          # 编译产出的含解答最终 PDF
├── README.md         # 本书统计、编译方式与题图核查/修复记录
├── chapters/         # 分章 .tex 文件（保留原题干 + \begin{solution}...\end{solution}）
└── figures/          # 按章存放的 TikZ 题图（必要时新增 figures/chapterN/fig_*.tex）
```

> 不将原书大体积 PDF、`ocr/` 全量缓存搬运到解答仓库，直接按需读取源仓库或 `D:\Work\临时区\` 中的原书 PDF 与 OCR 产物。

## 3. 搬运与求解规范

### 3.1 排版与环境
- 文档类：沿用 `\documentclass[11pt,a4paper,oneside,openany]{ctexbook}`。
- 数学排版：保留 `\everymath{\displaystyle}`、`lineskiplimit=5pt`、`lineskip=5pt`，防止高大行内公式与相邻文字行重叠。
- 题目环境：保留源做题本的 `problem` 标题栏（含 `\pdfbookmark[2]` 导航书签），**每道题均须另起新的一页**（在 `problem` 环境开头使用 `\clearpage`）；去掉原做题本末尾强制的 `\vfill\clearpage`，改由下一题开头分页，使长解答可以自然跨页续排。
- 解答环境：统一使用 `\begin{solution} ... \end{solution}`（建议用带左竖线与浅色标题的 `tcolorbox` 或清晰段落样式，支持 `breakable` 跨页断开），包含：
  - 物理建模 / 坐标与广义坐标选取 / 守恒量分析
  - 关键方程与完整代数/微积分推导（不跳关键步骤）
  - 最终结论（可用 `\boxed{...}` 突出显示）及必要的特例/物理讨论

### 3.2 数学与物理准确性
- 每一道题均需独立推导并做量纲分析、极限情况或对称性交叉检查。
- 涉及矢量符号统一遵循原题风格（一般为 `\vec{...}` 或 `\bm{...}`）。
- 引用原书题图或公式时编号必须准确；如题目存在原书印刷笔误或译本歧义，应在解答末尾用“**注**：”说明。

## 4. 题图核查与修复流程

对每一份搬运的做题本执行以下检查：

1. **静态引用检查**：扫描所有 `chapters/*.tex`，列出：
   - 题干提及“图 / 如图 / 见图 / Fig.”的所有题目
   - 实际 `\input{figures/...}` / `\includegraphics{...}` 的位置与文件存在性
   - 识别**题干引用图但未插图**的潜在漏图，以及**未被引用的孤立图文件**
2. **原书 PDF / OCR 对照核查**：
   - 使用 `PyMuPDF`（`fitz`）定位原书 PDF 对应页码（优先查看源做题本内附 PDF，其次 `D:\Work\临时区\`）。
   - 渲染含有题图的原页（以及可疑题目的原页）为 PNG，逐一核对 TikZ 源码与原书插图的几何构型、坐标轴方向、角度/长度标注、符号名称、虚实线和箭头方向。
3. **修复与同步策略**：
   - 发现漏图或错图时，先修正或补绘 TikZ 题图文件，并在解答仓库 `figures/` 中更新。
   - 若确认是源做题本（`d:\Work\Problem-Solving-Book\<PROJECT_NAME>`）的漏图或错图，在 `<PROJECT_NAME>/README.md` 的“题图核查记录”中明确列出**题号、图号、问题类型、修复内容与是否已同步回源仓库**。
   - 修改后的 TikZ 图必须单独渲染或随 `main.pdf` 编译抽检确认无视觉错误。

## 5. 编译与验收

每完成一本书：
1. 在 `<PROJECT_NAME>/` 下执行两遍 `xelatex -interaction=nonstopmode -halt-on-error main.tex`。
2. 确认日志中 **0 Error**，无未定义引用（`??`）、无缺失文件、无严重 `Overfull \hbox`。
3. 核对题目总数与源做题本完全一致，且每道题均有完整 `\begin{solution}...\end{solution}`。
4. 更新本仓库根目录 `README.md` 中的状态与统计表。

## 6. Git 提交与推送规范

每完成一本书（或一批题图修复）并通过编译验收后，按以下流程提交并推送到 GitHub：

1. **解答仓库（`d:\Work\Problem-Solving-Book-solution`）**：
   - 确保 `.gitignore` 已忽略 `_work/`、`_*` 与 LaTeX 编译中间文件（`*.aux`、`*.log`、`*.out`、`*.toc` 等），正式产出的 `main.pdf` **必须纳入版本控制**。
   - 检查 `git status`，确认仅包含当前书目源码、`figures/`、`main.pdf`、`README.md` 与规范文件（无临时 PNG/日志）。
   - 执行提交与推送（默认分支 `main`）：
     ```bash
     git add <PROJECT_NAME> README.md AGENTS.md .gitignore
     git commit -m "完成《书名》做题本详细解答（共 N 题）"
     git push origin main
     ```
2. **源做题本仓库（`d:\Work\Problem-Solving-Book`）**：
   - 若本次核查发现并同步修复了源做题本的漏图/错图，且已重新编译验证其 `main.pdf`，**仅暂存本次修改的 `figures/` 文件与对应 `main.pdf`**（严禁使用 `git add -A` 误提交无关未跟踪文件，如 `AGEBTS.docx`）。
   - 执行提交与推送：
     ```bash
     git add "<PROJECT_NAME>/figures/..." "<PROJECT_NAME>/main.pdf"
     git commit -m "修复《书名》题图（图 X, Y）并重新编译 main.pdf"
     git push origin main
     ```
3. **收尾核验**：确认两仓库 `git status` 干净（或仅余已知无关未跟踪文件）、远程推送成功（若解答仓库尚未创建 GitHub 远端，则先完成本地提交并提醒用户建仓/配置 `origin`）。
