#!/usr/bin/env python3
"""Cartoon Hub content generator (schedule driven).

  python generator/generate.py --plan                 # which schedule entries are due? (writes due=true/false to $GITHUB_OUTPUT)
  python generator/generate.py --due [--dry-run]      # generate everything that is due now
  python generator/generate.py --slot joke [--dry-run]  # manual: one item of a type (joke|english|animation|random)

Env (real mode): CF_ACCOUNT_ID, CF_API_TOKEN  (Cloudflare Workers AI)

The schedule lives in config/schedule.json (edited from the phone app). An entry is "due" when
its time is within LOOKAHEAD_MIN minutes ahead (or up to LATE_MIN minutes behind) and nothing was
generated for it today. The phone app schedules its own alarms from the same file and shows the
notification by reading content/manifest.json.
"""
import argparse
import base64
import datetime as dt
import json
import os
import time
import random
import re
import subprocess
import sys
import urllib.error
import urllib.request

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
CONFIG = os.path.join(ROOT, "config")
CONTENT = os.path.join(ROOT, "content")
MANIFEST = os.path.join(CONTENT, "manifest.json")
MMT = dt.timezone(dt.timedelta(hours=6, minutes=30))
MAX_ITEMS = 80
TYPES = ["joke", "english", "animation"]
LOOKAHEAD_MIN = 25      # entry အချိန်မတိုင်ခင် ဒီမိနစ်အတွင်းရောက်မှ ထုတ် (cron ၁၅ မိနစ် + ထုတ်ချိန် ~၅ မိနစ် + အပိုကို ဖုံးဖို့)
LATE_MIN = 360         # still generate if the run was late (feed still gets it)

IMAGE_MODEL = os.environ.get("CF_IMAGE_MODEL", "@cf/black-forest-labs/flux-1-schnell")
# Burmese ကောင်းတဲ့ model ကို အရင်စမ်း၊ မရရင် နောက်တစ်ခု၊ နောက်ဆုံး pool idea
TEXT_MODELS = [m for m in os.environ.get(
    "CF_TEXT_MODELS", "@cf/meta/llama-3.3-70b-instruct-fp8-fast").split(",") if m]


def load_json(name, default=None):
    path = os.path.join(CONFIG, name)
    if not os.path.exists(path):
        return default
    with open(path, encoding="utf-8") as f:
        return json.load(f)


def load_manifest():
    if os.path.exists(MANIFEST):
        with open(MANIFEST, encoding="utf-8") as f:
            return json.load(f)
    return {"version": 1, "items": []}


def save_manifest(m):
    m["updated"] = dt.datetime.now(MMT).isoformat(timespec="seconds")
    with open(MANIFEST, "w", encoding="utf-8") as f:
        json.dump(m, f, ensure_ascii=False, indent=2)


# ---------------------------------------------------------------- schedule

def due_entries(now=None):
    now = now or dt.datetime.now(MMT)
    sched = load_json("schedule.json", {"entries": []})
    manifest = load_manifest()
    today = now.strftime("%Y-%m-%d")
    done = {(i.get("schedule_id"), i.get("scheduled_date")) for i in manifest["items"]}
    out = []
    for e in sched.get("entries", []):
        if not e.get("enabled", True):
            continue
        if now.isoweekday() not in e.get("days", [1, 2, 3, 4, 5, 6, 7]):
            continue
        try:
            h, m = map(int, e["time"].split(":"))
        except Exception:  # noqa: BLE001
            print(f"[warn] bad time in entry {e.get('id')}: {e.get('time')}", file=sys.stderr)
            continue
        t = now.replace(hour=h, minute=m, second=0, microsecond=0)
        minutes_to = (t - now).total_seconds() / 60
        if -LATE_MIN <= minutes_to <= LOOKAHEAD_MIN and (e["id"], today) not in done:
            out.append(e)
    return out


# ---------------------------------------------------------------- Cloudflare

def cf_post(model, payload):
    acct = os.environ["CF_ACCOUNT_ID"]
    token = os.environ["CF_API_TOKEN"]
    url = f"https://api.cloudflare.com/client/v4/accounts/{acct}/ai/run/{model}"
    req = urllib.request.Request(
        url, data=json.dumps(payload).encode(),
        headers={"Authorization": f"Bearer {token}", "Content-Type": "application/json"},
    )
    try:
        with urllib.request.urlopen(req, timeout=120) as r:
            return json.loads(r.read())
    except urllib.error.HTTPError as e:
        raise RuntimeError(f"Cloudflare {model} -> HTTP {e.code}: {e.read()[:300]!r}")


def _save_img(b64, out_path):
    with open(out_path, "wb") as f:
        f.write(base64.b64decode(b64))
    from PIL import Image
    Image.open(out_path).convert("RGB").resize((768, 768)).save(out_path, quality=90)


def cf_image_multiref(model, prompt, ref_path, out_path, w, h):
    """flux-2 (multipart + reference image)။ ဇာတ်ကောင် ပုံစံ/အရွယ်အစား တည်ငြိမ်စေ။"""
    acct = os.environ["CF_ACCOUNT_ID"]
    token = os.environ["CF_API_TOKEN"]
    boundary = "----ch" + os.urandom(8).hex()
    parts = []

    def field(name, value):
        parts.append(f'--{boundary}\r\nContent-Disposition: form-data; name="{name}"\r\n\r\n{value}\r\n'.encode())

    if ref_path and os.path.exists(ref_path):
        prompt = ("Keep the two characters from the reference image exactly: same faces, outfits, colors, proportions and relative size. " + prompt)
    field("prompt", prompt)
    field("width", w)
    field("height", h)
    if ref_path and os.path.exists(ref_path):
        with open(ref_path, "rb") as f:
            img = f.read()
        parts.append((f'--{boundary}\r\nContent-Disposition: form-data; name="input_image_0"; filename="ref.jpg"\r\n'
                      f'Content-Type: image/jpeg\r\n\r\n').encode() + img + b"\r\n")
    parts.append(f"--{boundary}--\r\n".encode())
    req = urllib.request.Request(
        f"https://api.cloudflare.com/client/v4/accounts/{acct}/ai/run/{model}", data=b"".join(parts),
        headers={"Authorization": f"Bearer {token}", "Content-Type": f"multipart/form-data; boundary={boundary}"})
    try:
        with urllib.request.urlopen(req, timeout=180) as r:
            data = json.loads(r.read())
    except urllib.error.HTTPError as e:
        raise RuntimeError(f"Cloudflare {model} -> HTTP {e.code}: {e.read()[:300]!r}")
    b64 = (data.get("result") or {}).get("image")
    if not b64:
        raise RuntimeError(f"No image in response: {str(data)[:300]}")
    _save_img(b64, out_path)


def cf_image(prompt, out_path, chars=None):
    cfg = (chars or {}).get("image") or {}
    model = os.environ.get("CF_IMAGE_MODEL") or cfg.get("model") or IMAGE_MODEL
    if "flux-2" in model:
        try:
            ref = os.path.join(ROOT, cfg.get("reference", "")) if cfg.get("reference") else None
            cf_image_multiref(model, prompt, ref, out_path, cfg.get("width", 768), cfg.get("height", 768))
            print(f"[info] image from {model}")
            return
        except Exception as e:  # noqa: BLE001
            print(f"[warn] {model} failed: {e}; falling back")
            model = cfg.get("fallback") or IMAGE_MODEL
    data = cf_post(model, {"prompt": prompt, "steps": 6})
    b64 = (data.get("result") or {}).get("image")
    if not b64:
        raise RuntimeError(f"No image in response: {str(data)[:300]}")
    _save_img(b64, out_path)
    print(f"[info] image from {model}")


def cf_text(system, user, model):
    data = cf_post(model, {
        "messages": [{"role": "system", "content": system}, {"role": "user", "content": user}],
        "max_tokens": 700,
    })
    res = data.get("result") or {}
    resp = res.get("response")
    if isinstance(resp, (dict, list)):  # model က JSON object ကို တန်းပြန်လာတတ်တယ်
        return json.dumps(resp, ensure_ascii=False)
    if resp:
        return resp
    try:  # OpenAI-style reply
        return res["choices"][0]["message"]["content"] or ""
    except Exception:  # noqa: BLE001
        return ""


# ---- Gemini (Personal-News-App ထဲကလိုပဲ) - မြန်မာစာ ပိုကောင်း
GEMINI_KEY = os.environ.get("GEMINI_API_KEY", "").strip()
# STRICT: GEMINI_KEY ရှိရင် ဒီ "အရည်အသွေးကောင်း" model တွေနဲ့ပဲ ထုတ်၊ မရရင် ဘာမှမထုတ်ဘဲ နောက်တစ်ကြိမ် (cron) ကို စောင့်
# (အားနည်းတဲ့ model နဲ့ ဟာသညံ့ထုတ်ပြီး ပုံ quota မဖြုန်းအောင်)။ STRICT=0 ဆိုရင် အရင်လို fallback တွေအကုန်သုံး။
STRICT = os.environ.get("GEMINI_STRICT", "1") != "0"
GEMINI_MODELS = [m.strip() for m in (os.environ.get("GEMINI_MODELS") or
    "gemini-3.8-flash,gemini-3.5-flash,gemini-4-hydrogen" + ("" if STRICT else ",gemini-3.1-flash-lite,gemini-2.5-flash-lite")).split(",") if m.strip()]

_ZERO_RE = re.compile("(?<=[\u1000-\u1021\u102b-\u103e])\u1040|\u1040(?=[\u1000-\u1021\u102b-\u103e])")
_MARKS_RE = re.compile("[\u102b-\u102f\u1030\u1031\u103b-\u103e]{2,}")
_MARK_RANK = {"\u103b": 1, "\u103c": 2, "\u103d": 3, "\u103e": 4, "\u1031": 5, "\u102c": 6, "\u102b": 6,
              "\u102d": 7, "\u102e": 7, "\u102f": 8, "\u1030": 8}


def normalize_my(text):
    """AI မြန်မာစာမှာ အဖြစ်များတဲ့ အမှား (၀ နဲ့ ဝ ရောတာ၊ mark အစဉ်မှား၊ zero-width) ပြင်။"""
    if not isinstance(text, str):
        return text
    text = text.replace("\u200b", "").replace("\ufeff", "").replace("\u200c", "")
    text = _ZERO_RE.sub("\u101d", text)
    return _MARKS_RE.sub(lambda m: "".join(sorted(m.group(0), key=_MARK_RANK.__getitem__)), text).strip()


def gemini_text(system, user, model):
    url = f"https://generativelanguage.googleapis.com/v1beta/models/{model}:generateContent"
    body = {"systemInstruction": {"parts": [{"text": system}]},
            "contents": [{"role": "user", "parts": [{"text": user}]}],
            "generationConfig": {"responseMimeType": "application/json", "temperature": 1.2}}
    req = urllib.request.Request(url, data=json.dumps(body).encode(), headers={
        "Content-Type": "application/json", "x-goog-api-key": GEMINI_KEY})
    try:
        with urllib.request.urlopen(req, timeout=90) as r:
            data = json.loads(r.read())
    except urllib.error.HTTPError as e:
        raise RuntimeError(f"Gemini {model} HTTP {e.code}: {e.read().decode('utf-8', 'replace')[:300]}")
    return "".join(p.get("text", "") for p in data["candidates"][0]["content"]["parts"])


def burmese_ok(*texts):
    """Zawgyi (သို့) ပျက်နေတဲ့ မြန်မာစာကို ငြင်းပယ်။ Unicode မြန်မာစာက U+1000-1059 ပဲသုံး၊ Zawgyi က U+105A-1097 ကိုပါ သုံးတယ်။"""
    for t in texts:
        if not t:
            continue
        for ch in str(t):
            if 0x105A <= ord(ch) <= 0x109F and ord(ch) not in (0x109F,):
                return False
        if re.search(r"(^|\s)[\u1031\u103B\u103C]", str(t)):  # ေ/ျ/ြ နဲ့ စတာ = Zawgyi ပုံစံ
            return False
    return True


def extract_json(text):
    m = re.search(r"\{.*\}", text, re.S)
    if not m:
        raise ValueError("no JSON object in model reply")
    return json.loads(m.group(0))


# ---------------------------------------------------------------- ideas

def pick_pool_idea(kind, manifest):
    pool = load_json("ideas.json")[kind]
    used = {it.get("idea_id") for it in manifest["items"]}
    fresh = [i for i in pool if i["id"] not in used]
    return random.choice(fresh or pool)


# ---------------------------------------------------------------- user data (Admin panel ကနေ ထည့်တာ)

USED_DRAFTS = os.path.join(CONTENT, "used_drafts.json")
SOURCES = ["keys", "examples", "drafts", "free"]


def load_items(name):
    data = load_json(f"data/{name}.json", {}) or {}
    return [i for i in data.get("items", []) if isinstance(i, dict) and i.get("text") and i.get("enabled", True)]


def type_ok(item, kind):
    return item.get("type", "all") in ("all", kind)


def gen_settings():
    cfg = load_json("generation.json", {}) or {}
    srcs = [x for x in cfg.get("sources", SOURCES) if x in SOURCES] or ["free"]
    return {"sources": srcs, "rule_groups": cfg.get("rule_groups", ["default"]) or ["default"],
            "examples_n": int(cfg.get("examples_n", 4) or 4),
            "max_chars": max(20, min(300, int(cfg.get("max_chars", 90) or 90)))}


def used_draft_ids():
    try:
        with open(USED_DRAFTS, encoding="utf-8") as f:
            return set(json.load(f).get("used", []))
    except Exception:  # noqa: BLE001
        return set()


def mark_draft_used(draft_id):
    ids = sorted(used_draft_ids() | {draft_id})
    os.makedirs(CONTENT, exist_ok=True)
    with open(USED_DRAFTS, "w", encoding="utf-8") as f:
        json.dump({"used": ids}, f, ensure_ascii=False, indent=1)


def pick_source(kind, st):
    """ရွေးထားတဲ့ source တွေထဲက data ရှိတာကို ကျပန်းရွေး၊ ဘာမှမရှိရင် free။"""
    ok = []
    used = used_draft_ids()
    for s_ in st["sources"]:
        if s_ == "keys" and any(type_ok(i, kind) for i in load_items("keys")):
            ok.append(s_)
        elif s_ == "examples" and any(type_ok(i, kind) for i in load_items("examples")):
            ok.append(s_)
        elif s_ == "drafts" and any(type_ok(i, kind) and i.get("id") not in used for i in load_items("drafts")):
            ok.append(s_)
        elif s_ == "free":
            ok.append(s_)
    return random.choice(ok) if ok else "free"


def build_extras(kind, st):
    """source ရွေး၊ rules + (topic|examples|draft) ကို ထုတ်ပေး။"""
    source = pick_source(kind, st)
    extras = {"source": source, "max_chars": st.get("max_chars", 90), "rules": [], "topic": None, "examples": [], "draft": None}
    extras["rules"] = [r["text"] for r in load_items("rules")
                       if type_ok(r, kind) and r.get("group", "default") in st["rule_groups"]]
    if source == "keys":
        extras["topic"] = random.choice([i for i in load_items("keys") if type_ok(i, kind)])["text"]
    elif source == "examples":
        pool = [i["text"] for i in load_items("examples") if type_ok(i, kind)]
        extras["examples"] = random.sample(pool, min(st["examples_n"], len(pool)))
    elif source == "drafts":
        used = used_draft_ids()
        d = random.choice([i for i in load_items("drafts") if type_ok(i, kind) and i.get("id") not in used])
        extras["draft"] = d
    return extras


class Deferred(Exception):
    """ကောင်းတဲ့ model မရလို့ ဒီတစ်ခါ မထုတ်ဘဲ နောက်ကြိမ်စောင့်။"""


def ai_idea(kind, chars, extras):
    """New idea from the text model, or None on any failure (we then use the pool)."""
    names = ", ".join(c["name"] for c in chars["characters"].values())
    if kind == "joke":
        task = ("One-panel silent comedy with two characters: a young man and an astronaut. "
                "Keys: title, caption (supporting post text), image_text (the COMPLETE joke drawn on the picture: setup then punchline, in 1-2 short lines separated by a newline, max " + str(extras.get("max_chars", 90)) + " characters in total; never only the setup, the punchline must be readable in the picture), scene (what the two characters visibly do to show the punchline, AND the full setting/background of the place where it happens, described in detail: location, objects, time of day, mood).")
    elif kind == "english":
        task = ("A beginner English lesson for Burmese speakers: one short everyday sentence. "
                "Keys: title, english, meaning, caption (supporting post text), scene (characters' action AND a detailed setting/background that fits the sentence).")
    else:
        task = ("A 4-frame silent mini story. Keys: title, caption (supporting post text), "
                "image_text (short title drawn on the frames, max 30 characters), frames (array of exactly 4 short scene descriptions, each including the setting/background of that moment).")
    if extras.get("topic"):
        task += f" The idea must be about this topic: {extras['topic']}."
    if extras.get("examples"):
        task += (" Here are examples of the style, tone and length the author likes. Imitate the style but write something NEW, never copy:\n- "
                 + "\n- ".join(extras["examples"]))
    if extras.get("draft"):
        task += (" The author wrote this rough draft. Keep its core idea, fix spelling, tighten it, and complete all keys from it:\n"
                 + extras["draft"]["text"])
    system = ("You write content for a cartoon page. Characters: " + names + ". "
              "Reply with ONE JSON object only. 'scene' and 'frames' are in English (they are image prompts). "
              "'title', 'caption', 'image_text' and 'meaning' are in Burmese (Myanmar script), short and friendly; 'english' is English.")
    if extras.get("rules"):
        system += " Rules you MUST follow: " + " | ".join(extras["rules"]) + "."
    system += " Write Burmese in standard Unicode (Pyidaungsu), NEVER Zawgyi. Natural, casual spoken Burmese that people really say, light and genuinely funny, not bookish or formal; no spelling mistakes. Use Western digits 0-9 only, never the Myanmar digit zero as the letter wa."
    strict = bool(GEMINI_KEY) and STRICT
    chain = [("gemini", m) for m in (GEMINI_MODELS if GEMINI_KEY else [])] + ([] if strict else [("cf", m) for m in TEXT_MODELS])
    for kind_api, model in chain:
        try:
            raw = None
            for attempt in range(3):  # 503 / timeout လို ယာယီပြဿနာကို ၃ ကြိမ်အထိ ပြန်စမ်း
                try:
                    raw = gemini_text(system, task, model) if kind_api == "gemini" else cf_text(system, task, model)
                    break
                except Exception as te:  # noqa: BLE001
                    msg = str(te)
                    transient = any(x in msg for x in ("HTTP 500", "HTTP 502", "HTTP 503", "HTTP 504", "timed out"))
                    if not transient or attempt == 2:
                        raise
                    print(f"[warn] {model} temporary error ({msg[:60]}), retry in 20s", file=sys.stderr)
                    time.sleep(20)
            idea = extract_json(raw)
            for k in ("title", "caption", "image_text", "meaning"):
                if k in idea:
                    idea[k] = normalize_my(idea[k])
            idea["id"] = f"ai-{dt.datetime.now(MMT):%Y%m%d%H%M}"
            if kind == "animation" and len(idea.get("frames", [])) != 4:
                continue
            if kind != "animation" and not idea.get("scene"):
                continue
            if not burmese_ok(idea.get("title"), idea.get("caption"), idea.get("image_text"), idea.get("meaning")):
                print(f"[warn] {model}: Burmese looks broken (Zawgyi?) - trying next", file=sys.stderr)
                continue
            print(f"[info] idea from {kind_api}:{model}")
            return idea
        except Exception as e:  # noqa: BLE001
            print(f"[warn] AI idea failed with {model}: {str(e)[:200]}", file=sys.stderr)
    if strict:
        raise Deferred("Gemini quality models unavailable")
    return None


# ---------------------------------------------------------------- images

def build_prompt(chars, scene):
    c = chars["characters"]
    bg = chars.get("background") or {}
    bg_txt = f" Background: {bg['hint']}" if bg.get("mode", "scene") == "scene" and bg.get("hint") else ""
    return (f"{scene}. Characters: {c['man']['prompt']}; and {c['astro']['prompt']}. "
            f"Style: {chars['style']}.{bg_txt} {chars.get('size_note', '')} {chars['negative_note']}")


def make_placeholder(path, label, seed):
    from PIL import Image, ImageDraw
    rnd = random.Random(seed)
    img = Image.new("RGB", (768, 768), (rnd.randint(150, 215), rnd.randint(150, 215), rnd.randint(150, 215)))
    d = ImageDraw.Draw(img)
    d.rounded_rectangle((60, 60, 708, 480), 40, outline=(90, 90, 120), width=6)
    d.text((100, 100), f"DRY RUN\n{label}", fill=(60, 60, 90))
    img.save(path, quality=88)


def render_image(chars, scene, path, dry, label=""):
    if dry:
        make_placeholder(path, label or scene[:60], scene)
    else:
        cf_image(build_prompt(chars, scene), path, chars)


def add_text(path, kind, idea, entry):
    """Draw the main text. joke/animation: image_text. english: the sentence + Burmese meaning below."""
    if entry and entry.get("text_on") is False:
        return
    size = (entry or {}).get("text_size", "auto")
    pos = (entry or {}).get("text_pos", "bottom")
    try:
        import textdraw
        if kind == "english":
            textdraw.draw_file(path, idea.get("english", ""), size=size, pos=pos, sub=idea.get("meaning"))
        elif idea.get("image_text"):
            textdraw.draw_file(path, idea["image_text"], size=size, pos=pos)
    except Exception as e:  # noqa: BLE001
        print(f"[warn] text drawing failed: {e}", file=sys.stderr)


def make_video(frame_paths, out_base):
    """Cross-fading slideshow -> mp4 (Facebook) + ogv/Theora (plays inside Godot)."""
    n = len(frame_paths)
    per, fade = 1.6, 0.4
    inputs, filt = [], []
    for i, p in enumerate(frame_paths):
        inputs += ["-loop", "1", "-t", str(per + fade), "-i", p]
        filt.append(f"[{i}:v]scale=768:768,setsar=1,fps=24,format=yuv420p[v{i}]")
    last = "v0"
    for i in range(1, n):
        off = round(i * per, 2)
        out = f"x{i}"
        filt.append(f"[{last}][v{i}]xfade=transition=fade:duration={fade}:offset={off}[{out}]")
        last = out
    base = ["ffmpeg", "-y", "-loglevel", "error", *inputs, "-filter_complex", ";".join(filt), "-map", f"[{last}]"]
    subprocess.run(base + ["-c:v", "libx264", "-pix_fmt", "yuv420p", "-movflags", "+faststart", out_base + ".mp4"], check=True)
    subprocess.run(base + ["-c:v", "libtheora", "-q:v", "7", out_base + ".ogv"], check=True)


# ---------------------------------------------------------------- one item

def generate_one(kind, entry, dry, chars, manifest):
    """Create one content item (files + manifest record). `entry` is a schedule entry or None (manual)."""
    if kind == "random":
        kind = random.choice(TYPES)
    type_cfg = chars["types"][kind]
    idea = None
    if not dry:
        extras = build_extras(kind, gen_settings())
        idea = ai_idea(kind, chars, extras)
        if idea is not None:
            idea["source"] = extras["source"]
            if extras.get("draft"):
                mark_draft_used(extras["draft"]["id"])
                idea["draft_id"] = extras["draft"]["id"]
    if idea is None:
        idea = pick_pool_idea(kind, manifest)

    now = dt.datetime.now(MMT)
    today = now.strftime("%Y-%m-%d")
    sid = entry["id"] if entry else f"manual-{kind}"
    folder_rel = f"{now:%Y/%m/%d}"
    stem = f"{now:%H%M}-{sid}"
    folder = os.path.join(CONTENT, folder_rel)
    os.makedirs(folder, exist_ok=True)

    item = {
        "id": f"{today}-{sid}",
        "idea_id": idea["id"],
        "schedule_id": sid,
        "scheduled_date": today,
        "scheduled_time": entry["time"] if entry else now.strftime("%H:%M"),
        "slot": kind,
        "type": "video" if kind == "animation" else "image",
        "title": idea["title"],
        "caption": idea.get("caption", ""),
        "hashtags": type_cfg["hashtags"],
        "created": now.isoformat(timespec="seconds"),
        "source": idea.get("source", "pool"),
    }
    if kind == "english":
        item["english"] = idea["english"]
        item["meaning"] = idea["meaning"]
    if idea.get("image_text"):
        item["image_text"] = idea["image_text"]

    if kind == "animation":
        frames = []
        for i, scene in enumerate(idea["frames"], 1):
            p = os.path.join(folder, f"{stem}-f{i}.jpg")
            render_image(chars, scene, p, dry, label=f"frame {i}")
            add_text(p, kind, idea, entry)
            frames.append(p)
        base = os.path.join(folder, stem)
        make_video(frames, base)
        item["image"] = f"{folder_rel}/{stem}-f1.jpg"
        item["video_mp4"] = f"{folder_rel}/{stem}.mp4"
        item["video_ogv"] = f"{folder_rel}/{stem}.ogv"
    else:
        p = os.path.join(folder, f"{stem}.jpg")
        render_image(chars, idea["scene"], p, dry, label=idea["title"])
        add_text(p, kind, idea, entry)
        item["image"] = f"{folder_rel}/{stem}.jpg"

    manifest["items"] = [i for i in manifest["items"] if i["id"] != item["id"]]
    manifest["items"].insert(0, item)
    manifest["items"].sort(key=lambda i: i["created"], reverse=True)
    manifest["items"] = manifest["items"][:MAX_ITEMS]
    save_manifest(manifest)
    print("created", item["id"], item["image"])


# ---------------------------------------------------------------- main

def main():
    ap = argparse.ArgumentParser()
    g = ap.add_mutually_exclusive_group(required=True)
    g.add_argument("--plan", action="store_true", help="print due entries; set due=true/false in $GITHUB_OUTPUT")
    g.add_argument("--due", action="store_true", help="generate every entry that is due now")
    g.add_argument("--slot", choices=TYPES + ["random"], help="manual: generate one item of this type")
    ap.add_argument("--dry-run", action="store_true", help="placeholder images, no Cloudflare calls")
    args = ap.parse_args()

    if args.plan:
        due = due_entries()
        print("due:", [f"{e['id']}@{e['time']}({e.get('type')})" for e in due] or "none")
        out = os.environ.get("GITHUB_OUTPUT")
        if out:
            with open(out, "a") as f:
                f.write(f"due={'true' if due else 'false'}\n")
        return

    chars = load_json("characters.json")
    manifest = load_manifest()
    if args.slot:
        try:
            generate_one(args.slot, None, args.dry_run, chars, manifest)
        except Deferred as d:
            print(f"[defer] {d} - nothing generated, no image quota used")
        return
    failed = False
    for e in due_entries():
        try:
            generate_one(e.get("type", "random"), e, args.dry_run, chars, manifest)
        except Deferred as d:
            print(f"[defer] entry {e['id']}: {d} - will retry on next run, no image quota used")
        except Exception as ex:  # noqa: BLE001
            failed = True
            print(f"[error] entry {e['id']} failed: {ex}", file=sys.stderr)
    if failed:
        sys.exit(1)


if __name__ == "__main__":
    main()
