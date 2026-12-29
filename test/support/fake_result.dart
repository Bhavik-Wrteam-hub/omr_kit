import 'dart:typed_data';
import 'dart:ui' show Offset, Size;

import 'package:omr_kit/omr_kit.dart';
import 'package:omr_kit/src/layout/sheet_layout.dart';

/// Builds a result without scanning, for tests of scoring and widgets.
///
/// [answers] uses letters: `B` is filled, `AC` multiple, an empty string
/// blank and `?` unclear.
OmrResult fakeResult(
  OmrTemplate template,
  List<String> answers, {
  String set = 'A',
  String? roll,
  bool verified = true,
  int page = 1,
  Uint8List? image,
}) {
  final layout = SheetLayout.of(template).pages[page - 1];
  List<OmrBubble> bubbles(List<BubbleSpot> spots, List<String> labels) => [
    for (var i = 0; i < spots.length; i++)
      OmrBubble(
        label: labels[i],
        fill: 0,
        pagePosition: Offset(
          spots[i].x / SheetMetrics.pageWidth,
          spots[i].y / SheetMetrics.pageHeight,
        ),
        imagePosition: Offset(spots[i].x * 10, spots[i].y * 10),
        radius: spots[i].radius / SheetMetrics.pageWidth,
      ),
  ];
  (OmrAnswerStatus, List<int>) parse(String text, List<String> labels) {
    if (text == '?') return (OmrAnswerStatus.unclear, const []);
    final selected = [for (final c in text.split('')) labels.indexOf(c)];
    return (
      switch (selected.length) {
        0 => OmrAnswerStatus.blank,
        1 => OmrAnswerStatus.filled,
        _ => OmrAnswerStatus.multiple,
      },
      selected,
    );
  }

  OmrReading reading(List<BubbleSpot> spots, List<String> labels, String text) {
    final (status, selected) = parse(text, labels);
    return OmrReading(
      status: status,
      selected: selected,
      bubbles: bubbles(spots, labels),
      confidence: 1,
    );
  }

  final digits = [for (var d = 0; d < 10; d++) '$d'];
  final digitTexts = (roll ?? '1' * template.rollDigits).split('');
  return OmrResult(
    template: template,
    testId: verified ? 'T101' : null,
    pages: [
      OmrPage(
        page: page,
        photoSize: const Size(2100, 2970),
        verified: verified,
        image: image,
      ),
    ],
    rollDigits: [
      for (var i = 0; i < layout.rollDigits.length; i++)
        reading(layout.rollDigits[i], digits, digitTexts[i]),
    ],
    setReading: layout.sets.isEmpty
        ? null
        : reading(layout.sets, template.setLabels, set),
    answers: [
      for (final row in layout.questions)
        () {
          final (status, selected) = parse(
            answers[row.question - 1],
            template.optionLabels,
          );
          return OmrAnswer(
            question: row.question,
            status: status,
            selected: selected,
            bubbles: bubbles(row.bubbles, template.optionLabels),
            confidence: 1,
          );
        }(),
    ],
  );
}
