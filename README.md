# Noesis Study App

Noesis is a local-first iPad study workspace. Read a reference beside a PencilKit notebook, circle a handwritten step, and ask a tutor about it while you keep writing. A learning graph connects problems to topics, original attempts, tutor assistance, corrections, and later reviews.

## Run on an iPad

You need iPadOS 18 or later. For a Home Screen installation, open `Noesis.xcodeproj` in Xcode on a Mac, select your signing team under **Signing & Capabilities**, choose the paired iPad, and run the **Noesis** scheme. Use a bundle identifier available to your team if Xcode prompts you. See [Apple’s device setup guide](https://developer.apple.com/documentation/xcode/running-your-app-on-simulated-or-physical-devices).

For Swift Playground, download [the iPad study kit](https://github.com/lovefrosty/noesis-study-app/releases/download/v0.3.2/Noesis-iPad-0.3.2.zip) or run `bash scripts/package-playground.sh` on your Mac, transfer the generated ZIP to the iPad, unzip it in Files, and open `Noesis.swiftpm`. Playground and the standalone app have separate storage containers.

## A first study session

1. Open **Writing pad** or create a named notebook. Choose **Reference PDF → Import reference from Files** to add a PDF, image, or UTF-8 text file.
2. Write with Apple Pencil. Under **Learn → Current problem**, set the question you are working on. Assign a **Learning graph topic** to connect related problems across notebooks.
3. With a tutor connection configured, open **Ask**, choose **Circle work**, circle a step, and ask a question. You can keep writing while the reply streams.
4. Close the notebook and open **Learning graph** to revisit the evidence. Choose **Export notebooks to Files** to take the original references, editable ink, handwriting previews, study history, and graph JSON to another device.

## Optional live tutor

Writing, file import, history, and export work offline. Live tutoring requires an operator-funded HTTPS relay. The operator configures the Anthropic credential on the server and issues a tester code. The learner enters the URL and code under **Tutor connection**. [Relay setup](service/README.md)

The relay receives the current question, bounded conversation context, and selected handwriting. With observation enabled, changed ink inside the selected region can be sent about every two minutes during active study. The tutor has a pause control. Provider processing and retention depend on the operator’s provider agreement.

## Development

Use Node.js 22 or later for the relay and JavaScript tests. From the repository root:

```sh
npm ci
npm test
npx playwright install chromium
npm run test:browser
```

Run `bash scripts/verify.sh` with full Xcode selected for Swift core tests and a simulator build. On an Apple silicon Mac, `bash scripts/verify-catalyst.sh` exercises native ink recovery, PDF and tutor continuity, and export with synthetic data.

**Status:** beta source, version 0.3.2. Native checks use Mac Catalyst, and the relay regression uses a synthetic provider. A signed iPad installation and a funded tutor turn on hardware remain release checks. [Architecture](ARCHITECTURE.md)

## Visual lessons on iPad

Open a notebook page and tap **Demos** beside **Learn**. The included **Find the closest point** lesson runs offline. Draw your prediction on the page, tap **I've drawn my prediction**, then use the video controls or step through the five still frames. Reduce Motion selects still frames by default. Try the follow-up on the same page before comparing your answer. Demo progress travels with the page in a notebook export.

To create another lesson, start with the [authoring skill](.agents/skills/author-demo-video/SKILL.md) and the [rendering skill](skills/demo_video/SKILL.md).
