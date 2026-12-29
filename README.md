# OMR scanner and answer sheet generator for Flutter

[![pub package](https://img.shields.io/pub/v/omr_kit?color=2e7d32)](https://pub.dev/packages/omr_kit)
[![Platforms: Android and iOS](https://img.shields.io/badge/platforms-Android%20%7C%20iOS-2e7d32)](#installation)
[![License: MIT](https://img.shields.io/badge/license-MIT-2e7d32)](https://github.com/Bhavik-Wrteam-hub/omr_kit/blob/main/LICENSE)

![omr_kit for Flutter: a filled OMR answer sheet next to a phone that shows its score](https://raw.githubusercontent.com/Bhavik-Wrteam-hub/omr_kit/main/doc/images/flutter-omr-scanner.jpg)

omr_kit adds **optical mark recognition (OMR)** to your Flutter app. Print bubble
answer sheets, photograph the filled ones, and get every answer, the roll number
and the score. It all runs on the phone, without a server or a scanning machine.

[Quick start](#quick-start) |
[Installation](#installation) |
[Scanning](#scan-bubble-sheets) |
[Scoring](#score-mcq-tests) |
[Widgets](#widgets) |
[FAQ](#faq) |
[Example app](https://github.com/Bhavik-Wrteam-hub/omr_kit/tree/main/example)

## Why omr_kit

- **Works offline.** No server, no account and no cost per scan. Photos stay on
  the device.
- **Needs no special equipment.** Any printer, plain A4 paper, a pencil and a
  phone.
- **Made for phone photos.** Rotation, perspective and shadows are corrected
  before a single bubble is read.
- **Never guesses.** Half-filled or covered bubbles are reported as unclear, and
  the score stays provisional until a person has looked.
- **Knows exam rules.** Negative marking, question paper sets, roll numbers and
  questions with several correct options.
- **Fits into your app.** Use any camera or gallery package. Ready-made widgets
  show the marked sheet and correct unclear answers.

## From photo to score

<table>
  <tr>
    <th width="33%">1. The photo</th>
    <th width="33%">2. Flattened</th>
    <th width="33%">3. Read and scored</th>
  </tr>
  <tr>
    <td align="center"><img src="https://raw.githubusercontent.com/Bhavik-Wrteam-hub/omr_kit/main/doc/screenshots/photo-of-filled-omr-sheet.jpg" width="240" alt="Photo of a filled OMR answer sheet on a desk, tilted and half in shadow"></td>
    <td align="center"><img src="https://raw.githubusercontent.com/Bhavik-Wrteam-hub/omr_kit/main/doc/screenshots/straightened-answer-sheet.jpg" width="240" alt="The same answer sheet, flat and without shadows"></td>
    <td align="center"><img src="https://raw.githubusercontent.com/Bhavik-Wrteam-hub/omr_kit/main/doc/screenshots/marked-answer-sheet.jpg" width="240" alt="The answer sheet with green ticks, red crosses and an orange question mark"></td>
  </tr>
  <tr>
    <td align="center">Tilted, half in shadow.</td>
    <td align="center">Tilt and shadows are gone.</td>
    <td align="center">Green is correct, red is wrong, orange needs a person.</td>
  </tr>
</table>

Picture 1 is a sample made for this page: a sheet from omr_kit on a
computer-generated desk. Pictures 2 and 3 are what omr_kit made of it.

## Quick start

```dart
import 'package:omr_kit/omr_kit.dart';

final template = OmrTemplate.standard(
  questions: 50,
  options: 4,
  rollDigits: 6,
  sets: 4,
);

// 1. Create the sheet. Print, save or share the PDF bytes.
final pdf = await OmrSheetGenerator.generate(
  template,
  title: 'Science Test',
  testId: 'T101',
);

// 2. Scan a photo: the bytes of a JPEG or PNG, for example from image_picker.
final result = await OmrScanner().scan(imageBytes, template: template);
print('${result.testId} ${result.rollNumber} ${result.setCode}');

// 3. Score it.
final score = OmrScorer.score(
  result,
  answerKeys: {'A': keyA, 'B': keyB, 'C': keyC, 'D': keyD},
  correct: 4,
  wrong: -1,
);
print('${score.total} of ${score.maximum}');
if (score.isProvisional) print(score.provisionalReasons);
```

An answer key is one letter per question, `OmrAnswerKey.fromString('ABCD...')`,
or a list when a question has several correct options:
`OmrAnswerKey(['A', 'BC', 'D'])`.

Scan with the same template that created the sheet. Store it with
`template.toJson()` and restore it with `OmrTemplate.fromJson(json)`.

### See it in an app

<p align="center">
  <img src="https://raw.githubusercontent.com/Bhavik-Wrteam-hub/omr_kit/main/doc/images/omr-scanner-app-demo.gif" width="280" alt="Flutter OMR scanner app: create a sheet, scan the photo, review one unclear answer, see the final score">
</p>

The [example app](https://github.com/Bhavik-Wrteam-hub/omr_kit/tree/main/example)
creates a sheet, shares the PDF, scans a photo, lets you settle unclear answers
and shows the score. It comes with a sample photo, so you can try it without a
printer.

## Printable answer sheets

![Four printable OMR answer sheets with 30, 60, 100 and 200 questions](https://raw.githubusercontent.com/Bhavik-Wrteam-hub/omr_kit/main/doc/images/printable-omr-answer-sheets.jpg)

`OmrSheetGenerator` draws an A4 PDF for any `OmrTemplate`:

- 1 to 200 questions with 2 to 5 options each
- a roll number with up to 12 digits, or none
- up to 8 question paper sets
- a title and test ID in any script, such as Hindi or Arabic
- a QR code with the test ID and page, so your app knows which sheet it sees
- more pages when the bubbles would get too small to scan

## Installation

```sh
flutter pub add omr_kit
```

Requires Flutter 3.38 and Dart 3.10 or newer.

omr_kit uses OpenCV through [dartcv4](https://pub.dev/packages/dartcv4), which
**compiles OpenCV the first time you build your app**. That needs an internet
connection, CMake and Ninja, and takes several minutes. Later builds reuse the
result. OpenCV adds about 9 MB per CPU architecture to your app.

Install the tools, for example with `brew install cmake ninja` on a Mac. Or
reuse the ones from the Android SDK (SDK Manager > SDK Tools > CMake) by adding
this to the `pubspec.yaml` **of your app**:

```yaml
hooks:
  user_defines:
    dartcv4:
      prefer_android_cmake: true
      prefer_android_ninja: true
      ios:
        generator: Ninja
```

The `generator` line avoids a code signing error of older CMake versions with
current Xcode versions.

omr_kit has no camera dependency. Use `image_picker`, `camera` or anything else
that gives you image bytes, and add the permissions which that package needs.

## Scan bubble sheets

`OmrScanner().scan(...)` works in a background isolate, so your app stays
responsive.

### Errors

It throws an `OmrException` when the photo cannot be used:

```dart
try {
  final result = await OmrScanner().scan(imageBytes, template: template);
} on OmrException catch (e) {
  final message = switch (e.code) {
    OmrErrorCode.markersNotFound => 'Show all four corner squares.',
    OmrErrorCode.imageBlurred => 'Hold still and focus.',
    OmrErrorCode.wrongTemplate => 'This sheet belongs to another test.',
    OmrErrorCode.invalidImage => 'This image cannot be read.',
  };
}
```

### Results

Each answer has a status, the filled options, a confidence from 0 to 1 and the
fill value of every bubble:

| Status | Meaning |
| --- | --- |
| `filled` | One bubble is filled. |
| `blank` | No bubble is filled. |
| `multiple` | More than one bubble is filled. |
| `unclear` | A bubble is half filled, covered or hard to see. A person must look. |

`result.unclearAnswers` lists what needs review. `rollNumber`, `setCode` and
`testId` are null when they could not be read completely.

The QR code tells the scanner which template and page it sees. If the code is
unreadable, `result.templateVerified` is false and the score is provisional.

### Several pages

Sheets with many questions get several pages, see `template.pageCount`. The roll
number is on every page. Scan them in any order:

```dart
final result = await OmrScanner().scanPages(photos, template: template);
```

Or scan one by one and combine them with `OmrResult.merge([first, second])`.
Until all pages are there, `result.missingPages` lists the others and the score
is provisional.

### Better photos

- Lay the sheet flat and photograph it from above.
- Keep all four corner squares in the picture and let the sheet fill most of it.
- Fill bubbles completely with a dark pen or pencil.
- Print at 100% or "fit to page". Do not stretch the page.

### Settings

```dart
final scanner = OmrScanner(
  config: const OmrScanConfig(filledAbove: 0.75, blankBelow: 0.15),
);
```

Fill values are relative to the sheet: 0 is a typical empty bubble, 1 a typical
filled one. Everything between the two limits is unclear, so a wider range means
fewer mistakes and more review. The defaults are 0.7 and 0.2.

## Score MCQ tests

`OmrScorer.score(...)` adds up the marks for correct, wrong and blank answers.
`multipleAnswerPolicy` decides about double marks:

| Policy | A question with more than one filled bubble |
| --- | --- |
| `wrong` (default) | is wrong and gets the negative marks. |
| `ignore` | counts as blank. |
| `review` | needs review and makes the score provisional. |
| `exactMatch` | is correct if exactly the options of the key are filled. |

`OmrScore` has the totals, `correctCount`, `wrongCount`, `blankCount`,
`needsReviewCount` and the outcome of every question. Questions that need review
get no marks until a person has decided.

## Widgets

`OmrResultOverlay` shows the sheet with green, red and orange marks:

```dart
OmrResultOverlay(result: result, score: score)
```

`OmrReviewWidget` lists everything the scanner was not sure about, with a
close-up of the sheet. One tap settles a question:

<p align="center">
  <img src="https://raw.githubusercontent.com/Bhavik-Wrteam-hub/omr_kit/main/doc/screenshots/review-unclear-answer.jpg" width="480" alt="Review card for question 37: a close-up of a half-filled bubble with buttons A, B, C, D and Blank">
</p>

```dart
OmrReviewWidget(
  result: result,
  onChanged: (corrected) => setState(() => result = corrected),
)
```

It is a scrolling list, so give it a limited height, for example a page of its
own. Score the corrected result again to update the marks.

The labels are in English. To build your own review screen, use
`result.withAnswer`, `withRollNumber`, `withSet` and `withTestId`.

## Optional: AI

omr_kit contains no AI service. If you want to use one, implement
`OmrAiProvider` to generate questions, suggest an answer key, explain a result or
create a practice test.

**Call your own backend and let it talk to the AI service. Never put the API key
of an AI service in an app.** Anyone can extract it.

```dart
final assistant = OmrAiAssistant(MyBackendProvider());

final questions = await assistant.generateQuestions(
  OmrAiQuestionRequest(topic: 'Photosynthesis', count: 10),
);

// A teacher approves or corrects every suggested answer.
var draft = await assistant.suggestAnswerKey(questions);
draft = draft.approve(1);
draft = draft.approve(2, letters: 'C');
// ...
if (draft.isApproved) key = draft.toAnswerKey();
```

- AI never reads bubbles and never calculates scores.
- `OmrAiAssistant` checks the form of every answer and throws an
  `OmrAiException` for missing options, repeated questions and the like. It
  cannot check facts, so a teacher has to.
- The scorer does not accept a draft that is not fully approved.
- `OmrAiResultSummary` contains no roll number, test ID or photo.

For your tests, `package:omr_kit/testing.dart` has a `MockOmrAiProvider`.

## Accuracy

The tests fill sheets, photograph them with a simulated camera and compare every
reading:

| Photos | Readings | Correct | Unclear | Wrong |
| --- | --- | --- | --- | --- |
| Straight, rotated, tilted | 3258 | 3258 | 0 | 0 |
| Shadows, blur, noise, low resolution | 3258 | 3258 | 0 | 0 |
| Blank, double-marked, pencil | 2534 | 2534 | 0 | 0 |
| Paper curled by 2 to 4 mm | 1448 | 1448 | 0 | 0 |
| PDF rendered by another program | 268 | 268 | 0 | 0 |

**These are synthetic images, not photos of printed sheets.** Printers, phones
and students vary more. Try your own sheets and phones before an exam counts,
and keep a person in the loop for unclear answers.

Run it yourself with `flutter test test/accuracy`.

## FAQ

### Can it scan any OMR sheet?

No, only sheets created by omr_kit. Their corner squares and QR code are what
makes a phone photo readable.

### Does it work without internet?

Yes. Creating, scanning and scoring never use the network. Only the first build
on your computer downloads OpenCV.

### Which camera package do I need?

Any package that returns image bytes. `image_picker` is the quickest way to
start and also converts iPhone photos to JPEG. HEIC files from other sources have
to be converted to JPEG or PNG first.

### Can I use it for surveys and quizzes?

Yes, for anything with up to 200 questions and 2 to 5 options. Leave out the roll
number with `rollDigits: 0` and use the answers without scoring them.

### Does it run on the web or on desktop?

No, on Android and iOS only.

### Can I use it in a commercial app?

Yes, it has the MIT license.

## Limitations

- A4 only. The printed instructions are in English.
- Strongly curled or folded paper is rejected or reported as unclear.
- A double mark counts as double even if the student crossed one out.

## Help and feedback

Did omr_kit misread a sheet, or is something missing?
[Open an issue](https://github.com/Bhavik-Wrteam-hub/omr_kit/issues) and attach
the photo, without the student's name. If the package saves you time, a like on
pub.dev or a star on GitHub helps others find it.

## License

MIT, see [LICENSE](https://github.com/Bhavik-Wrteam-hub/omr_kit/blob/main/LICENSE).
