#!/usr/bin/env python3
"""Generate website/book/index.html from book/src/SUMMARY.md and book/src/*.md.

Zero external dependencies: uses only Python's standard library so CI, GitHub Pages,
and contributors can regenerate the web book anywhere.
"""

from __future__ import annotations

import html
import json
import re
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
BOOK_SRC = ROOT / "book" / "src"
OUT_HTML = ROOT / "website" / "book" / "index.html"

XCAML_KEYWORDS = {
    "use", "pub", "fn", "let", "mut", "type", "if", "else", "match",
    "while", "true", "false", "effect", "perform", "handle", "continue",
    "crate", "std", "return", "in",
}

XCAML_TYPES = {
    "Int", "Float", "String", "Bool", "Char", "Unit", "Bytes",
    "Int64", "Int32", "UInt64", "UInt32", "List", "Array",
    "Option", "Result", "JsonValue", "Some", "None", "Ok", "Err",
}


def highlight_xcaml(code: str) -> str:
    """Lightweight tokenizer-based syntax highlighter for XCaml/Rust code."""
    token_re = re.compile(
        r"(?P<comment>//[^\n]*)"
        r"|(?P<string>\"(?:\\.|[^\"\\])*\")"
        r"|(?P<number>\b0x[0-9A-Fa-f_]+(?:u64|u32|i64|i32)?\b|\b\d[\d_]*(?:\.\d[\d_]*)?(?:u64|u32|i64|i32)?\b)"
        r"|(?P<ident>\b[A-Za-z_][A-Za-z0-9_]*\b)"
    )
    out: list[str] = []
    pos = 0
    for m in token_re.finditer(code):
        if m.start() > pos:
            out.append(html.escape(code[pos : m.start()]))
        kind = m.lastgroup
        tok = m.group(0)
        esc = html.escape(tok)
        if kind == "comment":
            out.append(f'<span class="cm">{esc}</span>')
        elif kind == "string":
            out.append(f'<span class="st">{esc}</span>')
        elif kind == "number":
            out.append(f'<span class="nu">{esc}</span>')
        elif kind == "ident":
            if tok in XCAML_KEYWORDS:
                out.append(f'<span class="kw">{esc}</span>')
            elif tok in XCAML_TYPES or (tok[0].isupper() and any(c.islower() for c in tok)):
                out.append(f'<span class="ty">{esc}</span>')
            elif m.end() < len(code) and code[m.end()] == "(":
                out.append(f'<span class="fn">{esc}</span>')
            else:
                out.append(esc)
        pos = m.end()
    if pos < len(code):
        out.append(html.escape(code[pos:]))
    return "".join(out)


def highlight_bash(code: str) -> str:
    lines = []
    for line in code.splitlines():
        if line.lstrip().startswith("#"):
            lines.append(f'<span class="cm">{html.escape(line)}</span>')
        elif line.startswith("$ "):
            lines.append(f'<span class="kw">$</span> {html.escape(line[2:])}')
        else:
            lines.append(html.escape(line))
    return "\n".join(lines)


def highlight_diag(code: str) -> str:
    lines = []
    for line in code.splitlines():
        esc = html.escape(line)
        if line.startswith("error["):
            esc = re.sub(r"^(error\[[^\]]+\])", r'<span class="er">\1</span>', esc)
        elif line.startswith("warning["):
            esc = re.sub(r"^(warning\[[^\]]+\])", r'<span class="kw">\1</span>', esc)
        elif "^^^" in line:
            esc = esc.replace("^^^", '<span class="er">^^^</span>')
        elif "= help:" in line:
            esc = esc.replace("= help:", '<span class="hl">= help:</span>')
        elif "= note:" in line:
            esc = esc.replace("= note:", '<span class="nt">= note:</span>')
        lines.append(esc)
    return "\n".join(lines)


def render_inline(text: str) -> str:
    """Render inline Markdown: code, bold, italic, links."""
    # Split on inline code first so we don't touch code contents
    parts = re.split(r"(`[^`]+`)", text)
    rendered = []
    for part in parts:
        if part.startswith("`") and part.endswith("`") and len(part) >= 2:
            rendered.append(f"<code>{html.escape(part[1:-1])}</code>")
            continue
        s = html.escape(part)
        # Links: [label](href)
        def _link(m: re.Match[str]) -> str:
            label = m.group(1)
            href = m.group(2)
            if href.endswith(".md") and not href.startswith("http"):
                slug = Path(href).stem
                return f'<a href="#{slug}" data-chapter="{slug}">{label}</a>'
            target = ' target="_blank" rel="noopener"' if href.startswith("http") else ""
            return f'<a href="{href}"{target}>{label}</a>'

        s = re.sub(r"\[([^\]]+)\]\(([^)]+)\)", _link, s)
        s = re.sub(r"\*\*([^*]+)\*\*", r"<strong>\1</strong>", s)
        s = re.sub(r"(?<!\*)\*([^*]+)\*(?!\*)", r"<em>\1</em>", s)
        rendered.append(s)
    return "".join(rendered)


def slugify(text: str) -> str:
    s = re.sub(r"`[^`]*`", lambda m: m.group(0)[1:-1], text)
    s = re.sub(r"[^a-zA-Z0-9\s-]", "", s).strip().lower()
    return re.sub(r"[\s-]+", "-", s)


def render_markdown(md: str) -> tuple[str, list[dict[str, str]]]:
    """Convert chapter Markdown to clean HTML + list of h2/h3 headings."""
    lines = md.splitlines()
    out: list[str] = []
    headings: list[dict[str, str]] = []
    i = 0
    n = len(lines)

    def is_table_sep(line: str) -> bool:
        stripped = line.strip()
        return stripped.startswith("|") and bool(re.fullmatch(r"[\|\s:\-]+", stripped))

    while i < n:
        line = lines[i]
        stripped = line.strip()

        if not stripped:
            i += 1
            continue

        # Fenced code block
        if stripped.startswith("```"):
            lang = stripped[3:].strip().lower()
            code_lines = []
            i += 1
            while i < n and not lines[i].strip().startswith("```"):
                code_lines.append(lines[i])
                i += 1
            i += 1  # consume closing ```
            raw = "\n".join(code_lines)
            if lang in ("xcaml", "rust", "xc"):
                body = highlight_xcaml(raw)
                label = "xcaml"
            elif lang in ("bash", "sh", "shell"):
                body = highlight_bash(raw)
                label = "bash"
            elif lang in ("text", "txt", "") and ("error[" in raw or "warning[" in raw):
                body = highlight_diag(raw)
                label = "diagnostic"
            else:
                body = html.escape(raw)
                label = lang or "text"
            out.append(
                f'<div class="code-wrap">'
                f'<div class="code-head"><span>{html.escape(label)}</span>'
                f'<button class="code-copy" type="button" onclick="copyCode(this)">Copy</button></div>'
                f'<pre><code>{body}</code></pre></div>'
            )
            continue

        # Headings
        hm = re.match(r"^(#{1,4})\s+(.*)$", line)
        if hm:
            lvl = len(hm.group(1))
            text = hm.group(2).strip()
            hid = slugify(text)
            if lvl in (2, 3):
                headings.append({"level": str(lvl), "id": hid, "text": text})
            out.append(f'<h{lvl} id="{hid}">{render_inline(text)}</h{lvl}>')
            i += 1
            continue

        # Horizontal rule
        if re.fullmatch(r"-{3,}|\*{3,}", stripped):
            out.append("<hr />")
            i += 1
            continue

        # Blockquote
        if stripped.startswith(">"):
            bq_lines = []
            while i < n and lines[i].strip().startswith(">"):
                bq_lines.append(re.sub(r"^>\s?", "", lines[i].strip()))
                i += 1
            out.append(f'<blockquote><p>{render_inline(" ".join(bq_lines))}</p></blockquote>')
            continue

        # Markdown table
        if stripped.startswith("|") and i + 1 < n and is_table_sep(lines[i + 1]):
            headers = [c.strip() for c in stripped.strip("|").split("|")]
            i += 2
            rows = []
            while i < n and lines[i].strip().startswith("|"):
                rows.append([c.strip() for c in lines[i].strip().strip("|").split("|")])
                i += 1
            thead = "".join(f"<th>{render_inline(h)}</th>" for h in headers)
            tbody = "".join(
                "<tr>" + "".join(f"<td>{render_inline(c)}</td>" for c in r) + "</tr>"
                for r in rows
            )
            out.append(
                f'<div class="table-wrap"><table><thead><tr>{thead}</tr></thead>'
                f'<tbody>{tbody}</tbody></table></div>'
            )
            continue

        # Unordered list
        if re.match(r"^[-*]\s+", stripped):
            items = []
            while i < n and re.match(r"^[-*]\s+", lines[i].strip()):
                items.append(re.sub(r"^[-*]\s+", "", lines[i].strip()))
                i += 1
            out.append("<ul>" + "".join(f"<li>{render_inline(it)}</li>" for it in items) + "</ul>")
            continue

        # Ordered list
        if re.match(r"^\d+\.\s+", stripped):
            items = []
            while i < n and re.match(r"^\d+\.\s+", lines[i].strip()):
                items.append(re.sub(r"^\d+\.\s+", "", lines[i].strip()))
                i += 1
            out.append("<ol>" + "".join(f"<li>{render_inline(it)}</li>" for it in items) + "</ol>")
            continue

        # Paragraph
        para_lines = []
        while i < n:
            cur = lines[i].strip()
            if (
                not cur
                or cur.startswith("#")
                or cur.startswith("```")
                or cur.startswith(">")
                or cur.startswith("|")
                or re.match(r"^[-*]\s+", cur)
                or re.match(r"^\d+\.\s+", cur)
            ):
                break
            para_lines.append(cur)
            i += 1
        out.append(f'<p>{render_inline(" ".join(para_lines))}</p>')

    return "\n".join(out), headings


def parse_summary() -> list[dict[str, str]]:
    summary = (BOOK_SRC / "SUMMARY.md").read_text(encoding="utf-8")
    chapters = []
    for line in summary.splitlines():
        m = re.search(r"\[([^\]]+)\]\(\./([^)]+\.md)\)", line)
        if m:
            title, filename = m.group(1), m.group(2)
            chapters.append({
                "slug": Path(filename).stem,
                "title": title,
                "file": filename,
            })
    return chapters


def build() -> None:
    chapters_meta = parse_summary()
    chapters_data = []
    for ch in chapters_meta:
        md_path = BOOK_SRC / ch["file"]
        md = md_path.read_text(encoding="utf-8")
        rendered_html, headings = render_markdown(md)
        plain = re.sub(r"```[\s\S]*?```", " ", md)
        plain = re.sub(r"[#`*_\[\]()>|]", " ", plain)
        plain = re.sub(r"\s+", " ", plain).strip()
        chapters_data.append({
            "slug": ch["slug"],
            "title": ch["title"],
            "file": ch["file"],
            "html": rendered_html,
            "headings": headings,
            "searchText": plain.lower(),
        })

    sidebar_items = []
    for idx, ch in enumerate(chapters_data):
        active = " active" if idx == 0 else ""
        sidebar_items.append(
            f'<a class="nav-item{active}" href="#{ch["slug"]}" data-slug="{ch["slug"]}">'
            f'{html.escape(ch["title"])}</a>'
        )
    sidebar_html = "\n          ".join(sidebar_items)
    initial_html = chapters_data[0]["html"]
    data_json = json.dumps(chapters_data, ensure_ascii=False).replace("</", "<\\/")

    page = f"""<!DOCTYPE html>
<html lang="en">
<head>
  <meta charset="UTF-8" />
  <meta name="viewport" content="width=device-width, initial-scale=1.0" />
  <title>The XCaml Programming Language — Book</title>
  <meta name="description" content="The official XCaml Book: learn Hindley-Milner type inference, records, ADTs, algebraic effects, multicore concurrency, Cargo-style projects, and the batteries-included standard library." />
  <style>
    :root {{
      --bg: #0a0c10;
      --bg-sidebar: #0d1016;
      --bg-elev: #131720;
      --bg-code: #0d1016;
      --border: #1f2430;
      --border-hi: #2e3545;
      --text: #eef1f6;
      --muted: #9aa3b2;
      --dim: #667085;
      --accent: #f59e0b;
      --accent-2: #ea580c;
      --accent-soft: rgba(245, 158, 11, 0.12);
      --green: #34d399;
      --cyan: #38bdf8;
      --red: #f87171;
      --purple: #a78bfa;
      --radius: 10px;
      --font-sans: -apple-system, BlinkMacSystemFont, "Inter", "Segoe UI", Roboto, sans-serif;
      --font-mono: "JetBrains Mono", "Fira Code", ui-monospace, SFMono-Regular, Menlo, Consolas, monospace;
    }}
    body.light {{
      --bg: #fafafa;
      --bg-sidebar: #f3f4f6;
      --bg-elev: #ffffff;
      --bg-code: #11141b;
      --border: #e5e7eb;
      --border-hi: #d1d5db;
      --text: #111827;
      --muted: #4b5563;
      --dim: #6b7280;
      --accent: #d97706;
      --accent-2: #b45309;
      --accent-soft: rgba(217, 119, 6, 0.10);
    }}
    * {{ box-sizing: border-box; margin: 0; padding: 0; }}
    html {{ scroll-behavior: smooth; }}
    body {{
      background: var(--bg);
      color: var(--text);
      font-family: var(--font-sans);
      line-height: 1.72;
      -webkit-font-smoothing: antialiased;
    }}
    a {{ color: var(--accent); text-decoration: none; }}
    a:hover {{ text-decoration: underline; }}

    /* Top bar */
    .topbar {{
      position: sticky; top: 0; z-index: 50;
      height: 58px;
      background: rgba(10, 12, 16, 0.88);
      backdrop-filter: blur(12px);
      border-bottom: 1px solid var(--border);
      display: flex; align-items: center; justify-content: space-between;
      padding: 0 20px; gap: 16px;
    }}
    body.light .topbar {{ background: rgba(250, 250, 250, 0.9); }}
    .topbar-left {{ display: flex; align-items: center; gap: 14px; min-width: 0; }}
    .menu-btn {{
      display: none; background: var(--bg-elev); border: 1px solid var(--border-hi);
      color: var(--text); border-radius: 7px; padding: 5px 10px; cursor: pointer;
      font-size: 0.9rem;
    }}
    .brand {{
      display: flex; align-items: center; gap: 9px;
      color: var(--text); font-weight: 700; font-size: 1rem; letter-spacing: -0.02em;
      white-space: nowrap;
    }}
    .brand:hover {{ text-decoration: none; }}
    .logo-mark {{
      width: 28px; height: 28px; border-radius: 7px;
      background: linear-gradient(135deg, #f59e0b, #ea580c);
      display: grid; place-items: center;
      font-family: var(--font-mono); font-weight: 800; font-size: 0.82rem; color: #0a0c10;
    }}
    .book-pill {{
      font-family: var(--font-mono); font-size: 0.74rem; font-weight: 600;
      color: var(--accent); background: var(--accent-soft);
      border: 1px solid rgba(245, 158, 11, 0.3);
      padding: 2px 8px; border-radius: 999px;
    }}
    .topbar-right {{ display: flex; align-items: center; gap: 10px; }}
    .top-link {{
      color: var(--muted); font-size: 0.86rem; font-weight: 500;
      padding: 5px 10px; border-radius: 7px;
    }}
    .top-link:hover {{ color: var(--text); text-decoration: none; background: var(--bg-elev); }}
    .theme-btn {{
      background: var(--bg-elev); border: 1px solid var(--border-hi);
      color: var(--text); border-radius: 7px; padding: 5px 10px;
      font-family: var(--font-mono); font-size: 0.76rem; cursor: pointer;
    }}
    .theme-btn:hover {{ border-color: var(--accent); }}

    /* Layout */
    .shell {{
      display: grid;
      grid-template-columns: 290px minmax(0, 1fr);
      align-items: start;
    }}
    .sidebar {{
      position: sticky; top: 58px;
      max-height: calc(100% - 58px);
      overflow-y: auto;
      background: var(--bg-sidebar);
      border-right: 1px solid var(--border);
      padding: 18px 14px 28px;
      align-self: stretch;
    }}
    .search-box {{
      width: 100%;
      padding: 8px 11px;
      margin-bottom: 14px;
      border-radius: 8px;
      border: 1px solid var(--border-hi);
      background: var(--bg-elev);
      color: var(--text);
      font-size: 0.85rem;
      outline: none;
    }}
    .search-box:focus {{ border-color: var(--accent); }}
    .sidebar-label {{
      font-family: var(--font-mono); font-size: 0.72rem; font-weight: 700;
      text-transform: uppercase; letter-spacing: 0.08em;
      color: var(--dim); padding: 4px 10px 8px;
    }}
    .nav-list {{ display: flex; flex-direction: column; gap: 3px; }}
    .nav-item {{
      display: block; padding: 8px 10px; border-radius: 8px;
      color: var(--muted); font-size: 0.87rem; line-height: 1.38;
      border-left: 2px solid transparent;
      transition: background 0.12s, color 0.12s;
    }}
    .nav-item:hover {{ color: var(--text); background: rgba(255,255,255,0.04); text-decoration: none; }}
    body.light .nav-item:hover {{ background: rgba(0,0,0,0.04); }}
    .nav-item.active {{
      color: var(--accent); background: var(--accent-soft);
      border-left-color: var(--accent); font-weight: 600;
    }}
    .nav-item.hidden {{ display: none; }}

    /* Reading area */
    .content-wrap {{
      padding: 40px 36px 80px;
      display: flex; justify-content: center;
    }}
    .chapter {{
      width: 100%; max-width: 780px; min-width: 0;
    }}
    .chapter-meta {{
      display: flex; align-items: center; justify-content: space-between;
      font-family: var(--font-mono); font-size: 0.78rem; color: var(--dim);
      margin-bottom: 18px; padding-bottom: 12px; border-bottom: 1px solid var(--border);
    }}
    .chapter h1 {{
      font-size: clamp(1.85rem, 3.4vw, 2.5rem);
      line-height: 1.15; letter-spacing: -0.03em; font-weight: 800;
      margin-bottom: 18px;
    }}
    .chapter h2 {{
      font-size: 1.45rem; letter-spacing: -0.02em; font-weight: 700;
      margin-top: 38px; margin-bottom: 12px;
      padding-bottom: 6px; border-bottom: 1px solid var(--border);
    }}
    .chapter h3 {{
      font-size: 1.12rem; font-weight: 700;
      margin-top: 26px; margin-bottom: 8px; color: var(--text);
    }}
    .chapter p {{ margin-bottom: 15px; color: var(--text); font-size: 0.98rem; }}
    .chapter ul, .chapter ol {{ margin: 0 0 16px 24px; }}
    .chapter li {{ margin-bottom: 6px; font-size: 0.97rem; }}
    .chapter hr {{ border: none; border-top: 1px solid var(--border); margin: 28px 0; }}
    .chapter blockquote {{
      margin: 18px 0; padding: 12px 16px;
      border-left: 3px solid var(--accent);
      background: var(--accent-soft);
      border-radius: 0 8px 8px 0;
    }}
    .chapter blockquote p {{ margin-bottom: 0; color: var(--text); font-size: 0.94rem; }}
    .chapter code {{
      font-family: var(--font-mono); font-size: 0.85em;
      background: rgba(245, 158, 11, 0.1);
      color: var(--accent);
      padding: 2px 6px; border-radius: 5px;
    }}

    /* Code blocks */
    .code-wrap {{
      margin: 18px 0 22px;
      border-radius: var(--radius);
      border: 1px solid var(--border-hi);
      background: var(--bg-code);
      overflow: hidden;
    }}
    .code-head {{
      display: flex; align-items: center; justify-content: space-between;
      padding: 7px 14px;
      background: rgba(255, 255, 255, 0.03);
      border-bottom: 1px solid #1f2430;
      font-family: var(--font-mono); font-size: 0.74rem; color: #9aa3b2;
      text-transform: uppercase; letter-spacing: 0.05em;
    }}
    .code-copy {{
      background: #1a1f2b; border: 1px solid #2e3545; color: #dbe2ee;
      border-radius: 6px; padding: 3px 9px; cursor: pointer;
      font-family: var(--font-mono); font-size: 0.72rem;
    }}
    .code-copy:hover {{ border-color: #f59e0b; color: #f59e0b; }}
    .code-wrap pre {{
      margin: 0; padding: 15px 18px; overflow-x: auto;
      font-family: var(--font-mono); font-size: 0.83rem; line-height: 1.62;
      color: #dbe2ee;
    }}
    .code-wrap pre code {{
      background: transparent; color: inherit; padding: 0; font-size: inherit;
    }}
    .kw {{ color: #f59e0b; font-weight: 600; }}
    .ty {{ color: #38bdf8; }}
    .fn {{ color: #a78bfa; }}
    .st {{ color: #34d399; }}
    .nu {{ color: #fb923c; }}
    .cm {{ color: #64748b; font-style: italic; }}
    .er {{ color: #f87171; font-weight: 600; }}
    .nt {{ color: #38bdf8; }}
    .hl {{ color: #34d399; }}

    /* Tables */
    .table-wrap {{
      margin: 18px 0 22px; overflow-x: auto;
      border: 1px solid var(--border); border-radius: var(--radius);
      background: var(--bg-elev);
    }}
    table {{ width: 100%; border-collapse: collapse; font-size: 0.9rem; }}
    th, td {{ padding: 10px 14px; text-align: left; border-bottom: 1px solid var(--border); }}
    th {{
      font-family: var(--font-mono); font-size: 0.78rem; color: var(--muted);
      text-transform: uppercase; letter-spacing: 0.05em;
      background: rgba(255,255,255,0.02);
    }}
    tr:last-child td {{ border-bottom: none; }}

    /* Prev / Next */
    .pager {{
      margin-top: 48px; padding-top: 24px; border-top: 1px solid var(--border);
      display: grid; grid-template-columns: 1fr 1fr; gap: 14px;
    }}
    .pager-btn {{
      display: flex; flex-direction: column; gap: 3px;
      padding: 14px 16px; border-radius: var(--radius);
      background: var(--bg-elev); border: 1px solid var(--border);
      color: var(--text); transition: border-color 0.15s;
    }}
    .pager-btn:hover {{ border-color: var(--accent); text-decoration: none; }}
    .pager-btn.next {{ text-align: right; }}
    .pager-dir {{ font-family: var(--font-mono); font-size: 0.72rem; color: var(--dim); text-transform: uppercase; }}
    .pager-title {{ font-weight: 600; font-size: 0.92rem; color: var(--accent); }}

    @media (max-width: 860px) {{
      .menu-btn {{ display: inline-block; }}
      .shell {{ grid-template-columns: 1fr; }}
      .sidebar {{
        position: fixed; left: 0; top: 58px; bottom: 0; width: 280px; z-index: 45;
        transform: translateX(-100%); transition: transform 0.2s ease;
        box-shadow: 12px 0 40px rgba(0,0,0,0.45);
      }}
      .sidebar.open {{ transform: translateX(0); }}
      .content-wrap {{ padding: 26px 18px 64px; }}
      .pager {{ grid-template-columns: 1fr; }}
    }}
  </style>
</head>
<body>
  <header class="topbar">
    <div class="topbar-left">
      <button class="menu-btn" type="button" onclick="toggleSidebar()" aria-label="Toggle chapters">☰</button>
      <a class="brand" href="../index.html">
        <span class="logo-mark">XC</span>
        <span>XCaml</span>
      </a>
      <span class="book-pill">The Book · v0.1</span>
    </div>
    <div class="topbar-right">
      <a class="top-link" href="../index.html">Home</a>
      <a class="top-link" href="https://github.com/zksecurity/xcaml/tree/main/book" target="_blank" rel="noopener">Markdown Source ↗</a>
      <button class="theme-btn" type="button" id="theme-btn" onclick="toggleTheme()">Light</button>
    </div>
  </header>

  <div class="shell">
    <aside class="sidebar" id="sidebar">
      <input class="search-box" id="search" type="search" placeholder="Search chapters..." oninput="filterChapters(this.value)" />
      <div class="sidebar-label">Chapters ({len(chapters_data)})</div>
      <nav class="nav-list" id="nav-list">
          {sidebar_html}
      </nav>
    </aside>

    <main class="content-wrap">
      <article class="chapter">
        <div class="chapter-meta">
          <span id="chapter-crumb">The XCaml Programming Language</span>
          <a id="chapter-edit" href="https://github.com/zksecurity/xcaml/blob/main/book/src/title-page.md" target="_blank" rel="noopener">View on GitHub ↗</a>
        </div>
        <div id="chapter-body">
          {initial_html}
        </div>
        <nav class="pager" id="pager"></nav>
      </article>
    </main>
  </div>

  <script>
    const CHAPTERS = {data_json};
    let currentIdx = 0;

    function renderChapter(slug, pushHash = true) {{
      const idx = CHAPTERS.findIndex(c => c.slug === slug);
      currentIdx = idx >= 0 ? idx : 0;
      const ch = CHAPTERS[currentIdx];

      document.getElementById('chapter-body').innerHTML = ch.html;
      document.getElementById('chapter-crumb').textContent = ch.title;
      document.getElementById('chapter-edit').href =
        'https://github.com/zksecurity/xcaml/blob/main/book/src/' + ch.file;
      document.title = ch.title + ' — The XCaml Book';

      document.querySelectorAll('.nav-item').forEach(el => {{
        el.classList.toggle('active', el.dataset.slug === ch.slug);
      }});

      const prev = currentIdx > 0 ? CHAPTERS[currentIdx - 1] : null;
      const next = currentIdx < CHAPTERS.length - 1 ? CHAPTERS[currentIdx + 1] : null;
      let pagerHtml = '';
      if (prev) {{
        pagerHtml += `<a class="pager-btn prev" href="#${{prev.slug}}" onclick="goChapter('${{prev.slug}}');return false;">`
          + `<span class="pager-dir">← Previous</span><span class="pager-title">${{prev.title}}</span></a>`;
      }} else {{
        pagerHtml += '<div></div>';
      }}
      if (next) {{
        pagerHtml += `<a class="pager-btn next" href="#${{next.slug}}" onclick="goChapter('${{next.slug}}');return false;">`
          + `<span class="pager-dir">Next →</span><span class="pager-title">${{next.title}}</span></a>`;
      }}
      document.getElementById('pager').innerHTML = pagerHtml;

      document.querySelectorAll('#chapter-body a[data-chapter]').forEach(a => {{
        a.addEventListener('click', (e) => {{
          e.preventDefault();
          goChapter(a.dataset.chapter);
        }});
      }});

      if (pushHash && location.hash !== '#' + ch.slug) {{
        history.replaceState(null, '', '#' + ch.slug);
      }}
      window.scrollTo({{ top: 0, behavior: 'instant' }});
      document.getElementById('sidebar').classList.remove('open');
    }}

    function goChapter(slug) {{
      renderChapter(slug, true);
    }}

    document.querySelectorAll('.nav-item').forEach(el => {{
      el.addEventListener('click', (e) => {{
        e.preventDefault();
        goChapter(el.dataset.slug);
      }});
    }});

    function filterChapters(q) {{
      const needle = q.trim().toLowerCase();
      document.querySelectorAll('.nav-item').forEach((el, idx) => {{
        const ch = CHAPTERS[idx];
        const hit = !needle || ch.title.toLowerCase().includes(needle) || ch.searchText.includes(needle);
        el.classList.toggle('hidden', !hit);
      }});
    }}

    function copyCode(btn) {{
      const code = btn.closest('.code-wrap').querySelector('pre code').textContent;
      if (navigator.clipboard && navigator.clipboard.writeText) {{
        navigator.clipboard.writeText(code).catch(() => {{}});
      }}
      btn.textContent = 'Copied!';
      setTimeout(() => {{ btn.textContent = 'Copy'; }}, 1500);
    }}

    function toggleSidebar() {{
      document.getElementById('sidebar').classList.toggle('open');
    }}

    function toggleTheme() {{
      const isLight = document.body.classList.toggle('light');
      document.getElementById('theme-btn').textContent = isLight ? 'Dark' : 'Light';
    }}

    window.addEventListener('hashchange', () => {{
      const slug = location.hash.replace(/^#/, '');
      if (slug) renderChapter(slug, false);
    }});

    document.addEventListener('keydown', (e) => {{
      if (document.activeElement && document.activeElement.tagName === 'INPUT') return;
      if (e.key === 'ArrowRight' && currentIdx < CHAPTERS.length - 1) {{
        goChapter(CHAPTERS[currentIdx + 1].slug);
      }} else if (e.key === 'ArrowLeft' && currentIdx > 0) {{
        goChapter(CHAPTERS[currentIdx - 1].slug);
      }}
    }});

    const initialSlug = location.hash.replace(/^#/, '') || CHAPTERS[0].slug;
    renderChapter(initialSlug, false);
  </script>
</body>
</html>
"""
    OUT_HTML.parent.mkdir(parents=True, exist_ok=True)
    OUT_HTML.write_text(page, encoding="utf-8")
    print(f"Generated {OUT_HTML} ({len(chapters_data)} chapters, {len(page):,} bytes)")


if __name__ == "__main__":
    build()
