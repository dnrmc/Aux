import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import 'api/models.dart';
import 'app_state.dart';
import 'settings.dart';

const actionScheme = 'aux';
const _playHost = 'play';
const _coverPixels = 300;
const _onlineWait = Duration(seconds: 20);

String shortcutUri(TabSpec spec) => '$actionScheme://$_playHost/${spec.type.name}/${spec.id}';

class WidgetBridge {
  WidgetBridge(this.state);

  static const _channel = MethodChannel('aux/widgets');

  final AppState state;
  String? _lastSignature;
  String? _lastShortcuts;
  String? _coverSongId;
  String? _coverPath;

  static bool get supported => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  void start() {
    if (!supported) return;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'action') await _handle(call.arguments as String);
    });
    final player = state.player;
    player.current.addListener(_pushNowPlaying);
    player.onAir.addListener(_pushNowPlaying);
    player.playingStream.listen((_) => _pushNowPlaying());
    state.settings.addListener(_pushShortcuts);
    _pushShortcuts();
    _pushNowPlaying();
    _channel.invokeMethod<String>('takeAction').then((action) {
      if (action != null) _handle(action);
    });
  }

  Future<void> _pushNowPlaying() async {
    final player = state.player;
    final song = player.current.value;
    final playing = player.isPlaying;
    final artist = song == null ? null : (song.isRadio ? (player.onAir.value ?? 'Live radio') : song.artist);
    final cover = await _cover(song);
    final signature = '${song?.id}|$artist|$playing|$cover';
    if (signature == _lastSignature) return;
    _lastSignature = signature;
    await _channel.invokeMethod('nowPlaying', {
      'title': song?.title,
      'artist': artist,
      'playing': playing,
      'cover': cover,
    });
  }

  Future<String?> _cover(Song? song) async {
    if (song == null || song.coverArt == null || !state.online) return null;
    if (song.id == _coverSongId) return _coverPath;
    _coverSongId = song.id;
    try {
      final response = await http.get(state.client.coverUri(song.coverArt, size: _coverPixels));
      if (response.statusCode != 200) return _coverPath = null;
      final folder = await getTemporaryDirectory();
      final file = File('${folder.path}/widget_cover.jpg');
      await file.writeAsBytes(response.bodyBytes);
      return _coverPath = file.path;
    } catch (error) {
      debugPrint('Widget cover failed: $error');
      return _coverPath = null;
    }
  }

  void _pushShortcuts() {
    final json = jsonEncode([
      for (final spec in state.settings.widgetShortcuts)
        {'uri': shortcutUri(spec), 'name': spec.label, 'kind': spec.type.name},
    ]);
    if (json == _lastShortcuts) return;
    _lastShortcuts = json;
    _channel.invokeMethod('shortcuts', {'json': json});
  }

  Future<bool> _whenOnline() async {
    if (state.online) return true;
    final completer = Completer<bool>();
    void listener() {
      if (state.online && !completer.isCompleted) completer.complete(true);
    }

    state.addListener(listener);
    final online = await completer.future.timeout(_onlineWait, onTimeout: () => false);
    state.removeListener(listener);
    return online;
  }

  Future<void> _handle(String action) async {
    final uri = Uri.tryParse(action);
    if (uri == null || uri.host != _playHost || uri.pathSegments.length != 2) return;
    final type = TabType.values.asNameMap()[uri.pathSegments[0]];
    final id = uri.pathSegments[1];
    if (type == null || !await _whenOnline()) return;
    try {
      if (type == TabType.playlist) {
        final (_, songs) = await state.client.playlist(id);
        await state.player.playSongs(songs, shuffle: true);
      } else if (type == TabType.station) {
        final station = (await state.client.radioStations()).where((candidate) => candidate.id == id).firstOrNull;
        if (station != null) await state.player.playSongs([Song.fromRadio(station)]);
      }
    } catch (error) {
      debugPrint('Widget action $action failed: $error');
    }
  }
}
