#!/usr/bin/env python3
"""
Convert a Problem-Solving-Book LaTeX book into offline Flutter app assets:
  - assets/data/<book_id>.json
  - assets/data/books_index.json (updated in place)
  - assets/figures/<book_id>/<fig_key>.svg (compiled via xelatex + dvisvgm)

Usage:
  python app/tools/convert_book.py \
    --book-dir "朗道力学做题本" \
    --book-id "landau_mechanics" \
    --title "朗道《力学》（第五版）" \
    --author "朗道、栗弗席兹" \
    --subtitle "理论物理学教程第一卷 · 全部习题与详细解答"
"""

from __future__ import annotations

import argparse
import hashlib
import json
import pathlib
import re
import shutil
import subprocess
import sys
from typing import Any


TIKZ_STANDALONE_TEMPLATE = r"""\documentclass[tikz,border=4pt]{standalone}
\usepackage[UTF8,fontset=windows]{ctex}
\usepackage{amsmath,amssymb,mathtools,esint,bm}
\usepackage{siunitx,tikz,pgfplots,circuitikz}
\pgfplotsset{compat=1.18}
\usetikzlibrary{arrows.meta,calc,patterns,decorations.pathmorphing,decorations.markings,decorations.pathreplacing,positioning,angles,quotes,shapes.geometric,intersections,3d}
\newcommand{\avg}[1]{\left\langle #1\right\rangle}
\newcommand{\dd}{\mathrm{d}}
\tikzset{
  >=Latex,
  axis/.style={->,thin},
  vec/.style={->,thick},
  wall/.style={pattern=north east lines,pattern color=gray!60},
  spring/.style={decorate,decoration={coil,aspect=.4,segment length=2.5mm,amplitude=1.5mm}}
}
%(extra_tikz_defs)s
\begin{document}
%(body)s
\end{document}
"""


def find_matching_brace(text: str, start: int) -> int:
    """Given index of '{', return index of matching '}', or -1."""
    depth = 0
    i = start
    while i < len(text):
        ch = text[i]
        if ch == "\\":
            i += 2
            continue
        if ch == "{":
            depth += 1
        elif ch == "}":
            depth -= 1
            if depth == 0:
                return i
        i += 1
    return -1


def parse_chapter_inputs(main_tex: pathlib.Path) -> list[pathlib.Path]:
    content = main_tex.read_text(encoding="utf-8")
    # Strip comments
    lines = [re.sub(r"(?<!\\)%.*", "", ln) for ln in content.splitlines()]
    cleaned = "\n".join(lines)
    chapters: list[pathlib.Path] = []
    for m in re.finditer(r"\\(?:input|include)\{(chapters/[^}]+)\}", cleaned):
        rel = m.group(1)
        if not rel.endswith(".tex"):
            rel += ".tex"
        p = main_tex.parent / rel
        if p.exists():
            chapters.append(p)
    return chapters


def fig_key_from_path(rel_path: str) -> str:
    clean = rel_path.replace("\\", "/").removesuffix(".tex")
    if clean.startswith("figures/"):
        clean = clean[len("figures/") :]
    return re.sub(r"[^a-zA-Z0-9_-]+", "_", clean).strip("_")


def extract_figures_and_replace(
    tex: str, book_id: str, used_figs: dict[str, str]
) -> tuple[str, list[dict[str, str]]]:
    """Replace \\begin{center}...\\input{figures/...}...\\end{center} blocks with markers."""
    found: list[dict[str, str]] = []

    def replace_center(match: re.Match[str]) -> str:
        block = match.group(1)
        inputs = re.findall(r"\\input\{(figures/[^}]+)\}", block)
        if not inputs:
            return match.group(0)
        cap_match = re.search(r"\{\\small\s*([^}]+)\}", block)
        caption = cap_match.group(1).strip() if cap_match else ""
        markers = []
        for idx, inp in enumerate(inputs):
            key = fig_key_from_path(inp)
            used_figs[key] = inp if inp.endswith(".tex") else f"{inp}.tex"
            cap = caption if idx == len(inputs) - 1 else ""
            svg_asset = f"assets/figures/{book_id}/{key}.svg"
            found.append({"id": key, "asset": svg_asset, "caption": cap})
            markers.append(f"\n\n[[FIG:{key}|{cap}]]\n\n")
        return "".join(markers)

    # First handle center environments containing figure inputs
    tex = re.sub(
        r"\\begin\{center\}([\s\S]*?)\\end\{center\}",
        replace_center,
        tex,
    )

    # Also handle any standalone \input{figures/...} outside center
    def replace_bare(match: re.Match[str]) -> str:
        inp = match.group(1)
        key = fig_key_from_path(inp)
        used_figs[key] = inp if inp.endswith(".tex") else f"{inp}.tex"
        svg_asset = f"assets/figures/{book_id}/{key}.svg"
        found.append({"id": key, "asset": svg_asset, "caption": ""})
        return f"\n\n[[FIG:{key}|]]\n\n"

    tex = re.sub(r"\\input\{(figures/[^}]+)\}", replace_bare, tex)
    return tex, found


def expand_simple_macros(tex: str) -> str:
    """Expand common book-level LaTeX macros that KaTeX doesn't define natively."""
    tex = re.sub(r"\\dd(?![a-zA-Z])", r"\\mathrm{d}", tex)
    tex = re.sub(r"\\lambdabar(?![a-zA-Z])", r"\\bar{\\lambda}", tex)

    # Expand \avg{...}, \ket{...}, \bra{...}, \braket{...}{...} handling nested braces
    out: list[str] = []
    i = 0
    while i < len(tex):
        if tex.startswith("\\avg{", i):
            brace_start = i + 4
            brace_end = find_matching_brace(tex, brace_start)
            if brace_end != -1:
                inner = expand_simple_macros(tex[brace_start + 1 : brace_end])
                out.append(r"\left\langle " + inner + r"\right\rangle")
                i = brace_end + 1
                continue
        if tex.startswith("\\ket{", i):
            brace_start = i + 4
            brace_end = find_matching_brace(tex, brace_start)
            if brace_end != -1:
                inner = expand_simple_macros(tex[brace_start + 1 : brace_end])
                out.append(r"\lvert " + inner + r"\rangle ")
                i = brace_end + 1
                continue
        if tex.startswith("\\bra{", i):
            brace_start = i + 4
            brace_end = find_matching_brace(tex, brace_start)
            if brace_end != -1:
                inner = expand_simple_macros(tex[brace_start + 1 : brace_end])
                out.append(r"\langle " + inner + r"\rvert ")
                i = brace_end + 1
                continue
        if tex.startswith("\\braket{", i):
            b1_start = i + 7
            b1_end = find_matching_brace(tex, b1_start)
            if b1_end != -1:
                b2_start = b1_end + 1
                if b2_start < len(tex) and tex[b2_start] == "{":
                    b2_end = find_matching_brace(tex, b2_start)
                    if b2_end != -1:
                        inner1 = expand_simple_macros(tex[b1_start + 1 : b1_end])
                        inner2 = expand_simple_macros(tex[b2_start + 1 : b2_end])
                        out.append(r"\langle " + inner1 + r"\vert " + inner2 + r"\rangle")
                        i = b2_end + 1
                        continue
        out.append(tex[i])
        i += 1
    tex = "".join(out)

    # Basic \si{...} cleanup: \si{m/s^2} -> \mathrm{m/s^2}
    tex = re.sub(r"\\si\{([^}]*)\}", r"\\mathrm{\1}", tex)
    return tex


def make_plain_preview(tex: str, max_len: int = 72) -> str:
    s = re.sub(r"\[\[FIG:[^\]]*\]\]", "", tex)
    s = re.sub(r"\\begin\{[^}]+\}|\\end\{[^}]+\}", " ", s)
    s = re.sub(r"\\item\b", " ", s)
    s = re.sub(r"\\(textbf|textit|emph|mathrm|mathbf|vec|bm)\{([^}]*)\}", r"\2", s)
    s = re.sub(r"\\[a-zA-Z]+\s*", "", s)
    s = re.sub(r"[\${}\[\]]", "", s)
    s = re.sub(r"\s+", " ", s).strip()
    if len(s) > max_len:
        return s[:max_len].rstrip() + "…"
    return s


def expand_chapter_inputs(raw: str, book_dir: pathlib.Path, depth: int = 0) -> str:
    """Recursively expand nested \\input{chapters/...} inside a chapter file."""
    if depth > 4:
        return raw

    def repl(m: re.Match[str]) -> str:
        rel = m.group(1)
        if not rel.endswith(".tex"):
            rel += ".tex"
        sub = book_dir / rel
        if sub.exists():
            return "\n" + expand_chapter_inputs(sub.read_text(encoding="utf-8"), book_dir, depth + 1) + "\n"
        return m.group(0)

    return re.sub(r"\\(?:input|include)\{(chapters/[^}]+)\}", repl, raw)


def parse_book_tex(
    book_dir: pathlib.Path, book_id: str
) -> tuple[list[dict[str, Any]], dict[str, str]]:
    main_tex = book_dir / "main.tex"
    if not main_tex.exists():
        raise FileNotFoundError(f"Missing main.tex in {book_dir}")

    chapter_files = parse_chapter_inputs(main_tex)
    chapters: list[dict[str, Any]] = []
    used_figs: dict[str, str] = {}
    global_idx = 0

    for ch_file in chapter_files:
        raw = expand_chapter_inputs(ch_file.read_text(encoding="utf-8"), book_dir)
        # Remove full-line LaTeX comments while preserving escaped \%
        lines = []
        for ln in raw.splitlines():
            stripped = ln.lstrip()
            if stripped.startswith("%"):
                continue
            lines.append(re.sub(r"(?<!\\)%.*", "", ln))
        text = "\n".join(lines)

        # Match either \bookchapter{num}{title} or \chapter{title}
        ch_m = re.search(r"\\bookchapter\{([^}]*)\}\{([^}]*)\}", text)
        if ch_m:
            ch_num = ch_m.group(1).strip()
            ch_title = ch_m.group(2).strip()
        else:
            ch_m2 = re.search(r"\\chapter\*?\{([^}]*)\}", text)
            num_m = re.search(r"(\d+)", ch_file.stem)
            ch_num = num_m.group(1) if num_m else ch_file.stem
            ch_title = ch_m2.group(1).strip() if ch_m2 else ch_file.stem

        current_section = "习题"
        problems: list[dict[str, Any]] = []

        # Tokenize by \booksection{...}, \section{...}, and \begin{problem}{...}
        token_re = re.compile(
            r"\\(?:booksection|section)\*?\{([^}]*)\}|\\begin\{problem\}\{",
            re.MULTILINE,
        )
        pos = 0
        while True:
            m = token_re.search(text, pos)
            if not m:
                break
            if m.group(1) is not None:
                current_section = m.group(1).strip()
                pos = m.end()
                continue

            # Parse \begin{problem}{label}{title}
            label_start = m.end() - 1
            label_end = find_matching_brace(text, label_start)
            if label_end == -1:
                pos = m.end()
                continue
            prob_label = text[label_start + 1 : label_end].strip()

            title_start = text.find("{", label_end + 1)
            if title_start == -1 or text[label_end + 1 : title_start].strip() != "":
                prob_title = ""
                body_start = label_end + 1
            else:
                title_end = find_matching_brace(text, title_start)
                if title_end == -1:
                    pos = m.end()
                    continue
                prob_title = text[title_start + 1 : title_end].strip()
                # If the second arg is an internal bookmark slug (e.g. ex-1-1), don't display it as a title
                if re.fullmatch(r"[a-zA-Z0-9_:\-]+", prob_title):
                    prob_title = ""
                body_start = title_end + 1

            end_prob_tag = r"\end{problem}"
            body_end = text.find(end_prob_tag, body_start)
            if body_end == -1:
                break

            prob_body_raw = text[body_start:body_end].strip()
            after_prob = body_end + len(end_prob_tag)

            # Support both styles:
            # 1) \begin{solution}...\end{solution} nested INSIDE \begin{problem}...\end{problem}
            # 2) \begin{solution}...\end{solution} immediately AFTER \end{problem}
            sol_body_raw = ""
            nested_sol = re.search(r"\\begin\{solution\}", prob_body_raw)
            if nested_sol:
                end_sol_tag = r"\end{solution}"
                n_start = nested_sol.end()
                n_end = prob_body_raw.find(end_sol_tag, n_start)
                if n_end != -1:
                    sol_body_raw = prob_body_raw[n_start:n_end].strip()
                    prob_body_raw = (
                        prob_body_raw[: nested_sol.start()]
                        + prob_body_raw[n_end + len(end_sol_tag) :]
                    ).strip()
                    pos = after_prob
                else:
                    pos = after_prob
            else:
                sol_open = re.match(r"\s*\\begin\{solution\}", text[after_prob:])
                if sol_open:
                    sol_start = after_prob + sol_open.end()
                    end_sol_tag = r"\end{solution}"
                    sol_end = text.find(end_sol_tag, sol_start)
                    if sol_end != -1:
                        sol_body_raw = text[sol_start:sol_end].strip()
                        pos = sol_end + len(end_sol_tag)
                    else:
                        pos = after_prob
                else:
                    pos = after_prob

            prob_body_with_figs, prob_figs = extract_figures_and_replace(
                prob_body_raw, book_id, used_figs
            )
            sol_body_with_figs, sol_figs = extract_figures_and_replace(
                sol_body_raw, book_id, used_figs
            )

            prob_tex = expand_simple_macros(prob_body_with_figs)
            sol_tex = expand_simple_macros(sol_body_with_figs)

            global_idx += 1
            prob_id = f"{book_id}:p{global_idx:04d}"
            problems.append(
                {
                    "id": prob_id,
                    "index": global_idx,
                    "chapterNumber": ch_num,
                    "section": current_section,
                    "label": prob_label,
                    "title": prob_title,
                    "preview": make_plain_preview(prob_tex),
                    "statementTex": prob_tex,
                    "solutionTex": sol_tex,
                    "hasSolution": bool(sol_tex.strip()),
                    "figures": prob_figs,
                    "solutionFigures": sol_figs,
                }
            )

        chapters.append(
            {
                "number": ch_num,
                "title": ch_title,
                "problemCount": len(problems),
                "problems": problems,
            }
        )

    return chapters, used_figs


def compile_tikz_to_svg(
    tex_path: pathlib.Path,
    svg_out: pathlib.Path,
    work_dir: pathlib.Path,
    extra_tikz_defs: str = "",
) -> None:
    body = tex_path.read_text(encoding="utf-8")
    doc = TIKZ_STANDALONE_TEMPLATE % {
        "extra_tikz_defs": extra_tikz_defs,
        "body": body,
    }
    work_dir.mkdir(parents=True, exist_ok=True)
    svg_out.parent.mkdir(parents=True, exist_ok=True)

    stem = svg_out.stem
    build_tex = work_dir / f"{stem}.tex"
    build_pdf = work_dir / f"{stem}.pdf"
    hash_file = work_dir / f"{stem}.sha256"
    digest = hashlib.sha256(doc.encode("utf-8")).hexdigest()

    if svg_out.exists() and hash_file.exists() and hash_file.read_text().strip() == digest:
        return

    build_tex.write_text(doc, encoding="utf-8")

    xe = subprocess.run(
        ["xelatex", "-interaction=nonstopmode", "-halt-on-error", f"{stem}.tex"],
        cwd=work_dir,
        capture_output=True,
        text=True,
        encoding="utf-8",
        errors="replace",
    )
    if xe.returncode != 0 or not build_pdf.exists():
        raise RuntimeError(f"xelatex failed for {tex_path}:\n{xe.stdout[-1200:]}")

    # Convert PDF -> SVG with vector glyphs (--no-fonts) for crisp offline Android WebView rendering
    dvi = subprocess.run(
        ["dvisvgm", "--pdf", "--no-fonts", "--exact", "-o", str(svg_out), str(build_pdf)],
        cwd=work_dir,
        capture_output=True,
        text=True,
        encoding="utf-8",
        errors="replace",
    )
    if dvi.returncode != 0 or not svg_out.exists():
        # Fallback to pdftocairo
        cairo = subprocess.run(
            ["pdftocairo", "-svg", str(build_pdf), str(svg_out)],
            cwd=work_dir,
            capture_output=True,
            text=True,
            encoding="utf-8",
            errors="replace",
        )
        if cairo.returncode != 0 or not svg_out.exists():
            raise RuntimeError(
                f"Both dvisvgm and pdftocairo failed for {tex_path}:\n{dvi.stderr}\n{cairo.stderr}"
            )

    hash_file.write_text(digest, encoding="utf-8")


def update_books_index(index_path: pathlib.Path, entry: dict[str, Any]) -> None:
    if index_path.exists():
        data = json.loads(index_path.read_text(encoding="utf-8"))
        books = data.get("books", [])
    else:
        books = []

    books = [b for b in books if b.get("id") != entry["id"]]
    books.append(entry)
    index_path.parent.mkdir(parents=True, exist_ok=True)
    index_path.write_text(
        json.dumps({"books": books}, ensure_ascii=False, indent=2),
        encoding="utf-8",
    )


def main() -> int:
    parser = argparse.ArgumentParser(description="Convert LaTeX problem book to Flutter assets")
    parser.add_argument("--book-dir", required=True, help="Path to the LaTeX book directory")
    parser.add_argument("--book-id", required=True, help="ASCII slug id, e.g. landau_mechanics")
    parser.add_argument("--title", required=True, help="Display title")
    parser.add_argument("--author", default="", help="Author name")
    parser.add_argument("--subtitle", default="", help="Subtitle")
    parser.add_argument(
        "--out-dir",
        default=str(pathlib.Path(__file__).resolve().parent.parent / "assets"),
        help="Output Flutter assets directory",
    )
    parser.add_argument(
        "--work-dir",
        default=str(
            pathlib.Path(__file__).resolve().parent.parent.parent / "_work" / "svg_build"
        ),
        help="Scratch build directory for xelatex/dvisvgm",
    )
    parser.add_argument("--skip-svg", action="store_true", help="Skip TikZ->SVG compilation")
    args = parser.parse_args()

    book_dir = pathlib.Path(args.book_dir).resolve()
    out_dir = pathlib.Path(args.out_dir).resolve()
    work_dir = pathlib.Path(args.work_dir).resolve() / args.book_id

    chapters, used_figs = parse_book_tex(book_dir, args.book_id)
    total_problems = sum(ch["problemCount"] for ch in chapters)
    solved_count = sum(
        1 for ch in chapters for p in ch["problems"] if p.get("hasSolution")
    )

    svg_ok = 0
    svg_errors: list[tuple[str, str]] = []
    if not args.skip_svg:
        fig_out_dir = out_dir / "figures" / args.book_id
        for key, rel_tex in sorted(used_figs.items()):
            tex_path = book_dir / rel_tex
            if not tex_path.exists():
                svg_errors.append((key, f"Missing file: {tex_path}"))
                continue
            svg_out = fig_out_dir / f"{key}.svg"
            try:
                compile_tikz_to_svg(tex_path, svg_out, work_dir)
                svg_ok += 1
            except Exception as exc:
                svg_errors.append((key, str(exc)))

    book_payload = {
        "id": args.book_id,
        "title": args.title,
        "author": args.author,
        "subtitle": args.subtitle,
        "chapterCount": len(chapters),
        "problemCount": total_problems,
        "solvedCount": solved_count,
        "figureCount": len(used_figs),
        "chapters": chapters,
    }

    data_out = out_dir / "data" / f"{args.book_id}.json"
    data_out.parent.mkdir(parents=True, exist_ok=True)
    data_out.write_text(
        json.dumps(book_payload, ensure_ascii=False, indent=2),
        encoding="utf-8",
    )

    index_entry = {
        "id": args.book_id,
        "title": args.title,
        "author": args.author,
        "subtitle": args.subtitle,
        "asset": f"assets/data/{args.book_id}.json",
        "chapterCount": len(chapters),
        "problemCount": total_problems,
        "solvedCount": solved_count,
        "figureCount": len(used_figs),
    }
    update_books_index(out_dir / "data" / "books_index.json", index_entry)

    print(
        f"Converted '{args.title}' ({args.book_id}): "
        f"{len(chapters)} chapters, {total_problems} problems ({solved_count} solved), "
        f"{len(used_figs)} unique figures"
    )
    if not args.skip_svg:
        print(f"SVG export: {svg_ok}/{len(used_figs)} succeeded, {len(svg_errors)} failed")
        for key, err in svg_errors:
            print(f"  [ERROR] {key}: {err}", file=sys.stderr)
            return 1

    print(f"Wrote: {data_out}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
