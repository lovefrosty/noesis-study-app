# Study workflow reference screens

These are captures of the candidate’s native controllers running on Mac Catalyst with synthetic ink and a simulated tutor. The four profiles exercise 1024 × 768, 768 × 1024, 375 × 768, and 1024 × 768 with the accessibility text-size trait. Select an image to inspect it at full size. Physical Pencil, VoiceOver and next-day student use are separate pilot checks.

## First launch

Can someone open their own handout without enrolling?

| Landscape | Portrait | Narrow Split View | Large text |
| --- | --- | --- | --- |
| [![First launch in landscape](screens/landscape/01-first-launch.png)](screens/landscape/01-first-launch.png) | [![First launch in portrait](screens/portrait/01-first-launch.png)](screens/portrait/01-first-launch.png) | [![First launch in narrow](screens/narrow/01-first-launch.png)](screens/narrow/01-first-launch.png) | [![First launch in large-type](screens/large-type/01-first-launch.png)](screens/large-type/01-first-launch.png) |

## Writing

Are the reference and the writing page both usable?

| Landscape | Portrait | Narrow Split View | Large text |
| --- | --- | --- | --- |
| [![Writing in landscape](screens/landscape/02-writing.png)](screens/landscape/02-writing.png) | [![Writing in portrait](screens/portrait/02-writing.png)](screens/portrait/02-writing.png) | [![Writing in narrow](screens/narrow/02-writing.png)](screens/narrow/02-writing.png) | [![Writing in large-type](screens/large-type/02-writing.png)](screens/large-type/02-writing.png) |

## Selected work

Can someone tell what is attached and change the selection?

| Landscape | Portrait | Narrow Split View | Large text |
| --- | --- | --- | --- |
| [![Selected work in landscape](screens/landscape/03-selected-step.png)](screens/landscape/03-selected-step.png) | [![Selected work in portrait](screens/portrait/03-selected-step.png)](screens/portrait/03-selected-step.png) | [![Selected work in narrow](screens/narrow/03-selected-step.png)](screens/narrow/03-selected-step.png) | [![Selected work in large-type](screens/large-type/03-selected-step.png)](screens/large-type/03-selected-step.png) |

## Tutor replying

Does the dock stay clear of the third stroke while the tutor answers? Does Float keep the same question and selection?

| Landscape | Portrait | Narrow Split View | Large text |
| --- | --- | --- | --- |
| [![Tutor replying in landscape](screens/landscape/04-answer-in-progress.png)](screens/landscape/04-answer-in-progress.png) | [![Tutor replying in portrait](screens/portrait/04-answer-in-progress.png)](screens/portrait/04-answer-in-progress.png) | [![Tutor replying in narrow](screens/narrow/04-answer-in-progress.png)](screens/narrow/04-answer-in-progress.png) | [![Tutor replying in large-type](screens/large-type/04-answer-in-progress.png)](screens/large-type/04-answer-in-progress.png) |

## Returning

Does the home card identify the notebook and its last problem?

| Landscape | Portrait | Narrow Split View | Large text |
| --- | --- | --- | --- |
| [![Returning in landscape](screens/landscape/05-returning.png)](screens/landscape/05-returning.png) | [![Returning in portrait](screens/portrait/05-returning.png)](screens/portrait/05-returning.png) | [![Returning in narrow](screens/narrow/05-returning.png)](screens/narrow/05-returning.png) | [![Returning in large-type](screens/large-type/05-returning.png)](screens/large-type/05-returning.png) |

## Geometry walkthrough

| Step | Native screen | What to check |
| --- | --- | --- |
| 1. Open a handout or sample | [Library](screens/landscape/01-first-launch.png) | The primary action opens a file. The sample and previous notebook share the same location. |
| 2. Write a prediction | [Notebook](screens/landscape/08-projection-workspace.png) | The imported coordinate diagram, editable ink and tutor draft remain visible. |
| 3. Inspect the lesson | [Docked lesson](screens/landscape/09-projection-preview.png) | Expanding preserves the same player. Reduced Motion offers still frames. |
| 4. Revisit the evidence | [Learning graph](screens/landscape/12-learning-evidence.png) | Each visible connection has a labeled row. At accessibility text sizes the list carries all connections. |

The desktop walkthrough opens these screens at three iPad sizes and includes the interactive player. Native capture tests also exercise accessibility text size, local export and restore, plus a new notebook with an empty reference pane.

### Design checks

The shell uses midnight blue `#0D182E` and the light mid-grey accent `#C6CFDF`. Accent text on the shell measures 11.28:1. Light primary text `#F5F7FC` measures 16.50:1. The accent on the lighter blue panels measures 9.51:1. These pairs exceed the 4.5:1 minimum for normal text. [WCAG contrast guidance](https://www.w3.org/WAI/WCAG22/Understanding/contrast-minimum.html)

The reference, writing surface and dock share the available space on wider windows. In narrow Split View the dock moves below the notebook. Frequent controls stay within reach and secondary actions live in menus. [Apple iPad design guidance](https://developer.apple.com/design/human-interface-guidelines/designing-for-ipados) · [Apple toolbar guidance](https://developer.apple.com/design/human-interface-guidelines/toolbars)
