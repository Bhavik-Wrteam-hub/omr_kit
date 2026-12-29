/// Create, scan and score OMR answer sheets offline.
///
/// * [OmrTemplate] describes a sheet.
/// * [OmrSheetGenerator] prints it to a PDF.
/// * [OmrScanner] reads a photo of it into an [OmrResult].
/// * [OmrScorer] turns that into an [OmrScore].
/// * [OmrResultOverlay] and [OmrReviewWidget] show and correct it.
/// * [OmrAiProvider] is an optional connection to your own AI backend.
library;

export 'src/ai/omr_ai_assistant.dart';
export 'src/ai/omr_ai_key_draft.dart';
export 'src/ai/omr_ai_models.dart';
export 'src/ai/omr_ai_provider.dart';
export 'src/generator/omr_sheet_generator.dart';
export 'src/models/omr_answer_key.dart';
export 'src/models/omr_exception.dart';
export 'src/models/omr_result.dart';
export 'src/models/omr_template.dart';
export 'src/scanner/omr_scan_config.dart';
export 'src/scanner/omr_scanner.dart';
export 'src/scorer/omr_score.dart';
export 'src/scorer/omr_scorer.dart';
export 'src/widgets/omr_result_overlay.dart';
export 'src/widgets/omr_review_widget.dart';
