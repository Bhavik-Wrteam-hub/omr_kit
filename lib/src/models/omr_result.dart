import 'dart:math' as math;
import 'dart:ui' show Offset, Size;

import 'package:flutter/foundation.dart';

import 'omr_template.dart';

/// What was found in a group of bubbles, such as the options of a question.
enum OmrAnswerStatus {
  /// Exactly one bubble is filled.
  filled,

  /// No bubble is filled.
  blank,

  /// Two or more bubbles are clearly filled.
  multiple,

  /// At least one bubble is neither clearly filled nor clearly empty, or part
  /// of the group could not be seen. A person has to decide.
  unclear,
}

/// Measurement of a single printed bubble.
@immutable
class OmrBubble {
  /// Creates a bubble measurement.
  const OmrBubble({
    required this.label,
    required this.fill,
    required this.pagePosition,
    required this.imagePosition,
    required this.radius,
    this.visible = true,
  });

  /// Text of the bubble, such as `A` or `7`.
  final String label;

  /// How full the bubble is compared with the other bubbles on this sheet.
  /// 0 looks like a typical empty bubble, 1 like a typical filled one.
  final double fill;

  /// Centre on the straightened page, as a fraction of its width and height.
  final Offset pagePosition;

  /// Centre in the scanned photo, in pixels of the upright photo.
  final Offset imagePosition;

  /// Radius as a fraction of the page width.
  final double radius;

  /// Whether the printed bubble could be seen. False when it is hidden, for
  /// example by glare or a finger.
  final bool visible;
}

/// Reading of a group of bubbles of which normally one is filled.
@immutable
class OmrReading {
  /// Creates a reading.
  const OmrReading({
    required this.status,
    required this.selected,
    required this.bubbles,
    required this.confidence,
    this.reviewed = false,
  });

  /// What was found.
  final OmrAnswerStatus status;

  /// Zero-based indexes of the clearly filled bubbles, in order.
  ///
  /// When [status] is [OmrAnswerStatus.unclear] this is only what could be
  /// established, not the answer.
  final List<int> selected;

  /// Every bubble of the group with its fill value.
  final List<OmrBubble> bubbles;

  /// How far the fill values are from the decision limits, from 0 to 1.
  ///
  /// 1 means every bubble is as empty or as full as expected. This is a
  /// measure of clarity, not a probability of being correct.
  final double confidence;

  /// Whether a person set this value instead of the scanner.
  final bool reviewed;

  /// Fill value of every bubble, in order.
  List<double> get fillValues => [for (final b in bubbles) b.fill];

  /// Labels of the filled bubbles, for example `B`, `AC` or an empty string.
  String get text => [for (final i in selected) bubbles[i].label].join();

  /// Whether a person still has to look at this reading.
  bool get needsReview => status == OmrAnswerStatus.unclear;

  /// Returns the reading a person decided on.
  ///
  /// An empty [selected] means the student left it blank. Throws a
  /// [RangeError] when an index does not exist.
  OmrReading corrected(Iterable<int> selected) {
    final values = _validated(selected);
    return OmrReading(
      status: _statusFor(values),
      selected: values,
      bubbles: bubbles,
      confidence: 1,
      reviewed: true,
    );
  }

  List<int> _validated(Iterable<int> selected) {
    final values = selected.toSet().toList()..sort();
    for (final i in values) {
      RangeError.checkValidIndex(i, bubbles, 'selected');
    }
    return List.unmodifiable(values);
  }

  static OmrAnswerStatus _statusFor(List<int> selected) =>
      switch (selected.length) {
        0 => OmrAnswerStatus.blank,
        1 => OmrAnswerStatus.filled,
        _ => OmrAnswerStatus.multiple,
      };

  @override
  String toString() =>
      'OmrReading(${status.name}${text.isEmpty ? '' : ' $text'}, '
      'confidence: ${confidence.toStringAsFixed(2)})';
}

/// Reading of one question.
@immutable
class OmrAnswer extends OmrReading {
  /// Creates the reading of a question.
  const OmrAnswer({
    required this.question,
    required super.status,
    required super.selected,
    required super.bubbles,
    required super.confidence,
    super.reviewed,
  });

  /// Question number, starting at 1.
  final int question;

  @override
  OmrAnswer corrected(Iterable<int> selected) {
    final values = _validated(selected);
    return OmrAnswer(
      question: question,
      status: OmrReading._statusFor(values),
      selected: values,
      bubbles: bubbles,
      confidence: 1,
      reviewed: true,
    );
  }

  @override
  String toString() =>
      'OmrAnswer(Q$question ${status.name}${text.isEmpty ? '' : ' $text'}, '
      'confidence: ${confidence.toStringAsFixed(2)})';
}

/// One scanned page.
@immutable
class OmrPage {
  /// Creates a scanned page.
  const OmrPage({
    required this.page,
    required this.photoSize,
    required this.verified,
    this.image,
  });

  /// Page number, starting at 1.
  final int page;

  /// Size in pixels of the photo this page was read from.
  final Size photoSize;

  /// Whether the QR code confirmed the template and page number.
  final bool verified;

  /// The straightened page as a JPEG, or null when
  /// `OmrScanConfig.includePageImage` is off.
  final Uint8List? image;
}

/// Everything read from an answer sheet.
@immutable
class OmrResult {
  /// Creates a result. Normally only the scanner does this.
  const OmrResult({
    required this.template,
    required this.pages,
    required this.answers,
    required this.rollDigits,
    required this.setReading,
    required this.testId,
  });

  /// The template the sheet was scanned with.
  final OmrTemplate template;

  /// The scanned pages, in page order.
  final List<OmrPage> pages;

  /// One reading per question on the scanned pages, in question order.
  final List<OmrAnswer> answers;

  /// One reading per roll number digit.
  final List<OmrReading> rollDigits;

  /// Reading of the set column, or null when the template has a single set.
  final OmrReading? setReading;

  /// Test ID from the QR code, or null when the QR code could not be read.
  final String? testId;

  /// The roll number, or null when the sheet has none or any digit is not
  /// exactly one filled bubble. See [rollDigits] for what was found.
  String? get rollNumber {
    if (rollDigits.isEmpty) return null;
    if (rollDigits.any((d) => d.status != OmrAnswerStatus.filled)) return null;
    return [for (final d in rollDigits) d.text].join();
  }

  /// The set letter, or null when it is not exactly one filled bubble.
  /// Always `A` for a template with a single set.
  String? get setCode {
    final reading = setReading;
    if (reading == null) return OmrTemplate.letterFor(0);
    return reading.status == OmrAnswerStatus.filled ? reading.text : null;
  }

  /// Questions a person has to decide.
  List<OmrAnswer> get unclearAnswers => [
    for (final a in answers)
      if (a.needsReview) a,
  ];

  /// Page numbers of the template that have not been scanned.
  List<int> get missingPages {
    final scanned = {for (final p in pages) p.page};
    return [
      for (var p = 1; p <= template.pageCount; p++)
        if (!scanned.contains(p)) p,
    ];
  }

  /// Whether a QR code confirmed the template of every scanned page.
  bool get templateVerified => pages.every((p) => p.verified);

  /// The reading of [question], or null when its page was not scanned.
  OmrAnswer? answerFor(int question) {
    for (final a in answers) {
      if (a.question == question) return a;
    }
    return null;
  }

  /// Returns a copy in which a person set the answer of [question].
  ///
  /// [selected] holds zero-based option indexes; empty means blank. Throws an
  /// [ArgumentError] when the page of the question was not scanned.
  OmrResult withAnswer(int question, Iterable<int> selected) {
    if (answerFor(question) == null) {
      throw ArgumentError.value(question, 'question', 'was not scanned');
    }
    return _copyWith(
      answers: [
        for (final a in answers)
          a.question == question ? a.corrected(selected) : a,
      ],
    );
  }

  /// Returns a copy with the roll number a person read from the sheet.
  ///
  /// Throws an [ArgumentError] unless [rollNumber] has exactly as many digits
  /// as the template.
  OmrResult withRollNumber(String rollNumber) {
    if (rollNumber.length != rollDigits.length ||
        !RegExp(r'^[0-9]*$').hasMatch(rollNumber)) {
      throw ArgumentError.value(
        rollNumber,
        'rollNumber',
        'must have exactly ${rollDigits.length} digits',
      );
    }
    return _copyWith(
      rollDigits: [
        for (var i = 0; i < rollDigits.length; i++)
          rollDigits[i].corrected([int.parse(rollNumber[i])]),
      ],
    );
  }

  /// Returns a copy with the set a person read from the sheet.
  ///
  /// Throws an [ArgumentError] when the template has no such set.
  OmrResult withSet(String setCode) {
    final index = template.setLabels.indexOf(setCode);
    if (index < 0) {
      throw ArgumentError.value(
        setCode,
        'setCode',
        'must be one of ${template.setLabels.join(', ')}',
      );
    }
    return _copyWith(setReading: setReading?.corrected([index]));
  }

  /// Returns a copy with the test ID a person read from the sheet.
  ///
  /// Use it when the QR code is damaged. It confirms that the sheet belongs to
  /// this template, so [templateVerified] becomes true.
  OmrResult withTestId(String testId) => _copyWith(
    testId: testId,
    pages: [
      for (final p in pages)
        OmrPage(
          page: p.page,
          photoSize: p.photoSize,
          verified: true,
          image: p.image,
        ),
    ],
  );

  /// Combines the pages of one student's sheet.
  ///
  /// The roll number and set are printed on every page. Where two pages
  /// disagree, the combined reading becomes unclear instead of picking one.
  ///
  /// Throws an [ArgumentError] when the list is empty, a page occurs twice, or
  /// the pages belong to different templates or tests.
  static OmrResult merge(List<OmrResult> results) {
    if (results.isEmpty) {
      throw ArgumentError.value(results, 'results', 'must not be empty');
    }
    results = [...results]
      ..sort((a, b) => a.pages.first.page.compareTo(b.pages.first.page));
    final first = results.first;
    final pages = [for (final r in results) ...r.pages]
      ..sort((a, b) => a.page.compareTo(b.page));
    if ({for (final p in pages) p.page}.length != pages.length) {
      throw ArgumentError('The same page was scanned more than once.');
    }
    final testIds = {for (final r in results) ?r.testId};
    if (testIds.length > 1) {
      throw ArgumentError('The pages belong to different tests: $testIds.');
    }
    for (final r in results) {
      if (r.template != first.template) {
        throw ArgumentError('The pages belong to different templates.');
      }
    }
    final setReadings = [for (final r in results) ?r.setReading];
    final answers = [for (final r in results) ...r.answers]
      ..sort((a, b) => a.question.compareTo(b.question));
    return OmrResult(
      template: first.template,
      pages: List.unmodifiable(pages),
      answers: List.unmodifiable(answers),
      rollDigits: List.unmodifiable([
        for (var i = 0; i < first.rollDigits.length; i++)
          _agree([for (final r in results) r.rollDigits[i]]),
      ]),
      setReading: setReadings.isEmpty ? null : _agree(setReadings),
      testId: testIds.isEmpty ? null : testIds.single,
    );
  }

  static OmrReading _agree(List<OmrReading> readings) {
    final first = readings.first;
    final same = readings.every(
      (r) => r.status == first.status && listEquals(r.selected, first.selected),
    );
    // Always keep the bubbles of the first page, so that their positions
    // belong to a known photo.
    return OmrReading(
      status: same ? first.status : OmrAnswerStatus.unclear,
      selected: same ? first.selected : const [],
      bubbles: first.bubbles,
      confidence: same ? readings.map((r) => r.confidence).reduce(math.min) : 0,
      reviewed: same && readings.every((r) => r.reviewed),
    );
  }

  OmrResult _copyWith({
    List<OmrAnswer>? answers,
    List<OmrReading>? rollDigits,
    OmrReading? setReading,
    List<OmrPage>? pages,
    String? testId,
  }) => OmrResult(
    template: template,
    pages: List.unmodifiable(pages ?? this.pages),
    answers: List.unmodifiable(answers ?? this.answers),
    rollDigits: List.unmodifiable(rollDigits ?? this.rollDigits),
    setReading: setReading ?? this.setReading,
    testId: testId ?? this.testId,
  );

  @override
  String toString() =>
      'OmrResult(test: $testId, roll: $rollNumber, set: $setCode, '
      '${answers.length} answers, ${unclearAnswers.length} unclear)';
}
