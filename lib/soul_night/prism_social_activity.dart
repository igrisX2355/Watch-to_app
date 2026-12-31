import 'package:flutter/material.dart';

import 'appearance.dart';
import 'living_motion.dart';
import 'living_stage.dart';
import 'prism_widgets.dart';

class PrismSocialActivity extends StatefulWidget {
  const PrismSocialActivity({super.key, required this.child});
  final Widget child;

  @override
  State<PrismSocialActivity> createState() => _PrismSocialActivityState();
}

class _PrismSocialActivityState extends State<PrismSocialActivity>
    with WidgetsBindingObserver {
  bool _resumed = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _resumed =
        WidgetsBinding.instance.lifecycleState == null ||
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final resumed = state == AppLifecycleState.resumed;
    if (mounted && resumed != _resumed) setState(() => _resumed = resumed);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => TickerMode(
    enabled: _resumed && (ModalRoute.isCurrentOf(context) ?? true),
    child: LivingOverlay(child: widget.child),
  );
}

PopupMenuItem<String> livingRoomMenuItem(
  BuildContext context, {
  required String value,
  required int index,
  required Widget child,
  double height = kMinInteractiveDimension,
}) {
  final prism = context.appearance?.living == true;
  return PopupMenuItem(
    value: value,
    height: height,
    padding: prism ? EdgeInsets.zero : null,
    child: prism
        ? Builder(
            builder: (context) {
              final content = LivingMenuScope(
                requested: context.prismStill
                    ? LivingTier.reduced
                    : context.appearance?.livingTier,
                child: LivingControl(
                  card: true,
                  child: Container(
                    alignment: AlignmentDirectional.centerStart,
                    constraints: BoxConstraints(minHeight: height),
                    color: Colors.transparent,
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    child: child,
                  ),
                ),
              );
              return LivingRouteMotion(menuIndex: index, child: content);
            },
          )
        : child,
  );
}

class LivingChange extends StatelessWidget {
  const LivingChange({
    super.key,
    required this.value,
    required this.child,
    this.direction = 1,
  });
  final Object value;
  final Widget child;
  final double direction;

  @override
  Widget build(BuildContext context) {
    final stage = LivingStage.clockOf(context);
    if (stage == null) return child;
    final active =
        LivingStage.tierOf(context) != LivingTier.reduced &&
        stage.running &&
        TickerMode.getValuesNotifier(context).value.enabled;
    return TweenAnimationBuilder<double>(
      key: ValueKey(value),
      tween: Tween(begin: active ? 0 : 1, end: 1),
      duration: active ? const Duration(milliseconds: 335) : Duration.zero,
      curve: Curves.easeOutBack,
      child: RepaintBoundary(child: child),
      builder: (context, progress, body) {
        final phase = active ? 1 - progress : 0.0;
        return Transform(
          alignment: Alignment.center,
          transformHitTests: false,
          transform: phase == 0
              ? Matrix4.identity()
              : (Matrix4.identity()
                  ..setEntry(3, 2, -.001)
                  ..rotateY(direction * phase * .52)
                  ..rotateZ(direction * phase * .13)
                  ..scaleByDouble(1 - .24 * phase, 1 - .24 * phase, 1, 1)),
          child: body,
        );
      },
    );
  }
}

class PrismRoomSheet extends StatelessWidget {
  const PrismRoomSheet({
    super.key,
    required this.title,
    required this.child,
    this.scrollableChild = false,
  });
  final String title;
  final bool scrollableChild;
  final Widget child;

  @override
  Widget build(BuildContext context) => PrismSocialActivity(
    child: PrismSheet(
      title: title,
      backed: true,
      scrollableChild: scrollableChild,
      child: child,
    ),
  );
}
