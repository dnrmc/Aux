import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../api/models.dart';
import '../app_state.dart';
import 'desktop_shell.dart';
import 'item_menus.dart';
import 'playlist_picker.dart';
import 'widgets.dart';

class SongSelection extends ChangeNotifier {
  final Set<int> _positions = {};
  int? _anchor;
  bool _selecting = false;
  bool lastPressModified = false;

  int get length => _positions.length;
  bool get isEmpty => _positions.isEmpty;
  bool get isNotEmpty => _positions.isNotEmpty;
  bool get selecting => _selecting && _positions.isNotEmpty;
  bool get isMultiple => _positions.length > 1;
  bool contains(int position) => _positions.contains(position);

  List<int> sortedPositions(int songCount) => _positions.where((position) => position < songCount).toList()..sort();

  void selectOnly(int position) {
    _positions
      ..clear()
      ..add(position);
    _anchor = position;
    notifyListeners();
  }

  void startSelecting(int position) {
    _selecting = true;
    selectOnly(position);
  }

  void toggle(int position) {
    if (!_positions.remove(position)) _positions.add(position);
    _anchor = position;
    if (_positions.isEmpty) _selecting = false;
    notifyListeners();
  }

  void extendTo(int position) {
    final anchor = _anchor ?? position;
    final start = anchor < position ? anchor : position;
    final end = anchor < position ? position : anchor;
    _positions
      ..clear()
      ..addAll([for (var index = start; index <= end; index++) index]);
    notifyListeners();
  }

  void selectAll(int songCount) {
    _positions
      ..clear()
      ..addAll([for (var index = 0; index < songCount; index++) index]);
    _anchor ??= 0;
    notifyListeners();
  }

  void clear() {
    if (_positions.isEmpty && !_selecting) return;
    _positions.clear();
    _anchor = null;
    _selecting = false;
    notifyListeners();
  }
}

class SelectionAction extends SongAction {
  const SelectionAction(super.icon, super.label, super.run, {this.isRemoval = false});

  final bool isRemoval;
}

typedef SelectionActionsBuilder = List<SelectionAction> Function(List<int> positions);

List<SelectionAction> _clearingAfterwards(SongSelection selection, List<SelectionAction> actions) => [
  for (final action in actions)
    action.isRemoval
        ? action
        : SelectionAction(action.icon, action.label, () async {
            await action.run();
            selection.clear();
          }),
];

class SongSelectionScope extends InheritedNotifier<SongSelection> {
  const SongSelectionScope({super.key, required SongSelection selection, required this.actions, required super.child})
    : super(notifier: selection);

  final SelectionActionsBuilder actions;

  SongSelection get selection => notifier!;

  static SongSelectionScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<SongSelectionScope>();

  List<SelectionAction> currentActions(int songCount) =>
      _clearingAfterwards(selection, actions(selection.sortedPositions(songCount)));
}

List<SelectionAction> commonSelectionActions(BuildContext context, List<Song> songs, List<int> positions) {
  final state = AuxScope.read(context);
  final chosen = [for (final position in positions) songs[position]];
  final youtube = chosen.where((song) => song.isYoutube).toList();
  return [
    if (state.online && youtube.isNotEmpty)
      SelectionAction(Icons.library_add, 'Save to library', () => state.saveToLibrary(youtube)),
    if (state.online) SelectionAction(Icons.playlist_add, 'Add to playlist', () => addSongsToPlaylist(context, chosen)),
    SelectionAction(Icons.queue_music, 'Add to queue', () => state.player.addToQueue(chosen)),
    SelectionAction(Icons.playlist_play, 'Play next', () => state.player.playNext(chosen)),
    SelectionAction(Icons.play_arrow, 'Play', () => state.player.playSongs(chosen)),
    if (state.online && state.downloads.supported)
      SelectionAction(Icons.download, 'Download', () async {
        state.downloads.enqueue(chosen);
        if (context.mounted) showMessage(context, 'Downloading ${count(chosen.length, 'song')}');
      }),
  ];
}

Future<void> showSelectionMenu(BuildContext context, SongSelectionScope scope, int songCount, Offset? position) =>
    showItemMenu(
      context,
      title: '${count(scope.selection.length, 'song')} selected',
      position: position,
      actions: scope.currentActions(songCount),
    );

class SelectableSongs extends StatefulWidget {
  const SelectableSongs({
    super.key,
    this.selection,
    required this.songCount,
    required this.actions,
    required this.child,
  });

  final SongSelection? selection;
  final int songCount;
  final SelectionActionsBuilder actions;
  final Widget child;

  @override
  State<SelectableSongs> createState() => _SelectableSongsState();
}

class _SelectableSongsState extends State<SelectableSongs> {
  static const _barHeight = 56.0;

  SongSelection? _owned;

  SongSelection get _selection => widget.selection ?? (_owned ??= SongSelection());

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_onKey);
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_onKey);
    _owned?.dispose();
    super.dispose();
  }

  bool _onKey(KeyEvent event) {
    if (event is! KeyDownEvent || !mounted || keyboardIsTyping) return false;
    if (!(ModalRoute.of(context)?.isCurrent ?? true)) return false;
    final selection = _selection;
    final key = event.logicalKey;
    final control = HardwareKeyboard.instance.isControlPressed || HardwareKeyboard.instance.isMetaPressed;
    if (control && key == LogicalKeyboardKey.keyA) {
      selection.selectAll(widget.songCount);
      return true;
    }
    if (key == LogicalKeyboardKey.escape && selection.isNotEmpty) {
      selection.clear();
      return true;
    }
    if (key == LogicalKeyboardKey.delete && selection.isNotEmpty) {
      final positions = selection.sortedPositions(widget.songCount);
      final removal = widget.actions(positions).where((action) => action.isRemoval).firstOrNull;
      if (removal == null) return false;
      _run(removal);
      return true;
    }
    return false;
  }

  Future<void> _run(SongAction action) async {
    try {
      await action.run();
    } catch (error) {
      if (mounted) showError(context, error);
    }
  }

  @override
  Widget build(BuildContext context) {
    final desktop = isDesktopLayout(context);
    final selection = _selection;
    return SongSelectionScope(
      selection: selection,
      actions: widget.actions,
      child: ListenableBuilder(
        listenable: selection,
        builder: (context, child) {
          final showBar = desktop ? selection.isMultiple : selection.selecting;
          final media = MediaQuery.of(context);
          return PopScope(
            canPop: !selection.selecting,
            onPopInvokedWithResult: (didPop, _) {
              if (!didPop) selection.clear();
            },
            child: Stack(
              fit: StackFit.expand,
              children: [
                MediaQuery(
                  data: media.copyWith(
                    padding: media.padding.copyWith(bottom: media.padding.bottom + (showBar ? _barHeight : 0)),
                  ),
                  child: child!,
                ),
                if (showBar)
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    child: SizedBox(
                      height: _barHeight,
                      child: _SelectionBar(
                        selection: selection,
                        songCount: widget.songCount,
                        actions: _clearingAfterwards(
                          selection,
                          widget.actions(selection.sortedPositions(widget.songCount)),
                        ),
                        run: _run,
                      ),
                    ),
                  ),
              ],
            ),
          );
        },
        child: widget.child,
      ),
    );
  }
}

class _SelectionBar extends StatelessWidget {
  const _SelectionBar({required this.selection, required this.songCount, required this.actions, required this.run});

  static const _buttonWidth = 48.0;
  static const _countWidth = 96.0;
  static const _fixedButtons = 3;

  final SongSelection selection;
  final int songCount;
  final List<SelectionAction> actions;
  final Future<void> Function(SongAction action) run;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ordered = [...actions.where((action) => action.isRemoval), ...actions.where((action) => !action.isRemoval)];
    return Material(
      color: theme.colorScheme.secondaryContainer,
      elevation: 3,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final room = ((constraints.maxWidth - _countWidth) / _buttonWidth).floor() - _fixedButtons;
          final inline = ordered.take(room.clamp(0, ordered.length)).toList();
          final overflow = ordered.skip(inline.length).toList();
          return Row(
            children: [
              IconButton(icon: const Icon(Icons.close), tooltip: 'Clear selection', onPressed: selection.clear),
              Expanded(
                child: Text(
                  '${selection.length} selected',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleSmall?.copyWith(color: theme.colorScheme.onSecondaryContainer),
                ),
              ),
              IconButton(
                icon: const Icon(Icons.select_all),
                tooltip: 'Select all',
                onPressed: () => selection.selectAll(songCount),
              ),
              for (final action in inline)
                IconButton(icon: Icon(action.icon), tooltip: action.label, onPressed: () => run(action)),
              if (overflow.isNotEmpty)
                PopupMenuButton<SongAction>(
                  tooltip: 'More',
                  onSelected: run,
                  itemBuilder: (context) => [
                    for (final action in overflow)
                      PopupMenuItem(
                        value: action,
                        child: ListTile(
                          leading: Icon(action.icon),
                          title: Text(action.label),
                          contentPadding: EdgeInsets.zero,
                          dense: true,
                        ),
                      ),
                  ],
                ),
            ],
          );
        },
      ),
    );
  }
}
