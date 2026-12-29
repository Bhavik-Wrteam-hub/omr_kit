## 0.1.0

First release.

- `OmrTemplate`: sheets with 1 to 200 questions, 2 to 5 options, roll number
  and sets.
- `OmrSheetGenerator`: printable A4 PDF with corner markers and a QR code, on
  several pages when needed.
- `OmrScanner`: reads photos in a background isolate, corrects rotation,
  perspective, shadows and moderately curled paper, and reports unclear bubbles
  instead of guessing.
- `OmrScorer`: negative marks, policies for double marks, provisional scores.
- `OmrResultOverlay` and `OmrReviewWidget`.
- `OmrAiProvider`: optional interface to your own AI backend, with validation
  and teacher approval.
