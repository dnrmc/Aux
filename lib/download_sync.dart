import 'dart:async';

import 'package:flutter/foundation.dart';

import 'api/models.dart';
import 'api/navidrome_client.dart';
import 'app_state.dart';
import 'downloads.dart';
import 'mixes.dart';

const mixCollectionPrefix = 'mix:';

String mixCollectionId(String mixId) => '$mixCollectionPrefix$mixId';

class DownloadSync extends ChangeNotifier {
  DownloadSync(this.state);

  static const _interval = Duration(minutes: 30);
  static const _minimumGap = Duration(minutes: 5);

  final AppState state;
  Timer? _timer;
  bool _running = false;
  DateTime? lastRun;
  int lastChanges = 0;
  String? lastError;

  bool get running => _running;

  void start() {
    state.addListener(_maybeRun);
    _timer = Timer.periodic(_interval, (_) => run());
    _maybeRun();
  }

  @override
  void dispose() {
    _timer?.cancel();
    state.removeListener(_maybeRun);
    super.dispose();
  }

  void _maybeRun() {
    final previous = lastRun;
    if (!state.online || _running) return;
    if (previous != null && DateTime.now().difference(previous) < _minimumGap) return;
    run();
  }

  bool _sameDay(DateTime? a, DateTime b) => a != null && a.year == b.year && a.month == b.month && a.day == b.day;

  Future<void> run({bool force = false}) async {
    final downloads = state.downloads;
    if (_running || !state.online || !downloads.supported) return;
    final collections = downloads.playlists;
    if (collections.isEmpty) {
      lastRun = DateTime.now();
      notifyListeners();
      return;
    }
    _running = true;
    lastError = null;
    notifyListeners();
    final client = state.client;
    final now = DateTime.now();
    var changes = 0;
    List<Mix>? mixes;
    try {
      for (final collection in collections) {
        final id = collection.playlist.id;
        try {
          if (collection.kind == DownloadKind.playlist) {
            final (playlist, songs) = await client.playlist(id);
            changes += await downloads.replaceSongs(id, songs, playlist: playlist);
          } else {
            if (!force && _sameDay(collection.syncedAt, now)) continue;
            mixes ??= await buildMixes(client);
            final mixId = id.substring(mixCollectionPrefix.length);
            final mix = mixes.where((candidate) => candidate.id == mixId).firstOrNull;
            if (mix == null) continue;
            final songs = await mix.load();
            if (songs.isEmpty) continue;
            changes += await downloads.replaceSongs(id, songs, playlist: mixPlaylist(mixId, mix.title, songs));
          }
        } on NavidromeException catch (error) {
          debugPrint('Sync of $id skipped: $error');
        }
      }
      lastChanges = changes;
    } catch (error) {
      lastError = '$error';
    } finally {
      _running = false;
      lastRun = DateTime.now();
      notifyListeners();
    }
  }
}

Playlist mixPlaylist(String mixId, String title, List<Song> songs) => Playlist(
  id: mixCollectionId(mixId),
  name: title,
  songCount: songs.length,
  duration: songs.fold(0, (total, song) => total + song.duration),
  coverArt: songs.where((song) => song.coverArt != null).firstOrNull?.coverArt,
);

String timeAgo(DateTime? moment) {
  if (moment == null) return 'never';
  final elapsed = DateTime.now().difference(moment);
  if (elapsed.inMinutes < 1) return 'just now';
  if (elapsed.inHours < 1) return '${elapsed.inMinutes} min ago';
  if (elapsed.inDays < 1) return '${elapsed.inHours} h ago';
  return '${moment.year}-${moment.month.toString().padLeft(2, '0')}-${moment.day.toString().padLeft(2, '0')}';
}
