// Internal to the package, so members are documented only where it helps.
// ignore_for_file: public_member_api_docs

import 'dart:math' as math;

import '../models/omr_template.dart';

/// Page geometry shared by the generator and the scanner.
///
/// All values are millimetres on an A4 page, measured from the top left
/// corner. Changing any of them changes where bubbles are printed, so
/// [OmrTemplate.currentLayoutVersion] must be increased at the same time.
abstract final class SheetMetrics {
  static const double pageWidth = 210;
  static const double pageHeight = 297;

  /// Outer side length of a corner marker.
  static const double markerSize = 8;

  /// Side length of the white hole in the three hollow markers.
  static const double markerHole = 3.6;

  /// Distance of a marker centre from the nearest page edges.
  static const double markerInset = 12;

  /// Marker centres clockwise from the top left. The top left marker is solid,
  /// the other three are hollow, which tells the scanner which way is up.
  static const List<(double, double)> markers = [
    (markerInset, markerInset),
    (pageWidth - markerInset, markerInset),
    (pageWidth - markerInset, pageHeight - markerInset),
    (markerInset, pageHeight - markerInset),
  ];

  /// QR version used on every sheet. A fixed version keeps the module grid
  /// known to the scanner.
  static const int qrVersion = 4;

  /// Modules per side of a QR code of version [qrVersion].
  static const int qrModules = 17 + 4 * qrVersion;

  static const double qrLeft = 163;
  static const double qrTop = 8;
  static const double qrSize = 25;

  /// Horizontal range available for bubbles.
  static const double contentLeft = 14;
  static const double contentRight = 196;

  /// Top of the first section below the header.
  static const double bodyTop = 37;

  /// Lowest point of any bubble. Leaves a quiet area above the markers.
  static const double bodyBottom = 277;

  /// Roll number and set bubbles.
  static const double idDiameter = 4.6;
  static const double idPitchX = 6.4;
  static const double idPitchY = 5.7;
  static const double idFirstRow = bodyTop + 15;

  /// Top of the questions when the roll number or set section is printed.
  static const double questionsTopWithId = idFirstRow + 9 * idPitchY + 8;

  /// Question bubble sizes, from preferred to smallest acceptable.
  static const double maxDiameter = 5.2;
  static const double minDiameter = 4.2;
  static const double diameterStep = 0.2;

  /// Room for the question number left of the first bubble.
  static const double numberWidth = 8.4;

  /// Extra vertical space after every fifth question.
  static const double groupGap = 1.4;

  static const double minGutter = 4;
  static const double maxGutter = 14;

  static double pitchXFor(double diameter) => diameter + 1.5;
  static double pitchYFor(double diameter) => diameter + 1.3;
}

/// Centre and size of one printed bubble, in millimetres.
class BubbleSpot {
  const BubbleSpot(this.x, this.y, this.diameter);

  final double x;
  final double y;
  final double diameter;

  double get radius => diameter / 2;
}

/// The bubbles of one question.
class QuestionRow {
  const QuestionRow(this.question, this.bubbles);

  /// Question number, starting at 1.
  final int question;
  final List<BubbleSpot> bubbles;
}

/// Everything printed on one page that the scanner has to find again.
class PageLayout {
  const PageLayout({
    required this.page,
    required this.pageCount,
    required this.questions,
    required this.rollDigits,
    required this.sets,
  });

  /// Page number, starting at 1.
  final int page;
  final int pageCount;
  final List<QuestionRow> questions;

  /// `rollDigits[column][digit]`, empty when the sheet has no roll number.
  final List<List<BubbleSpot>> rollDigits;

  /// One bubble per set, empty when the sheet has a single set.
  final List<BubbleSpot> sets;

  /// Every bubble on the page, in reading groups.
  Iterable<List<BubbleSpot>> get groups sync* {
    yield* rollDigits;
    if (sets.isNotEmpty) yield sets;
    for (final row in questions) {
      yield row.bubbles;
    }
  }
}

/// Deterministic bubble positions for a template.
class SheetLayout {
  SheetLayout._(this.template, this.diameter, this.pages);

  final OmrTemplate template;

  /// Diameter of the question bubbles.
  final double diameter;
  final List<PageLayout> pages;

  static final Map<OmrTemplate, SheetLayout> _cache = {};

  /// Returns the layout for [template]. Layouts are immutable and cached.
  factory SheetLayout.of(OmrTemplate template) {
    final cached = _cache[template];
    if (cached != null) return cached;
    if (_cache.length > 32) _cache.clear();
    return _cache[template] = SheetLayout._build(template);
  }

  factory SheetLayout._build(OmrTemplate template) {
    final hasId = template.rollDigits > 0 || template.sets > 1;
    final top = hasId ? SheetMetrics.questionsTopWithId : SheetMetrics.bodyTop;

    // Use as few pages as the smallest acceptable bubble allows, then the
    // largest bubble that still fits on that many pages.
    final smallest = _Grid(SheetMetrics.minDiameter, template.options, top);
    final pageCount = (template.questions / smallest.capacity).ceil();
    var grid = smallest;
    final steps =
        ((SheetMetrics.maxDiameter - SheetMetrics.minDiameter) /
                SheetMetrics.diameterStep)
            .round();
    for (var i = 0; i <= steps; i++) {
      final diameter = SheetMetrics.maxDiameter - i * SheetMetrics.diameterStep;
      final candidate = _Grid(diameter, template.options, top);
      if (candidate.capacity * pageCount >= template.questions) {
        grid = candidate;
        break;
      }
    }

    final perPage = math.min(
      grid.capacity,
      _roundUpToFive((template.questions / pageCount).ceil()),
    );

    final roll = _rollSpots(template);
    final sets = _setSpots(template);
    final pages = <PageLayout>[];
    var next = 1;
    for (var page = 1; page <= pageCount; page++) {
      final count = math.min(perPage, template.questions - next + 1);
      pages.add(
        PageLayout(
          page: page,
          pageCount: pageCount,
          questions: grid.place(firstQuestion: next, count: count),
          rollDigits: roll,
          sets: sets,
        ),
      );
      next += count;
    }
    return SheetLayout._(template, grid.diameter, List.unmodifiable(pages));
  }

  static List<List<BubbleSpot>> _rollSpots(OmrTemplate template) => [
    for (var column = 0; column < template.rollDigits; column++)
      [
        for (var digit = 0; digit < 10; digit++)
          BubbleSpot(
            rollLeft + column * SheetMetrics.idPitchX,
            SheetMetrics.idFirstRow + digit * SheetMetrics.idPitchY,
            SheetMetrics.idDiameter,
          ),
      ],
  ];

  static List<BubbleSpot> _setSpots(OmrTemplate template) {
    if (template.sets < 2) return const [];
    return [
      for (var i = 0; i < template.sets; i++)
        BubbleSpot(
          setLeft(template),
          SheetMetrics.idFirstRow + i * SheetMetrics.idPitchY,
          SheetMetrics.idDiameter,
        ),
    ];
  }

  /// Centre of the first roll number column.
  static const double rollLeft = SheetMetrics.contentLeft + 5;

  /// Centre of the set column.
  static double setLeft(OmrTemplate template) => template.rollDigits == 0
      ? rollLeft
      : rollLeft + (template.rollDigits - 1) * SheetMetrics.idPitchX + 15;
}

int _roundUpToFive(int value) => (value + 4) ~/ 5 * 5;

/// Question columns for one bubble size.
class _Grid {
  _Grid(this.diameter, this.options, this.top)
    : pitchX = SheetMetrics.pitchXFor(diameter),
      pitchY = SheetMetrics.pitchYFor(diameter) {
    columnWidth = SheetMetrics.numberWidth + (options - 1) * pitchX + diameter;
    columns =
        ((_width + SheetMetrics.minGutter) /
                    (columnWidth + SheetMetrics.minGutter) +
                1e-9)
            .floor();
    var count = 0;
    while (_rowY(count) + diameter / 2 <= SheetMetrics.bodyBottom + 1e-9) {
      count++;
    }
    rows = count;
  }

  static const double _width =
      SheetMetrics.contentRight - SheetMetrics.contentLeft;

  final double diameter;
  final int options;
  final double top;
  final double pitchX;
  final double pitchY;
  late final double columnWidth;
  late final int columns;
  late final int rows;

  int get capacity => columns * rows;

  double _rowY(int row) =>
      top + diameter / 2 + row * pitchY + (row ~/ 5) * SheetMetrics.groupGap;

  List<QuestionRow> place({required int firstQuestion, required int count}) {
    final usedColumns = (count / rows).ceil();
    final usedRows = math.min(
      rows,
      _roundUpToFive((count / usedColumns).ceil()),
    );
    final free = _width - usedColumns * columnWidth;
    final gutter = usedColumns == 1
        ? 0.0
        : math.min(SheetMetrics.maxGutter, free / (usedColumns - 1));
    final used = usedColumns * columnWidth + (usedColumns - 1) * gutter;
    final left = SheetMetrics.contentLeft + (_width - used) / 2;
    return List.unmodifiable([
      for (var i = 0; i < count; i++)
        QuestionRow(
          firstQuestion + i,
          List.unmodifiable([
            for (var option = 0; option < options; option++)
              BubbleSpot(
                left +
                    (i ~/ usedRows) * (columnWidth + gutter) +
                    SheetMetrics.numberWidth +
                    diameter / 2 +
                    option * pitchX,
                _rowY(i % usedRows),
                diameter,
              ),
          ]),
        ),
    ]);
  }
}
