import 'package:flutter/material.dart';

import '../theme/tokens.dart';
import 'misc.dart' show posterPalette;

class MeshGlow extends StatelessWidget {
  const MeshGlow({
    super.key,
    required this.seed,
    this.intensity = 1,
    this.child,
  });
  final String seed;
  final double intensity;
  final Widget? child;
  @override
  Widget build(BuildContext context) {
    final colors = posterPalette(seed);
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: RadialGradient(
          radius: .8,
          colors: [
            colors[1].withValues(
              alpha: intensity * (context.palette.isDark ? .65 : .25),
            ),
            Colors.transparent,
          ],
        ),
      ),
      child: child,
    );
  }
}
