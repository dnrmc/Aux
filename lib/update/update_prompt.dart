import 'package:flutter/material.dart';

import '../ui/widgets.dart';
import 'updater.dart';

class UpdateCheck extends StatefulWidget {
  const UpdateCheck({super.key, required this.child});

  final Widget child;

  @override
  State<UpdateCheck> createState() => _UpdateCheckState();
}

class _UpdateCheckState extends State<UpdateCheck> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _check());
  }

  Future<void> _check() async {
    final AvailableUpdate? update;
    try {
      update = await Updater.check();
    } catch (error) {
      debugPrint('Update check failed: $error');
      return;
    }
    if (update == null || !mounted) return;
    await showDialog<void>(
      context: context,
      builder: (_) => UpdateDialog(update: update!),
    );
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

class UpdateDialog extends StatefulWidget {
  const UpdateDialog({super.key, required this.update});

  final AvailableUpdate update;

  @override
  State<UpdateDialog> createState() => _UpdateDialogState();
}

class _UpdateDialogState extends State<UpdateDialog> {
  double? _progress;
  String? _message;

  Future<void> _install() async {
    setState(() {
      _progress = 0;
      _message = null;
    });
    try {
      final apk = await Updater.download(widget.update, (value) {
        if (mounted) setState(() => _progress = value);
      });
      final outcome = await Updater.install(apk);
      if (!mounted) return;
      switch (outcome) {
        case InstallOutcome.started:
          Navigator.pop(context);
        case InstallOutcome.permissionNeeded:
          setState(() {
            _progress = null;
            _message = 'Allow Aux to install apps, then tap Update again.';
          });
        case InstallOutcome.signatureMismatch:
          setState(() {
            _progress = null;
            _message = 'This build is signed with a different key. Uninstall Aux once, then install the new version.';
          });
        case InstallOutcome.declined:
          setState(() => _progress = null);
      }
    } catch (error) {
      if (mounted) {
        setState(() => _progress = null);
        showError(context, error);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Update Aux?'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Version ${widget.update.version} is ready.'),
          if (_progress != null) ...[const SizedBox(height: 16), LinearProgressIndicator(value: _progress)],
          if (_message != null) ...[const SizedBox(height: 16), Text(_message!)],
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Later')),
        FilledButton(onPressed: _progress == null ? _install : null, child: const Text('Update')),
      ],
    );
  }
}
