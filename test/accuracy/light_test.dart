import 'package:flutter_test/flutter_test.dart';

import '../support/accuracy_run.dart';
import '../support/synthetic_sheet.dart';

void main() {
  test('shadowed, blurred and noisy photos', () async {
    await expectAccurate(const [
      Condition('soft shadow', Shot(shadow: true)),
      Condition('hard shadow', Shot(hardShadow: true)),
      Condition('both shadows', Shot(shadow: true, hardShadow: true)),
      Condition('slightly blurred', Shot(blurMm: 0.2)),
      Condition('blurred', Shot(blurMm: 0.35)),
      Condition('camera shake', Shot(motionMm: 1)),
      Condition('noisy', Shot(noise: 16)),
      Condition('strong compression', Shot(jpegQuality: 35)),
      Condition('low resolution', Shot(width: 900, height: 1200)),
    ]);
  });
}
