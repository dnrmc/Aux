import 'desktop_shell.dart';
import 'package:flutter/material.dart';

import '../api/models.dart';
import '../app_state.dart';
import '../download_sync.dart';
import '../downloads.dart';
import 'library_tab.dart';
import 'playlists_tab.dart';
import 'settings_screen.dart';
import 'widgets.dart';

const _pendingPreview = 20;

String etaLabel(Duration eta) {
  if (eta.inMinutes < 1) return 'done in under a minute';
  if (eta.inHours < 1) return 'done in about ${eta.inMinutes} min';
  final minutes = eta.inMinutes.remainder(Duration.minutesPerHour);
  return 'done in about ${eta.inHours} h${minutes == 0 ? '' : ' $minutes min'}';
}

Future<void> confirmRemoveAllDownloads(BuildContext context, Downloads downloads) async {
  final sure = await confirm(
    context,
    title: 'Remove all downloads?',
    message:
        '${count(downloads.songs.length, 'song')} (${formatBytes(downloads.usedBytes)}) leave this device and '
        'the queue is cleared. Your playlists stay on the server.',
    action: 'Remove all',
  );
  if (!sure) return;
  await downloads.removeAll();
  if (context.mounted) showMessage(context, 'Downloads removed');
}

class DownloadsTab extends StatelessWidget {
  const DownloadsTab({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AuxScope.of(context);
    final downloads = state.downloads;
    if (!downloads.supported) {
      return const Center(
        child: Padding(padding: EdgeInsets.all(32), child: Text('Downloads need the app, not the browser')),
      );
    }
    return ListenableBuilder(
      listenable: downloads,
      builder: (context, _) {
        final playlists = downloads.playlists;
        final songs = downloads.songs;
        final queued = downloads.queuedCount;
        if (playlists.isEmpty && songs.isEmpty && queued == 0) {
          return const Center(
            child: Padding(
              padding: EdgeInsets.all(32),
              child: Text('Download a playlist or song to play it without a connection', textAlign: TextAlign.center),
            ),
          );
        }
        final rows = <Widget>[
          _StorageSummary(downloads: downloads),
          if (playlists.isNotEmpty) const _SyncRow(),
          if (queued > 0) ...[
            SectionHeading(
              'Queue',
              trailing: TextButton(onPressed: downloads.cancelPending, child: const Text('Cancel all')),
            ),
            _QueueStatus(downloads: downloads),
            for (final song in downloads.active) _QueueTile(song: song, progress: downloads.progressOf(song.id)),
            for (final song in downloads.pending.take(_pendingPreview))
              _QueueTile(song: song, onCancel: () => downloads.cancel(song.id)),
            if (downloads.pending.length > _pendingPreview)
              ListTile(
                dense: true,
                title: Text('and ${count(downloads.pending.length - _pendingPreview, 'more song')}'),
              ),
          ],
          if (playlists.isNotEmpty) ...[
            const SectionHeading('Playlists'),
            for (final playlist in playlists) _PlaylistTile(playlist: playlist),
          ],
          if (songs.isNotEmpty)
            SectionHeading(
              'Songs',
              trailing: TextButton.icon(
                icon: const Icon(Icons.shuffle, size: 18),
                label: Text('Shuffle ${songs.length}'),
                onPressed: () => state.player.playSongs(songs, shuffle: true),
              ),
            ),
        ];
        final removeAll = ListTile(
          leading: const Icon(Icons.delete_sweep_outlined),
          title: const Text('Remove all downloads'),
          onTap: () => confirmRemoveAllDownloads(context, downloads),
        );
        return ListView.builder(
          itemCount: rows.length + songs.length + 1,
          itemBuilder: (context, index) {
            if (index < rows.length) return rows[index];
            final position = index - rows.length;
            if (position == songs.length) return removeAll;
            return SongTile(
              song: songs[position],
              onTap: () => state.player.playSongs(songs, start: position),
            );
          },
        );
      },
    );
  }
}

class _StorageSummary extends StatelessWidget {
  const _StorageSummary({required this.downloads});

  final Downloads downloads;

  @override
  Widget build(BuildContext context) {
    final settings = AuxScope.of(context).settings;
    final limit = settings.downloadLimitBytes;
    return ListTile(
      leading: const Icon(Icons.sd_storage_outlined),
      title: Text('${formatBytes(downloads.usedBytes)} downloaded'),
      subtitle: Text(
        [
          limit == 0 ? 'No storage limit' : 'Limit ${formatBytes(limit)}',
          settings.wifiOnlyDownloads ? 'Wi-Fi only' : 'Wi-Fi and mobile data',
        ].join(' · '),
      ),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => pushPage(context, const SettingsScreen()),
    );
  }
}

class _SyncRow extends StatelessWidget {
  const _SyncRow();

  @override
  Widget build(BuildContext context) {
    final state = AuxScope.of(context);
    final sync = state.downloadSync;
    return ListenableBuilder(
      listenable: sync,
      builder: (context, _) {
        final subtitle = sync.running
            ? 'Checking the server for changes'
            : sync.lastError != null
            ? 'Last sync failed: ${sync.lastError}'
            : 'Synced ${timeAgo(sync.lastRun)}${sync.lastChanges > 0 ? ', ${count(sync.lastChanges, 'change')}' : ''}';
        return ListTile(
          leading: sync.running
              ? const SizedBox.square(dimension: 24, child: CircularProgressIndicator(strokeWidth: 2))
              : const Icon(Icons.sync),
          title: const Text('Kept in sync with the server'),
          subtitle: Text(subtitle),
          trailing: TextButton(
            onPressed: sync.running || !state.online ? null : () => sync.run(force: true),
            child: const Text('Sync now'),
          ),
        );
      },
    );
  }
}

class _QueueStatus extends StatelessWidget {
  const _QueueStatus({required this.downloads});

  final Downloads downloads;

  @override
  Widget build(BuildContext context) {
    final message = switch (downloads.status) {
      DownloadStatus.waitingForWifi => 'Waiting for Wi-Fi. Allow mobile data in Settings to download now.',
      DownloadStatus.storageFull => 'Storage limit reached. Raise it in Settings or remove downloads.',
      _ => null,
    };
    if (message == null) {
      final left = '${count(downloads.queuedCount, 'song')} left';
      final eta = downloads.eta;
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        child: Text(eta == null ? left : '$left, ${etaLabel(eta)}', style: Theme.of(context).textTheme.bodyMedium),
      );
    }
    final colors = Theme.of(context).colorScheme;
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: colors.secondaryContainer, borderRadius: BorderRadius.circular(12)),
      child: Text(message, style: TextStyle(color: colors.onSecondaryContainer)),
    );
  }
}

class _QueueTile extends StatelessWidget {
  const _QueueTile({required this.song, this.progress, this.onCancel});

  final Song song;
  final double? progress;
  final VoidCallback? onCancel;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      dense: true,
      leading: CoverArt(song.coverArt, size: 40),
      title: Text(song.title, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: progress != null
          ? Padding(
              padding: const EdgeInsets.only(top: 6),
              child: LinearProgressIndicator(value: progress),
            )
          : Text(song.artist, maxLines: 1, overflow: TextOverflow.ellipsis),
      trailing: onCancel == null
          ? null
          : IconButton(icon: const Icon(Icons.close), tooltip: 'Cancel', onPressed: onCancel),
    );
  }
}

class _PlaylistTile extends StatelessWidget {
  const _PlaylistTile({required this.playlist});

  final DownloadedPlaylist playlist;

  @override
  Widget build(BuildContext context) {
    final state = AuxScope.of(context);
    final ready = state.downloads.songsOf(playlist).length;
    final total = playlist.songIds.length;
    return ListTile(
      leading: CoverArt(playlist.playlist.coverArt),
      title: Text(playlist.playlist.name, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('$ready of ${count(total, 'song')} on this device'),
          if (ready < total)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: LinearProgressIndicator(value: total == 0 ? 0 : ready / total),
            ),
        ],
      ),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => pushPage(context, DownloadedPlaylistScreen(playlistId: playlist.playlist.id)),
    );
  }
}

class DownloadedPlaylistScreen extends StatelessWidget {
  const DownloadedPlaylistScreen({super.key, required this.playlistId});

  final String playlistId;

  @override
  Widget build(BuildContext context) {
    final state = AuxScope.of(context);
    final downloads = state.downloads;
    return ListenableBuilder(
      listenable: downloads,
      builder: (context, _) {
        final playlist = downloads.playlists.where((item) => item.playlist.id == playlistId).firstOrNull;
        if (playlist == null) {
          return const AuxPage(
            title: 'Download',
            body: Center(child: Text('This download was removed')),
          );
        }
        final ready = downloads.songsOf(playlist);
        final colors = Theme.of(context).colorScheme;
        return AuxPage(
          title: playlist.playlist.name,
          actions: [
            IconButton(
              icon: const Icon(Icons.delete_outline),
              tooltip: 'Remove download',
              onPressed: () async {
                await downloads.removePlaylist(playlistId);
                if (context.mounted) Navigator.of(context).pop();
              },
            ),
          ],
          body: ListView.builder(
            itemCount: playlist.songIds.length + 1,
            itemBuilder: (context, index) {
              if (index == 0) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                      child: Text('${ready.length} of ${count(playlist.songIds.length, 'song')} on this device'),
                    ),
                    PlayShuffleRow(songs: ready),
                    ListTile(
                      leading: const Icon(Icons.sync),
                      title: Text(
                        playlist.kind == DownloadKind.mix ? 'Refreshed daily' : 'Kept in sync with the server',
                      ),
                      subtitle: Text('Last synced ${timeAgo(playlist.syncedAt)}'),
                    ),
                  ],
                );
              }
              final id = playlist.songIds[index - 1];
              final downloaded = downloads.song(id);
              final known = downloaded ?? downloads.queuedSong(id);
              final progress = downloads.progressOf(id);
              final queued = downloads.isQueued(id);
              return ListTile(
                dense: true,
                leading: SizedBox.square(
                  dimension: 24,
                  child: downloaded != null
                      ? Icon(Icons.download_done, color: colors.primary)
                      : progress != null
                      ? CircularProgressIndicator(value: progress, strokeWidth: 2.5)
                      : Icon(queued ? Icons.schedule : Icons.cloud_outlined, color: colors.outline),
                ),
                title: Text(known?.title ?? 'Not downloaded', maxLines: 1, overflow: TextOverflow.ellipsis),
                subtitle: Text(
                  downloaded != null
                      ? downloaded.artist
                      : (progress != null ? 'Downloading' : (queued ? 'In the queue' : 'Not downloaded')),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                onTap: downloaded == null
                    ? null
                    : () => state.player.playSongs(ready, start: ready.indexOf(downloaded)),
              );
            },
          ),
        );
      },
    );
  }
}
