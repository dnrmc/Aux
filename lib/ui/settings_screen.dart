import 'desktop_shell.dart';
import 'package:flutter/material.dart';

import '../app_state.dart';
import '../settings.dart';
import '../update/update_prompt.dart';
import '../update/updater.dart';
import '../version.dart';
import 'customize_screen.dart';
import 'downloads_tab.dart';
import 'library_tab.dart';
import 'widgets.dart';

String formatBytes(int bytes) {
  if (bytes >= AuxSettings.gigabyte) {
    final value = bytes / AuxSettings.gigabyte;
    return '${value.toStringAsFixed(value < 10 ? 1 : 0)} GB';
  }
  return '${(bytes / AuxSettings.megabyte).round()} MB';
}

String _limitLabel(int bytes) => bytes == AuxSettings.unlimited ? 'No limit' : formatBytes(bytes);

String _qualityLabel(int kbps) => kbps == AuxSettings.originalQuality ? 'Original' : 'Opus $kbps kbps';

String _qualityChoiceLabel(int kbps) => switch (kbps) {
  AuxSettings.originalQuality => 'Original (largest)',
  AuxSettings.defaultDownloadQuality => '${_qualityLabel(kbps)} (recommended)',
  _ => _qualityLabel(kbps),
};

String _bitrateLabel(int kbps) => kbps == AuxSettings.originalQuality ? 'Original' : '$kbps kbps';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  static const _maxContentWidth = 760.0;

  int? _cacheBytes;
  bool _checking = false;

  @override
  void initState() {
    super.initState();
    _measureCache();
  }

  Future<void> _measureCache() async {
    final bytes = await AuxScope.read(context).player.cache?.sizeBytes() ?? 0;
    if (mounted) setState(() => _cacheBytes = bytes);
  }

  Future<T?> _choose<T>(String title, List<T> choices, T current, String Function(T) label) {
    return showDialog<T>(
      context: context,
      builder: (context) => SimpleDialog(
        title: Text(title),
        children: [
          for (final choice in choices)
            ListTile(
              title: Text(label(choice)),
              trailing: choice == current ? const Icon(Icons.check) : null,
              onTap: () => Navigator.pop(context, choice),
            ),
        ],
      ),
    );
  }

  Future<void> _checkForUpdates() async {
    setState(() => _checking = true);
    try {
      final update = await Updater.check();
      if (!mounted) return;
      if (update == null) {
        showMessage(context, 'Aux $appVersion is the latest version');
      } else {
        await showDialog<void>(
          context: context,
          builder: (_) => UpdateDialog(update: update),
        );
      }
    } catch (error) {
      if (mounted) showError(context, error);
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = AuxScope.of(context);
    final settings = state.settings;
    final downloads = state.downloads;
    final cache = state.player.cache;
    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListenableBuilder(
        listenable: downloads,
        builder: (context, _) => Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: _maxContentWidth),
            child: ListView(
              padding: const EdgeInsets.only(bottom: 32),
              children: [
                if (downloads.supported) ...[
                  const SectionHeading('Downloads'),
                  SwitchListTile(
                    secondary: const Icon(Icons.wifi),
                    title: const Text('Download on Wi-Fi only'),
                    subtitle: const Text('Downloads wait until you are on Wi-Fi'),
                    value: settings.wifiOnlyDownloads,
                    onChanged: settings.setWifiOnlyDownloads,
                  ),
                  ListTile(
                    leading: const Icon(Icons.sd_storage_outlined),
                    title: const Text('Storage limit for downloads'),
                    subtitle: Text(
                      '${formatBytes(downloads.usedBytes)} used of ${_limitLabel(settings.downloadLimitBytes)}',
                    ),
                    onTap: () async {
                      final picked = await _choose(
                        'Storage limit',
                        AuxSettings.downloadLimitChoices,
                        settings.downloadLimitBytes,
                        _limitLabel,
                      );
                      if (picked != null) settings.setDownloadLimit(picked);
                    },
                  ),
                  ListTile(
                    leading: const Icon(Icons.compress),
                    title: const Text('Download quality'),
                    subtitle: Text(
                      settings.downloadQuality == AuxSettings.originalQuality
                          ? 'Original files, exactly as on the server'
                          : '${_qualityLabel(settings.downloadQuality)}. Songs above ${settings.shrinkAboveKbps} kbps '
                                'are shrunk, the rest download as they are. Changing this updates existing downloads.',
                    ),
                    onTap: () async {
                      final picked = await _choose(
                        'Download quality',
                        AuxSettings.downloadQualityChoices,
                        settings.downloadQuality,
                        _qualityChoiceLabel,
                      );
                      if (picked != null) settings.setDownloadQuality(picked);
                    },
                  ),
                  ListTile(
                    leading: const Icon(Icons.delete_sweep_outlined),
                    title: const Text('Remove all downloads'),
                    subtitle: const Text('Frees the space; your playlists stay on the server'),
                    enabled: downloads.songs.isNotEmpty || downloads.queuedCount > 0,
                    onTap: () => confirmRemoveAllDownloads(context, downloads),
                  ),
                ],
                if (cache?.supported == true) ...[
                  const SectionHeading('Cache'),
                  SwitchListTile(
                    secondary: const Icon(Icons.offline_bolt_outlined),
                    title: const Text('Keep songs I play'),
                    subtitle: const Text('Played songs stay on this device, so replays need no data and work offline'),
                    value: settings.cacheEnabled,
                    onChanged: settings.setCacheEnabled,
                  ),
                  ListTile(
                    leading: const Icon(Icons.data_usage),
                    title: const Text('Cache size'),
                    subtitle: Text(
                      '${_cacheBytes == null ? '...' : formatBytes(_cacheBytes!)} used of ${formatBytes(settings.cacheLimitBytes)}. Oldest songs go first.',
                    ),
                    onTap: () async {
                      final picked = await _choose(
                        'Cache size',
                        AuxSettings.cacheLimitChoices,
                        settings.cacheLimitBytes,
                        formatBytes,
                      );
                      if (picked == null) return;
                      settings.setCacheLimit(picked);
                      await cache?.prune();
                      await _measureCache();
                    },
                  ),
                  ListTile(
                    leading: const Icon(Icons.delete_sweep_outlined),
                    title: const Text('Clear cache'),
                    subtitle: const Text('Downloads are kept'),
                    onTap: () async {
                      await cache?.clear();
                      await _measureCache();
                      if (context.mounted) showMessage(context, 'Cache cleared');
                    },
                  ),
                ],
                const SectionHeading('Playback'),
                ListTile(
                  leading: const Icon(Icons.swap_horiz),
                  title: const Text('Crossfade'),
                  subtitle: Text(
                    settings.crossfadeSeconds == 0
                        ? 'Off. Songs play gapless, one straight into the next.'
                        : '${settings.crossfadeSeconds} seconds between songs',
                  ),
                  onTap: () async {
                    final picked = await _choose(
                      'Crossfade',
                      AuxSettings.crossfadeChoices,
                      settings.crossfadeSeconds,
                      (seconds) => seconds == 0 ? 'Off (gapless)' : '$seconds seconds',
                    );
                    if (picked != null) settings.setCrossfade(picked);
                  },
                ),
                SwitchListTile(
                  secondary: const Icon(Icons.equalizer),
                  title: const Text('Level volume'),
                  subtitle: const Text('Uses ReplayGain so loud and quiet songs play at the same volume'),
                  value: settings.volumeLevelling,
                  onChanged: settings.setVolumeLevelling,
                ),
                if (settings.volumeLevelling)
                  ListTile(
                    leading: const SizedBox.shrink(),
                    title: const Text('Loudness'),
                    subtitle: Text(
                      '${AuxSettings.loudnessChoices[settings.loudness] ?? 'Normal'} (${settings.loudness} LUFS). '
                      'Louder keeps more punch; quiet songs always stay at full volume.',
                    ),
                    onTap: () async {
                      final picked = await _choose(
                        'Loudness',
                        AuxSettings.loudnessChoices.keys.toList(),
                        settings.loudness,
                        (lufs) => '${AuxSettings.loudnessChoices[lufs]} ($lufs LUFS)',
                      );
                      if (picked != null) settings.setLoudness(picked);
                    },
                  ),
                const SectionHeading('Streaming'),
                ListTile(
                  leading: const Icon(Icons.signal_cellular_alt),
                  title: const Text('Quality on mobile data'),
                  subtitle: Text('${_bitrateLabel(settings.mobileBitrate)}. Wi-Fi always streams the original.'),
                  onTap: () async {
                    final picked = await _choose(
                      'Quality on mobile data',
                      AuxSettings.bitrateChoices,
                      settings.mobileBitrate,
                      _bitrateLabel,
                    );
                    if (picked != null) settings.setMobileBitrate(picked);
                  },
                ),
                if (state.online && state.client.discover != null)
                  SwitchListTile(
                    secondary: const Icon(Icons.auto_awesome),
                    title: const Text('Find new music in mixes and radio'),
                    subtitle: Text('Adds similar songs from ${state.client.discover!.source}'),
                    value: settings.mixInDiscover,
                    onChanged: settings.setMixInDiscover,
                  ),
                const SectionHeading('Look and layout'),
                ListTile(
                  leading: const Icon(Icons.tune),
                  title: const Text('Customize'),
                  subtitle: const Text('Bottom bar, Home sections, widget shortcuts, theme'),
                  onTap: () => pushPage(context, const CustomizeScreen()),
                ),
                const SectionHeading('About'),
                ListTile(
                  leading: const Icon(Icons.info_outline),
                  title: Text('Aux $appVersion'),
                  subtitle: state.online ? Text('Signed in to ${state.client.credentials.server}') : null,
                ),
                if (updatesSupported)
                  ListTile(
                    leading: const Icon(Icons.system_update),
                    title: const Text('Check for updates'),
                    trailing: _checking
                        ? const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2))
                        : null,
                    onTap: _checking ? null : _checkForUpdates,
                  ),
                ListTile(
                  leading: const Icon(Icons.logout),
                  title: const Text('Sign out'),
                  onTap: () {
                    Navigator.of(context).popUntil((route) => route.isFirst);
                    state.signOut();
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
