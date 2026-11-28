import 'package:flutter_test/flutter_test.dart';
import 'package:sravanam/epic_order.dart';

void main() {
  const mb = 'Mahabharatam_Chaganti';
  const ram = 'Sampoorna_Ramayanam';

  test('Mahabharata parvas come in recitation order, not alphabetically', () {
    final shuffled = [
      'Shanti Parvam',
      'Adi Parvam',
      'Anushasana Parvam',
      'Sabha Parvam',
      'Aranya Parvam',
      'Svargarohana Parvam',
    ]..sort((a, b) => compareEpic(mb, a, mb, b));

    expect(shuffled, [
      'Adi Parvam',
      'Sabha Parvam',
      'Aranya Parvam',
      'Shanti Parvam', // 12th parva
      'Anushasana Parvam', // 13th
      'Svargarohana Parvam', // 18th
    ]);
  });

  test('the whole eighteen-parva sequence', () {
    final order = [
      'Adi', 'Sabha', 'Aranya', 'Virata', 'Udyoga', 'Bheeshma', 'Drona',
      'Karna', 'Salya', 'Sauptika', 'Stree', 'Shanti', 'Anushasana',
      'Aswamedha', 'Ashramavasa', 'Mausala', 'Mahaprasthanika',
      'Svargarohana',
    ];
    final ranks = order.map((t) => epicRank(mb, '$t Parvam')).toList();
    // Strictly increasing: the table covers every parva in the archive.
    for (var i = 1; i < ranks.length; i++) {
      expect(ranks[i], greaterThan(ranks[i - 1]), reason: '${order[i]} after ${order[i - 1]}');
    }
  });

  test('Ramayana kandas come in order', () {
    final shuffled = ['Yuddha Kanda', 'Bala Kanda', 'Sundara Kanda', 'Ayodhya Kanda']
      ..sort((a, b) => compareEpic(ram, a, ram, b));
    expect(shuffled, ['Bala Kanda', 'Ayodhya Kanda', 'Sundara Kanda', 'Yuddha Kanda']);
  });

  test('the same name resolves per epic — Aranya is a kanda and a parva', () {
    expect(epicRank(ram, 'Aranya Kanda'), 2);
    expect(epicRank(mb, 'Aranya Parvam'), 2);
    expect(epicOf('Sampoorna_Ramayanam'), Epic.ramayana);
    expect(epicOf('Mahabharatam_Chaganti'), Epic.mahabharata);
    expect(epicOf('Bhagavad_Gita'), Epic.other);
  });

  test('unknown or non-epic titles sort last, then alphabetically', () {
    final list = ['Bhagavad Gita', 'Adi Parvam']
      ..sort((a, b) => compareEpic('mix', a, 'mix', b));
    // Both unknown in a mixed category, so title order decides.
    expect(list.first, 'Adi Parvam');
    expect(epicRank(mb, 'Some New Series'), 1000);
  });

  test('spelling variants are accepted', () {
    expect(epicRank(mb, 'Bhishma Parvam'), epicRank(mb, 'Bheeshma Parvam'));
    expect(epicRank(mb, 'Swargarohana Parvam'), 17);
    expect(epicRank(mb, 'Aswamedha Parvam'), 13);
    expect(epicRank(ram, 'Kiskindha Kanda'), 3);
  });
}
