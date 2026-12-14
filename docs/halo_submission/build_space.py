"""Build the writeup Space folder: README.md (static Space frontmatter) + index.html rendered from the final markdown.
Usage: python build_space.py FINAL_MD OUT_DIR"""
import pathlib
import sys

import markdown

src, out = pathlib.Path(sys.argv[1]), pathlib.Path(sys.argv[2])
md = src.read_text()
assert "{{" not in md, "unfilled placeholder in the writeup"
out.mkdir(parents=True, exist_ok=True)
lines, fence = [], False
for ln in md.splitlines():  # Python-Markdown nests at 4 spaces; the writeup indents by 2
    if ln.lstrip().startswith("```"):
        fence = not fence
    n = len(ln) - len(ln.lstrip(" "))
    lines.append(" " * (2 * n) + ln[n:] if n and not fence and not ln.lstrip().startswith("```") else ln)
body = markdown.markdown("\n".join(lines), extensions=["tables", "fenced_code", "sane_lists"])
css = """
body{max-width:860px;margin:2.5rem auto;padding:0 1.25rem;font:16px/1.6 -apple-system,BlinkMacSystemFont,"Segoe UI",Roboto,sans-serif;color:#1d1d1f;background:#fff}
h1{font-size:1.9rem;line-height:1.25;margin-bottom:.4rem}h2{margin-top:2.2rem;border-bottom:1px solid #e5e5e5;padding-bottom:.3rem}
h3{margin-top:1.6rem}table{border-collapse:collapse;margin:1rem 0;font-size:.93rem;display:block;overflow-x:auto}
th,td{border:1px solid #ddd;padding:.4rem .65rem;text-align:left;vertical-align:top}th{background:#f6f6f6}
code{background:#f3f3f3;padding:.1rem .3rem;border-radius:3px;font-size:.9em}pre{background:#f6f8fa;padding:.9rem;border-radius:6px;overflow-x:auto}
pre code{background:none;padding:0}a{color:#0b62c4}
@media (prefers-color-scheme:dark){body{background:#121212;color:#e6e6e6}th{background:#1e1e1e}th,td{border-color:#333}
code,pre{background:#1e1e1e}h2{border-color:#333}a{color:#6cb2ff}}
"""
title = md.splitlines()[0].lstrip("# ").strip()
(out / "index.html").write_text(
    f'<!DOCTYPE html>\n<html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">'
    f"<title>{title}</title><style>{css}</style></head><body>\n{body}\n</body></html>\n")
(out / "README.md").write_text(
    "---\ntitle: Neon Brass Halo writeup\nemoji: 🎮\ncolorFrom: yellow\ncolorTo: gray\nsdk: static\npinned: false\n"
    "short_description: Gemma 4 E2B plays a real-time strategy game via tool calls\n---\n\n"
    "Writeup for the White Circle Halo Competition (track ft-gemma): see index.html.\n")
print("built", out)
