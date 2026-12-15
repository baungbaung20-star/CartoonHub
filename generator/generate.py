#!/usr/bin/env python3
"""Cartoon Hub content generator.

Usage:
  python generator/generate.py --slot joke|english|animation [--dry-run]

Env (real mode):
  CF_ACCOUNT_ID, CF_API_TOKEN   Cloudflare Workers AI credentials

Flow: pick idea -> generate image(s) -> (animation: ffmpeg) -> update content/manifest.json
      (The phone app schedules its own alarms and notifies by reading manifest.json.)
"""
import argparse
import base64
import datetime as dt
import json
import os
import random
import re
import subprocess
import sys
import urllib.request
import urllib.error

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
CONFIG = os.path.join(ROOT, "config")
CONTENT = os.path.join(ROOT, "content")
MANIFEST = os.path.join(CONTENT, "manifest.json")
MMT = dt.timezone(dt.timedelta(hours=6, minutes=30))
MAX_ITEMS = 60

IMAGE_MODEL = os.environ.get("CF_IMAGE_MODEL", "@cf/black-forest-labs/flux-1-schnell")
TEXT_MODEL = os.environ.get("CF_TEXT_MODEL", "@cf/meta/llama-3.3-70b-instruct-fp8-fast")


def load_json(name):
    with open(os.path.join(CONFIG, name), encoding="utf-8") as f:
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


# ---------------------------------------------------------------- Cloudflare

def cf_post(model, payload):
    acct = os.environ["CF_ACCOUNT_ID"]
    token = os.environ["CF_API_TOKEN"]
    url = f"https://api.cloudflare.com/client/v4/accounts/{acct}/ai/run/{model}"
    req = urllib.request.Request(
        url,
        data=json.dumps(payload).encode(),
        headers={"Authorization": f"Bearer {token}", "Content-Type": "application/json"},
    )
    try:
        with urllib.request.urlopen(req, timeout=120) as r:
            return json.loads(r.read())
    except urllib.error.HTTPError as e:
        raise RuntimeError(f"Cloudflare {model} -> HTTP {e.code}: {e.read()[:300]!r}")


def cf_image(prompt, out_path):
    data = cf_post(IMAGE_MODEL, {"prompt": prompt, "steps": 6})
    b64 = (data.get("result") or {}).get("image")
    if not b64:
        raise RuntimeError(f"No image in response: {str(data)[:300]}")
    with open(out_path, "wb") as f:
        f.write(base64.b64decode(b64))


def cf_text(system, user):
    data = cf_post(TEXT_MODEL, {
        "messages": [{"role": "system", "content": system}, {"role": "user", "content": user}],
        "max_tokens": 700,
    })
    return (data.get("result") or {}).get("response", "")


def extract_json(text):
    m = re.search(r"\{.*\}", text, re.S)
    if not m:
        raise ValueError("no JSON object in model reply")
    return json.loads(m.group(0))


# ---------------------------------------------------------------- ideas

def used_ids(manifest):
    return {it.get("idea_id") for it in manifest["items"]}


def pick_pool_idea(slot, manifest):
    pool = load_json("ideas.json")[slot]
    used = used_ids(manifest)
    fresh = [i for i in pool if i["id"] not in used]
    return random.choice(fresh or pool)


def ai_idea(slot, chars, trends):
    """Ask the text model for a new idea. Returns None on any failure."""
    names = ", ".join(c["name"] for c in chars["characters"].values())
    if slot == "joke":
        extra = ""
        if trends:
            extra = f" Base it loosely on this everyday trend: {random.choice(trends)}."
        task = ("One-panel silent comedy (no speech) with two characters: a young man and an astronaut."
                + extra + " Keys: title, caption, scene.")
    elif slot == "english":
        task = ("A beginner English lesson for Burmese speakers: one short everyday sentence. "
                "Keys: title, english, meaning, caption, scene.")
    else:
        task = ("A 4-frame silent mini story. Keys: title, caption, frames (array of exactly 4 short scene descriptions).")
    system = ("You write content for a cartoon page. Characters: " + names + ". "
              "Reply with ONE JSON object only. 'scene' and 'frames' are in English (they are image prompts). "
              "'title', 'caption' and 'meaning' are in Burmese (Myanmar script), short and friendly; 'english' is English.")
    try:
        idea = extract_json(cf_text(system, task))
        idea["id"] = f"ai-{dt.datetime.now(MMT):%Y%m%d%H%M}"
        if slot == "animation" and len(idea.get("frames", [])) != 4:
            return None
        if slot != "animation" and not idea.get("scene"):
            return None
        return idea
    except Exception as e:  # noqa: BLE001
        print(f"[warn] AI idea failed, using pool: {e}", file=sys.stderr)
        return None


# ---------------------------------------------------------------- images

def build_prompt(chars, scene):
    c = chars["characters"]
    return (f"{scene}. Characters: {c['man']['prompt']}; and {c['astro']['prompt']}. "
            f"Style: {chars['style']}. {chars['negative_note']}")


def make_placeholder(path, label, seed):
    from PIL import Image, ImageDraw
    rnd = random.Random(seed)
    img = Image.new("RGB", (768, 768), (rnd.randint(200, 245), rnd.randint(200, 245), rnd.randint(200, 245)))
    d = ImageDraw.Draw(img)
    d.rounded_rectangle((60, 60, 708, 708), 40, outline=(90, 90, 120), width=6)
    d.text((100, 100), f"DRY RUN\n{label}", fill=(60, 60, 90))
    img.save(path, quality=88)


def render_image(chars, scene, path, dry, label=""):
    if dry:
        make_placeholder(path, label or scene[:60], scene)
    else:
        cf_image(build_prompt(chars, scene), path)


def make_video(frame_paths, out_base):
    """Cross-fading slideshow -> mp4 (for Facebook) + ogv/Theora (plays inside Godot)."""
    n = len(frame_paths)
    per, fade = 1.6, 0.4
    inputs, filt, last = [], [], None
    for i, p in enumerate(frame_paths):
        inputs += ["-loop", "1", "-t", str(per + fade), "-i", p]
        filt.append(f"[{i}:v]scale=768:768,setsar=1,fps=24,format=yuv420p[v{i}]")
    last = "v0"
    for i in range(1, n):
        off = round(i * per, 2)
        out = f"x{i}"
        filt.append(f"[{last}][v{i}]xfade=transition=fade:duration={fade}:offset={off}[{out}]")
        last = out
    fc = ";".join(filt)
    base = ["ffmpeg", "-y", "-loglevel", "error", *inputs, "-filter_complex", fc, "-map", f"[{last}]"]
    subprocess.run(base + ["-c:v", "libx264", "-pix_fmt", "yuv420p", "-movflags", "+faststart", out_base + ".mp4"], check=True)
    subprocess.run(base + ["-c:v", "libtheora", "-q:v", "7", out_base + ".ogv"], check=True)


# ---------------------------------------------------------------- main

def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--slot", required=True, choices=["joke", "english", "animation"])
    ap.add_argument("--dry-run", action="store_true", help="placeholder images, no Cloudflare calls")
    args = ap.parse_args()

    chars = load_json("characters.json")
    slot_cfg = chars["slots"][args.slot]
    manifest = load_manifest()

    idea = None
    if not args.dry_run:
        trends = load_json("trends.json").get("trends", []) if os.path.exists(os.path.join(CONFIG, "trends.json")) else []
        idea = ai_idea(args.slot, chars, trends)
    if idea is None:
        idea = pick_pool_idea(args.slot, manifest)

    now = dt.datetime.now(MMT)
    folder_rel = f"{now:%Y/%m/%d}"
    stem = f"{now:%H%M}-{args.slot}"
    folder = os.path.join(CONTENT, folder_rel)
    os.makedirs(folder, exist_ok=True)

    item = {
        "id": f"{now:%Y%m%d}-{args.slot}",
        "idea_id": idea["id"],
        "slot": args.slot,
        "type": "video" if args.slot == "animation" else "image",
        "title": idea["title"],
        "caption": idea.get("caption", ""),
        "hashtags": slot_cfg["hashtags"],
        "created": now.isoformat(timespec="seconds"),
        "scheduled_time": slot_cfg["time"],
    }
    if args.slot == "english":
        item["english"] = idea["english"]
        item["meaning"] = idea["meaning"]

    if args.slot == "animation":
        frames = []
        for i, scene in enumerate(idea["frames"], 1):
            p = os.path.join(folder, f"{stem}-f{i}.jpg")
            render_image(chars, scene, p, args.dry_run, label=f"frame {i}")
            frames.append(p)
        base = os.path.join(folder, stem)
        make_video(frames, base)
        item["image"] = f"{folder_rel}/{stem}-f1.jpg"   # poster
        item["video_mp4"] = f"{folder_rel}/{stem}.mp4"
        item["video_ogv"] = f"{folder_rel}/{stem}.ogv"
    else:
        p = os.path.join(folder, f"{stem}.jpg")
        render_image(chars, idea["scene"], p, args.dry_run, label=idea["title"])
        item["image"] = f"{folder_rel}/{stem}.jpg"

    # same id replaced (re-run on the same day) instead of duplicated
    manifest["items"] = [i for i in manifest["items"] if i["id"] != item["id"]]
    manifest["items"].insert(0, item)
    manifest["items"].sort(key=lambda i: i["created"], reverse=True)
    manifest["items"] = manifest["items"][:MAX_ITEMS]
    save_manifest(manifest)
    print("created", item["id"], item["image"])


if __name__ == "__main__":
    main()
