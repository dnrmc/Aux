import 'dart:convert';
import 'dart:io';

import 'package:aux_player/api/models.dart';
import 'package:aux_player/api/navidrome_client.dart';
import 'package:aux_player/downloads.dart';
import 'package:aux_player/settings.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _refused = 'yt-13';
const _audio = [1, 2, 3, 4, 5];

Song _song(String id) => Song(id: id, title: 'Song $id', artist: 'Someone', duration: 200, bitRate: 128, suffix: 'm4a');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory folder;
  late HttpServer server;
  late NavidromeClient client;
  late List<String> asked;
  var youtubeAtOnce = 0;
  var mostYoutubeAtOnce = 0;

  Future<void> answer(HttpRequest request) async {
    final path = request.uri.path;
    asked.add(path);
    final response = request.response;
    if (path == '/auth/login') {
      response.write(jsonEncode({'token': 't', 'subsonicSalt': 's', 'subsonicToken': 't'}));
    } else if (path == '/discover/status') {
      response.write(jsonEncode({'service': 'discover', 'source': 'YouTube'}));
    } else if (path.endsWith('/ready')) {
      youtubeAtOnce++;
      if (youtubeAtOnce > mostYoutubeAtOnce) mostYoutubeAtOnce = youtubeAtOnce;
      await Future<void>.delayed(const Duration(milliseconds: 40));
      response.statusCode = path.contains(_refused) ? 502 : 204;
      if (path.contains(_refused)) youtubeAtOnce--;
    } else {
      if (path.endsWith('/stream') && path.startsWith('/discover')) youtubeAtOnce--;
      response.add(_audio);
    }
    await response.close();
  }

  Future<void> finished(Downloads downloads) async {
    for (var tries = 0; downloads.queuedCount > 0 && tries < 200; tries++) {
      await Future<void>.delayed(const Duration(milliseconds: 25));
    }
    expect(downloads.queuedCount, 0);
    await downloads.settled;
  }

  setUp(() async {
    HttpOverrides.global = null;
    SharedPreferences.setMockInitialValues({});
    folder = Directory.systemTemp.createTempSync('aux-downloads-');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => folder.path,
    );
    asked = [];
    youtubeAtOnce = 0;
    mostYoutubeAtOnce = 0;
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen(answer);
    client = await NavidromeClient.login(
      Credentials(server: 'http://127.0.0.1:${server.port}', username: 'me', password: 'secret'),
    );
    await client.findDiscover();
  });

  tearDown(() async {
    client.close();
    await server.close(force: true);
    folder.deleteSync(recursive: true);
  });

  test('YouTube songs download one at a time and are there after a restart', () async {
    final downloads = await Downloads.open();
    downloads.client = client;
    downloads.enqueue([_song('yt-1'), _song('own'), _song('yt-2'), _song('yt-3')]);
    await finished(downloads);

    expect(mostYoutubeAtOnce, 1);
    expect(asked, contains('/rest/download'));
    final reopened = await Downloads.open();
    for (final id in ['yt-1', 'yt-2', 'yt-3', 'own']) {
      expect(File.fromUri(reopened.localUri(_song(id))!).readAsBytesSync(), _audio, reason: id);
    }
  });

  test('a refused song is reported and does not hold up the rest', () async {
    final problems = <String>[];
    final downloads = await Downloads.open();
    downloads
      ..client = client
      ..onProblem = problems.add
      ..enqueue([_song(_refused), _song('yt-2')]);
    await finished(downloads);

    expect(downloads.isDownloaded('yt-2'), isTrue);
    expect(downloads.isDownloaded(_refused), isFalse);
    expect(problems, ['Could not download Song $_refused']);
    expect(asked.where((path) => path.contains(_refused)), hasLength(2));
  });

  test('what was still waiting goes on after a restart', () async {
    final first = await Downloads.open();
    first.enqueue([_song('yt-1'), _song('yt-2'), _song('own')]);
    first.client = null;
    first.cancel('yt-2');
    await first.settled;

    final reopened = await Downloads.open();
    expect(reopened.pending.map((song) => song.id), ['yt-1', 'own']);
    reopened.client = client;
    await finished(reopened);
    expect(reopened.isDownloaded('yt-1') && reopened.isDownloaded('own'), isTrue);
    await reopened.settled;
    expect((await Downloads.open()).pending, isEmpty);
  });

  test('a downloaded mix keeps its YouTube songs', () async {
    final downloads = await Downloads.open();
    downloads.client = client;
    final songs = [_song('own'), _song('yt-1')];
    await downloads.downloadPlaylist(
      const Playlist(id: 'mix:daily-1', name: 'Daily'),
      songs,
      kind: DownloadKind.mix,
    );
    await finished(downloads);
    expect(downloads.songsOf(downloads.playlists.single).map((song) => song.id), ['own', 'yt-1']);
  });

  test('YouTube songs are never asked for in another quality', () async {
    final settings = await AuxSettings.load();
    settings.setDownloadQuality(64);
    expect(settings.encodingFor(_song('yt-1')), AuxSettings.originalQuality);
    expect(settings.encodingFor(_song('own')), 64);
  });
}
