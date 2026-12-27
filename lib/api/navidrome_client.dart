import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:http/http.dart' as http;

import 'discover_client.dart';
import 'models.dart';
import 'smart_rules.dart';

class NavidromeException implements Exception {
  NavidromeException(this.message, {this.badCredentials = false});

  final String message;
  final bool badCredentials;

  @override
  String toString() => message;
}

class Credentials {
  const Credentials({required this.server, required this.username, required this.password});

  final String server;
  final String username;
  final String password;
}

class NavidromeClient {
  NavidromeClient._(this.credentials, this._http, this._jwt, this._salt, this._token, {required this.supportsNative});

  static const _apiVersion = '1.16.1';
  static const _clientName = 'Aux';
  static const _albumPageSize = 100;
  static const _searchResultCount = 40;
  static const _searchSongCount = 200;
  static const _authHeader = 'x-nd-authorization';
  static const _wrongCredentialsCode = 40;
  static const _saltLength = 16;
  static final _webCoverSize = RegExp(r'/\d+x\d+-');
  static const _noNativeApiStatuses = {404, 405, 501};

  final Credentials credentials;
  final bool supportsNative;
  final http.Client _http;
  DiscoverClient? discover;
  bool mixInDiscover = true;
  String _jwt;
  String _salt;
  String _token;

  Uri get _base => Uri.parse(credentials.server);

  static String normalizeServer(String input) {
    var server = input.replaceAll(RegExp(r'\s'), '');
    if (!server.startsWith('http://') && !server.startsWith('https://')) server = 'https://$server';
    while (server.endsWith('/')) {
      server = server.substring(0, server.length - 1);
    }
    return server;
  }

  static Future<NavidromeClient> login(Credentials credentials, {http.Client? httpClient}) async {
    final client = httpClient ?? http.Client();
    final session = await _authenticate(client, credentials);
    if (session == null) return _subsonicLogin(client, credentials);
    return NavidromeClient._(
      credentials,
      client,
      session['token'] as String,
      session['subsonicSalt'] as String,
      session['subsonicToken'] as String,
      supportsNative: true,
    );
  }

  static Future<NavidromeClient> _subsonicLogin(http.Client http, Credentials credentials) async {
    final random = Random.secure();
    final salt = List.generate(_saltLength, (_) => random.nextInt(16).toRadixString(16)).join();
    final token = md5.convert(utf8.encode('${credentials.password}$salt')).toString();
    final client = NavidromeClient._(credentials, http, '', salt, token, supportsNative: false);
    try {
      await client._rest('ping');
    } on NavidromeException {
      rethrow;
    } catch (error) {
      throw NavidromeException('Could not reach ${credentials.server}');
    }
    return client;
  }

  static Future<Map<String, dynamic>?> _authenticate(http.Client client, Credentials credentials) async {
    final http.Response response;
    try {
      response = await client.post(
        Uri.parse('${credentials.server}/auth/login'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({'username': credentials.username, 'password': credentials.password}),
      );
    } catch (error) {
      throw NavidromeException('Could not reach ${credentials.server}');
    }
    if (response.statusCode == 401) throw NavidromeException('Wrong username or password', badCredentials: true);
    if (_noNativeApiStatuses.contains(response.statusCode)) return null;
    if (response.statusCode != 200) throw NavidromeException('Login failed (${response.statusCode})');
    try {
      final session = jsonDecode(response.body);
      return session is Map<String, dynamic> && session['token'] is String ? session : null;
    } on FormatException {
      return null;
    }
  }

  Future<void> _relogin() async {
    final session = (await _authenticate(_http, credentials))!;
    _jwt = session['token'] as String;
    _salt = session['subsonicSalt'] as String;
    _token = session['subsonicToken'] as String;
  }

  Map<String, String> get _authParams => {
    'u': credentials.username,
    't': _token,
    's': _salt,
    'v': _apiVersion,
    'c': _clientName,
    'f': 'json',
  };

  bool _discoverUnknown = true;

  /// True when this found the service just now. Asks again only as long as there was no clear answer.
  Future<bool> findDiscover() async {
    if (!_discoverUnknown) return false;
    try {
      discover = await DiscoverClient.find(_discoverUri, _http);
      _discoverUnknown = false;
    } catch (error) {
      debugPrint('Looking for the discover service: $error');
    }
    return discover != null;
  }

  Uri _discoverUri(String path, [Map<String, Object?> params = const {}]) => _signedUri('discover/$path', params);

  Uri _restUri(String method, [Map<String, Object?> params = const {}]) => _signedUri('rest/$method', params);

  Uri _signedUri(String path, Map<String, Object?> params) {
    final query = <String, dynamic>{..._authParams};
    params.forEach((key, value) {
      if (value == null) return;
      query[key] = value is List ? value.map((item) => '$item').toList() : '$value';
    });
    return _base.replace(path: '${_base.path}/$path', queryParameters: query);
  }

  Uri streamUri(String songId, {int? maxBitRate}) => isYoutubeId(songId)
      ? _discoverUri('songs/$songId/stream')
      : _restUri('stream', {'id': songId, 'maxBitRate': ?maxBitRate, if (maxBitRate != null) 'format': 'mp3'});

  Uri downloadUri(String songId, {int? opusKbps}) => isYoutubeId(songId)
      ? streamUri(songId)
      : opusKbps == null
      ? _restUri('download', {'id': songId})
      : _restUri('stream', {'id': songId, 'format': 'opus', 'maxBitRate': opusKbps});

  Uri coverUri(String? coverArtId, {int size = 300}) => coverArtId != null && coverArtId.startsWith('https://')
      ? Uri.parse(coverArtId.replaceFirst(_webCoverSize, '/${size}x$size-'))
      : _restUri('getCoverArt', {'id': coverArtId ?? '', 'size': size});

  Future<Map<String, dynamic>> _rest(String method, [Map<String, Object?> params = const {}]) async {
    final response = await _http.get(_restUri(method, params));
    if (response.statusCode != 200) throw NavidromeException('$method failed (${response.statusCode})');
    final body =
        (jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>)['subsonic-response']
            as Map<String, dynamic>;
    if (body['status'] != 'ok') {
      final error = body['error'] as Map<String, dynamic>?;
      throw NavidromeException(
        (error?['message'] as String?) ?? '$method failed',
        badCredentials: error?['code'] == _wrongCredentialsCode,
      );
    }
    return body;
  }

  Future<http.Response> _native(
    String method,
    String path, {
    Object? body,
    bool retry = true,
    Map<String, dynamic>? query,
  }) async {
    if (!supportsNative) throw NavidromeException('This server does not support that');
    final request = http.Request(method, _base.replace(path: '${_base.path}/api$path', queryParameters: query))
      ..headers['Content-Type'] = 'application/json'
      ..headers[_authHeader] = 'Bearer $_jwt';
    if (body != null) request.bodyBytes = utf8.encode(jsonEncode(body));
    final response = await http.Response.fromStream(await _http.send(request));
    final refreshed = response.headers[_authHeader];
    if (refreshed != null && refreshed.startsWith('Bearer ')) _jwt = refreshed.substring('Bearer '.length);
    if (response.statusCode == 401 && retry) {
      await _relogin();
      return _native(method, path, body: body, retry: false, query: query);
    }
    if (response.statusCode >= 300) {
      throw NavidromeException('Server said ${response.statusCode}: ${response.body.trim()}');
    }
    return response;
  }

  List<Map<String, dynamic>> _list(Object? value) =>
      ((value as List?) ?? const []).map((item) => Map<String, dynamic>.from(item as Map)).toList();

  Future<List<Playlist>> playlists() async {
    final body = await _rest('getPlaylists');
    final playlists = _list((body['playlists'] as Map?)?['playlist']).map(Playlist.fromJson).toList();
    playlists.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return playlists;
  }

  Future<(Playlist, List<Song>)> playlist(String id) async {
    final body = await _rest('getPlaylist', {'id': id});
    final json = body['playlist'] as Map<String, dynamic>;
    return (Playlist.fromJson(json), _list(json['entry']).map(Song.fromJson).toList());
  }

  Future<List<Artist>> artists() async {
    final body = await _rest('getArtists');
    final indexes = _list((body['artists'] as Map?)?['index']);
    return [for (final index in indexes) ..._list(index['artist']).map(Artist.fromJson)];
  }

  Future<(Artist, List<Album>)> artist(String id) async {
    final body = await _rest('getArtist', {'id': id});
    final json = body['artist'] as Map<String, dynamic>;
    return (Artist.fromJson(json), _list(json['album']).map(Album.fromJson).toList());
  }

  Future<(Album, List<Song>)> album(String id) async {
    final discover = this.discover;
    if (isYoutubeId(id) && discover != null) return discover.album(id);
    final body = await _rest('getAlbum', {'id': id});
    final json = body['album'] as Map<String, dynamic>;
    return (Album.fromJson(json), _list(json['song']).map(Song.fromJson).toList());
  }

  Future<List<Album>> albums({
    String type = 'alphabeticalByName',
    int offset = 0,
    int size = _albumPageSize,
    String? genre,
  }) async {
    final body = await _rest('getAlbumList2', {'type': type, 'offset': offset, 'size': size, 'genre': genre});
    return _list((body['albumList2'] as Map?)?['album']).map(Album.fromJson).toList();
  }

  Future<SearchResults> search(String query) async {
    final body = await _rest('search3', {
      'query': query,
      'artistCount': _searchResultCount,
      'albumCount': _searchResultCount,
      'songCount': _searchSongCount,
    });
    final result = (body['searchResult3'] as Map<String, dynamic>?) ?? const {};
    return SearchResults(
      artists: _list(result['artist']).map(Artist.fromJson).toList(),
      albums: _list(result['album']).map(Album.fromJson).toList(),
      songs: _list(result['song']).map(Song.fromJson).toList(),
    );
  }

  Future<SearchResults> starred() async {
    final body = await _rest('getStarred2');
    final result = (body['starred2'] as Map<String, dynamic>?) ?? const {};
    return SearchResults(
      artists: _list(result['artist']).map(Artist.fromJson).toList(),
      albums: _list(result['album']).map(Album.fromJson).toList(),
      songs: _list(result['song']).map(Song.fromJson).toList(),
    );
  }

  Future<void> setStarred({String? songId, String? albumId, String? artistId, required bool starred}) =>
      _rest(starred ? 'star' : 'unstar', {'id': songId, 'albumId': albumId, 'artistId': artistId});

  Future<void> scrobble(String songId, {required bool submission}) =>
      _rest('scrobble', {'id': songId, 'submission': submission});

  Future<String> createPlaylist(String name, {List<String> songIds = const []}) async {
    final body = await _rest('createPlaylist', {'name': name, 'songId': songIds});
    return (body['playlist'] as Map<String, dynamic>)['id'] as String;
  }

  Future<void> renamePlaylist(String id, String name) => _rest('updatePlaylist', {'playlistId': id, 'name': name});

  Future<void> addToPlaylist(String id, List<String> songIds) =>
      _rest('updatePlaylist', {'playlistId': id, 'songIdToAdd': songIds});

  Future<void> removeFromPlaylist(String id, List<int> indexes) =>
      _rest('updatePlaylist', {'playlistId': id, 'songIndexToRemove': indexes});

  Future<void> deletePlaylist(String id) => _rest('deletePlaylist', {'id': id});

  Future<SmartRules?> smartRules(String playlistId) async {
    final response = await _native('GET', '/playlist/$playlistId');
    final rules = (jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>)['rules'];
    return rules == null ? null : SmartRules.fromJson(Map<String, dynamic>.from(rules as Map));
  }

  Future<String> createSmartPlaylist(String name, SmartRules rules) async {
    final response = await _native('POST', '/playlist', body: {'name': name, 'rules': rules.toJson()});
    return (jsonDecode(response.body) as Map<String, dynamic>)['id'] as String;
  }

  Future<void> updateSmartPlaylist(String id, String name, SmartRules rules) =>
      _native('PUT', '/playlist/$id', body: {'name': name, 'rules': rules.toJson()});

  Future<String> libraryFingerprint() async {
    final results = await Future.wait([
      _rest('getPlaylists'),
      _rest('getScanStatus').catchError((Object _) => <String, dynamic>{}),
    ]);
    final playlists = _list(
      (results[0]['playlists'] as Map?)?['playlist'],
    ).map((item) => '${item['id']}:${item['name']}:${item['songCount']}:${item['changed']}').join('|');
    final scan = results[1]['scanStatus'] as Map?;
    final library = scan == null
        ? (await albums(type: 'newest', size: 1)).map((album) => album.id).join()
        : '${scan['count']}:${scan['lastScan']}';
    return '$playlists#$library';
  }

  Future<List<String>> genres() async {
    final body = await _rest('getGenres');
    final genres = _list((body['genres'] as Map?)?['genre']).map((genre) => genre['value'] as String).toList();
    genres.sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    return genres;
  }

  Future<List<RadioStation>> radioStations() async {
    final body = await _rest('getInternetRadioStations');
    final stations = _list(
      (body['internetRadioStations'] as Map?)?['internetRadioStation'],
    ).map(RadioStation.fromJson).toList();
    stations.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return stations;
  }

  Future<void> createRadioStation({required String name, required String streamUrl, String homePageUrl = ''}) => _rest(
    'createInternetRadioStation',
    {'name': name, 'streamUrl': streamUrl, if (homePageUrl.isNotEmpty) 'homepageUrl': homePageUrl},
  );

  Future<void> updateRadioStation(
    String id, {
    required String name,
    required String streamUrl,
    String homePageUrl = '',
  }) => _rest('updateInternetRadioStation', {
    'id': id,
    'name': name,
    'streamUrl': streamUrl,
    if (homePageUrl.isNotEmpty) 'homepageUrl': homePageUrl,
  });

  Future<void> deleteRadioStation(String id) => _rest('deleteInternetRadioStation', {'id': id});

  Future<List<Song>> randomSongs({int size = 50, String? genre}) async {
    final body = await _rest('getRandomSongs', {'size': size, 'genre': genre});
    return _list((body['randomSongs'] as Map?)?['song']).map(Song.fromJson).toList();
  }

  Future<List<Song>> similarSongs(String id, {int count = 30}) async {
    final body = await _rest('getSimilarSongs2', {'id': id, 'count': count});
    return _list((body['similarSongs2'] as Map?)?['song']).map(Song.fromJson).toList();
  }

  Future<List<Song>> sortedSongs({
    required String sort,
    bool descending = true,
    bool starredOnly = false,
    int limit = 50,
  }) async {
    final query = {
      '_sort': sort,
      '_order': descending ? 'DESC' : 'ASC',
      '_start': '0',
      '_end': '$limit',
      if (starredOnly) 'starred': 'true',
    };
    final response = await _native('GET', '/song', query: query);
    final list = jsonDecode(utf8.decode(response.bodyBytes)) as List;
    return list.map((item) => Song.fromNative(Map<String, dynamic>.from(item as Map))).toList();
  }

  Future<List<({String songId, DateTime at})>> plays({int limit = 5000}) async {
    final response = await _native(
      'GET',
      '/scrobble',
      query: {'_sort': 'submission_time', '_order': 'DESC', '_start': '0', '_end': '$limit'},
    );
    final list = jsonDecode(utf8.decode(response.bodyBytes)) as List;
    return [
      for (final item in list.cast<Map<String, dynamic>>())
        (
          songId: item['mediaFileId'] as String,
          at: DateTime.fromMillisecondsSinceEpoch(
            (item['submissionTime'] as num).toInt() * Duration.millisecondsPerSecond,
          ),
        ),
    ];
  }

  Future<List<Song>> songsByIds(List<String> ids) async {
    final response = await _native('GET', '/song', query: {'id': ids, '_start': '0', '_end': '${ids.length}'});
    final list = jsonDecode(utf8.decode(response.bodyBytes)) as List;
    return list.map((item) => Song.fromNative(Map<String, dynamic>.from(item as Map))).toList();
  }

  Future<List<({String name, int songs})>> genreCounts() async {
    final body = await _rest('getGenres');
    final genres = _list(
      (body['genres'] as Map?)?['genre'],
    ).map((genre) => (name: genre['value'] as String, songs: (genre['songCount'] as num?)?.toInt() ?? 0)).toList();
    genres.sort((a, b) => b.songs.compareTo(a.songs));
    return genres;
  }

  void close() => _http.close();
}
