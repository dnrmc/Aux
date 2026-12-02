import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:scale/scale.dart';

class _Counter extends StatefulWidget {
  const _Counter();

  @override
  State<_Counter> createState() => _CounterState();
}

class _CounterState extends State<_Counter> {
  int taps = 0;

  @override
  Widget build(BuildContext context) => TextButton(
        key: const ValueKey('counter'),
        onPressed: () => setState(() => taps++),
        child: Text('$taps'),
      );
}

void main() {
  Future<void> pumpAt(WidgetTester tester, Size logical, int percent, Widget child, {double ratio = 2.0}) async {
    tester.view.devicePixelRatio = ratio;
    tester.view.physicalSize = logical * ratio;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(builder: (context, app) => UiScaleCanvas(percent: percent, child: app!), home: child));
  }

  Widget probe(void Function(MediaQueryData media, Size laidOut) onBuild) => LayoutBuilder(
        builder: (context, constraints) {
          onBuild(MediaQuery.of(context), constraints.biggest);
          return const SizedBox.expand();
        },
      );

  testWidgets('100 percent leaves the app exactly as the screen gives it', (tester) async {
    late MediaQueryData seen;
    late Size laidOut;
    await pumpAt(tester, const Size(390, 844), 100, probe((media, size) {
      seen = media;
      laidOut = size;
    }));

    expect(seen.size, const Size(390, 844));
    expect(seen.devicePixelRatio, 2.0);
    expect(laidOut, const Size(390, 844));
  });

  testWidgets('110 percent lays the app out in a smaller area that is drawn larger, at the true pixel density', (tester) async {
    late MediaQueryData seen;
    late Size laidOut;
    await pumpAt(tester, const Size(1000, 800), 110, probe((media, size) {
      seen = media;
      laidOut = size;
    }));

    expect(seen.size.width, closeTo(1000 / 1.1, 1e-6));
    expect(seen.size.height, closeTo(800 / 1.1, 1e-6));
    expect(laidOut.width, closeTo(1000 / 1.1, 1e-6));
    expect(seen.devicePixelRatio, closeTo(2.2, 1e-9));
  });

  testWidgets('80 percent gives the app more room', (tester) async {
    late MediaQueryData seen;
    await pumpAt(tester, const Size(1000, 800), 80, probe((media, size) => seen = media));

    expect(seen.size, const Size(1250, 1000));
  });

  testWidgets('a small phone is never laid out narrower than 320 points, whatever the choice', (tester) async {
    for (final (screen, expected) in [
      (const Size(320, 568), const Size(320, 568)),
      (const Size(568, 320), const Size(568, 320)),
    ]) {
      late MediaQueryData seen;
      await pumpAt(tester, screen, 200, probe((media, size) => seen = media));
      expect(seen.size, expected, reason: '$screen');
    }

    late MediaQueryData phone;
    await pumpAt(tester, const Size(360, 800), 200, probe((media, size) => phone = media));
    expect(phone.size.width, closeTo(320, 1e-6));
    expect(phone.size.height, closeTo(800 / 1.125, 1e-6));
  });

  testWidgets('a policy of its own sets its own floor', (tester) async {
    late MediaQueryData seen;
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(720, 1280);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, app) => UiScaleCanvas(
          percent: 200,
          policy: const UiScale(minLayoutShortSide: 480, minLayoutLongSide: 800),
          child: app!,
        ),
        home: probe((media, size) => seen = media),
      ),
    );

    expect(seen.size.width, closeTo(480, 1e-6));
    expect(seen.size.height, closeTo(1280 / 1.5, 1e-6));
  });

  testWidgets('insets shrink with the canvas so a keyboard or a notch still covers the same part of the screen', (tester) async {
    late MediaQueryData seen;
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(1000, 800);
    tester.view.padding = const FakeViewPadding(top: 50);
    tester.view.viewInsets = const FakeViewPadding(bottom: 200);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, app) => UiScaleCanvas(percent: 125, child: app!),
        home: probe((media, size) => seen = media),
      ),
    );

    expect(seen.padding.top, closeTo(40, 1e-9));
    expect(seen.viewInsets.bottom, closeTo(160, 1e-9));
  });

  testWidgets('taps land on what is drawn under them after scaling', (tester) async {
    var tapped = false;
    await pumpAt(
      tester,
      const Size(1000, 800),
      150,
      Scaffold(
        body: Align(
          alignment: Alignment.bottomRight,
          child: TextButton(key: const ValueKey('corner'), onPressed: () => tapped = true, child: const Text('Corner')),
        ),
      ),
    );

    await tester.tap(find.byKey(const ValueKey('corner')));

    expect(tapped, isTrue);
  });

  testWidgets('a native view such as a WebView is laid out at the real screen size and drawn at the size it would have anyway', (tester) async {
    for (final percent in [80, 100, 125, 200]) {
      await pumpAt(
        tester,
        const Size(1000, 800),
        percent,
        const NativeScale(child: SizedBox.expand(key: ValueKey('native'))),
      );

      expect(tester.getSize(find.byKey(const ValueKey('native'))), const Size(1000, 800), reason: '$percent percent');
      expect(tester.getBottomRight(find.byKey(const ValueKey('native'))), const Offset(1000, 800), reason: '$percent percent');
    }
  });

  testWidgets('changing the choice keeps every screen and what is typed or counted in it', (tester) async {
    await pumpAt(tester, const Size(1000, 800), 100, const _Counter());
    await tester.tap(find.byKey(const ValueKey('counter')));
    await tester.tap(find.byKey(const ValueKey('counter')));
    await tester.pump();
    expect(find.text('2'), findsOneWidget);

    for (final percent in [125, 80, 100, 200]) {
      await tester.pumpWidget(
        MaterialApp(builder: (context, app) => UiScaleCanvas(percent: percent, child: app!), home: const _Counter()),
      );
      expect(find.text('2'), findsOneWidget, reason: 'after $percent percent');
    }
  });
}
