import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

const Map<String, Size> sweepSizes = {
  'phone': Size(390, 844),
  'phone 360': Size(360, 800),
  'phone landscape': Size(800, 360),
  'small phone': Size(320, 568),
  'small phone landscape': Size(568, 320),
  'tablet': Size(834, 1112),
  'tablet landscape': Size(1112, 834),
  'laptop': Size(1440, 900),
  'desktop': Size(1920, 1080),
};

class SweepCase {
  final String name;
  final Future<void> Function(WidgetTester tester) show;

  const SweepCase(this.name, this.show);
}

Future<List<String>> sweepForOverflow(
  WidgetTester tester, {
  required Iterable<SweepCase> cases,
  Map<String, Size> sizes = sweepSizes,
}) async {
  addTearDown(tester.view.reset);

  final reported = <String>[];
  final previousOnError = FlutterError.onError;
  FlutterError.onError = (details) {
    final text = details.exceptionAsString();
    if (!text.contains('overflowed')) {
      previousOnError?.call(details);
      return;
    }
    final where = RegExp(r'([A-Za-z]+):file:///[^\s]*/lib/([^\s:]+):(\d+)').firstMatch(details.toString());
    final at = where == null ? '' : ' -> ${where.group(1)} at lib/${where.group(2)}:${where.group(3)}';
    reported.add('${text.split('\n').first}$at');
  };

  final findings = <String>[];
  try {
    for (final testCase in cases) {
      for (final size in sizes.entries) {
        reported.clear();
        tester.view.physicalSize = size.value;
        tester.view.devicePixelRatio = 1.0;
        await testCase.show(tester);
        if (reported.isNotEmpty) findings.add('${testCase.name} @ ${size.key}: ${reported.toSet().join(' | ')}');
      }
    }
  } finally {
    FlutterError.onError = previousOnError;
  }
  return findings;
}

class LayoutFinding {
  final String kind;
  final double? scale;
  final String text;
  final String where;

  const LayoutFinding({required this.kind, required this.text, required this.where, this.scale});

  @override
  String toString() => '$kind${scale == null ? '' : ' ${scale!.toStringAsFixed(2)}'} "$text" in $where';
}

List<LayoutFinding> auditLayout(WidgetTester tester, {double shrunkBelow = 0.97}) {
  final findings = <LayoutFinding>[];

  void visit(RenderObject node) {
    if (node is RenderFittedBox && node.hasSize) {
      final child = node.child;
      if (child != null && child.hasSize && !child.size.isEmpty) {
        var scale = math.min(node.size.width / child.size.width, node.size.height / child.size.height);
        if (node.fit == BoxFit.scaleDown) scale = math.min(1.0, scale);
        if (scale < shrunkBelow) {
          findings.add(LayoutFinding(kind: 'shrunk', scale: scale, text: _firstText(node), where: _where(node)));
        }
      }
    }
    if (node is RenderParagraph && node.didExceedMaxLines) {
      findings.add(LayoutFinding(kind: 'ellipsis', text: node.text.toPlainText().replaceAll('\n', ' '), where: _where(node)));
    }
    node.visitChildren(visit);
  }

  visit(tester.binding.rootElement!.renderObject!);
  return findings;
}

String _firstText(RenderObject node) {
  var found = '';
  void look(RenderObject child) {
    if (found.isNotEmpty) return;
    if (child is RenderParagraph) {
      found = child.text.toPlainText().replaceAll('\n', ' ');
      return;
    }
    child.visitChildren(look);
  }

  node.visitChildren(look);
  return found;
}

String _where(RenderObject node) => (node.debugCreator?.toString() ?? '?').split(' ← ').take(6).join(' < ');
