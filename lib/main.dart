import 'package:audio_service/audio_service.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:just_audio_media_kit/just_audio_media_kit.dart';
import 'package:scale/scale.dart';

import 'app_state.dart';
import 'downloads.dart';
import 'library_watch.dart';
import 'network.dart';
import 'play_cache.dart';
import 'player.dart';
import 'settings.dart';
import 'widget_bridge.dart';
import 'windows_media.dart';
import 'ui/desktop_shell.dart';
import 'ui/home_screen.dart';
import 'update/update_prompt.dart';
import 'ui/login_screen.dart';
import 'ui/window_frame.dart';

const appName = 'Aux';

final messengerKey = GlobalKey<ScaffoldMessengerState>();

bool get _hasSystemMediaSession =>
    kIsWeb ||
    defaultTargetPlatform == TargetPlatform.android ||
    defaultTargetPlatform == TargetPlatform.iOS ||
    defaultTargetPlatform == TargetPlatform.macOS;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await setUpWindow();
  JustAudioMediaKit.prefetchPlaylist = true;
  JustAudioMediaKit.ensureInitialized(linux: true, windows: true);
  final settings = await AuxSettings.load();
  final network = await NetworkWatch.start();
  final downloads = await Downloads.open();
  downloads.attach(settings, network);
  final player = AuxPlayer(downloads)
    ..settings = settings
    ..network = network
    ..cache = await PlayCache.open(settings);
  settings.addListener(player.settingsChanged);
  if (_hasSystemMediaSession) {
    await AudioService.init(
      builder: () => player,
      config: const AudioServiceConfig(
        androidNotificationChannelId: 'com.dajno.aux_player.playback',
        androidNotificationChannelName: 'Playback',
        androidNotificationOngoing: true,
        androidNotificationIcon: 'drawable/ic_stat_aux',
      ),
    );
  }
  final state = AppState(player: player, downloads: downloads, settings: settings);
  state.notices.listen((text) => messengerKey.currentState?.showSnackBar(SnackBar(content: Text(text))));
  runApp(AuxApp(state: state));
  await state.restore();
  WidgetBridge(state).start();
  WindowsMedia(state).start();
  state.downloadSync.start();
  LibraryWatch(state).start();
}

ThemeData auxTheme({Color seed = const Color(AuxSettings.defaultAccent), Brightness brightness = Brightness.dark}) =>
    ThemeData(
      colorScheme: ColorScheme.fromSeed(seedColor: seed, brightness: brightness),
      useMaterial3: true,
    );

class AuxApp extends StatelessWidget {
  const AuxApp({super.key, required this.state});

  final AppState state;

  @override
  Widget build(BuildContext context) {
    return AuxScope(
      state: state,
      child: ListenableBuilder(
        listenable: state.settings,
        builder: (context, _) => MaterialApp(
          title: appName,
          debugShowCheckedModeBanner: false,
          theme: auxTheme(seed: state.settings.accent, brightness: Brightness.light),
          darkTheme: auxTheme(seed: state.settings.accent),
          themeMode: state.settings.themeMode,
          navigatorKey: rootNavigatorKey,
          scaffoldMessengerKey: messengerKey,
          builder: (context, child) => WindowFrame(
            child: MouseBackListener(
              child: UiScaleCanvas(percent: UiScale.standard.defaultPercent, child: child!),
            ),
          ),
          home: const UpdateCheck(child: SessionGate()),
        ),
      ),
    );
  }
}

class SessionGate extends StatelessWidget {
  const SessionGate({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AuxScope.of(context);
    return switch (state.status) {
      SessionStatus.starting => const Scaffold(body: Center(child: CircularProgressIndicator())),
      SessionStatus.signedOut => const LoginScreen(),
      SessionStatus.online || SessionStatus.offline => const HomeScreen(),
    };
  }
}
