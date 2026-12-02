import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:window_manager/window_manager.dart';

import '../api/models.dart';
import '../app_state.dart';
import 'brand.dart';

const _initialSize = Size(1280, 820);
const _minimumSize = Size(420, 640);
const titleStripHeight = 36.0;

bool get customWindowFrame => !kIsWeb && defaultTargetPlatform == TargetPlatform.windows;

Future<void> setUpWindow() async {
  if (!customWindowFrame) return;
  await windowManager.ensureInitialized();
  const options = WindowOptions(
    size: _initialSize,
    minimumSize: _minimumSize,
    center: true,
    backgroundColor: brandBackground,
    titleBarStyle: TitleBarStyle.hidden,
    title: 'Aux',
  );
  await windowManager.waitUntilReadyToShow(options, () async {
    await windowManager.show();
    await windowManager.focus();
  });
}

class WindowFrame extends StatelessWidget {
  const WindowFrame({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (!customWindowFrame) return child;
    return Column(
      children: [
        const _TitleStrip(),
        Expanded(child: child),
      ],
    );
  }
}

class _TitleStrip extends StatefulWidget {
  const _TitleStrip();

  @override
  State<_TitleStrip> createState() => _TitleStripState();
}

class _TitleStripState extends State<_TitleStrip> with WindowListener {
  bool _maximized = false;

  @override
  void initState() {
    super.initState();
    windowManager.addListener(this);
    windowManager.isMaximized().then((value) {
      if (mounted) setState(() => _maximized = value);
    });
  }

  @override
  void dispose() {
    windowManager.removeListener(this);
    super.dispose();
  }

  @override
  void onWindowMaximize() => setState(() => _maximized = true);

  @override
  void onWindowUnmaximize() => setState(() => _maximized = false);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final brightness = theme.brightness;
    final player = AuxScope.of(context).player;
    return Material(
      color: theme.colorScheme.surfaceContainerLowest,
      child: SizedBox(
        height: titleStripHeight,
        child: Row(
          children: [
            Expanded(
              child: DragToMoveArea(
                child: Row(
                  children: [
                    const SizedBox(width: 14),
                    const AuxLogo(size: 18),
                    const SizedBox(width: 10),
                    Text('Aux', style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600)),
                    const SizedBox(width: 16),
                    Expanded(
                      child: ValueListenableBuilder<Song?>(
                        valueListenable: player.current,
                        builder: (context, song, _) => Text(
                          song == null ? '' : '${song.title}  ·  ${song.isRadio ? 'Radio' : song.artist}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            WindowCaptionButton.minimize(brightness: brightness, onPressed: windowManager.minimize),
            _maximized
                ? WindowCaptionButton.unmaximize(brightness: brightness, onPressed: windowManager.unmaximize)
                : WindowCaptionButton.maximize(brightness: brightness, onPressed: windowManager.maximize),
            WindowCaptionButton.close(brightness: brightness, onPressed: windowManager.close),
          ],
        ),
      ),
    );
  }
}
