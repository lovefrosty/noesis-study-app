# Architecture

## One study session

The SwiftUI home screen opens a local notebook by stable ID. UIKit hosts the PencilKit board, PDFKit reference pane, and bundled WebKit tutor together. Changing the reference or opening the tutor keeps the writing controller mounted. Each notebook has one expandable board and can contain multiple problems.

```mermaid
flowchart LR
  Files[Files on iPad] --> Reference[Reference pane]
  Pencil[Apple Pencil] --> Board[PencilKit board]
  Board --> Draft[Local ink checkpoint]
  Board -->|Selected crop| Tutor[Study tutor]
  Tutor --> Session[Local session and learning graph]
  Tutor -->|HTTPS| Relay[Owner-operated relay]
  Relay -->|Bounded turn| Provider[Configured tutor provider]
  Provider -->|Stream| Relay
  Relay -->|NDJSON| Tutor
  Reference --> Export[Files export]
  Draft --> Export
  Session --> Export
```

## State and recovery

| State | Owner and format |
| --- | --- |
| Notebook catalog | `LocalLibrary.swift` persists stable IDs and titles in `notebooks.json` under Application Support. |
| Ink | `PencilBoardController.swift` and `DraftStore.swift` checkpoint the PencilKit drawing, coordinates, and source metadata in an atomic recovery file. The board can reopen a matching draft. |
| References | `StudyWorkspace.swift` copies imported originals into the notebook’s reference folder. It keeps a PDF representation for display and saves the reading position separately. |
| Learning history | `App/StudyUI/session.js` defines problems, attempts, help, judgments, and review relationships. The workspace saves the session and its graph together in `session.json`. |
| Tutor credentials | `TutorConnection.swift` stores the service URL and tester code in device-only Keychain storage. The provider credential belongs to the relay host. |

The app excludes its local library directory from OS backup. Export from the home screen creates a copy through the Files picker. The export includes per-notebook records and a combined graph. A nonempty drawing has both a native recovery representation and a PNG preview. Keep an export before removing an installation.

## Tutor request lifecycle

The native host accepts requests from its bundled tutor document, checks the session, problem, and page, and passes the bounded request to the configured HTTPS endpoint. An explicit selection freezes a handwriting crop. Later pen strokes can continue separately. Background observation checks activity, connectivity, changed ink and the selected region. An observation crop is transient.

The relay binds to loopback behind TLS. A funded deployment uses OpenAI for the tutor and optional speech. It validates the bearer token against configured hashes, limits concurrent and daily requests per tester, checks attachment size and digest, and streams newline-delimited JSON. The relay buffers provider output until it passes the shared versioned policy. The client checks complete content, its turn receipt and attachment identity before rendering or speaking. The client checks the result’s page and crop identity before recording it. A stale reply is discarded, and a failed request leaves the question and attachment available for retry.

The funded relay reserves the configured cost of each text or speech request in a persistent SQLite ledger before dispatch. Daily call counts and per-tester and pilot budgets survive restarts. The operator sizes reservations against the selected provider and model. Operating the HTTPS front end also requires configuring its logging and buffering. [Deployment details](service/README.md)

## What a graph edge means

A session links to studied problems. Each problem links to its evidence and can link to a learner-named topic. Practice and later reviews point back to the original problem. A judgment can point to the submission it assessed. Reusing a topic joins related problems in the combined graph. A shown solution, a correction after assistance, and an unaided attempt remain different kinds of evidence.

## Verification boundaries

Swift core tests cover portable data and geometry. Mac Catalyst checks exercise native framework interactions and reopen exported evidence. JavaScript tests cover session provenance, observation gating, and authenticated relay streaming. Browser tests drive the bundled tutor UI with a simulated bridge. Actual Pencil contact, device signing, and the learner’s HTTPS connection require an iPad trial.

Device voices use AVSpeechSynthesizer. Selecting a hosted voice routes only the requested reply text to the funded speech endpoint. UserDefaults stores the playback preference and voice choice. Dictation has priority over playback. The client can start the first sentence from a complete validated frame carrying the expected turn receipt, source page and crop hash. The funded relay buffers provider tokens until validation finishes. The final validated reply supplies the remaining text. Transports that only return complete responses use final-only playback. Stopping, dictating, changing problems, closing the panel and leaving the app invalidate automatic speech for that turn. Only completed study events enter the graph. Quiet observation can prepare a question and hint in memory until the learner requests it or the selected work changes.

Optional hands-free interruption uses the muted input of an Apple voice-processing audio engine during playback. A speech-start event cancels the utterance and its pending continuation. The detector has no audio capture tap and produces no transcript. Dictation remains a separate explicit action.

## Offline visual lessons

The authoring checker validates a declarative shot list against its schema and exact source chunks. The build-time renderer evaluates the Canvas timeline at 30 frames per second and encodes the frames with FFmpeg. The iPad bundle contains reviewed media or an original bundled example, static beat images, prompts and captions. The player runs without the authoring toolchain or a tutor service.

StudyWorkspace hosts a single lesson web view in the tutor panel alongside the conversation. Expanding that panel keeps the reference, PencilKit canvas, composer and video mounted. On short windows the player temporarily uses the conversation area. Hiding the player pauses media. A dedicated script-message handler checks the bundled page URL and accepts only progress reads and ordered phase updates. The page's study folder stores demo-progress.json, which the existing notebook export copies alongside the ink. These flags record the learner's progress through a demonstration and carry no mastery score.


## From a notebook page to a review

Opening a handout copies the source and builds a display PDF in the notebook folder. Home derives its resume card and due review from the local catalog, saved ink and session events. The last-selected notebook preference contains only an identifier. A new user can start with their own file and an empty graph.

The tutor UI and service both use `App/StudyUI/tutor-policy.js`. The learner’s action selects the allowed response. The device freezes the selected evidence for a turn and can attach a short excerpt of selected reference text. Saved events carry the assistance level, skill version, source identifiers and ink revision. The return view can surface a due retry independently of the server. Graph export carries this provenance to the computer. A current notebook export is a transfer snapshot. This candidate has no live cross-device session.

A PDF share renders just the writing page and editable strokes into one flattened document. Library backup serializes the recoverable notebook contents and combined graph. The public invite contains an installation URL. Private enrollment is handled separately in Keychain.

## Tutor panel and visual explanations

One bundled tutor web view serves both docked and floating presentations. The canvas and PDF controller retain their identity through layout changes. An explicit formula request selects the formula policy and stores a reply receipt with the problem and selected work. The closest-point lesson computes its diagram and distance from the same slider value on device. Viewing the mechanism creates a deduplicated visual-help event on the active problem. The event counts as assistance in subsequent checks and is included in the bounded evidence available to the tutor.

The public HTTPS path uses system trust. An owner pairing file may additionally pin a certificate for a local Mac hostname. Redirects are refused and the fingerprint stays in the same device-only Keychain item as the tester credential. Dictation uses Apple's on-device recognizer when available. Hosted speech sends the requested reply text to OpenAI.

To exercise the native transport against a real relay, set `NOESIS_LIVE_INVITE` to the path of a private invite when running `scripts/verify-catalyst.sh`. This optional check sends one synthetic image and one speech request, validates the returned source and decodes the audio without playing it.

## Visual presentation

The SwiftUI library and history views, the UIKit workspace and its PencilKit navigation use the palette in `App/StudyAppearance.swift`. The two bundled WebKit documents have local stylesheets. Midnight blue frames the workspace, silver marks actions and secondary information, and the document and writing surfaces use a light paper background. Screen size determines the tutor placement. Accessibility text sizes use the complete list of graph connections in place of a compact diagram.

The desktop presentation is generated from synthetic native captures. It embeds a copy of the bundled lesson in an isolated frame. Resizing the frame preserves its state. The walkthrough has no tutor service or notebook storage access. Review pins are scoped to one screen and device layout in browser tab history.
