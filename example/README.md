# omr_kit example

Creates an answer sheet, shares the PDF, scans a photo of the filled sheet, lets
you fix unclear answers and shows the score.

```sh
flutter run
```

The first build compiles OpenCV and takes several minutes. See the
[installation notes](../README.md#installation).

- `lib/create_page.dart`: template, PDF and answer key
- `lib/scan_page.dart`: photo, scan, overlay, review and score

No printer at hand? `assets/filled_sheet.jpg` is a filled sheet for the default
settings. `flutter test integration_test` scans it on a device.
