import 'package:aux_player/main.dart';
import 'package:aux_player/ui/login_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:scale/scale.dart';
import 'package:scale/testing.dart';

void main() {
  testWidgets('no screen overflows, upright or sideways, from 320 points to desktop, at 100 percent and at the largest interface size', (tester) async {
    final findings = await sweepForOverflow(
      tester,
      cases: [
        for (final percent in [UiScale.standard.defaultPercent, UiScale.standard.choices.last])
          SweepCase('login at $percent%', (tester) async {
            await tester.pumpWidget(
              MaterialApp(
                theme: auxTheme(),
                builder: (context, child) => UiScaleCanvas(percent: percent, child: child!),
                home: const LoginScreen(),
              ),
            );
            await tester.pumpAndSettle();
          }),
      ],
    );

    expect(findings, isEmpty, reason: findings.join('\n'));
  });
}
