import 'dart:convert';

import 'package:aux_player/api/navidrome_client.dart';
import 'package:aux_player/app_state.dart';
import 'package:aux_player/downloads.dart';
import 'package:aux_player/main.dart';
import 'package:aux_player/player.dart';
import 'package:aux_player/settings.dart';
import 'package:aux_player/ui/login_screen.dart';
import 'package:aux_player/ui/search_tab.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:scale/scale.dart';
import 'package:scale/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _longName = 'A Very Long Name That Goes On And On Until No Phone Could Ever Show All Of It (Extended Edition)';

Future<http.Response> _answer(http.Request request) async => switch (request.url.path) {
  '/auth/login' => http.Response(jsonEncode({'token': 't', 'subsonicSalt': 's', 'subsonicToken': 't'}), 200),
  '/discover/status' => http.Response(jsonEncode({'service': 'discover', 'source': 'YouTube'}), 200),
  '/discover/search' when request.url.queryParameters['q'] == 'nothing' => http.Response('{}', 200),
  '/discover/search' => http.Response(
    jsonEncode({
      'songs': [
        {'id': 'yt-1', 'title': _longName, 'artist': _longName, 'album': _longName, 'duration': 35999},
      ],
      'albums': [
        {'id': 'yt-2', 'name': _longName, 'artist': _longName, 'year': 2026},
      ],
    }),
    200,
  ),
  '/rest/search3' when request.url.queryParameters['query'] == 'long' => http.Response(
    jsonEncode({
      'subsonic-response': {
        'status': 'ok',
        'searchResult3': {
          'song': [
            for (var i = 0; i < 9; i++) {'id': 'own-$i', 'title': '$i $_longName', 'artist': _longName},
          ],
          'album': [
            {'id': 'al', 'name': 'Own $_longName', 'artist': _longName},
          ],
        },
      },
    }),
    200,
  ),
  _ => http.Response(
    jsonEncode({
      'subsonic-response': {'status': 'ok', 'searchResult3': <String, Object>{}},
    }),
    200,
  ),
};

Future<AppState> _signedIn() async {
  SharedPreferences.setMockInitialValues({});
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
    const MethodChannel('plugins.flutter.io/path_provider'),
    (call) async => 'build/sweep',
  );
  final settings = await AuxSettings.load();
  final downloads = await Downloads.open();
  final state = AppState(player: AuxPlayer(downloads), downloads: downloads, settings: settings);
  final client = await NavidromeClient.login(
    const Credentials(server: 'https://music.example', username: 'me', password: 'secret'),
    httpClient: MockClient(_answer),
  );
  await client.findDiscover();
  return state..attach(client);
}

void main() {
  testWidgets(
    'no screen overflows, upright or sideways, from 320 points to desktop, at 100 percent and at the largest interface size',
    (tester) async {
      final state = (await tester.runAsync(_signedIn))!;

      Future<void> show(WidgetTester tester, int percent, Widget home) async {
        await tester.pumpWidget(
          AuxScope(
            state: state,
            child: MaterialApp(
              theme: auxTheme(),
              builder: (context, child) => UiScaleCanvas(percent: percent, child: child!),
              home: home,
            ),
          ),
        );
        await tester.pump(const Duration(seconds: 2));
        await tester.pump(const Duration(seconds: 2));
      }

      Future<void> search(WidgetTester tester, int percent, {required bool found}) async {
        await show(
          tester,
          percent,
          Scaffold(
            body: SearchTab(key: UniqueKey(), initialQuery: found ? 'long' : 'nothing'),
          ),
        );
        expect(find.text(found ? 'Show all 10' : 'No results'), findsOneWidget);
      }

      final findings = await sweepForOverflow(
        tester,
        cases: [
          for (final percent in [UiScale.standard.defaultPercent, UiScale.standard.choices.last]) ...[
            SweepCase('login at $percent%', (tester) => show(tester, percent, const LoginScreen())),
            SweepCase('search at $percent%', (tester) => search(tester, percent, found: true)),
            SweepCase('empty search at $percent%', (tester) => search(tester, percent, found: false)),
          ],
        ],
      );

      expect(findings, isEmpty, reason: findings.join('\n'));
    },
  );
}
