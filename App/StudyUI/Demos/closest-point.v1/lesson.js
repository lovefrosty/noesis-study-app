window.demoLessons.push({
  "id": "closest-point.v1",
  "title": "Find the closest point",
  "prediction": "Sketch P = (3, 4). Where on the horizontal axis would you place the closest point?",
  "transfer": "Now use P = (−2, 5). Mark its closest point on the horizontal axis and label the distance.",
  "answer": "The foot is (−2, 0). The vertical distance is 5. Every other point adds a horizontal displacement.",
  "beats": [
    {
      "name": "hook",
      "caption": "P is at (3, 4). Which point on the horizontal axis is closest?",
      "start": 0,
      "still": "s1.png",
      "claims": [
        "noesis:claim:64814f26383456c0b5a235b4"
      ]
    },
    {
      "name": "setup",
      "caption": "Q moves along the axis from (0, 0) to (5, 0). Its height stays zero.",
      "start": 3,
      "still": "s2.png",
      "claims": [
        "noesis:claim:64814f26383456c0b5a235b4"
      ]
    },
    {
      "name": "mechanism",
      "caption": "Q slides to (3, 0). The vertical segment from P to Q has length 4.",
      "start": 8,
      "still": "s3.png",
      "claims": [
        "noesis:claim:953c9bd31ac87b554c64ace9"
      ]
    },
    {
      "name": "contrast",
      "caption": "The dashed diagonal to the origin measures 5. The vertical segment measures 4.",
      "start": 15,
      "still": "s4.png",
      "claims": [
        "noesis:claim:2e3ca28256eda0e13ec9fc2f"
      ]
    },
    {
      "name": "close",
      "caption": "The closest point is (3, 0). Moving sideways adds squared distance.",
      "start": 20,
      "still": "s5.png",
      "claims": [
        "noesis:claim:953c9bd31ac87b554c64ace9",
        "noesis:claim:2e3ca28256eda0e13ec9fc2f"
      ]
    }
  ]
});
