#!/usr/bin/env python3
"""Mechanical checks for a Noesis demonstration shot list (noesis_demo_shot_list_v1).

These are the geometry- and provenance-level gates that run BEFORE any frame is
rendered. Pixel-level gates (format, freeze, black frame, safe margin) run on
the rendered file and live in the renderer's verify step; see
skills/demo_video/SKILL.md, "Delivery gates".

Usage:
  python3 skills/demo_video/scripts/check_shot_list.py SHOTLIST.json [...]
  python3 skills/demo_video/scripts/check_shot_list.py --fill SHOTLIST.json
      Fill claim ids, chunk hashes and source review states for an authoring
      draft. Placeholders: "noesis:claim:PENDING-<key>", "sha256:PENDING",
      sourceReviewState "PENDING".
  python3 skills/demo_video/scripts/check_shot_list.py --manifest-out DIR SHOTLIST.json
      Also write <shotListId>.manifest.json (noesis_demo_manifest_v1) for every
      shot list that passes. Files and verification stay null until a render
      passes the pixel gates.

Schema validation needs the python jsonschema package; without it the run
says so and checks everything else.

Vault: --vault PATH, else $OBSIDIAN_VAULT_PATH, else ./vault.
Reads the vault only. Exit code 1 if any check fails.
"""
import argparse
import glob
import hashlib
import json
import os
import re
import sys
import unicodedata

HERE = os.path.dirname(os.path.abspath(__file__))
SCHEMA_PATH = os.path.join(HERE, "..", "schemas", "shot_list.v1.schema.json")

BEATS = ["hook", "setup", "mechanism", "contrast", "close"]
BEAT_SECONDS = {"hook": (2, 4), "setup": (2, 7), "mechanism": (5, 10), "contrast": (4, 8), "close": (2, 4)}
LEVEL_DURATION = {"novice": (22, 30), "developing": (20, 28), "fluent": (16, 24)}
LEVEL_SETUP = {"novice": (4, 7), "developing": (3, 6), "fluent": (2, 3)}
MAX_STATIC_HOLD_S = 1.5
CAPTION_FADE_S = 0.3
# Type minima in px at the canvas resolution, per aspect.
TYPE_MIN = {"16:9": {"caption": 44, "equation": 48, "label": 36}, "1:1": {"caption": 48, "equation": 52, "label": 40}}
# Usable widths in px (12-column grid, 112 px margin, 32 px gutters).
REGION_WIDTH = {"16:9": {"stage": 1120, "rail": 544, "caption": 1696}, "1:1": {"stage": 856, "rail": 856, "caption": 856}}
REGION_HEIGHT = {"16:9": {"stage": 704}, "1:1": {"stage": 480}}
RAIL_SLOTS = {"16:9": 6, "1:1": 3}  # 16:9 rail is a 704 px column; 1:1 rail is a 224 px band under the stage
GLYPH_WIDTH_EM = 0.52  # conservative average advance for the kit's sans face
CAPTION_MAX_LINES = 2
SUBJECT_MIN_PX = 360  # one third of 1080


def norm(text):
    return re.sub(r"\s+", " ", unicodedata.normalize("NFKC", text)).strip()


def stable(value):
    return json.dumps(value, sort_keys=True, separators=(",", ":"), ensure_ascii=False)


def sha(value):
    data = value if isinstance(value, str) else stable(value)
    return hashlib.sha256(data.encode("utf-8")).hexdigest()


def claim_id(claim):
    """noesis:claim:<24 hex>, the same truncation as noesis:assertion ids."""
    body = {
        "sourcePackageId": claim["sourcePackageId"],
        "chunkId": claim["chunkId"],
        "quote": norm(claim["quote"]),
        "proposition": norm(claim["proposition"]),
    }
    return "noesis:claim:" + sha(body)[:24]


def frame_fields(doc):
    """Everything that can change a pixel. Review state and prose for humans do not."""
    return {
        "template": doc["template"],
        "conceptRef": doc["concept"]["conceptRef"],
        "level": doc["level"],
        "aspect": doc["aspect"],
        "durationS": doc["durationS"],
        "fps": doc["fps"],
        "canvas": doc["canvas"],
        "misconception": {k: doc["misconception"][k] for k in ("misconceptionId", "statement")},
        "data": {"params": doc["data"]["params"], "derived": doc["data"]["derived"]},
        "posterAtS": doc["prediction"]["pauseAtS"],
        "shots": [{k: v for k, v in s.items() if k != "intent"} for s in doc["shots"]],
    }


def cache_key(doc, renderer_version, encoder_version):
    inputs = {
        "schema": "noesis_demo_cache_key_v1",
        "renderer": {"name": "noesis-demo-render", "version": renderer_version},
        "encoder": {"name": "libx264", "version": encoder_version},
        "conceptRef": doc["concept"]["conceptRef"],
        "level": doc["level"],
        "misconceptionId": doc["misconception"]["misconceptionId"],
        "templateId": doc["template"]["id"],
        "templateVersion": doc["template"]["version"],
        "aspect": doc["aspect"],
        "fps": doc["fps"],
        "resolution": [doc["canvas"]["width"], doc["canvas"]["height"]],
        "shotListSha256": sha(frame_fields(doc)),
        "dataSha256": sha({"params": doc["data"]["params"], "derived": doc["data"]["derived"]}),
    }
    return sha(inputs), inputs


class Report:
    def __init__(self, name):
        self.name, self.failures, self.notes = name, [], []

    def check(self, ok, message):
        if not ok:
            self.failures.append(message)
        return ok

    def note(self, message):
        self.notes.append(message)


def find_package(vault, package_id):
    hits = glob.glob(os.path.join(vault, "raw", "sources", "*", package_id))
    return hits[0] if hits else None


def load_chunks(vault, package_id, cache={}):
    if package_id not in cache:
        pkg = find_package(vault, package_id)
        if not pkg:
            cache[package_id] = (None, None)
        else:
            with open(os.path.join(pkg, "chunks.json"), encoding="utf-8") as f:
                chunks = {c["id"]: c for c in json.load(f)}
            with open(os.path.join(pkg, "manifest.json"), encoding="utf-8") as f:
                manifest = json.load(f)
            cache[package_id] = (chunks, manifest)
    return cache[package_id]


def fill(path, vault):
    with open(path, encoding="utf-8") as f:
        text = f.read()
    doc = json.loads(text)
    replacements = {}
    for claim in doc["claims"]:
        chunks, manifest = load_chunks(vault, claim["sourcePackageId"])
        if chunks is None or claim["chunkId"] not in chunks:
            raise SystemExit(f"{path}: cannot resolve {claim['sourcePackageId']} / {claim['chunkId']}")
        if claim["chunkSha256"] == "sha256:PENDING":
            claim["chunkSha256"] = chunks[claim["chunkId"]]["hash"]
        if claim["sourceReviewState"] == "PENDING":
            claim["sourceReviewState"] = manifest.get("reviewState") or manifest.get("status") or "unknown"
        if "PENDING" in claim["claimId"]:
            replacements[claim["claimId"]] = claim_id(claim)
    text = json.dumps(doc, indent=2, ensure_ascii=False) + "\n"
    for old, new in replacements.items():
        text = text.replace(f'"{old}"', f'"{new}"')
    with open(path, "w", encoding="utf-8") as f:
        f.write(text)
    print(f"filled {len(replacements)} claim id(s) in {path}")


def wrap_lines(text, size, width):
    limit = max(1, int(width / (size * GLYPH_WIDTH_EM)))
    lines, line = [], ""
    for word in text.split():
        candidate = (line + " " + word).strip()
        if len(candidate) > limit and line:
            lines.append(line)
            line = word
        else:
            line = candidate
    if line:
        lines.append(line)
    return lines, limit


def check(path, vault, schema, renderer_version, encoder_version):
    r = Report(path)
    with open(path, encoding="utf-8") as f:
        doc = json.load(f)

    if schema is not None:
        import jsonschema
        errors = sorted(jsonschema.Draft202012Validator(schema).iter_errors(doc), key=lambda e: list(e.path))
        for e in errors[:20]:
            r.check(False, f"schema: {'/'.join(map(str, e.path)) or '(root)'}: {e.message[:200]}")
        if errors:
            return r, None
    else:
        r.note("schema validation skipped (python jsonschema not installed)")

    aspect, level, dur = doc["aspect"], doc["level"], doc["durationS"]
    r.check((aspect == "16:9") == (doc["canvas"]["width"] == 1920), "canvas width does not match aspect")
    lo, hi = LEVEL_DURATION[level]
    r.check(lo <= dur <= hi, f"duration {dur}s outside {level} range {lo}-{hi}s")
    r.check(REGION_HEIGHT[aspect]["stage"] >= SUBJECT_MIN_PX, "stage region shorter than one third of frame height")

    # ── Provenance: every claim resolves to an exact span in a real chunk ──
    claims = {c["claimId"]: c for c in doc["claims"]}
    r.check(len(claims) == len(doc["claims"]), "duplicate claim ids")
    for c in doc["claims"]:
        chunks, manifest = load_chunks(vault, c["sourcePackageId"])
        if not r.check(chunks is not None, f"{c['claimId']}: source package {c['sourcePackageId']} not found in vault"):
            continue
        chunk = chunks.get(c["chunkId"])
        if not r.check(chunk is not None, f"{c['claimId']}: chunk {c['chunkId']} is not in package {c['sourcePackageId']}"):
            continue
        r.check(chunk.get("artifactId") == c["sourcePackageId"], f"{c['claimId']}: chunk artifactId does not name this package")
        r.check(chunk["hash"] == c["chunkSha256"], f"{c['claimId']}: chunk hash changed since authoring (stale claim)")
        r.check(norm(c["quote"]) in norm(chunk["text"]), f"{c['claimId']}: quote is not an exact span of {c['chunkId']}")
        r.check(claim_id(c) == c["claimId"], f"{c['claimId']}: id does not match its content (expected {claim_id(c)})")
        state = manifest.get("reviewState") or manifest.get("status")
        r.check(state == c["sourceReviewState"], f"{c['claimId']}: source review state is now {state!r}, shot list says {c['sourceReviewState']!r}")
        if c["support"] == "partial":
            r.check(bool(c["note"]), f"{c['claimId']}: partial support needs a reviewer note")
    unreviewed = sorted({c["sourcePackageId"] for c in doc["claims"] if c["sourceReviewState"] != "reviewed"})
    if unreviewed:
        r.note("course delivery requires reviewed source package(s): " + ", ".join(unreviewed))

    # ── Beats and timeline ──
    shots = doc["shots"]
    beats = [s["beat"] for s in shots]
    collapsed = [b for i, b in enumerate(beats) if i == 0 or beats[i - 1] != b]
    r.check(collapsed == BEATS, f"beats must run hook, setup, mechanism, contrast, close (got {collapsed})")
    r.check(abs(shots[0]["t0"]) < 1e-9, "first shot must start at 0")
    r.check(abs(shots[-1]["t1"] - dur) < 1e-6, "last shot must end at durationS")
    for a, b in zip(shots, shots[1:]):
        r.check(abs(a["t1"] - b["t0"]) < 1e-6, f"gap or overlap between {a['shotId']} and {b['shotId']}")
    for s in shots:
        r.check(s["t1"] > s["t0"], f"{s['shotId']}: empty shot")
    for beat in BEATS:
        total = sum(s["t1"] - s["t0"] for s in shots if s["beat"] == beat)
        blo, bhi = BEAT_SECONDS[beat]
        r.check(blo <= total <= bhi, f"{beat} lasts {total:.2f}s, outside {blo}-{bhi}s")
    setup = sum(s["t1"] - s["t0"] for s in shots if s["beat"] == "setup")
    slo, shi = LEVEL_SETUP[level]
    r.check(slo <= setup <= shi, f"setup {setup:.2f}s outside {level} policy {slo}-{shi}s")
    hook_end = max(s["t1"] for s in shots if s["beat"] == "hook")
    r.check(abs(doc["prediction"]["pauseAtS"] - hook_end) < 0.05, "prediction pause must sit at the end of the hook")

    # ── Claims coverage ──
    used = set()
    for s in shots:
        for cid in s["claimIds"]:
            r.check(cid in claims, f"{s['shotId']}: unknown claim {cid}")
            used.add(cid)
    for cid in doc["misconception"]["evidenceRefs"]:
        r.check(cid in claims, f"misconception evidence {cid} is not a declared claim")
        r.check(claims.get(cid, {}).get("role") == "contrast", f"misconception evidence {cid} must have role contrast")
        used.add(cid)
    for cid in claims:
        r.check(cid in used, f"claim {cid} is declared but never taught")
    teach_shots = [s for s in shots if s["beat"] in ("setup", "mechanism")]
    for c in doc["claims"]:
        if c["role"] == "teaches":
            r.check(any(c["claimId"] in s["claimIds"] for s in teach_shots), f"teaches-claim {c['claimId']} never appears in setup or mechanism")
    contrast_shots = [s for s in shots if s["beat"] == "contrast"]
    r.check(any(claims.get(cid, {}).get("role") == "contrast" for s in contrast_shots for cid in s["claimIds"]), "contrast beat cites no contrast claim")

    # ── Elements, lifetimes, motion bounds ──
    alive, styles, intervals = {}, {}, []
    guess_in_contrast = False
    tmin = TYPE_MIN[aspect]
    for s in shots:
        for cid in s["carry"]:
            r.check(cid in alive, f"{s['shotId']}: carries unknown or expired element {cid}")
        alive = {k: v for k, v in alive.items() if k in s["carry"]}
        intervals.append((s["t0"], s["t0"] + CAPTION_FADE_S))
        for e in s["elements"]:
            r.check(e["id"] not in alive and e["id"] not in styles, f"{s['shotId']}: element id {e['id']} reused")
            alive[e["id"]] = e
            styles[e["id"]] = e["style"]
            for m in e["motion"]:
                r.check(s["t0"] - 1e-6 <= m["t0"] < m["t1"] <= s["t1"] + 1e-6, f"{s['shotId']}/{e['id']}: {m['verb']} {m['t0']}-{m['t1']} outside shot {s['t0']}-{s['t1']}")
                intervals.append((m["t0"], m["t1"]))
            if e["primitive"] in ("label", "equation"):
                size = e["spec"].get("sizePx", tmin[e["primitive"]])
                r.check(size >= tmin[e["primitive"]], f"{s['shotId']}/{e['id']}: {size}px below {tmin[e['primitive']]}px minimum")
                text = e["spec"].get("text", "")
                width = REGION_WIDTH[aspect][e["region"]]
                r.check(len(text) * size * GLYPH_WIDTH_EM <= width, f"{s['shotId']}/{e['id']}: '{text}' likely overflows the {e['region']} ({width}px)")
            if s["beat"] == "contrast" and e["style"] == "guess":
                guess_in_contrast = True
        if s["beat"] == "close":
            for e in alive.values():
                r.check(e["style"] != "guess", f"{s['shotId']}: guess element {e['id']} is still on screen in the close")
        rail = [(e["spec"].get("slot"), e["id"]) for e in alive.values() if e["region"] == "rail"]
        for slot, eid in rail:
            r.check(isinstance(slot, int) and 1 <= slot <= RAIL_SLOTS[aspect], f"{s['shotId']}/{eid}: rail slot {slot!r} outside 1-{RAIL_SLOTS[aspect]} for {aspect}")
        slots = [slot for slot, _ in rail]
        r.check(len(slots) == len(set(slots)), f"{s['shotId']}: two rail elements share a slot ({sorted(slots)})")
        for q in s["cues"]:
            r.check(q["target"] in alive, f"{s['shotId']}: cue targets {q['target']}, which is not on screen")
            r.check(s["t0"] - 1e-6 <= q["t0"] < q["t1"] <= s["t1"] + 1e-6, f"{s['shotId']}: cue on {q['target']} outside shot")
            intervals.append((q["t0"], q["t1"]))
            if s["beat"] == "contrast" and styles.get(q["target"]) == "guess":
                guess_in_contrast = True
        cap = s["caption"]
        r.check(cap["sizePx"] >= tmin["caption"], f"{s['shotId']}: caption {cap['sizePx']}px below {tmin['caption']}px")
        lines, _ = wrap_lines(cap["text"], cap["sizePx"], REGION_WIDTH[aspect]["caption"])
        r.check(len(lines) <= CAPTION_MAX_LINES, f"{s['shotId']}: caption wraps to {len(lines)} lines (max {CAPTION_MAX_LINES})")
    r.check(guess_in_contrast, "contrast beat never draws the misconception (no element with style 'guess')")

    # ── No static hold longer than 1.5 s ──
    intervals.sort()
    cursor, worst = 0.0, (0.0, 0.0, 0.0)
    for a, b in intervals:
        if a - cursor > worst[0]:
            worst = (a - cursor, cursor, a)
        cursor = max(cursor, b)
    if dur - cursor > worst[0]:
        worst = (dur - cursor, cursor, dur)
    r.check(worst[0] <= MAX_STATIC_HOLD_S + 1e-6, f"static hold of {worst[0]:.2f}s from {worst[1]:.2f}s to {worst[2]:.2f}s (max {MAX_STATIC_HOLD_S}s)")

    key, inputs = cache_key(doc, renderer_version, encoder_version)
    r.note(f"cacheKey {key}")
    r.note(f"shotListSha256 {inputs['shotListSha256']}  dataSha256 {inputs['dataSha256']}")
    return r, key


def build_manifest(doc, path, renderer_version, encoder_version):
    """noesis_demo_manifest_v1 for an accepted shot list, before any render."""
    key, inputs = cache_key(doc, renderer_version, encoder_version)
    fps = doc["fps"]
    packages = {}
    for c in doc["claims"]:
        pkg = packages.setdefault(c["sourcePackageId"], {"sourcePackageId": c["sourcePackageId"], "reviewState": c["sourceReviewState"], "chunks": []})
        if all(x["chunkId"] != c["chunkId"] for x in pkg["chunks"]):
            pkg["chunks"].append({"chunkId": c["chunkId"], "chunkSha256": c["chunkSha256"]})
    return {
        "schemaVersion": "noesis_demo_manifest_v1",
        "demoId": "noesis:demo:" + key[:24],
        "cacheKey": key,
        "cacheKeyInputs": inputs,
        "status": doc["status"],
        "renderState": "not_rendered",
        "shotList": {"shotListId": doc["shotListId"], "sha256": inputs["shotListSha256"], "path": path},
        "concept": {k: doc["concept"][k] for k in ("label", "conceptRef", "conceptRefStatus", "competencyId")},
        "level": doc["level"],
        "aspect": doc["aspect"],
        "durationS": doc["durationS"],
        "fps": fps,
        "resolution": {"width": doc["canvas"]["width"], "height": doc["canvas"]["height"]},
        "misconception": {
            "misconceptionId": doc["misconception"]["misconceptionId"],
            "statement": doc["misconception"]["statement"],
            "derivation": doc["misconception"]["derivation"],
            "basis": doc["misconception"]["basis"],
            "evidenceClaimIds": doc["misconception"]["evidenceRefs"],
        },
        "claims": [{k: c[k] for k in ("claimId", "proposition", "role", "sourcePackageId", "chunkId", "chunkSha256", "quote", "support", "sourceReviewState")} for c in doc["claims"]],
        "timeline": [
            {"shotId": s["shotId"], "beat": s["beat"], "t0": s["t0"], "t1": s["t1"],
             "frameStart": round(s["t0"] * fps), "frameEnd": round(s["t1"] * fps),
             "claimIds": s["claimIds"], "caption": s["caption"]["text"]}
            for s in doc["shots"]
        ],
        "prediction": {"prompt": doc["prediction"]["prompt"], "pauseAtS": doc["prediction"]["pauseAtS"], "pauseFrame": round(doc["prediction"]["pauseAtS"] * fps)},
        "transfer": {"prompt": doc["transfer"]["prompt"], "referenceAnswerSha256": "sha256:" + sha(norm(doc["transfer"]["referenceAnswer"])), "revealPolicy": doc["transfer"]["revealPolicy"]},
        "files": {"video": None, "poster": None, "captions": None},
        "verification": None,
        "dependencies": {
            "conceptRef": doc["concept"]["conceptRef"],
            "templateId": doc["template"]["id"],
            "templateVersion": doc["template"]["version"],
            "sourcePackages": list(packages.values()),
        },
        "review": doc["review"],
    }


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("paths", nargs="+")
    ap.add_argument("--vault", default=os.environ.get("OBSIDIAN_VAULT_PATH") or "vault")
    ap.add_argument("--fill", action="store_true")
    ap.add_argument("--renderer-version", default="0.0.0-unbuilt")
    ap.add_argument("--encoder-version", default="unpinned")
    ap.add_argument("--manifest-out", metavar="DIR")
    args = ap.parse_args()

    if args.fill:
        for p in args.paths:
            fill(p, args.vault)
    try:
        import jsonschema  # noqa: F401
        with open(SCHEMA_PATH, encoding="utf-8") as f:
            schema = json.load(f)
    except ImportError:
        schema = None

    failed = False
    for p in args.paths:
        r, _ = check(p, args.vault, schema, args.renderer_version, args.encoder_version)
        print(("FAIL " if r.failures else "PASS ") + p)
        for m in r.failures:
            print("  x " + m)
        for m in r.notes:
            print("  · " + m)
        failed |= bool(r.failures)
        if args.manifest_out and not r.failures:
            with open(p, encoding="utf-8") as f:
                doc = json.load(f)
            os.makedirs(args.manifest_out, exist_ok=True)
            out = os.path.join(args.manifest_out, doc["shotListId"] + ".manifest.json")
            with open(out, "w", encoding="utf-8") as f:
                json.dump(build_manifest(doc, os.path.relpath(p), args.renderer_version, args.encoder_version), f, ensure_ascii=False, indent=2)
                f.write("\n")
            print("  · manifest " + out)
    sys.exit(1 if failed else 0)


if __name__ == "__main__":
    main()
