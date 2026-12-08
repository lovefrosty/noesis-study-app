# Noesis Study App

Noesis is a local-first iPad study workspace. Read a reference beside a PencilKit notebook, circle a handwritten step, and ask a tutor about it while you keep writing. A learning graph connects problems to topics, original attempts, tutor assistance, corrections, and later reviews.

[![Noesis on iPad with a projection problem, PencilKit diagram and docked tutor](docs/screens/landscape/09-projection-preview.png)](docs/reference-screens.md)

## Present the study workflow

Choose **Try a sample** to open the projection problem in a new library. Sketch the point on the writing page, tap **Ask**, then select **View closest-point animation**. In an existing sample notebook, choose **Reference PDF → Closest-point practice** to revisit it. The tutor stays alongside the page. **Expand** enlarges the lesson and **Collapse** returns to the same position. Find the problem and its recorded visual assistance under **Learning graph** in the library.

For a computer presentation, open the generated **Noesis-Review.html** file. Choose **Present** for a clean walkthrough or **Annotate** to pin feedback. The notebook and graph screens are native captures with synthetic work. The lesson player runs locally with its video, still frames and distance simulation. The file can be shared as an attachment.

To reproduce the walkthrough on an Apple silicon Mac, capture the native screens, then bundle them with the offline lesson.

```sh
NOESIS_QA_SCREENSHOTS="$PWD/dist/review-captures" bash scripts/verify-catalyst.sh
python3 scripts/package-review.py dist/review-captures dist/Noesis-Review.html
```

## Run on an iPad

You need iPadOS 18 or later. For a Home Screen installation, open `Noesis.xcodeproj` in Xcode on a Mac, select your signing team under **Signing & Capabilities**, choose the paired iPad, and run the **Noesis** scheme. Use a bundle identifier available to your team if Xcode prompts you. See [Apple’s device setup guide](https://developer.apple.com/documentation/xcode/running-your-app-on-simulated-or-physical-devices).

To try this candidate in Swift Playground, run `bash scripts/package-playground.sh`, transfer `dist/Noesis-iPad-0.6.0.zip` to the iPad, unzip in Files, then open and run `Noesis.swiftpm`. A standalone installation and Playground have separate local libraries. Use a notebook backup to move between them.

## A first study session

1. Choose **Open a handout** and pick a PDF, image or UTF-8 text file, or tap **Try a sample**. You can start with Apple Pencil offline.
2. Read the reference on the left and write on the right. To name the problem, use **Learn → Current problem**. **Ask → Circle work** shows the region the tutor can see. Keep writing while the answer arrives.
3. Inside **Ask**, choose a hint, a check, an explanation, or the full solution under **Study actions**. Expand **About this reply** to inspect its source and help level. Choose **Explain the formula** to see the relationship, its symbols and why it applies. The **Tools** menu enables the voice, practice and demo shortcuts.
4. Tap **Library** to leave the notebook. **Continue studying** reopens the problem. When a review is due, **Retry a problem** opens a new attempt tied to the original. Open **Learning graph** from the library.

## The live tutor

The beta operator supplies a private invitation for the funded HTTPS tutor. Open **Library actions → Tutor connection → Open private invite…**, check the address and tap **Connect tutor**. Reopen your notebook and ask a question. Provider credentials stay on the service. Each student has a separate allowance. [Relay setup](service/README.md)

A turn sends your question, limited context for the active problem and the selected handwriting when attached. With observation enabled, changed ink in the circled region can prepare a silent hint. A hosted voice sends the requested reply text to the speech service. Device voices play locally. The tutor and hosted voice need internet access.

**Ask** opens a docked tutor beside your notebook, or below it in narrow Split View. Use **Float** for a movable, resizable window and **Dock** to put it back. Your question, crop and reply stay in the same conversation.

For an existing Noesis Mac relay, import its private pairing JSON through **Tutor connection** and allow local network access. Keep the Mac and iPad on the same private Wi-Fi. The iPad validates the Mac certificate against the fingerprint from the invitation. Hosted testers use the HTTPS invitation from their operator.

## Sharing and backup

- **Share this page**, in the writing pane’s ellipsis menu, previews a single PDF containing the paper and its ink, including writing in the margins. Choose **Share PDF** to send it to a PDF reader through the system share sheet.
- **Back up notebooks**, under **Library actions**, saves an editable snapshot to Files. It includes the originals, ink, tutoring history and learning graph. Transfer that folder to your computer. **Restore a backup** imports it into Noesis. Export again to include later work.
- **Invite someone to Noesis** shares the build’s configured public TestFlight URL. Without a configured URL it opens the public releases page. Give each accepted tester their private tutor invitation separately.

## Development

Use Node.js 22 or later for the relay and JavaScript tests. From the repository root:

```sh
npm ci
npm test
npx playwright install chromium
npm run test:browser
```

Run `bash scripts/verify.sh` with full Xcode selected for Swift core tests and a simulator build. On an Apple silicon Mac, `bash scripts/verify-catalyst.sh` exercises native ink recovery, PDF and tutor continuity, and export with synthetic data.

This branch contains the 0.6.0 candidate, build 9. The public release page may list an earlier build. [Architecture](ARCHITECTURE.md) · [Five-tester acceptance guide](docs/beta-acceptance.md)

### Spoken replies on iPad

Enable **Tools → Ask by voice button** for the microphone shortcut. Open **Ask → Study actions**, turn on **Speak replies**, and choose **System voice**, **Gentle**, an installed English voice, or a hosted voice on a speech-enabled relay. The setting applies across notebooks on this iPad. Tap **Ask by voice**, ask the question, and keep writing. It submits once on the recognizer’s final transcript. **Send question** submits the current words immediately. For an editable transcript use **Study actions → Dictate an editable draft**. With a circled step and an empty draft, **Ask about this step** asks in one tap. **Stop speaking** silences the current turn. **Dictate** interrupts playback and opens editable on-device dictation. The optional **Stop when I speak** setting enables microphone speech-activity detection during playback. It stops the reply when you start talking. With it off, listening leaves the microphone off.

With a problem region circled, observation can prepare a hint and a possible question about changed work. Open **Possible question about my work** and tap the question to use the prepared hint. **Hint available** stays silent until selected. Circle a new region to ask about work outside the original selection.

## Visual lessons on iPad

Open **Ask**. When the current problem or conversation concerns closest points or orthogonal projection, tap **View closest-point animation** in the tutor panel. To show the shortcut on any problem, enable **Tools → Animation shortcut**. Tap **Expand** for the full workspace, **Collapse** to return to the panel, or **Hide** to return to the conversation. The included **Find the closest point** lesson runs offline. Draw your prediction on the page, tap **I've drawn my prediction**, then use the video controls or step through the five still frames. Reduce Motion selects still frames by default. Try the follow-up on the same page before comparing your answer. Choose **Simulate the distance** after predicting to move Q and inspect the diagram and distance formula together. Visual help is recorded on the current problem and later independent reviews stay distinct. Demo progress travels with the page in a notebook export.

To create another lesson, start with the [authoring skill](.agents/skills/author-demo-video/SKILL.md) and the [rendering skill](skills/demo_video/SKILL.md).
