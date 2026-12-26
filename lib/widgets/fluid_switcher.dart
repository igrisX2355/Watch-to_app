import 'package:flutter/material.dart';
import '../theme/tokens.dart';

/// A motion-safe crossfade + subtle rise used when swapping prominent content
/// (video artwork, tab panels, grids). Falls back to a hard swap when the OS
/// asks for reduced motion.
class FluidSwitcher extends StatelessWidget {
  const FluidSwitcher({
    super.key,
    required this.child,
    this.duration = WtMotion.gentle,
    this.offset = const Offset(0, 0.03),
    this.fill = true,
  });

  final Widget child;
  final Duration duration;
  final Offset offset;

  /// When true (default) the switcher expands to fill bounded parents such as
  /// an `AspectRatio` or `Expanded`. Set false for intrinsic-height content.
  final bool fill;

  @override
  Widget build(BuildContext context) {
    if (context.reduceMotion) return child;
    return AnimatedSwitcher(
      duration: duration,
      reverseDuration: WtMotion.fast,
      switchInCurve: WtMotion.emphasized,
      switchOutCurve: WtMotion.standard,
      layoutBuilder: (current, previous) {
        final children = <Widget>[...previous, if (current != null) current];
        return fill
            ? Stack(fit: StackFit.expand, children: children)
            : Stack(alignment: Alignment.center, children: children);
      },
      transitionBuilder: (child, animation) {
        final curved = CurvedAnimation(parent: animation, curve: WtMotion.emphasized, reverseCurve: WtMotion.standard);
        return FadeTransition(
          opacity: curved,
          child: SlideTransition(
            position: Tween<Offset>(begin: offset, end: Offset.zero).animate(curved),
            child: ScaleTransition(
              scale: Tween<double>(begin: 0.985, end: 1.0).animate(curved),
              child: child,
            ),
          ),
        );
      },
      child: child,
    );
  }
}
