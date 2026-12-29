import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:omr_kit/omr_kit.dart';

/// Step 2: photograph the sheet, review unclear answers and see the score.
class ScanPage extends StatefulWidget {
  const ScanPage({super.key, required this.template, required this.answerKey});

  final OmrTemplate template;
  final OmrAnswerKey answerKey;

  @override
  State<ScanPage> createState() => _ScanPageState();
}

class _ScanPageState extends State<ScanPage> {
  final _picker = ImagePicker();
  OmrResult? _result;
  String? _problem;
  bool _busy = false;

  Future<void> _scan(ImageSource source) async {
    try {
      final file = await _picker.pickImage(source: source);
      if (file == null) return;
      setState(() {
        _busy = true;
        _problem = null;
      });
      final scanned = await OmrScanner().scan(
        await file.readAsBytes(),
        template: widget.template,
      );
      if (!mounted) return;
      final before = _result;
      // Another page of the same sheet is added, anything else starts over.
      final next =
          before != null &&
              before.missingPages.contains(scanned.pages.single.page)
          ? OmrResult.merge([before, scanned])
          : scanned;
      setState(() => _result = next);
    } on OmrException catch (e) {
      _show(switch (e.code) {
        OmrErrorCode.markersNotFound =>
          'Move back until all four corner squares are visible.',
        OmrErrorCode.imageBlurred =>
          'The photo is blurred. Hold still and tap to focus.',
        OmrErrorCode.wrongTemplate =>
          'This sheet belongs to another test, or it is not flat.',
        OmrErrorCode.invalidImage =>
          'This image cannot be read. Try a larger JPEG or PNG.',
      });
    } on ArgumentError catch (e) {
      _show('${e.message}');
    } on Exception catch (e) {
      // For example a missing camera or permission.
      _show('Could not open the image: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _show(String problem) {
    if (mounted) setState(() => _problem = problem);
  }

  @override
  Widget build(BuildContext context) {
    final result = _result;
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Scan'),
          bottom: result == null
              ? null
              : TabBar(
                  tabs: [
                    const Tab(text: 'Sheet'),
                    Tab(text: 'Review (${_open(result)})'),
                  ],
                ),
        ),
        body: Column(
          children: [
            if (_busy) const LinearProgressIndicator(),
            if (_problem case final problem?)
              MaterialBanner(
                content: Text(problem),
                leading: const Icon(Icons.warning_amber),
                actions: [
                  TextButton(
                    onPressed: () => setState(() => _problem = null),
                    child: const Text('OK'),
                  ),
                ],
              ),
            Expanded(
              child: result == null
                  ? const Center(
                      child: Padding(
                        padding: EdgeInsets.all(32),
                        child: Text(
                          'Lay the sheet flat and photograph it from above, '
                          'with all four corner squares visible.',
                          textAlign: TextAlign.center,
                        ),
                      ),
                    )
                  : _resultView(result),
            ),
          ],
        ),
        bottomNavigationBar: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _busy ? null : () => _scan(ImageSource.gallery),
                    icon: const Icon(Icons.photo_library),
                    label: const Text('Pick'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: FilledButton.icon(
                    onPressed: _busy ? null : () => _scan(ImageSource.camera),
                    icon: const Icon(Icons.photo_camera),
                    label: const Text('Photo'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  int _open(OmrResult r) =>
      r.unclearAnswers.length +
      (r.rollNumber == null ? 1 : 0) +
      (r.templateVerified ? 0 : 1);

  Widget _resultView(OmrResult result) {
    final score = OmrScorer.score(
      result,
      answerKeys: {'A': widget.answerKey},
      correct: 4,
      wrong: -1,
    );
    return TabBarView(
      children: [
        ListView(
          padding: const EdgeInsets.all(16),
          children: [
            ScoreCard(result: result, score: score),
            for (final page in result.pages) ...[
              const SizedBox(height: 16),
              InteractiveViewer(
                maxScale: 6,
                child: OmrResultOverlay(
                  result: result,
                  score: score,
                  page: page.page,
                ),
              ),
            ],
          ],
        ),
        OmrReviewWidget(
          result: result,
          onChanged: (r) => setState(() => _result = r),
        ),
      ],
    );
  }
}

/// Shows the marks and what is still open.
class ScoreCard extends StatelessWidget {
  const ScoreCard({super.key, required this.result, required this.score});

  final OmrResult result;
  final OmrScore score;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${score.total} of ${score.maximum}',
              style: text.headlineMedium,
            ),
            Text(
              'Test ${result.testId ?? '?'}, '
              'roll number ${result.rollNumber ?? '?'}',
            ),
            const SizedBox(height: 8),
            Text(
              '${score.correctCount} correct, ${score.wrongCount} wrong, '
              '${score.blankCount} blank, '
              '${score.needsReviewCount} to review',
            ),
            if (score.isProvisional) ...[
              const SizedBox(height: 8),
              Text(
                [
                  'Provisional score.',
                  for (final reason in score.provisionalReasons)
                    switch (reason) {
                      OmrProvisionalReason.unclearAnswers =>
                        'Some answers need review.',
                      OmrProvisionalReason.missingPages =>
                        'Scan page ${result.missingPages.join(', ')} too.',
                      OmrProvisionalReason.templateNotVerified =>
                        'Confirm the test ID.',
                      OmrProvisionalReason.setNotReadable => 'Choose the set.',
                      OmrProvisionalReason.noKeyForSet =>
                        'There is no answer key for this set.',
                    },
                ].join(' '),
                style: text.bodyMedium?.copyWith(
                  color: Theme.of(context).colorScheme.error,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
