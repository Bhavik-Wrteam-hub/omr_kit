import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:omr_kit/omr_kit.dart';
import 'package:share_plus/share_plus.dart';

import 'scan_page.dart';

/// Step 1: describe the test, share the sheet and enter the answer key.
class CreatePage extends StatefulWidget {
  const CreatePage({super.key});

  @override
  State<CreatePage> createState() => _CreatePageState();
}

class _CreatePageState extends State<CreatePage> {
  final _title = TextEditingController(text: 'Science Test');
  final _testId = TextEditingController(text: 'T101');
  final _key = TextEditingController(
    text: 'CDBAABCBCBACABDCACACBCADDCADDCDBCCBDDCCCBDBDABDAAC',
  );
  double _questions = 50;
  int _options = 4;
  bool _busy = false;

  OmrTemplate get _template => OmrTemplate.standard(
    questions: _questions.round(),
    options: _options,
    rollDigits: 6,
  );

  /// What is wrong with the answer key, or null when it can be used.
  String? get _keyProblem {
    final letters = _key.text;
    final count = _questions.round();
    if (letters.length != count) return '${letters.length} of $count answers';
    final last = _template.optionLabels.last;
    return RegExp('^[A-$last]*\$').hasMatch(letters)
        ? null
        : 'Use only the letters A to $last';
  }

  @override
  void dispose() {
    _title.dispose();
    _testId.dispose();
    _key.dispose();
    super.dispose();
  }

  Future<void> _sharePdf(BuildContext button) async {
    // iPads show the share sheet next to this button.
    final box = button.findRenderObject()! as RenderBox;
    final origin = box.localToGlobal(Offset.zero) & box.size;
    setState(() => _busy = true);
    try {
      final pdf = await OmrSheetGenerator.generate(
        _template,
        title: _title.text,
        testId: _testId.text,
      );
      await SharePlus.instance.share(
        ShareParams(
          files: [XFile.fromData(pdf, mimeType: 'application/pdf')],
          fileNameOverrides: ['answer_sheet.pdf'],
          sharePositionOrigin: origin,
        ),
      );
    } on ArgumentError catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('${e.name} ${e.message}')));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _openScanner() => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => ScanPage(
        template: _template,
        answerKey: OmrAnswerKey.fromString(_key.text),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final pages = _template.pageCount;
    return Scaffold(
      appBar: AppBar(title: const Text('Create a sheet')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          TextField(
            controller: _title,
            decoration: const InputDecoration(labelText: 'Title'),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _testId,
            decoration: const InputDecoration(labelText: 'Test ID'),
          ),
          const SizedBox(height: 24),
          Text(
            '${_questions.round()} questions'
            '${pages > 1 ? ' on $pages pages' : ''}',
          ),
          Slider(
            value: _questions,
            min: 5,
            max: 200,
            divisions: 39,
            label: '${_questions.round()}',
            onChanged: (v) => setState(() => _questions = v),
          ),
          SegmentedButton<int>(
            segments: [
              for (
                var n = OmrTemplate.minOptions;
                n <= OmrTemplate.maxOptions;
                n++
              )
                ButtonSegment(value: n, label: Text('$n')),
            ],
            selected: {_options},
            onSelectionChanged: (s) => setState(() => _options = s.single),
          ),
          const SizedBox(height: 4),
          const Text('Options per question'),
          const SizedBox(height: 24),
          TextField(
            controller: _key,
            minLines: 1,
            maxLines: 6,
            textCapitalization: TextCapitalization.characters,
            inputFormatters: [
              FilteringTextInputFormatter.allow(RegExp('[A-Ea-e]')),
              TextInputFormatter.withFunction(
                (_, v) => v.copyWith(text: v.text.toUpperCase()),
              ),
            ],
            decoration: InputDecoration(
              labelText: 'Answer key, one letter per question',
              errorText: _keyProblem,
            ),
            onChanged: (_) => setState(() {}),
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              onPressed: () => setState(() {
                final labels = _template.optionLabels;
                _key.text = [
                  for (var i = 0; i < _questions.round(); i++)
                    labels[i % labels.length],
                ].join();
              }),
              child: const Text('Fill with a sample key'),
            ),
          ),
          const SizedBox(height: 16),
          Builder(
            builder: (button) => OutlinedButton.icon(
              onPressed: _busy ? null : () => _sharePdf(button),
              icon: const Icon(Icons.picture_as_pdf),
              label: const Text('Share the PDF'),
            ),
          ),
          const SizedBox(height: 8),
          FilledButton.icon(
            onPressed: _keyProblem == null ? _openScanner : null,
            icon: const Icon(Icons.document_scanner),
            label: const Text('Scan a filled sheet'),
          ),
        ],
      ),
    );
  }
}
