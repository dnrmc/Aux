import 'dart:convert';

import 'package:aux_player/api/models.dart';
import 'package:aux_player/api/navidrome_client.dart';
import 'package:aux_player/mixes.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

const _credentials = Credentials(server: 'https://music.example', username: 'me', password: 'secret');

Map<String, Object?> _youtube(String id, String title, String artist) => {
  'id': 'yt-$id',
  'title': title,
  'artist': artist,
  'album': '',
  'albumId': null,
  'duration': 200,
  'coverArt': 'https://covers.example/$id/500x500-000000-80-0-0.jpg',
  'suffix': 'm4a',
  'bitRate': 128,
  'trackGain': -9.5,
};

Future<NavidromeClient> _client({bool discover = true, List<Uri>? asked}) async {
  final client = await NavidromeClient.login(
    _credentials,
    httpClient: MockClient((request) async {
      asked?.add(request.url);
      final path = request.url.path;
      if (path == '/auth/login') {
        return http.Response(jsonEncode({'token': 'jwt', 'subsonicSalt': 'salt', 'subsonicToken': 'token'}), 200);
      }
      if (path.startsWith('/discover/')) {
        if (!discover) return http.Response('<html>Navidrome</html>', 200);
        return switch (path.substring('/discover/'.length)) {
          'status' => http.Response(jsonEncode({'service': 'discover', 'source': 'YouTube'}), 200),
          'radio' => http.Response(
            jsonEncode({
              'songs': [
                _youtube('1', 'Seed', 'Artist'),
                _youtube('2', 'Known already (Official Video)', 'Artist, Guest'),
                _youtube('3', 'Brand new', 'Someone'),
              ],
            }),
            200,
          ),
          _ => http.Response('', 404),
        };
      }
      final similar = {'id': 'own', 'title': 'Artist - Known already', 'artist': 'uploader', 'duration': 200};
      return http.Response(
        jsonEncode({
          'subsonic-response': {
            'status': 'ok',
            'similarSongs2': {
              'song': [similar],
            },
          },
        }),
        200,
      );
    }),
  );
  await client.findDiscover();
  return client;
}

void main() {
  const seed = Song(id: 'lib', title: 'Seed', artist: 'Artist');

  test('radio adds similar YouTube songs, but not ones the library has', () async {
    final songs = await songRadio(await _client(), seed);
    expect(songs.first.id, 'lib');
    expect(songs.map((song) => song.id).toSet(), {'lib', 'own', 'yt-3'});
  });

  test('radio stays in the library when the switch is off, except when it starts from a YouTube song', () async {
    final client = await _client();
    client.mixInDiscover = false;
    expect((await songRadio(client, seed)).any((song) => song.isYoutube), isFalse);

    final fromYoutube = Song.fromJson(_youtube('3', 'Brand new', 'Someone'));
    expect(await songRadio(client, fromYoutube), hasLength(3));
  });

  test('a server without the discover service works as before', () async {
    final client = await _client(discover: false);
    expect(client.discover, isNull);
    expect((await songRadio(client, seed)).map((song) => song.id), ['lib', 'own']);
  });

  test('a service that is down at the start is found later', () async {
    var status = 502;
    final client = await NavidromeClient.login(
      _credentials,
      httpClient: MockClient(
        (request) async => request.url.path == '/auth/login'
            ? http.Response(jsonEncode({'token': 'jwt', 'subsonicSalt': 'salt', 'subsonicToken': 'token'}), 200)
            : http.Response(jsonEncode({'service': 'discover', 'source': 'YouTube'}), status),
      ),
    );
    expect(await client.findDiscover(), isFalse);
    expect(client.discover, isNull);
    status = 200;
    expect(await client.findDiscover(), isTrue);
    expect(client.discover, isNotNull);
    expect(await client.findDiscover(), isFalse);
  });

  test('YouTube songs stream and take covers from the right place', () async {
    final asked = <Uri>[];
    final client = await _client(asked: asked);
    final stream = client.streamUri('yt-3', maxBitRate: 128);
    expect(stream.path, '/discover/songs/yt-3/stream');
    expect(stream.queryParameters, containsPair('u', 'me'));
    expect(stream.queryParameters.containsKey('maxBitRate'), isFalse);
    expect(client.streamUri('own').path, '/rest/stream');
    expect(
      client.coverUri('https://covers.example/x/500x500-000000-80-0-0.jpg', size: 600).toString(),
      'https://covers.example/x/600x600-000000-80-0-0.jpg',
    );
    expect(asked.map((uri) => uri.path), contains('/discover/status'));
  });

  test('an artist radio works from the name alone', () async {
    final songs = await artistRadio(await _client(), const Artist(id: 'ar', name: 'Artist/Guest'), const []);
    expect(songs.any((song) => song.isYoutube), isTrue);
  });

  test('songs know where they come from', () {
    final youtube = Song.fromJson(_youtube('3', 'Brand new', 'Someone'));
    const radio = Song(id: 'radio-1', title: 'FM', radioUrl: 'https://radio.example');
    expect((youtube.isYoutube, youtube.inLibrary, youtube.trackGain), (true, false, -9.5));
    expect((seed.isYoutube, seed.inLibrary), (false, true));
    expect(radio.inLibrary, isFalse);
  });

  test('suggestions take turns between the songs they came from', () {
    Song song(String id) => Song(id: id, title: id, artist: 'x');
    final mixed = takeTurns(
      [
        [song('a1'), song('a2'), song('a3')],
        [song('b1'), song('a2')],
      ],
      known: [song('a3')],
      count: 10,
    );
    expect(mixed.map((song) => song.id), ['a1', 'b1', 'a2']);
  });
}
