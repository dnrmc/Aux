import 'package:aux_player/api/models.dart';
import 'package:aux_player/api/smart_rules.dart';
import 'package:aux_player/ui/item_menus.dart';
import 'package:aux_player/update/updater.dart';
import 'package:aux_player/ui/song_selection.dart';
import 'package:aux_player/ui/widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('smart rules survive a round trip, including rules the editor does not understand', () {
    final json = {
      'all': [
        {'contains': {'genre': 'Phonk'}},
        {'inTheRange': {'year': [1990, 1999]}},
        {'any': [{'is': {'loved': true}}, {'gt': {'playcount': 10}}]},
      ],
      'sort': '-dateadded',
      'limit': 50,
      'limitPercent': 0,
    };
    final rules = SmartRules.fromJson(json);
    expect(rules.items.whereType<SmartRule>().length, 2);
    expect(rules.items.whereType<RawSmartItem>().length, 1);
    expect(rules.toJson(), json);
  });

  test('legacy sort plus order becomes a signed sort', () {
    final rules = SmartRules.fromJson({'any': [{'is': {'loved': true}}], 'sort': 'year', 'order': 'desc'});
    expect(rules.matchAll, isFalse);
    expect(rules.sort, '-year');
  });

  test('a new rule encodes numbers as numbers', () {
    final rule = SmartRule(operator: 'gt', field: 'playcount', value: '5');
    expect(rule.toJson(), {'gt': {'playcount': 5}});
  });

  test('song selection: click, shift range, ctrl toggle, select all', () {
    final selection = SongSelection()..selectOnly(2);
    selection.extendTo(5);
    expect(selection.sortedPositions(10), [2, 3, 4, 5]);
    selection.extendTo(0);
    expect(selection.sortedPositions(10), [0, 1, 2]);
    selection.toggle(1);
    selection.toggle(7);
    expect(selection.sortedPositions(10), [0, 2, 7]);
    selection.extendTo(9);
    expect(selection.sortedPositions(10), [7, 8, 9]);
    expect(selection.sortedPositions(8), [7]);
    selection.selectAll(4);
    expect(selection.sortedPositions(4), [0, 1, 2, 3]);
    selection.clear();
    expect(selection.isEmpty, isTrue);
  });

  testWidgets('a right-click menu inside an offset nested navigator opens at the pointer', (tester) async {
    const sidebarWidth = 240.0;
    const click = Offset(500, 300);
    const maxDrift = 72.0;
    late BuildContext pageContext;
    await tester.pumpWidget(
      MaterialApp(
        home: Row(
          children: [
            const SizedBox(width: sidebarWidth),
            Expanded(
              child: Navigator(
                onGenerateRoute: (_) => MaterialPageRoute(
                  builder: (context) {
                    pageContext = context;
                    return const Scaffold();
                  },
                ),
              ),
            ),
          ],
        ),
      ),
    );
    showItemMenu(
      pageContext,
      title: 'Song',
      position: click,
      actions: [SongAction(Icons.add, 'Pick me', () async {})],
    );
    await tester.pumpAndSettle();
    final menuItem = tester.getTopLeft(find.text('Pick me'));
    expect((menuItem - click).distance, lessThan(maxDrift));
  });

  test('version comparison', () {
    expect(isNewer('1.0.1', '1.0.0'), isTrue);
    expect(isNewer('v1.2.0', '1.10.0'), isFalse);
    expect(isNewer('1.0.0', '1.0.0'), isFalse);
  });

  test('smart playlists are recognised from the subsonic payload', () {
    final smart = Playlist.fromJson({'id': 'a', 'name': 'Phonk', 'readonly': true, 'validUntil': '2026-11-17T09:00:00Z'});
    final shared = Playlist.fromJson({'id': 'b', 'name': 'Theirs', 'readonly': true});
    expect(smart.isSmart, isTrue);
    expect(shared.isSmart, isFalse);
    expect(shared.tracksEditable, isFalse);
  });

  test('durations', () {
    expect(formatDuration(65), '1:05');
    expect(formatDuration(3725), '1:02:05');
    expect(formatTotal(7260), '2 h 1 min');
  });
}
