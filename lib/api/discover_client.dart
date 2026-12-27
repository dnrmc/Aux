import 'dart:convert';

import 'package:http/http.dart' as http;

import 'models.dart';

typedef DiscoverUri = Uri Function(String path, [Map<String, Object?> params]);

enum SaveState { queued, running, done, failed }

typedef PlaylistProgress = ({bool finished, int failed, String? error});

class DiscoverException implements Exception {
  DiscoverException(this.message);

  final String message;

  @override
  String toString() => message;
}

class DiscoverClient {
  DiscoverClient._(this._uri, this._http, this.source);

  static const _serviceName = 'discover';
  static const _findTimeout = Duration(seconds: 4);
  static const _answerTimeout = Duration(seconds: 15);
  static const _readyTimeout = Duration(seconds: 75);

  final DiscoverUri _uri;
  final http.Client _http;
  final String source;

  /// Null when the server has no such service. Throws when it cannot tell, because the service is down for a moment.
  static Future<DiscoverClient?> find(DiscoverUri uri, http.Client client) async {
    final response = await client.get(uri('status')).timeout(_findTimeout);
    if (response.statusCode >= 500) throw DiscoverException('No answer (${response.statusCode})');
    if (response.statusCode != 200) return null;
    try {
      final body = jsonDecode(response.body);
      if (body is! Map || body['service'] != _serviceName) return null;
      return DiscoverClient._(uri, client, body['source'] as String);
    } on FormatException {
      return null;
    }
  }

  Uri streamUri(String songId) => _uri('songs/$songId/stream');

  Future<SearchResults> search(String query) async {
    final body = await _get('search', {'q': query});
    return SearchResults(songs: _songs(body['songs']), albums: _items(body['albums']).map(Album.fromJson).toList());
  }

  Future<(Album, List<Song>)> album(String id) async {
    final body = await _get('albums/$id');
    return (Album.fromJson(Map<String, dynamic>.from(body['album'] as Map)), _songs(body['songs']));
  }

  Future<List<Song>> similarTo(Song song) async {
    final params = song.isYoutube ? {'id': song.id} : {'artist': song.artist, 'title': song.title};
    return _songs((await _get('radio', params))['songs']);
  }

  Future<void> prepare(Iterable<String> songIds) async {
    await _http.post(_uri('prepare', {'id': songIds.toList()})).timeout(_answerTimeout);
  }

  Future<void> waitUntilReady(String songId) async {
    _check(await _http.get(_uri('songs/$songId/ready')).timeout(_readyTimeout));
  }

  Future<void> save(String songId) async {
    _check(await _http.post(_uri('songs/$songId/save')).timeout(_answerTimeout));
  }

  Future<SaveState> saveState(String songId) async {
    final body = await _get('songs/$songId/save');
    return SaveState.values.asNameMap()[body['state']] ?? SaveState.failed;
  }

  /// Saves what is not in the library yet and adds everything to the playlist, in this order. Returns the job to ask about.
  Future<String> addToPlaylist(String playlistId, List<String> songIds) async {
    final response = _check(
      await _http
          .post(
            _uri('playlists/$playlistId/songs'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode(songIds),
          )
          .timeout(_answerTimeout),
    );
    return (jsonDecode(response.body) as Map<String, dynamic>)['job'] as String;
  }

  Future<PlaylistProgress> playlistProgress(String job) async {
    final body = await _get('playlists/jobs/$job');
    return (
      finished: body['finished'] == true,
      failed: (body['failed'] as num?)?.toInt() ?? 0,
      error: body['error'] as String?,
    );
  }

  Future<Map<String, dynamic>> _get(String path, [Map<String, Object?> params = const {}]) async {
    final response = _check(await _http.get(_uri(path, params)).timeout(_answerTimeout));
    return jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
  }

  http.Response _check(http.Response response) {
    if (response.statusCode >= 300) throw DiscoverException('$source did not answer (${response.statusCode})');
    return response;
  }

  List<Map<String, dynamic>> _items(Object? value) => [
    for (final item in value as List? ?? const []) Map<String, dynamic>.from(item as Map),
  ];

  List<Song> _songs(Object? value) => _items(value).map(Song.fromJson).toList();
}
