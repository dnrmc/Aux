import 'dart:async';
import 'dart:convert';

import 'package:aux_player/api/models.dart';
import 'package:aux_player/api/navidrome_client.dart';
import 'package:aux_player/app_state.dart';
import 'package:aux_player/downloads.dart';
import 'package:aux_player/player.dart';
import 'package:aux_player/search_merge.dart';
import 'package:aux_player/settings.dart';
import 'package:aux_player/ui/search_tab.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

Song _song(String id, String artist, String title) => Song(id: id, title: title, artist: artist);

void main() {
  test('the library comes first and its songs are not shown twice', () {
    final merged = mergeSearch(
      SearchResults(
        songs: [_song('a', 'Air/Beth Hirsch', 'All I Need'), _song('b', 'uploader', 'Zeds Dead - Fallin Down')],
        albums: const [Album(id: 'al', name: 'Moon Safari', artist: 'Air')],
      ),
      SearchResults(
        songs: [
          _song('yt-1', 'Air', 'All I Need (Official Video)'),
          _song('yt-2', 'Zeds Dead', 'Fallin Down'),
          _song('yt-3', 'Air', 'All I Need (Live)'),
          _song('yt-4', 'Air', 'Kelly Watch the Stars'),
        ],
        albums: const [
          Album(id: 'yt-5', name: 'Moon Safari (Remastered)', artist: 'Air'),
          Album(id: 'yt-6', name: 'Talkie Walkie', artist: 'Air'),
        ],
      ),
    );
    expect(merged.songs.map((song) => song.id), ['a', 'b', 'yt-3', 'yt-4']);
    expect(merged.albums.map((album) => album.id), ['al', 'yt-6']);
  });

  test('a preview has some of both', () {
    final songs = [for (var i = 0; i < 9; i++) _song('$i', '', ''), for (var i = 0; i < 9; i++) _song('yt-$i', '', '')];
    expect(preview(songs, (song) => song.isYoutube, 2).map((song) => song.id), ['0', '1', 'yt-0', 'yt-1']);
  });

  Future<Completer<http.Response>> openSearch(WidgetTester tester, {bool libraryWorks = true}) async {
    final youtube = Completer<http.Response>();
    SharedPreferences.setMockInitialValues({});
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => 'build/search-test',
    );
    final state = (await tester.runAsync(() async {
      final client = await NavidromeClient.login(
        const Credentials(server: 'https://music.example', username: 'me', password: 'secret'),
        httpClient: MockClient(
          (request) async => switch (request.url.path) {
            '/auth/login' => http.Response(jsonEncode({'token': 't', 'subsonicSalt': 's', 'subsonicToken': 't'}), 200),
            '/discover/status' => http.Response(jsonEncode({'service': 'discover', 'source': 'YouTube'}), 200),
            '/discover/search' => await youtube.future,
            _ when !libraryWorks => http.Response('', 500),
            _ => http.Response(
              jsonEncode({
                'subsonic-response': {
                  'status': 'ok',
                  'searchResult3': {
                    'song': [
                      {'id': 'own', 'title': 'Mine', 'artist': 'Air'},
                    ],
                  },
                },
              }),
              200,
            ),
          },
        ),
      );
      await client.findDiscover();
      final settings = await AuxSettings.load();
      final downloads = await Downloads.open();
      return AppState(player: AuxPlayer(downloads), downloads: downloads, settings: settings)..attach(client);
    }))!;
    await tester.pumpWidget(
      AuxScope(
        state: state,
        child: const MaterialApp(
          home: Scaffold(body: SearchTab(initialQuery: 'air')),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    return youtube;
  }

  final answer = http.Response(
    jsonEncode({
      'songs': [
        {'id': 'yt-1', 'title': 'Theirs', 'artist': 'Air'},
      ],
    }),
    200,
  );

  testWidgets('the library does not wait for YouTube', (tester) async {
    final youtube = await openSearch(tester);
    expect(find.text('Mine'), findsOneWidget);
    expect(find.text('Theirs'), findsNothing);

    youtube.complete(answer);
    await tester.pump();
    await tester.pump();
    expect(tester.getTopLeft(find.text('Mine')).dy, lessThan(tester.getTopLeft(find.text('Theirs')).dy));
  });

  testWidgets('one side failing still shows the other', (tester) async {
    (await openSearch(tester)).complete(http.Response('', 502));
    await tester.pump();
    await tester.pump();
    expect(find.text('Mine'), findsOneWidget);
    expect(find.textContaining('YouTube did not answer'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    (await openSearch(tester, libraryWorks: false)).complete(answer);
    await tester.pump();
    await tester.pump();
    expect(find.text('Theirs'), findsOneWidget);
    expect(find.textContaining('search3 failed'), findsOneWidget);
    await tester.pump(const Duration(seconds: 20));
  });
}
