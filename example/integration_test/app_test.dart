import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import '../test/scan_flow.dart';

/// Run on a device or simulator: `flutter test integration_test`.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('create, scan, review and score', scanFlow);
}
