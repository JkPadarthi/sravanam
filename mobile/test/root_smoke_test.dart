import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sravanam/app_state.dart';
import 'package:sravanam/config.dart';
import 'package:sravanam/main.dart';

/// The blank screen of 1.0.0 was *not* in the widget tree — it was an `await`
/// before `runApp`. This test keeps the tree honest: the real root must paint
/// the splash and must not throw.
void main() {
  testWidgets('the real app root paints the splash without a Dart exception', (
    tester,
  ) async {
    final state = AppState();
    await tester.pumpWidget(SravanamApp(state: state));
    await tester.pump();

    expect(find.byType(MaterialApp), findsOneWidget);
    expect(find.text(Config.appName), findsWidgets);
    expect(tester.takeException(), isNull);

    // PlaybackService holds a 10 s progress timer; dispose cancels it, or the
    // framework rightly fails the test on a pending timer.
    await tester.pumpWidget(const SizedBox.shrink());
    state.dispose();
    await tester.pump();
  });
}
