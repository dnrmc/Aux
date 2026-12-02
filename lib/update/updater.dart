import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import '../version.dart';

const releasesApi = String.fromEnvironment(
  'AUX_UPDATE_API',
  defaultValue: 'https://api.github.com/repos/dnrmc/Aux/releases/latest',
);
const _apkSuffix = '.apk';
const _windowsPrefix = 'aux-windows-';
const _windowsSuffix = '.zip';
const _linuxPrefix = 'aux-linux-';
const _linuxSuffix = '.tar.gz';

const _linuxSwapScript = r'''
archive="$1"
target="$2"
process_id="$3"
executable="$4"
exec > "$(dirname "$0")/swap.log" 2>&1
while kill -0 "$process_id" 2>/dev/null; do sleep 0.2; done
sleep 0.7
staging="$(mktemp -d)"
if tar -xzf "$archive" -C "$staging"; then
  attempt=0
  until cp -rf "$staging"/. "$target"/; do
    attempt=$((attempt + 1))
    if [ "$attempt" -ge 10 ]; then echo "Update failed: could not copy into $target"; break; fi
    sleep 1
  done
  rm -f "$archive"
else
  echo "Update failed: could not extract $archive"
fi
rm -rf "$staging"
nohup "$executable" > /dev/null 2>&1 &
''';

const _windowsSwapScript = r'''
param([string]$Archive, [string]$Target, [int]$ProcessId, [string]$Executable)
$ProgressPreference = 'SilentlyContinue'
Start-Transcript -Path (Join-Path $PSScriptRoot 'swap.log') -Force | Out-Null
Wait-Process -Id $ProcessId -ErrorAction SilentlyContinue
Start-Sleep -Milliseconds 700
$staging = Join-Path ([System.IO.Path]::GetTempPath()) 'aux-update-staging'
Remove-Item -Recurse -Force $staging -ErrorAction SilentlyContinue
try {
  Expand-Archive -Path $Archive -DestinationPath $staging -Force -ErrorAction Stop
  $attempt = 0
  while ($true) {
    try {
      Copy-Item -Path (Join-Path $staging '*') -Destination $Target -Recurse -Force -ErrorAction Stop
      break
    } catch {
      $attempt++
      if ($attempt -ge 10) { throw }
      Start-Sleep -Seconds 1
    }
  }
  Remove-Item -Force $Archive -ErrorAction SilentlyContinue
} catch {
  Write-Output "Update failed: $_"
} finally {
  Remove-Item -Recurse -Force $staging -ErrorAction SilentlyContinue
  Start-Process -FilePath $Executable
  Stop-Transcript | Out-Null
}
''';

class AvailableUpdate {
  const AvailableUpdate({required this.version, required this.url, required this.size});

  final String version;
  final Uri url;
  final int size;
}

enum InstallOutcome { started, permissionNeeded, declined, signatureMismatch }

bool get _android => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

bool get _windows => !kIsWeb && defaultTargetPlatform == TargetPlatform.windows;

bool get _linux => !kIsWeb && defaultTargetPlatform == TargetPlatform.linux;

bool get updatesSupported => _android || _windows || _linux;

String get _archivePrefix => _windows ? _windowsPrefix : _linuxPrefix;

String get _archiveSuffix => _windows ? _windowsSuffix : _linuxSuffix;

List<int> _parts(String version) =>
    version.replaceFirst(RegExp('^v'), '').split('+').first.split('.').map((part) => int.tryParse(part) ?? 0).toList();

bool isNewer(String candidate, String current) {
  final a = _parts(candidate);
  final b = _parts(current);
  for (var index = 0; index < 3; index++) {
    final left = index < a.length ? a[index] : 0;
    final right = index < b.length ? b[index] : 0;
    if (left != right) return left > right;
  }
  return false;
}

bool _isOwnAsset(String name) =>
    _android ? name.endsWith(_apkSuffix) : name.startsWith(_archivePrefix) && name.endsWith(_archiveSuffix);

class Updater {
  static const _channel = MethodChannel('aux/package_installer');

  static Future<AvailableUpdate?> check() async {
    if (!updatesSupported) return null;
    final response = await http.get(Uri.parse(releasesApi));
    if (response.statusCode != 200) return null;
    final release = jsonDecode(response.body) as Map<String, dynamic>;
    final version = (release['tag_name'] as String).replaceFirst(RegExp('^v'), '');
    if (!isNewer(version, appVersion)) return null;
    final assets = (release['assets'] as List).cast<Map<String, dynamic>>();
    final asset = assets.where((candidate) => _isOwnAsset(candidate['name'] as String)).firstOrNull;
    if (asset == null) return null;
    return AvailableUpdate(
      version: version,
      url: Uri.parse(asset['browser_download_url'] as String),
      size: (asset['size'] as num?)?.toInt() ?? 0,
    );
  }

  static Future<File> download(AvailableUpdate update, void Function(double progress) onProgress) async {
    final base = _android ? await getApplicationSupportDirectory() : await getTemporaryDirectory();
    final folder = Directory('${base.path}${Platform.pathSeparator}${_android ? 'updates' : 'aux-update'}');
    if (await folder.exists()) await folder.delete(recursive: true);
    await folder.create(recursive: true);
    final name = _android ? 'aux-${update.version}$_apkSuffix' : '$_archivePrefix${update.version}$_archiveSuffix';
    final target = File('${folder.path}${Platform.pathSeparator}$name');
    final client = http.Client();
    try {
      final response = await client.send(http.Request('GET', update.url));
      if (response.statusCode != 200) throw HttpException('Download failed (${response.statusCode})');
      final total = response.contentLength ?? update.size;
      var received = 0;
      final sink = target.openWrite();
      await for (final chunk in response.stream) {
        sink.add(chunk);
        received += chunk.length;
        if (total > 0) onProgress(received / total);
      }
      await sink.close();
      return target;
    } finally {
      client.close();
    }
  }

  static Future<InstallOutcome> install(File file) async {
    if (_windows) return _installWindows(file);
    if (_linux) return _installLinux(file);
    final allowed = await _channel.invokeMethod<bool>('canRequestPackageInstalls') ?? false;
    if (!allowed) {
      await _channel.invokeMethod<void>('openInstallPermissionSettings');
      return InstallOutcome.permissionNeeded;
    }
    final result = await _channel.invokeMethod<String>('install', {'path': file.path});
    return switch (result) {
      'started' => InstallOutcome.started,
      'signatureMismatch' => InstallOutcome.signatureMismatch,
      _ => InstallOutcome.declined,
    };
  }

  static Future<InstallOutcome> _installLinux(File archive) async {
    final executable = Platform.resolvedExecutable;
    final target = File(executable).parent;
    final probe = File('${target.path}${Platform.pathSeparator}.update-probe');
    try {
      await probe.writeAsString('');
      await probe.delete();
    } on FileSystemException {
      throw Exception('Aux cannot replace itself in ${target.path}. Download the new version from the releases page.');
    }
    final script = File('${archive.parent.path}${Platform.pathSeparator}swap.sh');
    await script.writeAsString(_linuxSwapScript);
    await Process.start('sh', [script.path, archive.path, target.path, '$pid', executable]);
    exit(0);
  }

  static Future<InstallOutcome> _installWindows(File archive) async {
    final executable = Platform.resolvedExecutable;
    final script = File('${archive.parent.path}${Platform.pathSeparator}swap.ps1');
    await script.writeAsString(_windowsSwapScript);
    await Process.start('powershell.exe', [
      '-NoProfile',
      '-ExecutionPolicy',
      'Bypass',
      '-WindowStyle',
      'Hidden',
      '-File',
      script.path,
      '-Archive',
      archive.path,
      '-Target',
      File(executable).parent.path,
      '-ProcessId',
      '$pid',
      '-Executable',
      executable,
    ]);
    exit(0);
  }
}
