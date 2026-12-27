import 'dart:async';

import 'package:flutter/widgets.dart';

import 'api/discover_client.dart';
import 'api/models.dart';
import 'api/navidrome_client.dart';
import 'download_sync.dart';
import 'downloads.dart';
import 'player.dart';
import 'session.dart';
import 'settings.dart';

enum SessionStatus { starting, signedOut, online, offline }

class AppState extends ChangeNotifier {
  AppState({required this.player, required this.downloads, required this.settings}) {
    settings.addListener(_settingsChanged);
    player.onProblem = _notices.add;
    downloads.onProblem = _notices.add;
  }

  static const _savePoll = Duration(seconds: 3);
  static const _saveTimeout = Duration(minutes: 30);
  static const _playlistTimeout = Duration(hours: 2);
  static const _maxProgressFailures = 10;

  final AuxPlayer player;
  final Downloads downloads;
  final AuxSettings settings;
  late final DownloadSync downloadSync = DownloadSync(this);
  NavidromeClient? _client;
  Credentials? _credentials;
  SessionStatus status = SessionStatus.starting;
  String? lastError;
  int libraryVersion = 0;
  final _notices = StreamController<String>.broadcast();

  Stream<String> get notices => _notices.stream;

  NavidromeClient get client => _client!;

  bool get online => _client != null;

  Future<void> restore() async {
    final saved = await SessionStore.load();
    if (saved == null) {
      _setStatus(SessionStatus.signedOut);
      return;
    }
    _credentials = saved;
    await _connect(saved);
  }

  Future<void> signIn(Credentials credentials) async {
    final client = await NavidromeClient.login(credentials);
    await client.findDiscover();
    await SessionStore.save(credentials);
    _credentials = credentials;
    attach(client);
  }

  Future<void> retry() async {
    final saved = _credentials;
    if (saved != null) await _connect(saved);
  }

  Future<void> _connect(Credentials credentials) async {
    try {
      final client = await NavidromeClient.login(credentials);
      await client.findDiscover();
      attach(client);
    } on NavidromeException catch (error) {
      lastError = error.message;
      if (error.badCredentials) {
        _setStatus(SessionStatus.signedOut);
      } else {
        _setStatus(SessionStatus.offline);
      }
    }
  }

  @visibleForTesting
  void attach(NavidromeClient client) {
    client.mixInDiscover = settings.mixInDiscover;
    _client = client;
    player.client = client;
    downloads.client = client;
    lastError = null;
    _setStatus(SessionStatus.online);
  }

  Future<void> signOut() async {
    await player.reset();
    await SessionStore.clear();
    _client?.close();
    _client = null;
    player.client = null;
    downloads.client = null;
    _setStatus(SessionStatus.signedOut);
  }

  void libraryChanged() {
    libraryVersion++;
    notifyListeners();
  }

  Future<Song> toggleStar(Song song) async {
    final updated = song.copyWith(starred: !song.starred);
    await client.setStarred(songId: song.id, starred: updated.starred);
    player.updateSong(updated);
    libraryChanged();
    return updated;
  }

  void _settingsChanged() {
    _client?.mixInDiscover = settings.mixInDiscover;
    notifyListeners();
  }

  Future<void> saveToLibrary(List<Song> songs) async {
    final discover = client.discover;
    final wanted = {for (final song in songs.where((song) => song.isYoutube)) song.id: song};
    if (discover == null || wanted.isEmpty) return;
    final label = wanted.length == 1 ? wanted.values.first.title : '${wanted.length} songs';
    await wanted.keys.map(discover.save).wait;
    _notices.add('Saving $label to your library');
    unawaited(_followSave(discover, wanted.keys.toSet(), label));
  }

  Future<void> _followSave(DiscoverClient discover, Set<String> waiting, String label) async {
    final deadline = DateTime.now().add(_saveTimeout);
    var failed = 0;
    while (waiting.isNotEmpty && DateTime.now().isBefore(deadline)) {
      await Future<void>.delayed(_savePoll);
      for (final id in waiting.toList()) {
        try {
          final state = await discover.saveState(id);
          if (state != SaveState.done && state != SaveState.failed) continue;
          waiting.remove(id);
          if (state == SaveState.failed) failed++;
        } catch (error) {
          debugPrint('Save status of $id: $error');
        }
      }
    }
    failed += waiting.length;
    _notices.add(
      failed == 0 ? 'Saved $label. It shows up in your library in a moment.' : 'Could not save $failed of $label',
    );
  }

  Future<void> createPlaylist(String name, List<Song> songs) async {
    if (songs.every((song) => song.inLibrary)) {
      await client.createPlaylist(name, songIds: songs.map((song) => song.id).toList());
      libraryChanged();
      _notices.add('Created $name');
      return;
    }
    final id = await client.createPlaylist(name);
    libraryChanged();
    await addToPlaylist(id, name, songs);
  }

  /// Navidrome only takes songs of the library, so the service saves the others first. It goes on without this app.
  Future<void> addToPlaylist(String playlistId, String name, List<Song> songs) async {
    final ids = songs.map((song) => song.id).toList();
    if (songs.every((song) => song.inLibrary)) {
      await client.addToPlaylist(playlistId, ids);
      libraryChanged();
      _notices.add('Added to $name');
      return;
    }
    final discover = client.discover;
    if (discover == null) throw DiscoverException('YouTube is not available');
    final job = await discover.addToPlaylist(playlistId, ids);
    final label = songs.length == 1 ? songs.single.title : '${songs.length} songs';
    _notices.add('Adding $label to $name, saving to your library first');
    unawaited(_followPlaylist(discover, job, name, songs.length));
  }

  Future<void> _followPlaylist(DiscoverClient discover, String job, String name, int total) async {
    final deadline = DateTime.now().add(_playlistTimeout);
    var failures = 0;
    while (failures < _maxProgressFailures && DateTime.now().isBefore(deadline)) {
      await Future<void>.delayed(_savePoll);
      if (_client?.discover != discover) return;
      try {
        final progress = await discover.playlistProgress(job);
        failures = 0;
        if (!progress.finished) continue;
        libraryChanged();
        _notices.add(
          progress.error != null
              ? 'Could not add everything to $name'
              : progress.failed == 0
              ? 'Added to $name'
              : 'Added to $name, but ${progress.failed} of $total could not be saved',
        );
        return;
      } catch (error) {
        debugPrint('Playlist progress: $error');
        failures++;
      }
    }
  }

  void _setStatus(SessionStatus value) {
    status = value;
    notifyListeners();
  }
}

class AuxScope extends InheritedNotifier<AppState> {
  const AuxScope({super.key, required AppState state, required super.child}) : super(notifier: state);

  static AppState of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<AuxScope>()!.notifier!;

  static AppState read(BuildContext context) => context.getInheritedWidgetOfExactType<AuxScope>()!.notifier!;
}
