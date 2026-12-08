"""Build a self-contained walkthrough from native QA captures and the bundled lesson."""
import argparse
import base64
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
DEMOS = ROOT / "App/StudyUI/Demos"
LESSON = "closest-point.v1"
SCREENS = {
    "library": "01-first-launch",
    "workspace": "08-projection-workspace",
    "lesson": "10-projection-animation",
    "expanded": "11-projection-expanded",
    "graph": "12-learning-evidence",
}


def data_url(path, mime):
    return f"data:{mime};base64," + base64.b64encode(path.read_bytes()).decode()


def inline_lesson():
    html = (DEMOS / "index.html").read_text()
    html = html.replace("script-src 'self'; style-src 'self'; img-src 'self'; media-src 'self'",
                        "script-src 'unsafe-inline'; style-src 'unsafe-inline'; img-src data:; media-src data:")
    html = html.replace('<link rel="stylesheet" href="player.css">',
                        '<style>' + (DEMOS / 'player.css').read_text() + '</style>')
    assets = {file.name: data_url(file, "image/png") for file in (DEMOS / LESSON).glob("*.png")}
    assets["animation.mp4"] = data_url(DEMOS / LESSON / "animation.mp4", "video/mp4")
    for src in ["catalog.js", LESSON + "/lesson.js", "player.js"]:
        code = (DEMOS / src).read_text()
        if src == "player.js":
            # Keep the shipped player intact except for its local resource addresses.
            for old, key in [("lesson.id + '/' + beat.still", "beat.still"),
                             ("lesson.id + '/' + lesson.beats[0].still", "lesson.beats[0].still"),
                             ("lesson.id + '/animation.mp4'", "'animation.mp4'")]:
                if code.count(old) != 1:
                    raise ValueError("Lesson asset mapping changed: " + old)
                code = code.replace(old, "reviewAssets[" + key + "]")
            code = "const reviewAssets=" + json.dumps(assets) + ";\n" + code
            code += "\nwindow.addEventListener('message', e => { if (e.source === parent && e.data === 'pause') film.pause() });"
        tag = f'<script src="{src}"></script>'
        if tag not in html:
            raise ValueError("Missing lesson script: " + src)
        html = html.replace(tag, "<script>" + code + "</script>")
    return html


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("captures", type=Path)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    profiles = {}
    for profile in ("landscape", "portrait", "narrow"):
        folder = args.captures / profile
        screens = {}
        for name, stem in SCREENS.items():
            png = folder / (stem + ".png")
            image = {"image": data_url(png, "image/png")}
            if name in ("lesson", "expanded"):
                image.update(json.loads((folder / (stem + ".json")).read_text()))
                if not image.get("player"):
                    raise ValueError("Recapture screens using the current version of WorkspaceCheck")
            screens[name] = image
        profiles[profile] = screens
    data = json.dumps({"profiles": profiles, "lesson": inline_lesson()}, separators=(',', ':'))
    # JSON is embedded as script text. Escape markup even when a lesson contains closing tags.
    html = (ROOT / "scripts/review-template.html").read_text().replace("REVIEW_DATA", data.replace("<", r"\u003c"))
    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(html)
    print(args.output)


if __name__ == "__main__":
    main()
