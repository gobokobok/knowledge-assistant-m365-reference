#!/usr/bin/env python3
"""Build the Word templates used by the agent workflows: the case card ("Submit case card") and the
code card ("Process artefacts", step 7b).

Same look as the uploaded cards (content/build.py): document title, header block
(Title, TaskId, TaskType, Stage, Owner, Completed, Sensitivity label, Status), then the
kb-demo card sections. Every field is a plain-text content control (multi-line), which
is what "Populate a Microsoft Word template" fills. Control tags = the field keys below.

Code card: header block (Title, TaskId, TaskType, Source file, Source link, Modified, Owner, Sensitivity label,
Status), a Summary and one Snippets field in a monospace font (snippets with their descriptions, verbatim code).

Output: content/templates/Case card template.docx and Code card template.docx (reproducible, fixed SOURCE_DATE_EPOCH).
Run: python3 content/build_card_template.py
"""
import os
import re
import subprocess
import sys
import zipfile
from pathlib import Path
from xml.dom import minidom

REPO = Path(__file__).resolve().parent.parent
MONO = {"snippets"}  # fields rendered in a monospace font

HEADER = [  # (label, tag)
    ("Title", "title"), ("TaskId", "taskid"), ("TaskType", "tasktype"), ("Stage", "stage"),
    ("Owner", "owner"), ("Completed", "completed"), ("Sensitivity label", "sensitivitylabel"), ("Status", "status"),
]
SECTIONS = [  # (heading, tag) = kb-demo card body keys
    ("Context", "context"), ("Data", "data"), ("Method", "method"), ("Results", "results"),
    ("Validation", "validation"), ("Implementation", "implementation"),
    ("Lessons learned", "lessons_learned"), ("Artefact index", "artefact_index"),
]
CODE_HEADER = [
    ("Title", "title"), ("TaskId", "taskid"), ("TaskType", "tasktype"), ("Source file", "sourcefile"),
    ("Source link", "sourcelink"), ("Modified", "modified"), ("Owner", "owner"),
    ("Sensitivity label", "sensitivitylabel"), ("Status", "status"),
]
CODE_SECTIONS = [("Summary", "summary"), ("Snippets", "snippets")]

TEMPLATES = [  # (file name, core title, header, sections, first content-control id)
    ("Case card template.docx", "Case card template", HEADER, SECTIONS, 1001),
    ("Code card template.docx", "Code card template", CODE_HEADER, CODE_SECTIONS, 2001),
]
ALIAS = {}


def token(tag: str) -> str:  # markdown-safe placeholder (no underscores)
    return "CC" + tag.replace("_", "X")


def markdown(header, sections) -> str:
    rows = "\n".join(f"| **{label}** | {token(tag)} |" for label, tag in header)
    body = "\n\n".join(f"## {heading}\n\n{token(tag)}" for heading, tag in sections)
    return f"| | |\n|---|---|\n{rows}\n\n{body}\n"


def content_control(tag: str, cid: int, run_xml: str) -> str:
    alias = ALIAS[tag]
    run = re.sub(r">CC\w+</w:t>", f">[{alias}]</w:t>", run_xml)
    rpr = ""
    if tag in MONO:
        rpr = '<w:rPr><w:rFonts w:ascii="Consolas" w:hAnsi="Consolas" w:cs="Consolas"/><w:sz w:val="18"/></w:rPr>'
        run = re.sub(r"^<w:r>(?:<w:rPr>.*?</w:rPr>)?", "<w:r>" + rpr, run, flags=re.S)
    return (f'<w:sdt><w:sdtPr>{rpr}<w:alias w:val="{alias}"/><w:tag w:val="{tag}"/><w:id w:val="{cid}"/>'
            f'<w:text w:multiLine="1"/></w:sdtPr><w:sdtContent>{run}</w:sdtContent></w:sdt>')


def build(name, core_title, header, sections, first_id) -> int:
    global ALIAS
    ALIAS = {"cardtitle": "Card title", **{t: l for l, t in header}, **{t: h for h, t in sections}}
    OUT = REPO / "content" / "templates" / name
    OUT.parent.mkdir(parents=True, exist_ok=True)
    tmp = OUT.with_suffix(".pandoc.docx")
    env = {**os.environ, "SOURCE_DATE_EPOCH": "1762646400"}
    subprocess.run(["pandoc", "-f", "gfm", "-t", "docx", "-M", f"title={token('cardtitle')}", "-o", str(tmp)],
                   input=markdown(header, sections).encode(), env=env, check=True)

    tag_of = {token(t): t for t in ALIAS}
    with zipfile.ZipFile(tmp) as zin:
        parts = {i.filename: zin.read(i.filename) for i in zin.infolist()}
        infos = zin.infolist()

    doc = parts["word/document.xml"].decode("utf-8")
    counter = iter(range(first_id, first_id + 999))
    pattern = re.compile(r"<w:r>(?:(?!<w:r>).)*?<w:t(?: [^>]*)?>(CC\w+)</w:t></w:r>", re.S)
    doc, n = pattern.subn(lambda m: content_control(tag_of[m.group(1)], next(counter), m.group(0)), doc)
    missing = [t for t in tag_of if t in doc]
    if n != len(ALIAS) or missing:
        print(f"expected {len(ALIAS)} controls, made {n}; tokens left: {missing}", file=sys.stderr)
        return 1
    minidom.parseString(doc)  # well-formed check
    parts["word/document.xml"] = doc.encode("utf-8")
    parts["docProps/core.xml"] = parts["docProps/core.xml"].replace(token("cardtitle").encode(), core_title.encode())

    with zipfile.ZipFile(OUT, "w", zipfile.ZIP_DEFLATED) as zout:
        for info in infos:  # keep original order and timestamps (reproducible)
            zout.writestr(info, parts[info.filename])
    tmp.unlink()
    print(f"built {OUT.relative_to(REPO)} with {n} content controls: {', '.join(ALIAS)}")
    return 0


def main() -> int:
    return max(build(*t) for t in TEMPLATES)


if __name__ == "__main__":
    sys.exit(main())
