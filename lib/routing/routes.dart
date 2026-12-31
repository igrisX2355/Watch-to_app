import 'package:flutter/material.dart';
import '../theme/tokens.dart';
import '../soul_night/appearance.dart';

Route<T> fadeRoute<T>(Widget page, {
  bool fullscreenDialog = false,
  bool stationaryPlayer = false,
}) {
  return PageRouteBuilder<T>(
    transitionDuration: WtMotion.gentle,
    reverseTransitionDuration: WtMotion.fast,
    fullscreenDialog: fullscreenDialog,
    pageBuilder: (context, animation, secondary) => page,
    transitionsBuilder: (context, animation, secondary, child) {
      if (context.reduceMotion ||
          (stationaryPlayer && context.appearance?.living == true)) {
        return child;
      }
      final curve = CurvedAnimation(parent: animation, curve: WtMotion.emphasized);
      return FadeTransition(
        opacity: curve,
        child: ScaleTransition(
          scale: Tween<double>(begin: 0.985, end: 1).animate(curve),
          child: child,
        ),
      );
    },
  );
}

class Routes {
  static const welcome = '/';
  static const auth = '/auth';
}
