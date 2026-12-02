import 'package:flutter/widgets.dart';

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
    settings.addListener(notifyListeners);
  }

  final AuxPlayer player;
  final Downloads downloads;
  final AuxSettings settings;
  late final DownloadSync downloadSync = DownloadSync(this);
  NavidromeClient? _client;
  Credentials? _credentials;
  SessionStatus status = SessionStatus.starting;
  String? lastError;
  int libraryVersion = 0;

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
    await SessionStore.save(credentials);
    _credentials = credentials;
    _attach(client);
  }

  Future<void> retry() async {
    final saved = _credentials;
    if (saved != null) await _connect(saved);
  }

  Future<void> _connect(Credentials credentials) async {
    try {
      _attach(await NavidromeClient.login(credentials));
    } on NavidromeException catch (error) {
      lastError = error.message;
      if (error.badCredentials) {
        _setStatus(SessionStatus.signedOut);
      } else {
        _setStatus(SessionStatus.offline);
      }
    }
  }

  void _attach(NavidromeClient client) {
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
