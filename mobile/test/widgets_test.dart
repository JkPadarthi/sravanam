import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sravanam/models.dart';
import 'package:sravanam/series_card.dart';
import 'package:sravanam/strings.dart';
import 'package:sravanam/theme.dart';
import 'package:sravanam/widgets.dart';

/// Layout smoke tests: these catch the failures a build cannot — overflow,
/// unconstrained boxes, missing theme extensions — on a phone-sized surface.
const _phone = Size(1080, 2340);

const _series = Series(
  id: 1,
  title: 'Adi Parvam',
  speaker: 'Chaganti Koteswara Rao',
  category: 'Mahabharatam_Chaganti',
  description: null,
  itemCount: 49,
  durationS: 149659.7,
  coverUrl: null,
);

Widget _host(Widget child, {Lang lang = Lang.en}) => MaterialApp(
  theme: AppTheme.dark(),
  home: Scaffold(
    body: Padding(
      padding: const EdgeInsets.all(16),
      child: StringsProvider(lang: lang, child: child),
    ),
  ),
);

void main() {
  setUp(() {
    TestWidgetsFlutterBinding.ensureInitialized();
  });

  testWidgets('SeriesCard renders without overflow (English)', (tester) async {
    tester.view.physicalSize = _phone;
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      _host(
        SizedBox(
          width: 180,
          height: 265,
          child: SeriesCard(series: _series, baseUrl: 'http://host', onTap: () {}),
        ),
      ),
    );

    expect(find.text('Adi Parvam'), findsOneWidget);
    expect(find.text('49 episodes'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('SeriesCard renders Telugu episode count', (tester) async {
    tester.view.physicalSize = _phone;
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      _host(
        SizedBox(
          width: 180,
          height: 265,
          child: SeriesCard(series: _series, baseUrl: 'http://host', onTap: () {}),
        ),
        lang: Lang.te,
      ),
    );

    expect(find.text('ఆది పర్వం'), findsOneWidget);
    expect(find.text('49 భాగాలు'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Pill and StatusChip render every state', (tester) async {
    await tester.pumpWidget(
      _host(
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: const [
            Pill(label: '1×'),
            Pill(label: 'Sleep', icon: Icons.bedtime_outlined, active: true),
            StatusChip(status: 'open', label: 'Open'),
            StatusChip(status: 'accepted', label: 'Accepted'),
            StatusChip(status: 'added', label: 'Added'),
            StatusChip(status: 'declined', label: 'Declined'),
          ],
        ),
      ),
    );

    expect(find.text('Open'), findsOneWidget);
    expect(find.text('Declined'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('EmptyState and ErrorNote lay out', (tester) async {
    await tester.pumpWidget(
      _host(
        Column(
          children: [
            const Expanded(
              child: EmptyState(
                message: 'Nothing matches that search.',
                icon: Icons.search_off,
              ),
            ),
            ErrorNote(message: 'Network unreachable.', onRetry: () {}, retryLabel: 'Retry'),
          ],
        ),
      ),
    );

    expect(find.text('Nothing matches that search.'), findsOneWidget);
    expect(find.text('Retry'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('ProgressLine clamps out-of-range values', (tester) async {
    await tester.pumpWidget(
      _host(
        const Column(
          children: [
            ProgressLine(value: -1),
            ProgressLine(value: 2),
          ],
        ),
      ),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('light theme also carries the palette extension', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Builder(
          builder: (context) {
            final pal = Pal.of(context);
            expect(pal.bg, const Color(0xFFF4EFE4));
            expect(pal.accent, const Color(0xFFE8A228));
            return const SizedBox.shrink();
          },
        ),
      ),
    );
    expect(tester.takeException(), isNull);
  });
}
