import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import 'api/models.dart';
import 'api/navidrome_client.dart';
import 'network.dart';
import 'settings.dart';

enum DownloadStatus { idle, running, waitingForWifi, storageFull }

enum DownloadKind { playlist, mix }

class DownloadedPlaylist {
  const DownloadedPlaylist(this.playlist, this.songIds, {this.kind = DownloadKind.playlist, this.syncedAt});

  final Playlist playlist;
  final List<String> songIds;
  final DownloadKind kind;
  final DateTime? syncedAt;

  DownloadedPlaylist copyWith({List<String>? songIds, DateTime? syncedAt, Playlist? playlist}) => DownloadedPlaylist(
    playlist ?? this.playlist,
    songIds ?? this.songIds,
    kind: kind,
    syncedAt: syncedAt ?? this.syncedAt,
  );

  Map<String, dynamic> toJson() => {
    'playlist': playlist.toJson(),
    'songIds': songIds,
    'kind': kind.name,
    if (syncedAt != null) 'syncedAt': syncedAt!.toIso8601String(),
  };

  factory DownloadedPlaylist.fromJson(Map<String, dynamic> json) => DownloadedPlaylist(
    Playlist.fromJson(Map<String, dynamic>.from(json['playlist'] as Map)),
    List<String>.from(json['songIds'] as List),
    kind: DownloadKind.values.asNameMap()[json['kind']] ?? DownloadKind.playlist,
    syncedAt: DateTime.tryParse((json['syncedAt'] ?? '') as String),
  );
}

class Downloads extends ChangeNotifier {
  Downloads._(this._root);

  static const _indexFile = 'index.json';
  static const _parallelDownloads = 3;
  static const _progressSteps = 50;
  static const _opusSuffix = 'opus';
  static const _bytesPerKbpsSecond = 125;
  static const _opusOverhead = 1.15;
  static const _estimatedProgressCap = 0.95;
  static const _stallTimeout = Duration(seconds: 30);
  static const _maxAttempts = 3;
  static const _maxYoutubeAttempts = 2;
  static const _etaWarmup = Duration(seconds: 5);

  final Directory? _root;
  final Map<String, Song> _songs = {};
  final Map<String, DownloadedPlaylist> _playlists = {};
  final Set<String> _standalone = {};
  final Map<String, double> _progress = {};
  final List<Song> _pending = [];
  final Map<String, Song> _active = {};
  final Map<String, Song> _queuedSongs = {};
  final Map<String, int> _encoded = {};
  int _running = 0;
  int _generation = 0;
  final Map<String, int> _attempts = {};
  final Stopwatch _runClock = Stopwatch();
  int _runBytes = 0;
  int _usedBytes = 0;
  int _reservedBytes = 0;
  DownloadStatus _status = DownloadStatus.idle;
  NavidromeClient? _client;
  AuxSettings? _settings;
  int? _appliedQuality;
  NetworkWatch? _network;
  void Function(String message)? onProblem;

  DownloadStatus get status => _status;

  NavidromeClient? get client => _client;

  set client(NavidromeClient? value) {
    _client = value;
    if (value == null) return;
    _applyQuality();
    _pump();
  }

  int encodedKbps(String songId) => _encoded[songId] ?? AuxSettings.originalQuality;

  List<Song> get active => _active.values.toList();

  List<Song> get pending => List.unmodifiable(_pending);

  int get usedBytes => _usedBytes;

  bool get supported => _root != null;

  List<Song> get songs =>
      _songs.values.toList()..sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));

  List<DownloadedPlaylist> get playlists =>
      _playlists.values.toList()
        ..sort((a, b) => a.playlist.name.toLowerCase().compareTo(b.playlist.name.toLowerCase()));

  Map<String, double> get progress => Map.unmodifiable(_progress);

  int get queuedCount => _pending.length + _running;

  bool isQueued(String songId) => _progress.containsKey(songId);

  Song? queuedSong(String songId) => _queuedSongs[songId];

  double? progressOf(String songId) => _active.containsKey(songId) ? _progress[songId] : null;

  bool isDownloaded(String songId) => _songs.containsKey(songId);

  bool isPlaylistDownloaded(String playlistId) => _playlists.containsKey(playlistId);

  DownloadedPlaylist? collection(String id) => _playlists[id];

  Uri? localUri(Song song) => supported && _songs.containsKey(song.id) ? _fileFor(_songs[song.id]!).uri : null;

  Song? song(String id) => _songs[id];

  List<Song> songsOf(DownloadedPlaylist playlist) => [
    for (final id in playlist.songIds)
      if (_songs[id] != null) _songs[id]!,
  ];

  void attach(AuxSettings settings, NetworkWatch network) {
    _settings = settings;
    _network = network;
    settings.addListener(_pump);
    settings.addListener(_qualityChanged);
    network.addListener(_pump);
  }

  static Future<Downloads> open() async {
    if (kIsWeb) return Downloads._(null);
    final base = await getApplicationSupportDirectory();
    final root = Directory('${base.path}${Platform.pathSeparator}downloads');
    await root.create(recursive: true);
    final downloads = Downloads._(root);
    await downloads._loadIndex();
    return downloads;
  }

  File _fileFor(Song song) => _fileAt(song, encodedKbps(song.id));

  File _fileAt(Song song, int kbps) => File(
    '${_root!.path}${Platform.pathSeparator}${song.id}.${kbps == AuxSettings.originalQuality ? song.suffix : _opusSuffix}',
  );

  int _targetKbps(Song song) => _settings?.encodingFor(song) ?? AuxSettings.originalQuality;

  int _expectedSize(Song song) {
    final kbps = _targetKbps(song);
    if (song.size == 0) return song.duration * song.bitRate * _bytesPerKbpsSecond;
    return kbps == AuxSettings.originalQuality
        ? song.size
        : (song.duration * kbps * _bytesPerKbpsSecond * _opusOverhead).round();
  }

  void _qualityChanged() {
    if (_settings?.downloadQuality != _appliedQuality) _applyQuality();
  }

  void _applyQuality() {
    final settings = _settings;
    if (settings == null || _client == null || !supported) return;
    _appliedQuality = settings.downloadQuality;
    var queued = false;
    for (final song in _songs.values) {
      if (_targetKbps(song) == encodedKbps(song.id) || _progress.containsKey(song.id)) continue;
      _progress[song.id] = 0;
      _queuedSongs[song.id] = song;
      _pending.add(song);
      queued = true;
    }
    if (!queued) return;
    notifyListeners();
    _pump();
  }

  File get _index => File('${_root!.path}${Platform.pathSeparator}$_indexFile');

  Future<void> _loadIndex() async {
    if (!await _index.exists()) return;
    final json = jsonDecode(await _index.readAsString()) as Map<String, dynamic>;
    (json['encoded'] as Map? ?? const {}).forEach((id, kbps) => _encoded['$id'] = (kbps as num).toInt());
    for (final song in (json['songs'] as List? ?? const [])) {
      final parsed = Song.fromJson(Map<String, dynamic>.from(song as Map));
      final file = _fileFor(parsed);
      if (await file.exists()) {
        _songs[parsed.id] = parsed;
        _usedBytes += await file.length();
      }
    }
    for (final playlist in (json['playlists'] as List? ?? const [])) {
      final parsed = DownloadedPlaylist.fromJson(Map<String, dynamic>.from(playlist as Map));
      _playlists[parsed.playlist.id] = parsed;
    }
    _standalone.addAll(List<String>.from(json['standalone'] as List? ?? const []));
    for (final item in (json['queue'] as List? ?? const [])) {
      final song = Song.fromJson(Map<String, dynamic>.from(item as Map));
      if (_songs.containsKey(song.id) || _progress.containsKey(song.id)) continue;
      _progress[song.id] = 0;
      _queuedSongs[song.id] = song;
      _pending.add(song);
    }
  }

  Future<void> _saves = Future.value();

  @visibleForTesting
  Future<void> get settled => _saves;

  /// One after the other: they all write the same temporary file.
  Future<void> _saveIndex() => _saves = _saves
      .then((_) => _writeIndex())
      .catchError((Object error) => debugPrint('Could not save the download index: $error'));

  Future<void> _writeIndex() async {
    if (!supported) return;
    final json = {
      'songs': _songs.values.map((song) => song.toJson()).toList(),
      'playlists': _playlists.values.map((playlist) => playlist.toJson()).toList(),
      'standalone': _standalone.toList(),
      'encoded': _encoded,
      'queue': [..._active.values, ..._pending].map((song) => song.toJson()).toList(),
    };
    final temp = File('${_index.path}.tmp');
    await temp.writeAsString(jsonEncode(json));
    await temp.rename(_index.path);
  }

  Duration? get eta {
    if (_status != DownloadStatus.running || _runClock.elapsed < _etaWarmup || _runBytes == 0) return null;
    var remaining = 0.0;
    for (final song in _pending) {
      remaining += _expectedSize(song);
    }
    for (final song in _active.values) {
      remaining += _expectedSize(song) * (1 - (_progress[song.id] ?? 0));
    }
    final bytesPerSecond = _runBytes / _runClock.elapsedMilliseconds * Duration.millisecondsPerSecond;
    return Duration(seconds: (remaining / bytesPerSecond).ceil());
  }

  void _setStatus(DownloadStatus value) {
    if (value == _status) return;
    if (value == DownloadStatus.running) {
      _runBytes = 0;
      _runClock
        ..reset()
        ..start();
    } else {
      _runClock.stop();
    }
    _status = value;
    notifyListeners();
  }

  void cancel(String songId) {
    final index = _pending.indexWhere((song) => song.id == songId);
    if (index < 0) return;
    _pending.removeAt(index);
    _progress.remove(songId);
    _queuedSongs.remove(songId);
    _saveIndex();
    notifyListeners();
  }

  void cancelPending() {
    for (final song in _pending) {
      _progress.remove(song.id);
      _queuedSongs.remove(song.id);
    }
    _pending.clear();
    _saveIndex();
    _setStatus(_running > 0 ? DownloadStatus.running : DownloadStatus.idle);
    notifyListeners();
  }

  void enqueue(Iterable<Song> songs, {bool standalone = true}) {
    if (!supported) return;
    var marked = false;
    for (final song in songs.where((song) => !song.isRadio)) {
      if (standalone) marked = _standalone.add(song.id) || marked;
      if (_songs.containsKey(song.id) || _progress.containsKey(song.id)) continue;
      _progress[song.id] = 0;
      _queuedSongs[song.id] = song;
      _pending.add(song);
    }
    if (marked || _pending.isNotEmpty) _saveIndex();
    notifyListeners();
    _pump();
  }

  Future<void> downloadPlaylist(
    Playlist playlist,
    List<Song> songs, {
    DownloadKind kind = DownloadKind.playlist,
  }) async {
    _playlists[playlist.id] = DownloadedPlaylist(
      playlist,
      songs.where((song) => !song.isRadio).map((song) => song.id).toList(),
      kind: kind,
      syncedAt: DateTime.now(),
    );
    await _saveIndex();
    enqueue(songs, standalone: false);
  }

  Future<int> replaceSongs(String collectionId, List<Song> songs, {Playlist? playlist}) async {
    final current = _playlists[collectionId];
    if (current == null) return 0;
    final newIds = songs.map((song) => song.id).toList();
    final removed = current.songIds.toSet().difference(newIds.toSet());
    final added = songs.where((song) => !current.songIds.contains(song.id)).length;
    _playlists[collectionId] = current.copyWith(songIds: newIds, syncedAt: DateTime.now(), playlist: playlist);
    await _deleteOrphans(removed);
    await _saveIndex();
    enqueue(songs, standalone: false);
    return added + removed.length;
  }

  Future<void> _deleteOrphans(Iterable<String> candidates) async {
    final stillUsed = {for (final other in _playlists.values) ...other.songIds};
    for (final id in candidates) {
      if (stillUsed.contains(id) || _standalone.contains(id)) continue;
      cancel(id);
      await _deleteFile(id);
    }
  }

  Future<void> _deleteFile(String songId) async {
    final song = _songs.remove(songId);
    if (song == null) return;
    final file = _fileFor(song);
    _encoded.remove(songId);
    if (await file.exists()) {
      _usedBytes -= await file.length();
      await file.delete();
    }
  }

  void _pump() {
    if (_pending.isEmpty) {
      _setStatus(_running > 0 ? DownloadStatus.running : DownloadStatus.idle);
      return;
    }
    // Offline: the queue waits, the client setter starts it again.
    if (_client == null) return;
    if (_settings?.wifiOnlyDownloads == true && _network?.onWifi == false) {
      _setStatus(DownloadStatus.waitingForWifi);
      return;
    }
    while (_running < _parallelDownloads && _pending.isNotEmpty) {
      // YouTube refuses an address that asks for many songs at once.
      final youtubeBusy = _active.values.any((song) => song.isYoutube);
      final index = _pending.indexWhere((song) => !youtubeBusy || !song.isYoutube);
      if (index < 0) return;
      final song = _pending[index];
      final limit = _settings?.downloadLimitBytes ?? AuxSettings.unlimited;
      final expected = _expectedSize(song);
      if (limit != AuxSettings.unlimited && _usedBytes + _reservedBytes + expected > limit) {
        _setStatus(DownloadStatus.storageFull);
        return;
      }
      _pending.removeAt(index);
      _reservedBytes += expected;
      _active[song.id] = song;
      _running++;
      _setStatus(DownloadStatus.running);
      _download(song).whenComplete(() {
        _running--;
        _active.remove(song.id);
        _reservedBytes -= expected;
        _saveIndex();
        _pump();
      });
    }
  }

  Future<void> _download(Song song) async {
    final api = client;
    if (api == null) {
      _progress.remove(song.id);
      notifyListeners();
      return;
    }
    final generation = _generation;
    final kbps = _targetKbps(song);
    final transcode = kbps != AuxSettings.originalQuality;
    final previous = _songs.containsKey(song.id) ? _fileFor(_songs[song.id]!) : null;
    final target = _fileAt(song, kbps);
    final partial = File('${target.path}.part');
    final httpClient = http.Client();
    var retry = false;
    try {
      if (song.isYoutube) {
        final discover = api.discover;
        if (discover == null) throw StateError('YouTube is not available');
        await discover.waitUntilReady(song.id);
      }
      final response = await httpClient
          .send(http.Request('GET', api.downloadUri(song.id, opusKbps: transcode ? kbps : null)))
          .timeout(_stallTimeout);
      if (response.statusCode != 200) throw HttpException('HTTP ${response.statusCode}');
      final total = response.contentLength ?? _expectedSize(song);
      final cap = response.contentLength == null ? _estimatedProgressCap : 1.0;
      var received = 0;
      final sink = partial.openWrite();
      try {
        await for (final chunk in response.stream.timeout(_stallTimeout)) {
          sink.add(chunk);
          received += chunk.length;
          _runBytes += chunk.length;
          if (total > 0) {
            final fraction = (received / total).clamp(0.0, cap);
            if ((fraction * _progressSteps).floor() > ((_progress[song.id] ?? 0) * _progressSteps).floor()) {
              _progress[song.id] = fraction;
              notifyListeners();
            }
          }
        }
      } finally {
        await sink.close();
      }
      if (generation != _generation) {
        await partial.delete();
        return;
      }
      if (previous != null && await previous.exists()) {
        _usedBytes -= await previous.length();
        if (previous.path != target.path) await previous.delete();
      }
      await partial.rename(target.path);
      _usedBytes += await target.length();
      _songs[song.id] = song;
      if (transcode) {
        _encoded[song.id] = kbps;
      } else {
        _encoded.remove(song.id);
      }
      await _saveIndex();
    } catch (error) {
      debugPrint('Download of ${song.id} failed: $error');
      if (await partial.exists()) await partial.delete();
      final attempts = (_attempts[song.id] ?? 0) + 1;
      _attempts[song.id] = attempts;
      final most = song.isYoutube ? _maxYoutubeAttempts : _maxAttempts;
      retry = attempts < most && generation == _generation;
      if (!retry && generation == _generation && _standalone.contains(song.id)) {
        onProblem?.call('Could not download ${song.title}');
      }
    } finally {
      httpClient.close();
      if (retry) {
        _progress[song.id] = 0;
        _pending.add(song);
      } else {
        _attempts.remove(song.id);
        _progress.remove(song.id);
        _queuedSongs.remove(song.id);
      }
      notifyListeners();
    }
  }

  Future<void> removeAll() async {
    _generation++;
    cancelPending();
    _playlists.clear();
    _standalone.clear();
    for (final id in _songs.keys.toList()) {
      await _deleteFile(id);
    }
    _encoded.clear();
    await _saveIndex();
    notifyListeners();
  }

  Future<void> removeSong(String songId) async {
    _standalone.remove(songId);
    final stillUsed = {for (final other in _playlists.values) ...other.songIds};
    if (!stillUsed.contains(songId)) await _deleteFile(songId);
    await _saveIndex();
    notifyListeners();
  }

  Future<void> removePlaylist(String playlistId) async {
    final removed = _playlists.remove(playlistId);
    if (removed != null) await _deleteOrphans(removed.songIds);
    await _saveIndex();
    notifyListeners();
  }
}
