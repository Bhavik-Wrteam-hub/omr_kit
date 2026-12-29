import 'package:flutter_test/flutter_test.dart';

import '../support/accuracy_run.dart';
import '../support/synthetic_sheet.dart';

void main() {
  test('straight, rotated and tilted photos', () async {
    await expectAccurate(const [
      Condition('straight', Shot()),
      Condition('rotated 7', Shot(rotation: 7)),
      Condition('rotated -20', Shot(rotation: -20)),
      Condition('rotated 90', Shot(rotation: 90)),
      Condition('rotated 180', Shot(rotation: 180)),
      Condition('rotated 268', Shot(rotation: 268)),
      Condition('tilted sideways', Shot(tilt: (0.3, 0))),
      Condition('tilted back', Shot(tilt: (0, 0.35))),
      Condition('tilted and rotated', Shot(tilt: (0.2, -0.2), rotation: 15)),
    ]);
  });
}
