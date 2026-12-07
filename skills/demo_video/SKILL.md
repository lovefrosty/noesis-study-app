---
name: demo-video
description: Render and verify a five-beat Noesis visual lesson for offline iPad playback. Use for an existing authored shot list or when packaging a reviewed animation.
---

# Render a Noesis visual lesson

Start at the repository root. The included closest-point example is original teaching material. Its small source fixture lets a new contributor run the full build on a clean machine. Learners only need the app.

## Reproduce the example

Install Python 3 with jsonschema, Node.js with Playwright, Chromium, and FFmpeg with libx264. A virtual environment keeps the Python dependency local.

```sh
python3 -m venv .venv
. .venv/bin/activate
python3 -m pip install jsonschema
npm install --no-save --package-lock=false playwright
npx playwright install chromium
python3 skills/demo_video/scripts/check_shot_list.py \
  --vault skills/demo_video/fixture skills/demo_video/closest-point.json
node skills/demo_video/scripts/render.cjs skills/demo_video/closest-point.json \
  skills/demo_video/fixture /tmp/noesis-closest-point
```

The renderer also accepts CHROME_BIN and FFMPEG_BIN for existing installations. It writes an H.264 movie, a still for the last frame of each beat and lesson.js containing the prompts, captions, timings and claim IDs. Its output directory is a build destination. Use a fresh directory for review. A second machine can produce slightly different pixels from fonts or encoder versions.

## Review and deliver

1. Read the source quotes. Independently solve the example and its transfer question. For the included example the squared distance is (x − 3)² + 16, minimized at x = 3. For the transfer point it is (x + 2)² + 25.
2. Open the movie and all five stills. Inspect label collisions, the perpendicular segment and the longer dashed diagonal at narrow notebook width. Read the captions without the pictures. Each should explain what changes.
3. Source-backed course material requires reviewed sources, clearance for the intended audience, and human approval of the rendered version. The checker reports provenance and layout failures. A successful render alone is a review artifact. The bundled original example is identified by the fixture manifest's example state.
4. Put approved media in App/StudyUI/Demos/<shotListId>/ and add its lesson.js script after catalog.js in Demos/index.html. The learner menu populates from those registrations. Keep all private source packages and learner records outside the public repository.
5. Run scripts/verify-catalyst.sh on macOS. Open a notebook, switch to Demos, predict with Pencil and watch or step through the frames. Try the follow-up before comparing. Reopen the page and export the notebook to check progress and ink.
