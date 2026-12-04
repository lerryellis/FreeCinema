#!/usr/bin/env python3
"""Builds the compact program guide that Ellis TV downloads.

Full XMLTV guides are far too big for a Roku (Pluto's is ~63 MB), so this keeps only the channels in
the Ellis TV playlist and the next few hours, and writes guide.json:

    {"v": 1, "generated": <epoch>, "ch": {"<key>": [[start, stop, "title", "desc"], ...]}}

<key> is the id the app can read from a channel's stream URL (e.g. Pluto: jmp2.uk/plu-<id>.m3u8).
Run by .github/workflows/guide.yml every few hours; usage: build_guide.py [output.json]
"""
import json
import re
import sys
import time
import urllib.request
import xml.etree.ElementTree as ET
from datetime import datetime

PLAYLIST = "https://iptv-org.github.io/iptv/index.m3u"
# (stream URL pattern -> guide channel id, XMLTV guide URL)
SOURCES = [
    (re.compile(r"jmp2\.uk/plu-([0-9a-f]{24})"), "https://i.mjh.nz/PlutoTV/all.xml"),
]
HOURS_BEFORE = 1
HOURS_AFTER = 6
DESC_MAX = 120
TITLE_MAX = 70


def fetch(url):
    req = urllib.request.Request(url, headers={"User-Agent": "EllisTV-guide/1.0"})
    with urllib.request.urlopen(req, timeout=180) as r:
        return r.read()


def xmltv_time(value):
    return int(datetime.strptime(value.strip(), "%Y%m%d%H%M%S %z").timestamp())


def main():
    out = sys.argv[1] if len(sys.argv) > 1 else "guide.json"
    now = int(time.time())
    start_limit = now - HOURS_BEFORE * 3600
    end_limit = now + HOURS_AFTER * 3600

    playlist = fetch(PLAYLIST).decode("utf-8", "replace")
    guide = {}
    for pattern, url in SOURCES:
        wanted = set(pattern.findall(playlist))
        # Stream-parse so the 60+ MB file never sits in memory as a tree.
        for _, el in ET.iterparse(urllib.request.urlopen(
                urllib.request.Request(url, headers={"User-Agent": "EllisTV-guide/1.0"}), timeout=300)):
            if el.tag != "programme":
                if el.tag == "channel":
                    el.clear()
                continue
            ch = el.get("channel")
            if ch in wanted:
                start, stop = xmltv_time(el.get("start")), xmltv_time(el.get("stop"))
                if stop > start_limit and start < end_limit:
                    title = (el.findtext("title") or "").strip()
                    sub = (el.findtext("sub-title") or "").strip()
                    if sub and sub.lower() not in title.lower():
                        title = f"{title} - {sub}"
                    if len(title) > TITLE_MAX:
                        title = title[:TITLE_MAX - 1].rstrip() + "…"
                    desc = (el.findtext("desc") or "").strip()
                    if len(desc) > DESC_MAX:
                        desc = desc[:DESC_MAX - 1].rsplit(" ", 1)[0] + "…"
                    guide.setdefault(ch, []).append([start, stop, title, desc])
            el.clear()

    for items in guide.values():
        items.sort(key=lambda p: p[0])
    with open(out, "w", encoding="utf-8") as f:
        json.dump({"v": 1, "generated": now, "ch": guide}, f, ensure_ascii=False, separators=(",", ":"))
    count = sum(len(v) for v in guide.values())
    print(f"{out}: {len(guide)} channels, {count} programmes")


if __name__ == "__main__":
    main()
