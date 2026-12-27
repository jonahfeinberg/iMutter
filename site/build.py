#!/usr/bin/env python3
"""Puts the shared top and bottom around each page in site/pages and writes site/public. Run: python3 site/build.py"""
import pathlib, re
root = pathlib.Path(__file__).parent
frame = (root / "frame.html").read_text()
for page in sorted((root / "pages").glob("*.html")):
    head, body = page.read_text().split("\n---\n", 1)
    info = dict(line.split(": ", 1) for line in head.splitlines())
    out = frame.replace("{{body}}", body.strip())
    for key, value in info.items(): out = out.replace("{{" + key + "}}", value)
    out = out.replace(f'href="{page.name}"', f'href="{page.name}" aria-current="page"')
    assert "{{" not in out, (page.name, re.findall(r"{{.*?}}", out))
    (root / "public" / page.name).write_text(out)
    print(page.name)
