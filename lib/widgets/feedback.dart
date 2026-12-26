import 'package:flutter/material.dart';

import '../theme/tokens.dart';
import '../theme/text_styles.dart';

void showWtToast(
  BuildContext context,
  String message, {
  IconData icon = Icons.check_circle_rounded,
  Color? color,
}) {
  final p = context.palette;
  final t = context.type;
  final overlay = Overlay.maybeOf(context, rootOverlay: true);
  if (overlay == null) return;
  final entry = OverlayEntry(
    builder: (context) => Positioned(
      bottom:
          MediaQuery.viewInsetsOf(context).bottom +
          MediaQuery.paddingOf(context).bottom +
          24,
      left: 16,
      right: 16,
      child: Center(
        child: TweenAnimationBuilder<double>(
          tween: Tween(begin: 0, end: 1),
          duration: context.motion(),
          curve: WtMotion.emphasized,
          builder: (context, v, child) => Opacity(
            opacity: v,
            child: Transform.translate(
              offset: Offset(0, 12 * (1 - v)),
              child: child,
            ),
          ),
          child: IgnorePointer(
            child: Semantics(
              liveRegion: true,
              child: Material(
                color: Colors.transparent,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: Spacing.s5,
                    vertical: Spacing.s3,
                  ),
                  decoration: BoxDecoration(
                    color: p.bgOverlay,
                    borderRadius: BorderRadius.circular(Radii.pill),
                    border: Border.all(color: p.borderHairline),
                    boxShadow: WtElevation.e3(p.isDark),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(icon, size: 18, color: color ?? p.signalSync),
                      const SizedBox(width: Spacing.s3),
                      Flexible(
                        child: Text(
                          message,
                          style: t.label.copyWith(color: p.textPrimary),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  overlay.insert(entry);
  Future<void>.delayed(
    const Duration(milliseconds: 2400),
    () => entry.remove(),
  );
}
