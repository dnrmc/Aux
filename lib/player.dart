import 'dart:async';
import 'dart:math';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';

import 'api/models.dart';
import 'api/navidrome_client.dart';
import 'downloads.dart';
import 'network.dart';
import 'play_cache.dart';
import 'settings.dart';

class AuxPlayer extends BaseAudioHandler with SeekHandler {
  AuxPlayer(this.downloads) {
    for (final player in _players) {
      _bind(player);
    }
  }

  static const _restartThreshold = Duration(seconds: 3);
  static const _scrobbleCap = Duration(minutes: 4);
  static const _coverSize = 600;
  static const _fadeTick = Duration(milliseconds: 50);
  static const _decibelsPerTenfold = 20.0;
  static const _minimumFadeTrackFactor = 2;
  static const _preparedAhead = 2;
  static const _lastCall = Duration(seconds: 30);
  static const _preparedLifetime = Duration(hours: 4);
  static const _maxFailuresInARow = 3;
  static const _requeueTimeout = Duration(seconds: 15);

  final Downloads downloads;
  final List<AudioPlayer> _players = [AudioPlayer(), AudioPlayer()];
  final _random = Random();
  NavidromeClient? client;
  PlayCache? cache;
  AuxSettings? settings;
  NetworkWatch? network;
  void Function(String message)? onProblem;

  int _active = 0;
  List<Song> _source = [];
  List<Song> _order = [];
  int _index = -1;
  bool _shuffle = false;
  AudioServiceRepeatMode _repeat = AudioServiceRepeatMode.none;
  bool _scrobbled = false;
  int? _gaplessNext;
  int? _standbyIndex;
  Timer? _fadeTimer;
  int _generation = 0;
  int _loadedGeneration = 0;
  double _volumeBeforeMute = 1;
  int _queuedCrossfade = 0;
  int _failuresInARow = 0;
  bool _playOnceLoaded = false;
  bool _lastCallDone = false;
  final Map<String, DateTime> _preparedAt = {};
  final Map<String, Future<void>> _preparations = {};
  Future<void> _requeues = Future.value();

  final _positionEvents = StreamController<Duration>.broadcast();
  final _durationEvents = StreamController<Duration?>.broadcast();
  final _playingEvents = StreamController<bool>.broadcast();

  final ValueNotifier<Song?> current = ValueNotifier(null);
  final ValueNotifier<List<Song>> upNext = ValueNotifier(const []);
  final ValueNotifier<int> currentIndex = ValueNotifier(-1);
  final ValueNotifier<String?> onAir = ValueNotifier(null);
  final ValueNotifier<double> volume = ValueNotifier(1);
  final ValueNotifier<bool> preparing = ValueNotifier(false);

  AudioPlayer get _audio => _players[_active];
  AudioPlayer get _other => _players[1 - _active];
  bool get _fading => _fadeTimer != null;
  int get _crossfadeSeconds => settings?.crossfadeSeconds ?? 0;

  Stream<Duration> get positionStream async* {
    yield _audio.position;
    yield* _positionEvents.stream;
  }

  Stream<Duration?> get durationStream async* {
    yield _audio.duration;
    yield* _durationEvents.stream;
  }

  Stream<bool> get playingStream async* {
    yield isPlaying;
    yield* _playingEvents.stream;
  }

  bool get shuffleOn => _shuffle;
  AudioServiceRepeatMode get repeat => _repeat;
  Duration get position => _audio.position;
  bool get isPlaying => preparing.value || _audio.playing;

  void _bind(AudioPlayer player) {
    player.playbackEventStream.listen((_) {
      if (player == _audio) _broadcast();
    }, onError: (Object error) => debugPrint('Playback: $error'));
    player.playingStream.listen((playing) {
      if (player != _audio) return;
      _playingEvents.add(isPlaying);
      _broadcast();
    });
    player.durationStream.listen((duration) {
      if (player == _audio) _durationEvents.add(duration);
    });
    player.positionStream.listen((position) {
      if (player != _audio) return;
      // Until the new song is loaded this is still the position of the one before it.
      if (_loadedGeneration != _generation) return;
      _positionEvents.add(position);
      _checkScrobble(position);
      _checkCrossfade(position);
      _checkNext(position);
    });
    player.processingStateStream.listen((state) {
      if (player == _audio && state == ProcessingState.completed) _onCompleted();
    });
    player.currentIndexStream.listen((index) {
      if (player == _audio && _gaplessNext != null && index == 1) _onGaplessAdvance();
    });
    player.icyMetadataStream.listen((icy) {
      if (player == _audio) _onIcy(icy);
    });
  }

  Future<void> playSongs(List<Song> songs, {int start = 0, bool shuffle = false}) async {
    if (songs.isEmpty) return;
    _source = List.of(songs);
    _shuffle = shuffle;
    if (shuffle) {
      final first = start < songs.length && start > 0 ? songs[start] : songs[_random.nextInt(songs.length)];
      _order = _shuffledWithFirst(first, _source);
      await _load(0);
    } else {
      _order = List.of(_source);
      await _load(start.clamp(0, _order.length - 1));
    }
  }

  List<Song> _shuffledWithFirst(Song first, List<Song> songs) {
    final rest = List.of(songs);
    final firstIndex = rest.indexWhere((song) => song.id == first.id);
    if (firstIndex >= 0) rest.removeAt(firstIndex);
    rest.shuffle(_random);
    return [first, ...rest];
  }

  MediaItem _mediaItemFor(Song song) => MediaItem(
    id: song.id,
    title: song.title,
    artist: song.isRadio ? (onAir.value ?? 'Live radio') : song.artist,
    album: song.album,
    duration: song.isRadio ? null : Duration(seconds: song.duration),
    artUri: song.coverArt == null ? null : client?.coverUri(song.coverArt, size: _coverSize),
  );

  void _onIcy(IcyMetadata? icy) {
    final song = current.value;
    final title = icy?.info?.title?.trim();
    if (song == null || !song.isRadio || title == null || title.isEmpty || title == onAir.value) return;
    onAir.value = title;
    mediaItem.add(_mediaItemFor(song));
  }

  void _publishQueue() {
    upNext.value = List.unmodifiable(_order);
    currentIndex.value = _index;
    queue.add(_order.map(_mediaItemFor).toList());
  }

  int? _nextIndex(int from) {
    if (_order.isEmpty || _order[from].isRadio || _repeat == AudioServiceRepeatMode.one) return null;
    if (from < _order.length - 1) return from + 1;
    if (_repeat == AudioServiceRepeatMode.all) return 0;
    return null;
  }

  double _levelFor(Song? song) {
    final gain = song?.trackGain;
    if (song == null || gain == null || settings?.volumeLevelling == false) return 1;
    final target = settings?.loudness ?? AuxSettings.defaultLoudness;
    var factor = pow(10, (gain + target - AuxSettings.replayGainReference) / _decibelsPerTenfold).toDouble();
    final peak = song.trackPeak;
    if (peak != null && peak > 0) factor = min(factor, 1 / peak);
    return factor.clamp(0.0, 1.0);
  }

  Future<void> _applyVolume() async {
    if (_fading) return;
    await _audio.setVolume(volume.value * _levelFor(current.value));
  }

  void _showSong(int index) {
    _index = index;
    final song = _order[index];
    current.value = song;
    onAir.value = null;
    mediaItem.add(_mediaItemFor(song));
    _publishQueue();
    _scrobbled = false;
    _lastCallDone = false;
    unawaited(cache?.prune(keepSongId: song.id));
    if (song.inLibrary) _report(client?.scrobble(song.id, submission: false));
  }

  void _cancelFade() {
    _fadeTimer?.cancel();
    _fadeTimer = null;
  }

  bool _isPrepared(Song song) {
    if (!song.isYoutube || downloads.localUri(song) != null || cache?.cached(song) != null) return true;
    final at = _preparedAt[song.id];
    return at != null && DateTime.now().difference(at) < _preparedLifetime;
  }

  Future<void> _prepare(Song song) {
    if (_isPrepared(song)) return Future.value();
    // A block, not an arrow: whenComplete waits for a returned future, and remove returns this very one.
    return _preparations[song.id] ??= _askForLink(song).whenComplete(() {
      _preparations.remove(song.id);
    });
  }

  Future<void> _askForLink(Song song) async {
    final discover = client?.discover;
    if (discover == null) throw StateError('YouTube is not available');
    await discover.waitUntilReady(song.id);
    _preparedAt[song.id] = DateTime.now();
  }

  AudioSource? _preparedSource(int? index) =>
      index == null || !_isPrepared(_order[index]) ? null : _sourceFor(_order[index]);

  void _prepareAhead() {
    var index = _index;
    for (var step = 0; step < _preparedAhead; step++) {
      final next = _nextIndex(index);
      if (next == null) return;
      final song = _order[next];
      if (!_isPrepared(song)) {
        _prepare(song)
            .then((_) {
              final following = _index < 0 ? null : _nextIndex(_index);
              final waitsForThis = _gaplessNext == null && _standbyIndex == null && !preparing.value;
              if (waitsForThis && following != null && _order[following].id == song.id) unawaited(_requeueUpcoming());
            })
            .catchError((Object error) => debugPrint('Could not prepare ${song.id}: $error'));
      }
      index = next;
    }
  }

  /// The next song was prepared when this one began. If that failed, there is still time for another try.
  void _checkNext(Duration position) {
    final duration = _audio.duration;
    if (_lastCallDone || duration == null || duration - position > _lastCall) return;
    _lastCallDone = true;
    _prepareAhead();
  }

  void _setPreparing(bool value) {
    if (preparing.value == value) return;
    preparing.value = value;
    _playingEvents.add(isPlaying);
    _broadcast();
  }

  Future<bool> _waitForLink(Song song, int generation) async {
    if (_isPrepared(song)) return true;
    _setPreparing(true);
    await _audio.stop();
    _positionEvents.add(Duration.zero);
    try {
      await _prepare(song);
      return generation == _generation;
    } catch (error) {
      debugPrint('Could not prepare ${song.id}: $error');
      if (generation == _generation) await _skipUnplayable(song);
      return false;
    }
  }

  Future<void> _skipUnplayable(Song song) async {
    onProblem?.call('Could not play ${song.title}');
    final next = _nextIndexIgnoringRepeatOne(_index);
    if (next == null || ++_failuresInARow >= _maxFailuresInARow) {
      _failuresInARow = 0;
      _setPreparing(false);
      return;
    }
    await _load(next);
  }

  Future<void> _load(int index, {bool autoplay = true}) async {
    if (index < 0 || index >= _order.length) return;
    final generation = ++_generation;
    _playOnceLoaded = autoplay;
    _queuedCrossfade = _crossfadeSeconds;
    _cancelFade();
    _standbyIndex = null;
    _gaplessNext = null;
    await _other.stop();
    _showSong(index);
    final song = _order[index];
    if (!await _waitForLink(song, generation)) return;
    // Only now: asked for together, the songs after this one would slow it down.
    _prepareAhead();
    final source = _sourceFor(song);
    if (source == null) {
      _setPreparing(false);
      return;
    }
    final next = _crossfadeSeconds == 0 ? _nextIndex(index) : null;
    final nextSource = _preparedSource(next);
    try {
      if (nextSource != null) {
        await _audio.setAudioSources([source, nextSource], initialIndex: 0);
        if (generation == _generation) _gaplessNext = next;
      } else {
        await _audio.setAudioSource(source);
      }
    } on PlayerInterruptedException {
      return;
    } catch (error) {
      debugPrint('Could not load ${song.id}: $error');
      if (generation != _generation) return;
      if (song.isYoutube) {
        _preparedAt.remove(song.id);
        await _skipUnplayable(song);
      } else {
        _setPreparing(false);
      }
      return;
    }
    if (generation != _generation) return;
    _loadedGeneration = generation;
    await _audio.setLoopMode(_repeat == AudioServiceRepeatMode.one ? LoopMode.one : LoopMode.off);
    await _applyVolume();
    if (generation != _generation) return;
    if (_playOnceLoaded) unawaited(_audio.play());
    _failuresInARow = 0;
    _setPreparing(false);
    if (_gaplessNext == null && _preparedSource(next) != null) unawaited(_requeueUpcoming());
    _prepareStandby();
  }

  Future<void> _onGaplessAdvance() async {
    final next = _gaplessNext;
    if (next == null || next >= _order.length) return;
    _gaplessNext = null;
    _showSong(next);
    await _applyVolume();
    try {
      await _audio.removeAudioSourceAt(0);
      final following = _crossfadeSeconds == 0 ? _nextIndex(next) : null;
      final followingSource = _preparedSource(following);
      if (followingSource != null) {
        await _audio.addAudioSource(followingSource);
        _gaplessNext = following;
      }
    } catch (error) {
      debugPrint('Gapless queue update failed: $error');
    }
    _prepareAhead();
  }

  Future<void> _prepareStandby() async {
    if (_crossfadeSeconds == 0 || _index < 0) return;
    _prepareAhead();
    final next = _nextIndex(_index);
    final source = _preparedSource(next);
    if (source == null) return;
    final generation = _generation;
    try {
      await _other.setVolume(0);
      await _other.setAudioSource(source);
      if (generation == _generation) _standbyIndex = next;
    } catch (error) {
      debugPrint('Could not prepare next song: $error');
    }
  }

  void _checkCrossfade(Duration position) {
    final seconds = _crossfadeSeconds;
    final standby = _standbyIndex;
    final duration = _audio.duration;
    if (seconds == 0 || standby == null || _fading || duration == null) return;
    if (duration.inSeconds < seconds * _minimumFadeTrackFactor) return;
    if (duration - position <= Duration(seconds: seconds)) _startFade(standby, Duration(seconds: seconds));
  }

  void _startFade(int incomingIndex, Duration length) {
    final outgoing = _audio;
    final outgoingSong = current.value;
    final incoming = _other;
    _standbyIndex = null;
    _active = 1 - _active;
    _showSong(incomingIndex);
    final incomingSong = current.value;
    unawaited(incoming.play());
    _playingEvents.add(true);
    _durationEvents.add(incoming.duration);
    var elapsed = Duration.zero;
    _fadeTimer = Timer.periodic(_fadeTick, (timer) {
      elapsed += _fadeTick;
      final progress = (elapsed.inMilliseconds / length.inMilliseconds).clamp(0.0, 1.0);
      outgoing.setVolume(volume.value * _levelFor(outgoingSong) * (1 - progress));
      incoming.setVolume(volume.value * _levelFor(incomingSong) * progress);
      if (progress >= 1) {
        _cancelFade();
        outgoing.stop();
        _prepareStandby();
      }
    });
  }

  Future<void> _finishFadeNow() async {
    if (!_fading) return;
    _cancelFade();
    await _other.stop();
    await _applyVolume();
    _prepareStandby();
  }

  AudioSource? _sourceFor(Song song) {
    if (song.isRadio) return AudioSource.uri(Uri.parse(song.radioUrl!));
    final local = downloads.localUri(song);
    if (local != null) return AudioSource.uri(local);
    final cached = cache?.cached(song);
    final api = client;
    if (api == null) return cached == null ? null : AudioSource.file(cached.path);
    final bitrate = settings?.mobileBitrate ?? AuxSettings.originalQuality;
    final transcode = bitrate != AuxSettings.originalQuality && network?.onWifi == false;
    if (transcode && cached == null && !song.isYoutube) {
      return AudioSource.uri(api.streamUri(song.id, maxBitRate: bitrate));
    }
    final uri = api.streamUri(song.id);
    return cache?.source(song, uri) ?? AudioSource.uri(uri);
  }

  void _report(Future<void>? call) => call?.catchError((Object error) => debugPrint('Scrobble: $error'));

  void _checkScrobble(Duration position) {
    final song = current.value;
    if (_scrobbled || song == null || !song.inLibrary || song.duration <= 0) return;
    final half = Duration(seconds: song.duration ~/ 2);
    if (position >= (half < _scrobbleCap ? half : _scrobbleCap)) {
      _scrobbled = true;
      _report(client?.scrobble(song.id, submission: true));
    }
  }

  Future<void> _onCompleted() async {
    if (current.value?.isRadio == true) {
      await _load(_index);
      return;
    }
    final next = _index < 0 ? null : _nextIndex(_index);
    if (next != null) {
      await _load(next);
    } else {
      await _audio.pause();
      await _audio.seek(Duration.zero);
    }
  }

  void _broadcast() {
    final playing = isPlaying;
    playbackState.add(
      playbackState.value.copyWith(
        controls: [
          MediaControl.skipToPrevious,
          if (playing) MediaControl.pause else MediaControl.play,
          MediaControl.skipToNext,
        ],
        systemActions: const {MediaAction.seek, MediaAction.seekForward, MediaAction.seekBackward},
        androidCompactActionIndices: const [0, 1, 2],
        processingState: preparing.value
            ? AudioProcessingState.loading
            : const {
                ProcessingState.idle: AudioProcessingState.idle,
                ProcessingState.loading: AudioProcessingState.loading,
                ProcessingState.buffering: AudioProcessingState.buffering,
                ProcessingState.ready: AudioProcessingState.ready,
                ProcessingState.completed: AudioProcessingState.completed,
              }[_audio.processingState]!,
        playing: playing,
        updatePosition: preparing.value ? Duration.zero : _audio.position,
        bufferedPosition: preparing.value ? Duration.zero : _audio.bufferedPosition,
        speed: _audio.speed,
        queueIndex: _index < 0 ? null : _index,
        shuffleMode: _shuffle ? AudioServiceShuffleMode.all : AudioServiceShuffleMode.none,
        repeatMode: _repeat,
      ),
    );
  }

  /// One at a time, or two calls close together would both add the next song.
  Future<void> _requeueUpcoming() => _requeues = _requeues
      .then((_) => _requeueNow().timeout(_requeueTimeout))
      .catchError((Object error) => debugPrint('Could not queue next song: $error'));

  Future<void> _requeueNow() async {
    if (_index < 0 || _fading || preparing.value) return;
    try {
      if (_audio.sequence.length > 1) await _audio.removeAudioSourceAt(1);
    } catch (error) {
      debugPrint('Could not drop queued song: $error');
    }
    _gaplessNext = null;
    _standbyIndex = null;
    await _other.stop();
    if (_crossfadeSeconds > 0) {
      await _prepareStandby();
      return;
    }
    _prepareAhead();
    final next = _nextIndex(_index);
    final source = _preparedSource(next);
    if (source == null) return;
    try {
      await _audio.addAudioSource(source);
      _gaplessNext = next;
    } catch (error) {
      debugPrint('Could not queue next song: $error');
    }
  }

  @override
  Future<void> play() async {
    if (_index < 0) return;
    _playOnceLoaded = true;
    if (_audio.processingState == ProcessingState.idle) {
      await _load(_index);
      return;
    }
    unawaited(_audio.play());
  }

  @override
  Future<void> pause() async {
    _playOnceLoaded = false;
    if (preparing.value) {
      _generation++;
      _setPreparing(false);
      return;
    }
    await _finishFadeNow();
    await _audio.pause();
  }

  @override
  Future<void> stop() async {
    _generation++;
    _setPreparing(false);
    _cancelFade();
    await _other.stop();
    await _audio.stop();
    await super.stop();
  }

  @override
  Future<void> seek(Duration position) async {
    await _finishFadeNow();
    await _audio.seek(position);
  }

  @override
  Future<void> skipToNext() async {
    final next = _index < 0 ? null : _nextIndexIgnoringRepeatOne(_index);
    if (next != null) await _load(next);
  }

  int? _nextIndexIgnoringRepeatOne(int from) {
    if (from < _order.length - 1) return from + 1;
    if (_repeat == AudioServiceRepeatMode.all && _order.isNotEmpty) return 0;
    return null;
  }

  @override
  Future<void> skipToPrevious() async {
    if (!preparing.value && (_audio.position > _restartThreshold || _index <= 0)) {
      await seek(Duration.zero);
      return;
    }
    await _load(max(0, _index - 1));
  }

  @override
  Future<void> skipToQueueItem(int index) => _load(index);

  @override
  Future<void> setShuffleMode(AudioServiceShuffleMode shuffleMode) async {
    final enable = shuffleMode != AudioServiceShuffleMode.none;
    if (enable == _shuffle) return;
    _shuffle = enable;
    final playingSong = _index >= 0 ? _order[_index] : null;
    if (playingSong == null) {
      _broadcast();
      return;
    }
    if (enable) {
      _order = _shuffledWithFirst(playingSong, _source);
      _index = 0;
    } else {
      _order = List.of(_source);
      _index = max(0, _order.indexWhere((song) => song.id == playingSong.id));
    }
    _publishQueue();
    _broadcast();
    await _requeueUpcoming();
  }

  @override
  Future<void> setRepeatMode(AudioServiceRepeatMode repeatMode) async {
    _repeat = repeatMode;
    await _audio.setLoopMode(repeatMode == AudioServiceRepeatMode.one ? LoopMode.one : LoopMode.off);
    _broadcast();
    await _requeueUpcoming();
  }

  void toggleShuffle() => setShuffleMode(_shuffle ? AudioServiceShuffleMode.none : AudioServiceShuffleMode.all);

  void cycleRepeat() => setRepeatMode(switch (_repeat) {
    AudioServiceRepeatMode.none => AudioServiceRepeatMode.all,
    AudioServiceRepeatMode.all => AudioServiceRepeatMode.one,
    _ => AudioServiceRepeatMode.none,
  });

  Future<void> playNext(List<Song> songs) async {
    if (_index < 0) {
      await playSongs(songs);
      return;
    }
    _order.insertAll(_index + 1, songs);
    final sourceIndex = _source.indexWhere((song) => song.id == _order[_index].id);
    _source.insertAll(sourceIndex + 1, songs);
    _publishQueue();
    await _requeueUpcoming();
  }

  Future<void> addToQueue(List<Song> songs) async {
    if (_index < 0) {
      await playSongs(songs);
      return;
    }
    final wasLast = _index == _order.length - 1;
    _order.addAll(songs);
    _source.addAll(songs);
    _publishQueue();
    if (wasLast) await _requeueUpcoming();
  }

  void removeFromQueue(int index) {
    if (index == _index || index < 0 || index >= _order.length) return;
    final removed = _order.removeAt(index);
    _source.remove(removed);
    final wasNext = index == _index + 1;
    if (index < _index) _index--;
    _publishQueue();
    if (wasNext) unawaited(_requeueUpcoming());
  }

  void updateSong(Song song) {
    _order = [for (final item in _order) item.id == song.id ? song : item];
    _source = [for (final item in _source) item.id == song.id ? song : item];
    if (current.value?.id == song.id) current.value = song;
    upNext.value = List.unmodifiable(_order);
  }

  Future<void> setVolume(double value) async {
    volume.value = value;
    await _applyVolume();
  }

  Future<void> toggleMute() async {
    if (volume.value > 0) {
      _volumeBeforeMute = volume.value;
      await setVolume(0);
    } else {
      await setVolume(_volumeBeforeMute == 0 ? 1 : _volumeBeforeMute);
    }
  }

  Future<void> settingsChanged() async {
    await _applyVolume();
    if (_crossfadeSeconds == _queuedCrossfade) return;
    _queuedCrossfade = _crossfadeSeconds;
    await _requeueUpcoming();
  }

  Future<void> reset() async {
    _generation++;
    _setPreparing(false);
    _cancelFade();
    _gaplessNext = null;
    _standbyIndex = null;
    await _other.stop();
    await _audio.stop();
    _source = [];
    _order = [];
    _index = -1;
    current.value = null;
    _publishQueue();
    mediaItem.add(null);
  }
}
