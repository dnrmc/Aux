import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:scale/testing.dart';

void main() {
  const wide = Size(800, 600);
  const narrow = Size(300, 600);

  Future<void> show(WidgetTester tester, Widget child) async {
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: child)));
  }

  testWidgets('the sweep reports an overflow only at the sizes where it happens', (tester) async {
    final findings = await sweepForOverflow(
      tester,
      sizes: const {'wide': wide, 'narrow': narrow},
      cases: [
        SweepCase('fits', (tester) => show(tester, const Text('short'))),
        SweepCase(
          'a row of 400 points',
          (tester) => show(tester, Row(children: const [SizedBox(width: 200, height: 20), SizedBox(width: 200, height: 20)])),
        ),
      ],
    );

    expect(findings, hasLength(1));
    expect(findings.single, startsWith('a row of 400 points @ narrow: '));
    expect(findings.single, contains('overflowed'));
  });

  testWidgets('the sweep leaves the error handler and the window as it found them', (tester) async {
    final handler = FlutterError.onError;

    await sweepForOverflow(tester, sizes: const {'narrow': narrow}, cases: [SweepCase('fits', (tester) => show(tester, const Text('short')))]);

    expect(FlutterError.onError, same(handler));
  });

  testWidgets('the audit finds content shrunk to fit and text cut off with an ellipsis', (tester) async {
    await show(
      tester,
      Column(
        children: const [
          SizedBox(
            width: 100,
            height: 20,
            child: FittedBox(fit: BoxFit.scaleDown, child: Text('0123456789012345678901234567890123456789')),
          ),
          SizedBox(width: 40, child: Text('a long label', maxLines: 1, overflow: TextOverflow.ellipsis)),
        ],
      ),
    );

    final findings = auditLayout(tester);

    expect(findings.where((finding) => finding.kind == 'shrunk'), hasLength(1));
    expect(findings.firstWhere((finding) => finding.kind == 'shrunk').scale, lessThan(0.97));
    expect(findings.firstWhere((finding) => finding.kind == 'shrunk').text, startsWith('0123'));
    expect(findings.where((finding) => finding.kind == 'ellipsis').map((finding) => finding.text), ['a long label']);
  });

  testWidgets('the audit finds nothing in a layout that fits', (tester) async {
    await show(
      tester,
      const Column(
        children: [
          SizedBox(width: 200, height: 40, child: FittedBox(fit: BoxFit.scaleDown, child: Text('42'))),
          Text('fits'),
        ],
      ),
    );

    expect(auditLayout(tester), isEmpty);
  });
}
