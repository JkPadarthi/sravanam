import 'package:flutter_test/flutter_test.dart';
import 'package:sravanam/library_view.dart';
import 'package:sravanam/models.dart';

/// The Continue rail shipped with a gate that asked only "is anything
/// unfinished?" and then rendered every row it had — so a chapter finished on
/// the website, on another phone, or by tapping the tick stayed in the rail and
/// read "0s left". These pin the rule.
Item _item({int id = 1, double duration = 3600}) => Item(
  id: id,
  seriesId: 26,
  title: 'Bala Kanda — $id',
  indexNo: id,
  durationS: duration,
  sizeBytes: 1000,
);

Resume _resume({
  int id = 1,
  double position = 600,
  double duration = 3600,
  bool finishedFlag = false,
}) => Resume(
  itemId: id,
  positionS: position,
  updatedAt: DateTime(2026, 12, 11),
  item: _item(id: id, duration: duration),
  seriesTitle: 'Srimad Bhagavatam',
  finishedFlag: finishedFlag,
);

void main() {
  group('continueItems', () {
    test('keeps a chapter that is started and unfinished', () {
      final rows = [_resume(position: 600)];
      expect(continueItems(rows).map((r) => r.itemId), [1]);
    });

    test('drops a chapter the server marked finished', () {
      final rows = [_resume(position: 600, finishedFlag: true)];
      expect(continueItems(rows), isEmpty);
    });

    test('drops a chapter parked at the end even without the flag', () {
      // The web writes exactly `duration` on completion, so these rows exist.
      final rows = [_resume(position: 3600, duration: 3600)];
      expect(continueItems(rows), isEmpty);
    });

    test('keeps an "up next" chapter the server parked at zero', () {
      // Finishing Bala 5 puts Bala 6 here at 0:00 — it must NOT be filtered out
      // just because nothing has been played yet.
      final rows = [
        Resume(
          itemId: 6,
          positionS: 0,
          updatedAt: DateTime(2026, 12, 11),
          item: _item(id: 6, duration: 7993),
          seriesTitle: 'Bala Kanda',
          upNext: true,
        ),
      ];
      expect(continueItems(rows).map((r) => r.itemId), [6]);
      expect(continueItems(rows).single.upNext, isTrue);
    });

    test('keeps the survivors in the order the API returned them', () {
      final rows = [
        _resume(id: 1, position: 100),
        _resume(id: 2, position: 3600, duration: 3600),
        _resume(id: 3, position: 900),
      ];
      expect(continueItems(rows).map((r) => r.itemId), [1, 3]);
    });

    test('handles an empty list', () {
      expect(continueItems(const []), isEmpty);
    });
  });
}
