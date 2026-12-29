import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker_platform_interface/image_picker_platform_interface.dart';
import 'package:omr_kit/omr_kit.dart';
import 'package:omr_kit_example/main.dart';

/// Returns the sample photo instead of opening the camera.
class _SamplePicker extends ImagePickerPlatform {
  _SamplePicker(this.photo);

  final Uint8List photo;

  @override
  Future<XFile?> getImageFromSource({
    required ImageSource source,
    ImagePickerOptions options = const ImagePickerOptions(),
  }) async => XFile.fromData(photo, mimeType: 'image/jpeg');
}

/// Goes through the whole app with a photo of a filled sheet: 41 correct
/// answers, 5 wrong ones, a double mark, 2 blanks and a half-filled bubble.
Future<void> scanFlow(WidgetTester tester) async {
  await tester.runAsync(() async {
    final data = await rootBundle.load('assets/filled_sheet.jpg');
    ImagePickerPlatform.instance = _SamplePicker(data.buffer.asUint8List());
  });
  await tester.pumpWidget(const ExampleApp());

  final scanButton = find.text('Scan a filled sheet');
  await tester.scrollUntilVisible(
    scanButton,
    200,
    scrollable: find.byType(Scrollable).first,
  );
  await tester.ensureVisible(scanButton);
  await tester.pumpAndSettle();
  await tester.tap(scanButton);
  await tester.pumpAndSettle();
  await tester.tap(find.text('Photo'));

  // The scan runs in a real background isolate.
  final overlay = find.byType(OmrResultOverlay);
  for (var i = 0; i < 100 && overlay.evaluate().isEmpty; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await tester.pump();
  }
  expect(overlay, findsOneWidget);
  expect(find.textContaining('roll number 204817'), findsOneWidget);
  expect(find.text('158 of 200'), findsOneWidget);
  expect(find.textContaining('Provisional'), findsOneWidget);

  await tester.tap(find.text('Review (1)'));
  await tester.pumpAndSettle();
  expect(find.text('Question 37'), findsOneWidget);
  await tester.tap(find.widgetWithText(FilterChip, 'D'));
  await tester.pumpAndSettle();
  expect(find.text('Review (0)'), findsOneWidget);

  await tester.tap(find.text('Sheet'));
  await tester.pumpAndSettle();
  expect(find.text('162 of 200'), findsOneWidget);
  expect(find.textContaining('Provisional'), findsNothing);
}
