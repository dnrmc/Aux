import 'dart:ui';

import 'package:flutter/widgets.dart';

import 'ui_scale.dart';

class ScaledCanvas extends StatelessWidget {
  final double scale;
  final Widget child;

  const ScaledCanvas({super.key, required this.scale, required this.child});

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);

    return LayoutBuilder(
      builder: (context, constraints) {
        final area = constraints.biggest.isFinite ? constraints.biggest : media.size;

        return FittedBox(
          alignment: Alignment.topLeft,
          child: SizedBox.fromSize(
            size: area / scale,
            child: MediaQuery(
              data: media.copyWith(
                size: media.size / scale,
                devicePixelRatio: media.devicePixelRatio * scale,
                padding: media.padding / scale,
                viewPadding: media.viewPadding / scale,
                viewInsets: media.viewInsets / scale,
                systemGestureInsets: media.systemGestureInsets / scale,
                displayFeatures: [
                  for (final feature in media.displayFeatures)
                    DisplayFeature(
                      bounds: Rect.fromLTRB(
                        feature.bounds.left / scale,
                        feature.bounds.top / scale,
                        feature.bounds.right / scale,
                        feature.bounds.bottom / scale,
                      ),
                      type: feature.type,
                      state: feature.state,
                    ),
                ],
              ),
              child: child,
            ),
          ),
        );
      },
    );
  }
}

double canvasScaleOf(BuildContext context) => MediaQuery.devicePixelRatioOf(context) / View.of(context).devicePixelRatio;

class NativeScale extends StatelessWidget {
  final Widget child;

  const NativeScale({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    final scale = canvasScaleOf(context);

    return LayoutBuilder(
      builder: (context, constraints) {
        if (!constraints.hasBoundedWidth || !constraints.hasBoundedHeight) return child;

        return FittedBox(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: constraints.maxWidth * scale,
            height: constraints.maxHeight * scale,
            child: child,
          ),
        );
      },
    );
  }
}

class UiScaleCanvas extends StatelessWidget {
  final int percent;
  final UiScale policy;
  final Widget child;

  const UiScaleCanvas({super.key, required this.percent, this.policy = UiScale.standard, required this.child});

  @override
  Widget build(BuildContext context) => ScaledCanvas(
        scale: policy.effective(percent: percent, screen: MediaQuery.sizeOf(context)),
        child: child,
      );
}
