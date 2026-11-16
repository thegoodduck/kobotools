#!/usr/bin/env python3
"""Build apps/kt_youtube.koplugin/ktyt_catalog.lua: a big keyless catalogue of YouTube videos + Shorts.

Sources (no API key): youtube.com search result pages (ytInitialData) for many topics, the RSS feeds of
the channels found there, and oEmbed to drop videos whose owners disabled embedding (they can't play in
the app's embed player). Run:  python3 tools/ktyt-gen-catalog.py   (takes a few minutes)
"""
import json, re, sys, time, random, urllib.request, urllib.parse, concurrent.futures as cf
from xml.etree import ElementTree as ET

OUT = "apps/kt_youtube.koplugin/ktyt_catalog.lua"
UA = "Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/130.0 Safari/537.36"

TOPICS = [
    # (topic label, search query)
    ("Science", "science explained"), ("Science", "physics experiment"), ("Science", "veritasium"),
    ("Science", "kurzgesagt"), ("Space", "space documentary"), ("Space", "nasa rocket launch"),
    ("Space", "james webb telescope"), ("Nature", "nature documentary 4k"), ("Nature", "wildlife animals"),
    ("Nature", "ocean deep sea creatures"), ("Animals", "funny cats"), ("Animals", "funny dogs"),
    ("Animals", "cute animals compilation"), ("Tech", "tech review smartphone"), ("Tech", "mkbhd"),
    ("Tech", "linus tech tips"), ("Tech", "how computers work"), ("Engineering", "engineering explained"),
    ("Engineering", "mark rober"), ("Engineering", "how its made factory"), ("Math", "3blue1brown"),
    ("Math", "numberphile"), ("History", "history documentary"), ("History", "ancient rome"),
    ("History", "world war 2 documentary"), ("Geography", "geography now"), ("Travel", "travel vlog japan"),
    ("Travel", "walking tour 4k"), ("Travel", "best places to visit"), ("Food", "cooking recipe easy"),
    ("Food", "street food"), ("Food", "gordon ramsay"), ("Food", "baking bread"), ("DIY", "diy woodworking"),
    ("DIY", "restoration rusty"), ("DIY", "lego build"), ("Art", "drawing tutorial"), ("Art", "painting timelapse"),
    ("Music", "music video official"), ("Music", "lofi hip hop"), ("Music", "piano cover"),
    ("Music", "guitar lesson"), ("Music", "tiny desk concert"), ("Music", "live performance acoustic"),
    ("Gaming", "minecraft"), ("Gaming", "fortnite"), ("Gaming", "gta 6"), ("Gaming", "nintendo direct"),
    ("Gaming", "speedrun world record"), ("Gaming", "retro games"), ("Gaming", "roblox"),
    ("Sport", "football highlights"), ("Sport", "best goals"), ("Sport", "nba highlights"),
    ("Sport", "formula 1 highlights"), ("Sport", "tennis best points"), ("Sport", "skateboarding"),
    ("Sport", "olympics best moments"), ("Cars", "car review"), ("Cars", "top gear"),
    ("Cars", "supercar"), ("Comedy", "comedy sketch"), ("Comedy", "stand up comedy"),
    ("Comedy", "mr bean"), ("Fun", "mrbeast"), ("Fun", "dude perfect"), ("Fun", "magic tricks revealed"),
    ("Fun", "satisfying video"), ("Movies", "movie trailer official"), ("Movies", "behind the scenes movie"),
    ("Animation", "animation short film"), ("Animation", "pixar short"), ("Learning", "ted talk"),
    ("Learning", "crash course"), ("Learning", "learn english"), ("Learning", "life hacks"),
    ("Fitness", "home workout"), ("Fitness", "yoga for beginners"), ("Chess", "chess"),
    ("Planes", "airplane landing"), ("Trains", "train ride"), ("Weather", "storm chasing tornado"),
    ("Kids", "sesame street"), ("Podcasts", "podcast clip"), ("Books", "book review"),
]

def get(url, timeout=25, tries=3):
    for i in range(tries):
        try:
            req = urllib.request.Request(url, headers={"User-Agent": UA, "Accept-Language": "en-US,en;q=0.9"})
            with urllib.request.urlopen(req, timeout=timeout) as r:
                return r.status, r.read().decode("utf-8", "replace")
        except urllib.error.HTTPError as e:
            return e.code, ""
        except Exception:
            time.sleep(1 + i)
    return 0, ""

def initial_data(html):
    m = re.search(r"var ytInitialData = (\{.*?\});</script>", html)
    return json.loads(m.group(1)) if m else None

def walk(o, keys, out):
    if isinstance(o, dict):
        for k, v in o.items():
            if k in keys: out.append((k, v))
            else: walk(v, keys, out)
    elif isinstance(o, list):
        for v in o: walk(v, keys, out)
    return out

def txt(o):
    if not o: return ""
    if "simpleText" in o: return o["simpleText"]
    if "runs" in o: return "".join(r.get("text", "") for r in o["runs"])
    if "content" in o: return o["content"]
    return ""

def clock(s):
    p = [int(x) for x in re.findall(r"\d+", s or "")]
    n = 0
    for x in p: n = n * 60 + x
    return n

def count(s):
    s = (s or "").replace(",", "").strip()
    m = re.match(r"([\d.]+)\s*([KMB]?)", s, re.I)
    if not m: return 0
    v = float(m.group(1)); u = m.group(2).upper()
    return int(v * {"": 1, "K": 1e3, "M": 1e6, "B": 1e9}[u])

def ago(s):
    # "3 days ago" -> unix (approx)
    m = re.search(r"(\d+)\s*(second|minute|hour|day|week|month|year)", s or "")
    if not m: return 0
    n = int(m.group(1)); u = m.group(2)
    sec = {"second": 1, "minute": 60, "hour": 3600, "day": 86400, "week": 604800, "month": 2592000, "year": 31536000}[u]
    return int(time.time()) - n * sec

def parse(d, topic):
    vids, shorts, chans = [], [], {}
    for k, v in walk(d, ("videoRenderer", "shortsLockupViewModel", "reelItemRenderer"), []):
        if k == "videoRenderer":
            dur = clock(txt(v.get("lengthText")))
            if not dur: continue  # live / upcoming
            owner = (v.get("ownerText") or {}).get("runs", [{}])[0]
            cid = owner.get("navigationEndpoint", {}).get("browseEndpoint", {}).get("browseId", "")
            it = {"id": v["videoId"], "title": txt(v.get("title")), "channel": owner.get("text", ""), "cid": cid,
                  "dur": dur, "views": count(txt(v.get("viewCountText"))), "pub": ago(txt(v.get("publishedTimeText"))),
                  "short": dur <= 60 and "/shorts/" in json.dumps(v.get("navigationEndpoint", {})), "topic": topic}
            if cid: chans[cid] = owner.get("text", "")
            (shorts if it["short"] else vids).append(it)
        else:
            try:
                ep = v["onTap"]["innertubeCommand"]["reelWatchEndpoint"]
                vid = ep["videoId"]
            except Exception:
                vid = v.get("videoId")
                if not vid: continue
            om = v.get("overlayMetadata") or {}
            title = txt(om.get("primaryText")) or (v.get("accessibilityText") or "").split(",")[0]
            shorts.append({"id": vid, "title": title, "channel": "", "cid": "", "dur": 0,
                           "views": count(txt(om.get("secondaryText"))), "pub": 0, "short": True, "topic": topic})
    return vids, shorts, chans

def search(q, shorts=False):
    url = "https://www.youtube.com/results?hl=en&gl=US&search_query=" + urllib.parse.quote_plus(q + (" #shorts" if shorts else ""))
    if not shorts: url += "&sp=EgIQAQ%253D%253D"
    code, html = get(url)
    d = initial_data(html) if code == 200 else None
    return d

def rss(cid):
    code, xml = get("https://www.youtube.com/feeds/videos.xml?channel_id=" + cid, timeout=15)
    if code != 200: return []
    ns = {"a": "http://www.w3.org/2005/Atom", "yt": "http://www.youtube.com/xml/schemas/2015",
          "media": "http://search.yahoo.com/mrss/"}
    out = []
    try:
        root = ET.fromstring(xml)
    except Exception:
        return []
    for e in root.findall("a:entry", ns):
        vid = e.findtext("yt:videoId", "", ns)
        link = e.find("a:link", ns)
        href = link.get("href") if link is not None else ""
        st = e.find(".//media:statistics", ns)
        pub = e.findtext("a:published", "", ns)
        try:
            t = int(time.mktime(time.strptime(pub[:19], "%Y-%m-%dT%H:%M:%S")) - time.timezone)
        except Exception:
            t = 0
        out.append({"id": vid, "title": e.findtext("a:title", "", ns), "channel": e.findtext("a:author/a:name", "", ns),
                    "cid": cid, "dur": 0, "views": int(st.get("views")) if st is not None and st.get("views") else 0,
                    "pub": t, "short": "/shorts/" in href, "topic": ""})
    return out

def embeddable(vid):
    code, _ = get("https://www.youtube.com/oembed?format=json&url=" +
                  urllib.parse.quote("https://www.youtube.com/watch?v=" + vid), timeout=12, tries=2)
    return code == 200

def lua_str(s):
    s = (s or "").replace("\\", "\\\\").replace('"', '\\"').replace("\n", " ").replace("\r", " ")
    return '"' + s + '"'

def main():
    random.seed(7)
    items, chans, topic_of = {}, {}, {}
    jobs = [(t, q, sh) for t, q in TOPICS for sh in (False, True)]
    print(f"searching {len(jobs)} pages…", file=sys.stderr)
    with cf.ThreadPoolExecutor(6) as ex:
        futs = {ex.submit(search, q, sh): (t, q, sh) for t, q, sh in jobs}
        for f in cf.as_completed(futs):
            t, q, sh = futs[f]
            d = f.result()
            if not d: print("  fail", q, sh, file=sys.stderr); continue
            v, s, c = parse(d, t)
            for it in v + s:
                items.setdefault(it["id"], it)
            for cid, n in c.items():
                chans[cid] = n; topic_of.setdefault(cid, t)
    print(f"{len(items)} items, {len(chans)} channels from search", file=sys.stderr)
    # fresh uploads of every channel found (RSS is tiny and has view counts)
    with cf.ThreadPoolExecutor(8) as ex:
        for cid, lst in zip(chans, ex.map(rss, list(chans))):
            for it in lst:
                it["topic"] = topic_of.get(cid, "")
                if it["id"] in items:
                    old = items[it["id"]]
                    old["pub"] = old["pub"] or it["pub"]; old["cid"] = old["cid"] or cid
                    old["channel"] = old["channel"] or it["channel"]
                else:
                    items[it["id"]] = it
    print(f"{len(items)} items after RSS", file=sys.stderr)
    ids = list(items)
    ok = {}
    with cf.ThreadPoolExecutor(12) as ex:
        for vid, good in zip(ids, ex.map(embeddable, ids)):
            ok[vid] = good
    keep = [items[i] for i in ids if ok.get(i) and items[i]["title"]]
    print(f"{len(keep)} embeddable", file=sys.stderr)
    random.shuffle(keep)
    # channel list for fresh RSS feeds: the channels with most catalogue entries
    cnt = {}
    for it in keep:
        if it["cid"]: cnt[it["cid"]] = cnt.get(it["cid"], 0) + 1
    top = sorted(cnt, key=lambda c: -cnt[c])[:160]
    with open(OUT, "w", encoding="utf-8") as f:
        f.write("-- Generated by tools/ktyt-gen-catalog.py on %s. Keyless catalogue: embeddable videos + Shorts.\n" % time.strftime("%Y-%m-%d"))
        f.write("-- V = { id, title, channel, channel_id, duration_s, views, published_unix, is_short (1/0), topic }\n")
        f.write("local V = {\n")
        for it in keep:
            f.write("{%s,%s,%s,%s,%d,%d,%d,%d,%s},\n" % (lua_str(it["id"]), lua_str(it["title"][:160]), lua_str(it["channel"]),
                    lua_str(it["cid"]), it["dur"], it["views"], it["pub"], 1 if it["short"] else 0, lua_str(it["topic"])))
        f.write("}\nlocal CH = {\n")
        for c in top:
            f.write("{%s,%s,%s},\n" % (lua_str(c), lua_str(chans.get(c) or next((i["channel"] for i in keep if i["cid"] == c), "")), lua_str(topic_of.get(c, ""))))
        f.write("}\nreturn { videos = V, channels = CH, built = %d }\n" % int(time.time()))
    nshort = sum(1 for i in keep if i["short"])
    print(f"wrote {OUT}: {len(keep) - nshort} videos, {nshort} shorts, {len(top)} channels", file=sys.stderr)

if __name__ == "__main__":
    main()
