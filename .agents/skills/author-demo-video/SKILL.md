---
name: author-demo-video
description: Author a source-backed, five-beat animation for Noesis. Use when a learner needs to see a change, a construction, or two contrasting outcomes.
---

# Author a visual lesson

Start from skills/demo_video/closest-point.json and its adjacent fixture. Read skills/demo_video/schemas/shot_list.v1.schema.json before introducing a primitive or a motion. Select one source-backed mechanism a student can predict and one plausible competing explanation.

1. Write the prediction and a follow-up with different inputs. Work both independently. Keep answers out of the poster, prediction, and accessible description of the opening frame.
2. Put each supported claim beside an exact source span. Record its package, chunk ID, hash and review state. Use the existing vault for course material. For original public teaching material, author and include a small reproducible source fixture.
3. Draw five beats in order. The hook asks the question. Setup names the parts. The mechanism changes one thing visibly. The contrast draws the alternative and shows how to tell it apart. The close states the rule the student can transfer.
4. Assign a unique ID to each element. Carry it explicitly between shots. Schedule all motions inside the beat and leave space for labels at both ends of each motion. Use line style or labels as well as color. Write a plain-language caption that also works in the still-frame reader.
5. Run the checker from the repository root. Use --fill on a working copy to populate pending provenance fields. Review any change in quoted text before accepting new hashes. Keep review and publication decisions with the reviewer.
6. Hand the shot list, source directory, unresolved questions and exact checker command to the render skill. Its worked example includes the render command and the iPad acceptance test.

When tutoring, offer a matching bundled demo on request. Ask the learner to mark the prediction on the current page. After playback, ask the transfer question and wait for an attempt. Watching alone supplies no evidence of independent recall.
