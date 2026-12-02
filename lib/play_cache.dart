import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';
import 'package:path_provider/path_provider.dart';

import 'api/models.dart';
import 'settings.dart';

class PlayCache {
  PlayCache._(this._root, this._settings);

  static const _partialSuffixes = ['.part', '.mime'];

  final Directory? _root;
  final AuxSettings _settings;

  bool get supported => _root != null;

  static Future<PlayCache> open(AuxSettings settings) async {
    if (kIsWeb) return PlayCache._(null, settings);
    final base = await getApplicationCacheDirectory();
    final root = Directory('${base.path}${Platform.pathSeparator}songs');
    await root.create(recursive: true);
    return PlayCache._(root, settings);
  }

  File _file(Song song) => File('${_root!.path}${Platform.pathSeparator}${song.id}.${song.suffix}');

  File? cached(Song song) {
    if (!supported) return null;
    final file = _file(song);
    return file.existsSync() ? file : null;
  }

  AudioSource source(Song song, Uri uri) {
    if (!supported || !_settings.cacheEnabled) return AudioSource.uri(uri);
    final file = _file(song);
    if (file.existsSync()) {
      try {
        file.setLastModifiedSync(DateTime.now());
      } catch (_) {}
      return AudioSource.file(file.path);
    }
    return LockCachingAudioSource(uri, cacheFile: file);
  }

  List<File> _completeFiles() => [
    for (final entity in _root!.listSync())
      if (entity is File && !_partialSuffixes.any(entity.path.endsWith)) entity,
  ];

  Future<int> sizeBytes() async {
    if (!supported) return 0;
    return _completeFiles().fold<int>(0, (total, file) => total + file.lengthSync());
  }

  Future<void> prune({String? keepSongId}) async {
    if (!supported) return;
    final limit = _settings.cacheLimitBytes;
    final files = _completeFiles()..sort((a, b) => a.lastModifiedSync().compareTo(b.lastModifiedSync()));
    var total = files.fold<int>(0, (sum, file) => sum + file.lengthSync());
    for (final file in files) {
      if (total <= limit) break;
      if (keepSongId != null && file.uri.pathSegments.last.startsWith(keepSongId)) continue;
      total -= file.lengthSync();
      try {
        file.deleteSync();
      } catch (_) {}
    }
  }

  Future<void> clear() async {
    if (!supported) return;
    for (final entity in _root!.listSync()) {
      try {
        entity.deleteSync(recursive: true);
      } catch (_) {}
    }
  }
}
