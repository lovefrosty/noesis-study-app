# Five-student beta acceptance

Use the same signed build and relay policy version throughout the pilot. Keep tester observations local. Give each tester an individual private tutor invitation. A forwarded installation link alone grants no tutor budget.

## Release setup

1. Run the checks in the README and verify the candidate archive. Review [the native reference screens](reference-screens.md) for first launch, writing, selected work, a pending reply and return to a notebook. To regenerate all four viewport profiles, set `NOESIS_QA_SCREENSHOTS` to an empty output directory when running `bash scripts/verify-catalyst.sh`. These are Catalyst captures from synthetic notebooks.
2. Configure the funded HTTPS relay, persistent ledger, daily call limit, per-tester and pilot budgets and conservative reservations. Enroll one real iPad. Confirm that a text request and hosted voice debit the expected tester. Revoke that access and confirm the next call fails. [Operator instructions](../service/README.md)
3. Sign and archive the Noesis scheme with the intended Apple team. In App Store Connect, provide a feedback email, beta description, reviewer access and testing instructions. Use an external TestFlight group capped at five. Once Apple provides the public invitation, set the Release build setting `NOESIS_TESTFLIGHT_JOIN_URL` to the URL and archive the next build with an incremented build number; the Info.plist reads this setting for in-app sharing. Verify the installed build opens the intended TestFlight group. [Apple TestFlight](https://developer.apple.com/testflight/)
4. On a physical iPad open the same inserted practice page from the existing library or restore its editable backup. Make two Pencil strokes, circle just the second, and ask for a hint with Speak replies on. Write a third stroke while the reply plays. Interrupt playback, return to the page offline, and check all three strokes, the crop and the original page identity. Grant microphone access only when testing voice features.

## Uncoached task

Give each student their installer, private tutor enrollment and this task: “Open a handout from your course. Write one step and ask for a hint about the part you’re unsure of. Keep writing while it answers. Tomorrow, return to that problem.”

Measure from first launch to the first relevant hint. Record the first hesitation and intervention, whether the right part of the page was sent, and whether the student returned independently on another day. Ask the returning student what brought them back. For a student who did not return, ask what they used instead. Use anonymous tester numbers 1–5. Leave missing observations blank.

| Tester | Minutes to relevant hint | First hesitation or intervention | Independent next-day return / why |
| --- | --- | --- | --- |
| 1 | | | |
| 2 | | | |
| 3 | | | |
| 4 | | | |
| 5 | | | |

## Decision to widen access

Require four of five to import their own handout and get a relevant hint on a circled step in ten minutes without coaching. On the same iPad test both orientations, narrow Split View, large text, Reduce Motion and VoiceOver. Check the order from the current problem to Ask, Change selection, Stop and back to writing.

Run `node Tests/policy-replay.mjs` to print the fixed cases and human grading rubric. Replay a hint, ambiguous ink, an explicit solution, a stale selection, an interrupted spoken reply and a later unaided attempt. Require every automated boundary check to pass. Have a subject reviewer grade the math, the help level and the usefulness of each reply.

Send one previewed PDF to a recipient without Noesis and inspect the file. Restore a different editable backup and add a stroke. Block wider distribution for lost ink, a reply attached to the wrong page, or private tutor/history material in the shared PDF. Record the pilot results before making a public claim about usability or retention.


## 0.5.1 integration check

A real OpenAI Responses call read the number seventeen from a synthetic JPEG and returned the selected page and crop digest. OpenAI speech synthesized the reply. The running private Mac endpoint also accepted its existing invitation, answered the synthetic image question and returned a decodable MP3. The native UI passed the dock, float, ink continuity, formula receipt and visual-help checks with fixture transport. An independent Catalyst network check timed out resolving the Mac’s local hostname during pairing. Check the iPad’s Local Network permission and complete one turn on hardware before marking native pairing verified.
