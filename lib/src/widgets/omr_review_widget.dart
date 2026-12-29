import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../layout/sheet_layout.dart';
import '../models/omr_result.dart';

/// Lets a person decide everything the scanner could not read for certain:
/// unclear answers, the roll number, the set and a damaged QR code.
///
/// Every entry shows the matching part of the sheet. Entries stay in the list
/// after they were decided, so a mistake can be corrected.
///
/// The widget does not keep the result. Store what [onChanged] delivers and
/// pass it back as [result]:
///
/// ```dart
/// OmrReviewWidget(
///   result: result,
///   onChanged: (r) => setState(() => result = r),
/// )
/// ```
///
/// It is a scrolling list, so it needs a parent with a limited height.
class OmrReviewWidget extends StatefulWidget {
  /// Creates a review list.
  const OmrReviewWidget({
    super.key,
    required this.result,
    required this.onChanged,
    this.padding = const EdgeInsets.all(16),
    this.whenDone = const Padding(
      padding: EdgeInsets.all(24),
      child: Text('Nothing to review.', textAlign: TextAlign.center),
    ),
  });

  /// The scan result to review.
  final OmrResult result;

  /// Called with a corrected copy of [result] after every decision.
  final ValueChanged<OmrResult> onChanged;

  /// Space around the list.
  final EdgeInsetsGeometry padding;

  /// Shown when the scan left nothing to decide.
  final Widget whenDone;

  @override
  State<OmrReviewWidget> createState() => _OmrReviewWidgetState();
}

class _OmrReviewWidgetState extends State<OmrReviewWidget> {
  bool _testId = false;
  bool _set = false;
  bool _roll = false;
  final Set<int> _questions = {};

  /// Identifies the sheet. Page objects are kept by every correction, except
  /// for the one that confirms the test ID.
  List<int> _sheet = const [];

  @override
  void initState() {
    super.initState();
    _collect();
  }

  @override
  void didUpdateWidget(OmrReviewWidget old) {
    super.didUpdateWidget(old);
    _collect();
  }

  void _collect() {
    final result = widget.result;
    final sheet = [
      for (final p in result.pages) ...[
        p.page,
        identityHashCode(p.image ?? p.photoSize),
      ],
    ];
    if (!_sameList(sheet, _sheet)) {
      _sheet = sheet;
      _testId = _set = _roll = false;
      _questions.clear();
    }
    _testId |= !result.templateVerified;
    _set |= result.setCode == null;
    _roll |= result.rollDigits.isNotEmpty && result.rollNumber == null;
    _questions.addAll(result.unclearAnswers.map((a) => a.question));
  }

  static bool _sameList(List<int> a, List<int> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final result = widget.result;
    final questions = _questions.toList()..sort();
    final entries = <Widget Function()>[
      if (_testId) () => _TestIdCard(result, widget.onChanged),
      if (_roll) () => _RollCard(result, widget.onChanged),
      if (_set) () => _setCard(result),
      for (final q in questions)
        if (result.answerFor(q) case final answer?) () => _question(answer),
    ];
    if (entries.isEmpty) return widget.whenDone;
    return ListView.builder(
      padding: widget.padding,
      itemCount: entries.length,
      itemBuilder: (context, index) => entries[index](),
    );
  }

  Widget _question(OmrAnswer answer) => _ReviewCard(
    key: ValueKey('question ${answer.question}'),
    title: 'Question ${answer.question}',
    done: !answer.needsReview,
    image: _imageFor(widget.result, answer.question),
    bubbles: answer.bubbles,
    child: Wrap(
      spacing: 8,
      runSpacing: 4,
      children: [
        for (var i = 0; i < answer.bubbles.length; i++)
          FilterChip(
            label: Text(answer.bubbles[i].label),
            selected: answer.reviewed && answer.selected.contains(i),
            onSelected: (selected) {
              final options = {if (answer.reviewed) ...answer.selected};
              selected ? options.add(i) : options.remove(i);
              _answer(answer, options);
            },
          ),
        FilterChip(
          label: const Text('Blank'),
          selected: answer.reviewed && answer.selected.isEmpty,
          onSelected: (_) => _answer(answer, const {}),
        ),
      ],
    ),
  );

  void _answer(OmrAnswer answer, Set<int> selected) =>
      widget.onChanged(widget.result.withAnswer(answer.question, selected));

  Widget _setCard(OmrResult result) {
    final reading = result.setReading!;
    return _ReviewCard(
      key: const ValueKey('set'),
      title: 'Set',
      done: result.setCode != null,
      image: result.pages.first.image,
      bubbles: reading.bubbles,
      child: Wrap(
        spacing: 8,
        runSpacing: 4,
        children: [
          for (final label in result.template.setLabels)
            ChoiceChip(
              label: Text(label),
              selected: result.setCode == label,
              onSelected: (_) => widget.onChanged(result.withSet(label)),
            ),
        ],
      ),
    );
  }
}

Uint8List? _imageFor(OmrResult result, int question) {
  for (final page in result.pages) {
    if (result.template.questionsOnPage(page.page).contains(question)) {
      return page.image;
    }
  }
  return null;
}

class _RollCard extends StatefulWidget {
  const _RollCard(this.result, this.onChanged);

  final OmrResult result;
  final ValueChanged<OmrResult> onChanged;

  @override
  State<_RollCard> createState() => _RollCardState();
}

class _RollCardState extends State<_RollCard> {
  @override
  Widget build(BuildContext context) {
    final result = widget.result;
    final digits = result.rollDigits;
    final read = [
      for (final d in digits) d.status == OmrAnswerStatus.filled ? d.text : '?',
    ].join();
    return _ReviewCard(
      key: const ValueKey('roll'),
      title: 'Roll number',
      done: result.rollNumber != null,
      image: result.pages.first.image,
      bubbles: [for (final d in digits) ...d.bubbles],
      child: TextFormField(
        initialValue: result.rollNumber,
        keyboardType: TextInputType.number,
        maxLength: digits.length,
        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
        decoration: InputDecoration(
          labelText: 'Roll number (${digits.length} digits)',
          helperText: 'Read from the sheet: $read',
        ),
        onChanged: (text) {
          if (text.length != digits.length) return;
          widget.onChanged(widget.result.withRollNumber(text));
        },
      ),
    );
  }
}

class _TestIdCard extends StatefulWidget {
  const _TestIdCard(this.result, this.onChanged);

  final OmrResult result;
  final ValueChanged<OmrResult> onChanged;

  @override
  State<_TestIdCard> createState() => _TestIdCardState();
}

class _TestIdCardState extends State<_TestIdCard> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.result.testId,
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _ReviewCard(
    key: const ValueKey('test ID'),
    title: 'Test ID',
    done: widget.result.templateVerified,
    image: null,
    bubbles: const [],
    child: Row(
      children: [
        Expanded(
          child: TextField(
            controller: _controller,
            decoration: const InputDecoration(
              labelText: 'Test ID printed on the sheet',
              helperText: 'The QR code could not be read.',
            ),
            onChanged: (_) => setState(() {}),
          ),
        ),
        const SizedBox(width: 12),
        FilledButton(
          onPressed: _controller.text.trim().isEmpty
              ? null
              : () => widget.onChanged(
                  widget.result.withTestId(_controller.text.trim()),
                ),
          child: const Text('Confirm'),
        ),
      ],
    ),
  );
}

class _ReviewCard extends StatelessWidget {
  const _ReviewCard({
    super.key,
    required this.title,
    required this.done,
    required this.image,
    required this.bubbles,
    required this.child,
  });

  final String title;
  final bool done;
  final Uint8List? image;
  final List<OmrBubble> bubbles;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final image = this.image;
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    title,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                Icon(
                  done ? Icons.check_circle : Icons.help,
                  color: done
                      ? const Color(0xFF2E7D32)
                      : const Color(0xFFEF6C00),
                  semanticLabel: done ? 'Decided' : 'Needs review',
                ),
              ],
            ),
            if (image != null && bubbles.isNotEmpty) ...[
              const SizedBox(height: 12),
              _SheetCrop(image: image, bubbles: bubbles),
            ],
            const SizedBox(height: 12),
            child,
          ],
        ),
      ),
    );
  }
}

/// The part of the page around some bubbles.
class _SheetCrop extends StatelessWidget {
  const _SheetCrop({required this.image, required this.bubbles});

  static const double _ratio = SheetMetrics.pageWidth / SheetMetrics.pageHeight;

  final Uint8List image;
  final List<OmrBubble> bubbles;

  @override
  Widget build(BuildContext context) {
    final xs = bubbles.map((b) => b.pagePosition.dx);
    final ys = bubbles.map((b) => b.pagePosition.dy);
    // Fractions of the page. The left side also shows the question number.
    final left = math.max(0.0, xs.reduce(math.min) - 0.07);
    final right = math.min(1.0, xs.reduce(math.max) + 0.03);
    final top = math.max(0.0, ys.reduce(math.min) - 0.016);
    final bottom = math.min(1.0, ys.reduce(math.max) + 0.016);
    final aspect = (right - left) / (bottom - top) * _ratio;
    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: 280, maxWidth: 280 * aspect),
      child: AspectRatio(
        aspectRatio: aspect,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final width = constraints.maxWidth / (right - left);
            final height = width / _ratio;
            return ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: Stack(
                children: [
                  Positioned(
                    left: -left * width,
                    top: -top * height,
                    width: width,
                    height: height,
                    child: Image.memory(
                      image,
                      fit: BoxFit.fill,
                      gaplessPlayback: true,
                      semanticLabel: 'Part of the scanned sheet',
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}
