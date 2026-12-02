import 'desktop_shell.dart';
import 'dart:async';

import 'package:flutter/material.dart';

import '../api/models.dart';
import '../api/radio_directory.dart';
import '../app_state.dart';
import 'playlists_tab.dart';
import 'widgets.dart';

class RadioTab extends StatelessWidget {
  const RadioTab({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AuxScope.of(context);
    return Scaffold(
      body: LoadView<List<RadioStation>>(
        reloadKey: state.libraryVersion,
        load: state.client.radioStations,
        builder: (context, stations, reload) => RefreshIndicator(
          onRefresh: reload,
          child: stations.isEmpty
              ? ListView(
                  children: const [
                    Padding(
                      padding: EdgeInsets.all(32),
                      child: Center(child: Text('No stations yet. Tap Add to find some.')),
                    ),
                  ],
                )
              : ValueListenableBuilder<Song?>(
                  valueListenable: state.player.current,
                  builder: (context, current, _) => ListView.builder(
                    itemCount: stations.length,
                    itemBuilder: (context, index) => _StationTile(
                      station: stations[index],
                      playing: current?.id == Song.fromRadio(stations[index]).id,
                      onTap: () => state.player.playSongs(stations.map(Song.fromRadio).toList(), start: index),
                    ),
                  ),
                ),
        ),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _add(context),
        icon: const Icon(Icons.add),
        label: const Text('Add'),
      ),
    );
  }

  Future<void> _add(BuildContext context) async {
    final choice = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.travel_explore),
              title: const Text('Find a station'),
              subtitle: const Text('Search thousands of stations by name'),
              onTap: () => Navigator.pop(context, 'directory'),
            ),
            ListTile(
              leading: const Icon(Icons.link),
              title: const Text('Add by stream URL'),
              onTap: () => Navigator.pop(context, 'url'),
            ),
          ],
        ),
      ),
    );
    if (!context.mounted || choice == null) return;
    if (choice == 'directory') {
      await pushPage(context, const StationDirectoryScreen());
    } else {
      await editStation(context);
    }
  }
}

class _StationTile extends StatelessWidget {
  const _StationTile({required this.station, required this.playing, required this.onTap});

  final RadioStation station;
  final bool playing;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final host = Uri.tryParse(station.homePageUrl)?.host ?? '';
    return ListTile(
      leading: CircleAvatar(
        backgroundColor: playing ? theme.colorScheme.primary : theme.colorScheme.surfaceContainerHighest,
        child: Icon(Icons.radio, color: playing ? theme.colorScheme.onPrimary : theme.colorScheme.onSurfaceVariant),
      ),
      title: Text(
        station.name,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: playing ? TextStyle(color: theme.colorScheme.primary) : null,
      ),
      subtitle: host.isEmpty ? null : Text(host, maxLines: 1, overflow: TextOverflow.ellipsis),
      onTap: onTap,
      trailing: PopupMenuButton<String>(
        onSelected: (value) async {
          final state = AuxScope.read(context);
          try {
            if (value == 'edit') {
              await editStation(context, station: station);
            } else if (value == 'delete') {
              final sure = await confirm(
                context,
                title: 'Delete station?',
                message: '"${station.name}" will be removed from the server.',
              );
              if (!sure) return;
              await state.client.deleteRadioStation(station.id);
              state.libraryChanged();
            }
          } catch (error) {
            if (context.mounted) showError(context, error);
          }
        },
        itemBuilder: (context) => const [
          PopupMenuItem(value: 'edit', child: Text('Edit')),
          PopupMenuItem(value: 'delete', child: Text('Delete')),
        ],
      ),
    );
  }
}

Future<void> editStation(BuildContext context, {RadioStation? station}) async {
  final name = TextEditingController(text: station?.name ?? '');
  final stream = TextEditingController(text: station?.streamUrl ?? '');
  final homePage = TextEditingController(text: station?.homePageUrl ?? '');
  final saved = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(station == null ? 'Add station' : 'Edit station'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: name,
              decoration: const InputDecoration(labelText: 'Name'),
            ),
            TextField(
              controller: stream,
              decoration: const InputDecoration(labelText: 'Stream URL'),
              keyboardType: TextInputType.url,
              autocorrect: false,
              enableSuggestions: false,
            ),
            TextField(
              controller: homePage,
              decoration: const InputDecoration(labelText: 'Homepage (optional)'),
              keyboardType: TextInputType.url,
              autocorrect: false,
              enableSuggestions: false,
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
        FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Save')),
      ],
    ),
  );
  if (saved != true || !context.mounted) return;
  final state = AuxScope.read(context);
  final values = (name.text.trim(), stream.text.replaceAll(RegExp(r'\s'), ''), homePage.text.trim());
  if (values.$1.isEmpty || values.$2.isEmpty) {
    showMessage(context, 'A station needs a name and a stream URL');
    return;
  }
  try {
    if (station == null) {
      await state.client.createRadioStation(name: values.$1, streamUrl: values.$2, homePageUrl: values.$3);
    } else {
      await state.client.updateRadioStation(station.id, name: values.$1, streamUrl: values.$2, homePageUrl: values.$3);
    }
    state.libraryChanged();
    if (context.mounted) showMessage(context, 'Saved ${values.$1}');
  } catch (error) {
    if (context.mounted) showError(context, error);
  }
}

class StationDirectoryScreen extends StatefulWidget {
  const StationDirectoryScreen({super.key});

  @override
  State<StationDirectoryScreen> createState() => _StationDirectoryScreenState();
}

class _StationDirectoryScreenState extends State<StationDirectoryScreen> {
  static const _debounce = Duration(milliseconds: 400);

  Timer? _timer;
  List<DirectoryStation>? _results;
  Set<String> _known = {};
  bool _loading = false;
  String? _error;
  int _request = 0;

  @override
  void initState() {
    super.initState();
    _refreshKnown();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _refreshKnown() async {
    try {
      final stations = await AuxScope.read(context).client.radioStations();
      if (mounted) setState(() => _known = stations.map((station) => station.streamUrl).toSet());
    } catch (_) {}
  }

  void _onChanged(String text) {
    _timer?.cancel();
    _timer = Timer(_debounce, () => _search(text.trim()));
  }

  Future<void> _search(String query) async {
    if (query.isEmpty) return;
    final request = ++_request;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final results = await RadioDirectory.search(query);
      if (request == _request && mounted) setState(() => _results = results);
    } catch (error) {
      if (request == _request && mounted) setState(() => _error = '$error');
    } finally {
      if (request == _request && mounted) setState(() => _loading = false);
    }
  }

  Future<void> _addStation(DirectoryStation station) async {
    final state = AuxScope.read(context);
    try {
      await state.client.createRadioStation(
        name: station.name,
        streamUrl: station.streamUrl,
        homePageUrl: station.homePage,
      );
      state.libraryChanged();
      setState(() => _known = {..._known, station.streamUrl});
      if (mounted) showMessage(context, 'Added ${station.name}');
    } catch (error) {
      if (mounted) showError(context, error);
    }
  }

  void _preview(DirectoryStation station) {
    AuxScope.read(context).player.playSongs([
      Song(id: 'preview-${station.streamUrl}', title: station.name, artist: 'Radio', radioUrl: station.streamUrl),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final results = _results;
    return AuxPage(
      title: 'Find a station',
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: SearchBar(
              autoFocus: true,
              hintText: 'Station name',
              leading: const Icon(Icons.search),
              onChanged: _onChanged,
              onSubmitted: (text) => _search(text.trim()),
            ),
          ),
          if (_loading) const LinearProgressIndicator(minHeight: 2),
          Expanded(
            child: _error != null
                ? Center(
                    child: Padding(padding: const EdgeInsets.all(24), child: Text(_error!)),
                  )
                : results == null
                ? const Center(
                    child: Padding(
                      padding: EdgeInsets.all(24),
                      child: Text('Tap a result to listen, + to add it to your server', textAlign: TextAlign.center),
                    ),
                  )
                : results.isEmpty
                ? const Center(child: Text('No stations found'))
                : ListView.builder(
                    itemCount: results.length,
                    itemBuilder: (context, index) {
                      final station = results[index];
                      final added = _known.contains(station.streamUrl);
                      return ListTile(
                        leading: const Icon(Icons.radio),
                        title: Text(station.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                        subtitle: Text(station.details, maxLines: 1, overflow: TextOverflow.ellipsis),
                        onTap: () => _preview(station),
                        trailing: IconButton(
                          icon: Icon(added ? Icons.check : Icons.add),
                          tooltip: added ? 'On your server' : 'Add to your server',
                          onPressed: added ? null : () => _addStation(station),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
