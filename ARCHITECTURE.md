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
  Relay -->|Bounded turn| Provider[Anthropic API]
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

The relay binds to loopback and expects an HTTPS front end. It validates the bearer token against configured hashes, limits concurrent and daily requests per tester, checks attachment size and digest, and streams newline-delimited JSON. Ordinary questions can display partial text. Structured teaching actions use the completed result. The client checks the result’s page and crop identity before recording it. A stale reply is discarded, and a failed request leaves the question and attachment available for retry.

The relay keeps per-process usage counters. Restart resets those counters. Provider billing limits belong on the provider account. Operating the HTTPS front end also requires configuring its logging and buffering. [Deployment details](service/README.md)

## What a graph edge means

A session links to studied problems. Each problem links to its evidence and can link to a learner-named topic. Practice and later reviews point back to the original problem. A judgment can point to the submission it assessed. Reusing a topic joins related problems in the combined graph. A shown solution, a correction after assistance, and an unaided attempt remain different kinds of evidence.

## Verification boundaries

Swift core tests cover portable data and geometry. Mac Catalyst checks exercise native framework interactions and reopen exported evidence. JavaScript tests cover session provenance, observation gating, and authenticated relay streaming. Browser tests drive the bundled tutor UI with a simulated bridge. Actual Pencil contact, device signing, and the learner’s HTTPS connection require an iPad trial.

## Offline visual lessons

The authoring checker validates a declarative shot list against its schema and exact source chunks. The build-time renderer evaluates the Canvas timeline at 30 frames per second and encodes the frames with FFmpeg. The iPad bundle contains reviewed media or an original bundled example, static beat images, prompts and captions. The player runs without the authoring toolchain or a tutor service.

StudyWorkspace keeps the Demos web view beside the existing PencilKit controller. A dedicated script-message handler checks the bundled page URL and accepts only progress reads and ordered phase updates. The page's study folder stores demo-progress.json, which the existing notebook export copies alongside the ink. These flags record the learner's progress through a demonstration and carry no mastery score.
