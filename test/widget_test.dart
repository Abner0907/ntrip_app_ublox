import 'package:flutter_test/flutter_test.dart';
import 'package:f9p_ntrip_console/main.dart';

void main() {
  testWidgets('F9pNtripConsoleApp renders main console title', (tester) async {
    await tester.pumpWidget(const F9pNtripConsoleApp());
    expect(find.text('ZED-F9P NTRIP Console'), findsOneWidget);
  });
}
