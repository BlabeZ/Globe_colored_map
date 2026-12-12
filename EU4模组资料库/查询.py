"""离线查询 EU4 模组笔记，或根据当前 Markdown 与来源清单重建 JSONL。"""

import argparse
import csv
import hashlib
import json
import os
import re
import tempfile
from pathlib import Path


ROOT = Path(__file__).resolve().parent
SOURCE_ID = r"[A-Z]+[0-9]+"


def read_sources():
    sources = {}
    with (ROOT / "来源清单.csv").open(encoding="utf-8-sig", newline="") as stream:
        for row in csv.DictReader(stream):
            code = row["编号"]
            if code in sources or not re.fullmatch(SOURCE_ID, code):
                raise ValueError(f"来源编号有误或重复：{code}")
            link = row["原文链接"]
            if row["来源类别"] == "本机文件核验":
                evidence = (ROOT / link).resolve()
                valid_link = evidence.is_relative_to(ROOT / "来源核验") and evidence.is_file()
            else:
                valid_link = link.startswith("https://")
            if not all(row.values()) or not valid_link:
                raise ValueError(f"来源字段不完整：{code}")
            excerpt = row["核对用短摘"].encode("utf-8")
            row["短摘SHA256"] = hashlib.sha256(excerpt).hexdigest()
            sources[code] = row
    return sources


def read_notes(sources):
    for path in sorted(ROOT.glob("[0-9][0-9]-*/*.md")):
        raw = path.read_bytes()
        note = raw.decode("utf-8-sig").replace("\r\n", "\n")
        header, sep, references = note.partition("\n## 原文定位\n")
        title, _, keywords, _, body = header.split("\n", 4)
        if not sep or not title.startswith("# ") or not keywords.startswith("关键词："):
            raise ValueError(f"笔记缺少标题、关键词或原文定位：{path.name}")
        ids = list(dict.fromkeys(re.findall(rf"\[({SOURCE_ID})\]", body)))
        urls = dict(re.findall(rf"^\[({SOURCE_ID})\]: (\S+)$", references, re.M))
        if not ids or set(ids) != set(urls):
            raise ValueError(f"正文引用与文末链接不一致：{path.name}")
        for code in ids:
            if code not in sources:
                raise ValueError(f"{path.name} 引用了未登记的来源：{code}")
            source = sources[code]
            link = source["原文链接"]
            if source["来源类别"] == "本机文件核验":
                link = Path(os.path.relpath(ROOT / link, path.parent)).as_posix()
            if link != urls[code]:
                raise ValueError(f"{path.name} 与来源清单不一致：{code}")
        yield {
            "title": title[2:],
            "category": path.parent.name,
            "path": path.relative_to(ROOT).as_posix(),
            "keywords": keywords.removeprefix("关键词：").split(),
            "body": body.strip(),
            "sources": [sources[code] for code in ids],
            "markdown_sha256": hashlib.sha256(raw).hexdigest(),
        }


def rebuild(notes):
    target = ROOT / "条目索引.jsonl"
    with tempfile.NamedTemporaryFile(dir=ROOT, delete=False) as stream:
        temporary = Path(stream.name)
    try:
        with temporary.open("w", encoding="utf-8", newline="\n") as stream:
            for note in notes:
                stream.write(json.dumps(note, ensure_ascii=False) + "\n")
        os.replace(temporary, target)
    finally:
        temporary.unlink(missing_ok=True)
    print(f"已重建 {target.name}，共 {len(notes)} 篇。")


def search(notes, terms):
    matches = []
    for note in notes:
        title = note["title"].casefold()
        keywords = " ".join(note["keywords"]).casefold()
        body = note["body"].casefold()
        if all(any(term in field for field in (title, keywords, body)) for term in terms):
            score = sum(4 * (term in title) + 2 * (term in keywords) for term in terms)
            matches.append((-score, note["path"], note))
    for _, path, note in sorted(matches):
        print(f'{note["title"]}\n  {path}')
    if not matches:
        print("没有找到。试试文件名、字段名，或把长问题拆成更短的关键词。")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("keywords", nargs="*", help="中文词、游戏字段或文件名，多词须同时命中")
    parser.add_argument("--rebuild", action="store_true", help="根据笔记与来源清单更新条目索引")
    args = parser.parse_args()
    terms = " ".join(args.keywords).casefold().split()
    if not terms and not args.rebuild:
        parser.print_help()
        return
    notes = list(read_notes(read_sources()))
    if args.rebuild:
        rebuild(notes)
    if terms:
        search(notes, terms)


if __name__ == "__main__":
    main()
