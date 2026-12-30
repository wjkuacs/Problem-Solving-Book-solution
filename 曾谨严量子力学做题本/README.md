# 曾谨言《量子力学（卷 I）》（第四版）做题本详细解答

本目录存放从源仓库 `d:\Work\Problem-Solving-Book\曾谨严量子力学做题本` 搬运并逐题编写**详细解答过程**的 LaTeX 做题本，保留原书题干与 TikZ 矢量题图，并在每题下方附完整推导、物理讨论与最终结论（`\boxed{...}`）。

## 统计信息

- **覆盖范围**：第 1–14 章全部正文例题（练习）109 题与课后习题 268 题，共 **377 题**（已完成 **377/377**）
- **编译成品**：[main.pdf](main.pdf)（共 **476 页**，双遍 `xelatex` 编译 **0 Error、0 未定义引用、0 缺失字符**）
- **TikZ 题图**：共 **26 幅**独立矢量图文件，已全部编译渲染抽检并通过
- **App 导入**：已导入 Flutter 刷题 App（`book_id`: `zeng_quantum_mechanics`，377 题 / 26 幅 SVG，0 失败）

## 题图核查与修复记录

| 题号 / 文件 | 问题类型 | 修复内容 | 是否已同步源仓库 |
| --- | --- | --- | --- |
| `figures/chapter1/fig_1_12.tex` | 标签间距过近 | 将 `V(x)=g\|x\|` 标签向右微调，避免贴近折线 | 是 |
| `figures/chapter1/fig_1_13.tex` | 标签间距过近 | 将 `V(x)=e\mathcal{E}x` 标签向右微调，避免贴近斜线 | 是 |
| `figures/chapter3/fig_3_39.tex` | 标签靠近箭头 | 将能量标号 `E` 移至虚线左侧并微调竖直箭头 | 是 |
| `figures/chapter5/fig_5_7.tex` | 坐标轴标签拥挤 | 上移并右移 $K'$ 系原点，避免 `z'` 与 `x` 标签重叠 | 是 |
| `figures/chapter6/fig_6_15.tex` | 标签贴近原点 | 将 $r_0=(A/B)^{1/4}$ 标注略微右移 | 是 |
| `figures/chapter11/fig_11_3.tex` | 标签严重重叠 | 将 `r_{a2}`、`r_{b1}` 移至两条斜线上方（`pos=0.75`）彻底避让 | 是 |
| 习题 3.3、3.5、3.17 | 跨题引用 `图 3.2` | 为使每道题（单页/App）自洽，补入 `\input{figures/chapter3/fig_3_2.tex}` | 仅解答版（源仓库已在习题 3.2 提供） |

## 常见原书印刷笔误/补充说明

在对应解答末尾均以“**注**：”说明，主要包括：
- **习题 4.15 / 4.20**：原书分别印作 $\vec{l}^2\vec{p}^2$ 与 $-\mathrm{i}\hbar\vec{l}^2\vec{p}^2$，由双重矢积恒等式与量纲分析应为 $\vec{l}\vec{p}^2$ 与 $-\mathrm{i}\hbar\vec{l}\vec{p}^2$。
- **习题 4.16**：$[\vec{p}^2, 1/r] = 2\hbar^2 r^{-2}\partial_r$ 在 $r>0$ 成立；含原点时需补入 $4\pi\hbar^2\delta(\vec{r})$。
- **习题 4.19**：第二式右端应为 $-\vec{l}^2/r + 2\hbar^2\partial_r$（原印少 $\hbar$ 的平方）。
- **习题 5.4(2)**：原书表达式多印一个负号，正确为 $+$（与第 (3) 问一致）。
- **练习 9.1.5**：原印 $[\sigma_z,\sigma_{\pm}] = \pm\sigma_{\pm}$，精确结果为 $\pm 2\sigma_{\pm}$。
- **习题 10.6**：提示末尾 $\exp(\mp\mathrm{i}\lambda)$ 应为 $\exp(\pm\mathrm{i}\lambda)$。

## 编译方式

```bash
xelatex -interaction=nonstopmode -halt-on-error main.tex
xelatex -interaction=nonstopmode -halt-on-error main.tex
```
