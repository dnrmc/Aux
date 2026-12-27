import 'dart:convert';

import 'package:aux_player/api/models.dart';
import 'package:aux_player/api/navidrome_client.dart';
import 'package:aux_player/app_state.dart';
import 'package:aux_player/downloads.dart';
import 'package:aux_player/player.dart';
import 'package:aux_player/settings.dart';
import 'package:aux_player/ui/widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _own = Song(id: 'own', title: 'Mine', artist: 'Air');
const _youtube = Song(id: 'yt-1', title: 'Theirs', artist: 'Air');

void main() {
  late List<http.Request> asked;

  Future<AppState> signedIn(WidgetTester tester) async {
    asked = [];
    SharedPreferences.setMockInitialValues({});
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => 'build/playlist-test',
    );
    return (await tester.runAsync(() async {
      final client = await NavidromeClient.login(
        const Credentials(server: 'https://music.example', username: 'me', password: 'secret'),
        httpClient: MockClient((request) async {
          asked.add(request);
          return http.Response(
            jsonEncode(switch (request.url.path) {
              '/auth/login' => {'token': 't', 'subsonicSalt': 's', 'subsonicToken': 't'},
              '/discover/status' => {'service': 'discover', 'source': 'YouTube'},
              '/discover/playlists/list/songs' => {'job': 'job-1'},
              '/discover/playlists/jobs/job-1' => {'total': 2, 'added': 2, 'failed': 0, 'finished': true},
              _ => {
                'subsonic-response': {
                  'status': 'ok',
                  'playlist': {'id': 'list', 'name': 'Road trip'},
                  'playlists': {
                    'playlist': [
                      {'id': 'list', 'name': 'Road trip', 'owner': 'me'},
                    ],
                  },
                },
              },
            }),
            200,
          );
        }),
      );
      await client.findDiscover();
      final settings = await AuxSettings.load();
      final downloads = await Downloads.open();
      return AppState(player: AuxPlayer(downloads), downloads: downloads, settings: settings)..attach(client);
    }))!;
  }

  Iterable<String> paths() => asked.map((request) => request.url.path);

  testWidgets('a YouTube song can be added from its menu', (tester) async {
    final state = await signedIn(tester);
    final notices = <String>[];
    state.notices.listen(notices.add);
    await tester.pumpWidget(
      AuxScope(
        state: state,
        child: MaterialApp(
          home: Builder(
            builder: (context) =>
                TextButton(onPressed: () => showSongActions(context, _youtube), child: const Text('Open')),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add to playlist'));
    await tester.pumpAndSettle();
    expect(find.text('This song is saved to your library first.'), findsOneWidget);

    await tester.tap(find.text('Road trip'));
    await tester.pumpAndSettle();
    final sent = asked.firstWhere((request) => request.url.path == '/discover/playlists/list/songs');
    expect(jsonDecode(sent.body), ['yt-1']);
    expect(paths(), isNot(contains('/rest/updatePlaylist')));

    await tester.pump(const Duration(seconds: 4));
    await tester.pump();
    expect(notices, ['Adding Theirs to Road trip, saving to your library first', 'Added to Road trip']);
  });

  testWidgets('library songs go to Navidrome directly, a mixed list goes to the service in order', (tester) async {
    final state = await signedIn(tester);
    await state.addToPlaylist('list', 'Road trip', [_own]);
    expect(paths(), contains('/rest/updatePlaylist'));
    expect(paths(), isNot(contains('/discover/playlists/list/songs')));

    await state.createPlaylist('Road trip', [_youtube, _own]);
    final created = asked.firstWhere((request) => request.url.path == '/rest/createPlaylist');
    expect(created.url.queryParameters.containsKey('songId'), isFalse);
    expect(jsonDecode(asked.last.body), ['yt-1', 'own']);
    await tester.pump(const Duration(seconds: 4));
    await tester.pump();
  });
}
