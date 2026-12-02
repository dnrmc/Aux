import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'app_state.dart';

class WindowsMedia {
  WindowsMedia(this.state);

  static const _channel = MethodChannel('aux/windows_media');
  static const _coverPixels = 300;

  final AppState state;
  String? _lastSignature;

  static bool get supported => !kIsWeb && defaultTargetPlatform == TargetPlatform.windows;

  void start() {
    if (!supported) return;
    final player = state.player;
    _channel.setMethodCallHandler((call) async {
      if (call.method != 'button') return;
      switch (call.arguments as String) {
        case 'play':
          await player.play();
        case 'pause':
          await player.pause();
        case 'next':
          await player.skipToNext();
        case 'previous':
          await player.skipToPrevious();
        default:
          player.isPlaying ? await player.pause() : await player.play();
      }
    });
    player.current.addListener(_push);
    player.onAir.addListener(_push);
    player.playingStream.listen((_) => _push());
    _push();
  }

  void _push() {
    final player = state.player;
    final song = player.current.value;
    final playing = player.isPlaying;
    final artist = song == null ? '' : (song.isRadio ? (player.onAir.value ?? 'Live radio') : song.artist);
    final cover = song?.coverArt == null || !state.online
        ? ''
        : state.client.coverUri(song!.coverArt, size: _coverPixels).toString();
    final signature = '${song?.id}|$artist|$playing|$cover';
    if (signature == _lastSignature) return;
    _lastSignature = signature;
    _channel.invokeMethod('update', {
      'hasSong': song != null,
      'playing': playing,
      'title': song?.title ?? '',
      'artist': artist,
      'album': song?.album ?? '',
      'cover': cover,
    });
  }
}
