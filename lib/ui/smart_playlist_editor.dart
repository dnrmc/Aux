import 'dart:convert';

import 'package:flutter/material.dart';

import '../api/models.dart';
import '../api/smart_rules.dart';
import '../app_state.dart';
import 'widgets.dart';

class SmartPlaylistEditor extends StatefulWidget {
  const SmartPlaylistEditor({super.key, this.playlistId, this.initialName = ''});

  final String? playlistId;
  final String initialName;

  @override
  State<SmartPlaylistEditor> createState() => _SmartPlaylistEditorState();
}

class _EditorData {
  const _EditorData(this.rules, this.playlists, this.genres);

  final SmartRules rules;
  final List<Playlist> playlists;
  final List<String> genres;
}

class _SmartPlaylistEditorState extends State<SmartPlaylistEditor> {
  late final _name = TextEditingController(text: widget.initialName);
  bool _saving = false;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<_EditorData> _load() async {
    final client = AuxScope.read(context).client;
    final results = await Future.wait([
      widget.playlistId == null ? Future.value(null) : client.smartRules(widget.playlistId!),
      client.playlists(),
      client.genres(),
    ]);
    final rules =
        results[0] as SmartRules? ??
        SmartRules(
          items: [SmartRule(operator: 'contains', field: 'genre', value: '')],
        );
    return _EditorData(rules, results[1] as List<Playlist>, results[2] as List<String>);
  }

  Future<void> _save(SmartRules rules) async {
    final name = _name.text.trim();
    if (name.isEmpty) {
      showMessage(context, 'Give the playlist a name');
      return;
    }
    if (rules.items.isEmpty) {
      showMessage(context, 'Add at least one rule');
      return;
    }
    setState(() => _saving = true);
    final state = AuxScope.read(context);
    try {
      if (widget.playlistId == null) {
        await state.client.createSmartPlaylist(name, rules);
      } else {
        await state.client.updateSmartPlaylist(widget.playlistId!, name, rules);
      }
      state.libraryChanged();
      if (mounted) Navigator.of(context).pop(true);
    } catch (error) {
      if (mounted) showError(context, error);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return LoadView<_EditorData>(
      load: _load,
      builder: (context, data, reload) => Scaffold(
        appBar: AppBar(
          title: Text(widget.playlistId == null ? 'New smart playlist' : 'Edit smart playlist'),
          actions: [TextButton(onPressed: _saving ? null : () => _save(data.rules), child: const Text('Save'))],
        ),
        body: _RulesForm(name: _name, data: data),
      ),
    );
  }
}

class _RulesForm extends StatefulWidget {
  const _RulesForm({required this.name, required this.data});

  final TextEditingController name;
  final _EditorData data;

  @override
  State<_RulesForm> createState() => _RulesFormState();
}

class _RulesFormState extends State<_RulesForm> {
  SmartRules get _rules => widget.data.rules;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        TextField(
          controller: widget.name,
          decoration: const InputDecoration(labelText: 'Name'),
        ),
        const SizedBox(height: 16),
        Row(
          children: [
            const Text('Match'),
            const SizedBox(width: 12),
            Expanded(
              child: SegmentedButton<bool>(
                segments: const [
                  ButtonSegment(value: true, label: Text('All rules')),
                  ButtonSegment(value: false, label: Text('Any rule')),
                ],
                selected: {_rules.matchAll},
                showSelectedIcon: false,
                onSelectionChanged: (selection) => setState(() => _rules.matchAll = selection.single),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        for (var index = 0; index < _rules.items.length; index++) _itemCard(context, index, _rules.items[index]),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            icon: const Icon(Icons.add),
            label: const Text('Add rule'),
            onPressed: () =>
                setState(() => _rules.items.add(SmartRule(operator: 'contains', field: 'genre', value: ''))),
          ),
        ),
        const Divider(height: 32),
        Text('Order', style: theme.textTheme.titleSmall),
        Row(
          children: [
            Expanded(
              child: DropdownButton<String>(
                isExpanded: true,
                value: sortFields.containsKey(_rules.sortField) ? _rules.sortField : 'dateadded',
                items: [
                  for (final entry in sortFields.entries) DropdownMenuItem(value: entry.key, child: Text(entry.value)),
                ],
                onChanged: (value) => setState(() => _rules.sort = '${_rules.sortDescending ? '-' : '+'}$value'),
              ),
            ),
            IconButton(
              icon: Icon(_rules.sortDescending ? Icons.arrow_downward : Icons.arrow_upward),
              tooltip: _rules.sortDescending ? 'Descending' : 'Ascending',
              onPressed: () => setState(() => _rules.sort = '${_rules.sortDescending ? '+' : '-'}${_rules.sortField}'),
            ),
          ],
        ),
        const SizedBox(height: 8),
        TextFormField(
          initialValue: _rules.limit?.toString() ?? '',
          decoration: const InputDecoration(labelText: 'Limit to', hintText: 'No limit', suffixText: 'songs'),
          keyboardType: TextInputType.number,
          onChanged: (value) => _rules.limit = int.tryParse(value),
        ),
      ],
    );
  }

  Widget _itemCard(BuildContext context, int index, SmartItem item) {
    final remove = IconButton(
      icon: const Icon(Icons.delete_outline),
      tooltip: 'Remove rule',
      onPressed: () => setState(() => _rules.items.removeAt(index)),
    );
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 6),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 4, 4, 12),
        child: switch (item) {
          SmartRule rule => _RuleEditor(
            key: ObjectKey(rule),
            rule: rule,
            playlists: widget.data.playlists,
            genres: widget.data.genres,
            trailing: remove,
            onChanged: () => setState(() {}),
          ),
          RawSmartItem raw => Row(
            children: [
              Expanded(
                child: Text(
                  'Advanced rule, kept as is:\n${jsonEncode(raw.json)}',
                  maxLines: 4,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              remove,
            ],
          ),
        },
      ),
    );
  }
}

class _RuleEditor extends StatelessWidget {
  const _RuleEditor({
    super.key,
    required this.rule,
    required this.playlists,
    required this.genres,
    required this.trailing,
    required this.onChanged,
  });

  final SmartRule rule;
  final List<Playlist> playlists;
  final List<String> genres;
  final Widget trailing;
  final VoidCallback onChanged;

  Object? _defaultValue(SmartField field, String operator) => switch (field.kind) {
    FieldKind.boolean => true,
    FieldKind.playlist => playlists.isEmpty ? '' : playlists.first.id,
    _ when operator == 'inTheRange' => ['', ''],
    _ => '',
  };

  @override
  Widget build(BuildContext context) {
    final field = rule.smartField;
    final operators = operatorsByKind[field.kind]!;
    if (!operators.contains(rule.operator)) rule.operator = operators.first;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: DropdownButton<String>(
                isExpanded: true,
                value: smartFields.any((candidate) => candidate.key == field.key) ? field.key : null,
                hint: Text(field.label),
                items: [
                  for (final candidate in smartFields)
                    DropdownMenuItem(value: candidate.key, child: Text(candidate.label)),
                ],
                onChanged: (key) {
                  final next = fieldFor(key!);
                  rule.field = key;
                  rule.operator = operatorsByKind[next.kind]!.first;
                  rule.value = _defaultValue(next, rule.operator);
                  onChanged();
                },
              ),
            ),
            trailing,
          ],
        ),
        DropdownButton<String>(
          isExpanded: true,
          value: rule.operator,
          items: [for (final op in operators) DropdownMenuItem(value: op, child: Text(operatorLabels[op]!))],
          onChanged: (op) {
            final wasRange = rule.operator == 'inTheRange';
            rule.operator = op!;
            if (wasRange != (op == 'inTheRange')) rule.value = _defaultValue(field, op);
            onChanged();
          },
        ),
        _valueInput(context, field),
      ],
    );
  }

  Widget _valueInput(BuildContext context, SmartField field) {
    switch (field.kind) {
      case FieldKind.boolean:
        return SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(rule.value == true ? 'Yes' : 'No'),
          value: rule.value == true,
          onChanged: (value) {
            rule.value = value;
            onChanged();
          },
        );
      case FieldKind.playlist:
        final value = rule.value is Map ? (rule.value as Map)['id'] : rule.value;
        final known = playlists.any((playlist) => playlist.id == value);
        return DropdownButton<String>(
          isExpanded: true,
          value: known ? value as String : null,
          hint: const Text('Pick a playlist'),
          items: [
            for (final playlist in playlists)
              DropdownMenuItem(
                value: playlist.id,
                child: Text(playlist.name, overflow: TextOverflow.ellipsis),
              ),
          ],
          onChanged: (id) {
            rule.value = id;
            onChanged();
          },
        );
      case FieldKind.number when rule.operator == 'inTheRange':
        if (rule.value is! List || (rule.value as List).length != 2) rule.value = ['', ''];
        final range = rule.value as List;
        return Row(
          children: [
            Expanded(child: _textField('From', '${range[0]}', TextInputType.number, (text) => range[0] = text)),
            const SizedBox(width: 12),
            Expanded(child: _textField('To', '${range[1]}', TextInputType.number, (text) => range[1] = text)),
          ],
        );
      case FieldKind.date when rule.operator == 'before' || rule.operator == 'after':
        return _DateField(rule: rule);
      case FieldKind.date:
        return _textField('Days', '${rule.value ?? ''}', TextInputType.number, (text) => rule.value = text);
      case FieldKind.number:
        return _textField('Value', '${rule.value ?? ''}', TextInputType.number, (text) => rule.value = text);
      case FieldKind.text when field.key == 'genre':
        return _GenreField(rule: rule, genres: genres);
      case FieldKind.text:
        return _textField('Value', '${rule.value ?? ''}', TextInputType.text, (text) => rule.value = text);
    }
  }

  Widget _textField(String label, String initial, TextInputType type, void Function(String) onText) => TextFormField(
    key: ValueKey('${rule.field}-${rule.operator}-$label'),
    initialValue: initial,
    decoration: InputDecoration(labelText: label),
    keyboardType: type,
    onChanged: onText,
  );
}

class _GenreField extends StatelessWidget {
  const _GenreField({required this.rule, required this.genres});

  final SmartRule rule;
  final List<String> genres;

  @override
  Widget build(BuildContext context) {
    return Autocomplete<String>(
      initialValue: TextEditingValue(text: '${rule.value ?? ''}'),
      optionsBuilder: (value) {
        final query = value.text.toLowerCase();
        return query.isEmpty ? genres : genres.where((genre) => genre.toLowerCase().contains(query));
      },
      onSelected: (genre) => rule.value = genre,
      fieldViewBuilder: (context, controller, focusNode, onSubmitted) => TextField(
        controller: controller,
        focusNode: focusNode,
        decoration: const InputDecoration(labelText: 'Genre'),
        onChanged: (text) => rule.value = text,
      ),
    );
  }
}

class _DateField extends StatefulWidget {
  const _DateField({required this.rule});

  final SmartRule rule;

  @override
  State<_DateField> createState() => _DateFieldState();
}

class _DateFieldState extends State<_DateField> {
  static final _firstDate = DateTime(1900);

  @override
  Widget build(BuildContext context) {
    final text = '${widget.rule.value ?? ''}';
    return ListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(text.isEmpty ? 'Pick a date' : text),
      trailing: const Icon(Icons.calendar_today),
      onTap: () async {
        final now = DateTime.now();
        final picked = await showDatePicker(
          context: context,
          firstDate: _firstDate,
          lastDate: now,
          initialDate: DateTime.tryParse(text) ?? now,
        );
        if (picked == null) return;
        setState(
          () => widget.rule.value =
              '${picked.year}-${picked.month.toString().padLeft(2, '0')}-${picked.day.toString().padLeft(2, '0')}',
        );
      },
    );
  }
}
