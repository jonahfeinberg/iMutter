#!/usr/bin/env python3
"""Puts the shared top and bottom around each page in site/pages and writes site/public. Run: python3 site/build.py
{{keys}} and {{computer}} say the right thing on a Mac or a PC, and so does anything inside class="mac" or class="pc".
Reading pages also get a list of their sections, made from their h2 headings."""
import pathlib, re
root = pathlib.Path(__file__).parent
frame = (root / "frame.html").read_text()
both = {"keys": '<span class="mac"><kbd>fn</kbd> <kbd>space</kbd></span><span class="pc"><kbd>ctrl</kbd> <kbd>windows</kbd></span>',
        "computer": '<span class="mac">Mac</span><span class="pc">PC</span>'}

def with_contents(body):
    links = []
    def name(m):
        words = re.sub(r"<.*?>", "", m[2])
        found = re.search(r'id="([^"]+)"', m[1])
        spot = found[1] if found else re.sub(r"[^a-z0-9]+", "-", words.lower().replace("’", "")).strip("-")
        links.append(f'<li><a href="#{spot}">{words}</a></li>')
        return f'<h2 id="{spot}">{m[2]}</h2>'
    body = re.sub(r"<h2([^>]*)>(.*?)</h2>", name, body)
    return body.replace("{{contents}}", '<nav class="contents" aria-label="On this page"><ul>' + "".join(links) + "</ul></nav>")

for page in sorted((root / "pages").glob("*.html")):
    head, body = page.read_text().split("\n---\n", 1)
    info = dict(line.split(": ", 1) for line in head.splitlines())
    if info["kind"] == "read": body = with_contents(body)
    out = frame.replace("{{body}}", body.strip())
    for key, value in (info | both).items(): out = out.replace("{{" + key + "}}", value)
    out = out.replace(f'href="{page.name}"', f'href="{page.name}" aria-current="page"')
    assert "{{" not in out, (page.name, re.findall(r"{{.*?}}", out))
    (root / "public" / page.name).write_text(out)
    print(page.name)
