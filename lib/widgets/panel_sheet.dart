import 'package:flutter/material.dart';

import '../theme/text_styles.dart';
import '../theme/tokens.dart';
import 'buttons.dart';
import '../soul_night/appearance.dart';
import '../soul_night/prism_social_activity.dart';

class PanelSheet extends StatelessWidget {
  const PanelSheet({
    super.key,
    required this.icon,
    required this.title,
    this.subtitle,
    required this.child,
  });
  final IconData icon;
  final String title;
  final String? subtitle;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    if (context.appearance?.living == true) {
      return PrismRoomSheet(
        title: title,
        child: Padding(
          padding: const EdgeInsets.only(top: 12, bottom: 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (subtitle != null) ...[
                Text(subtitle!),
                const SizedBox(height: 18),
              ],
              child,
            ],
          ),
        ),
      );
    }
    return SafeArea(
      top: false,
      child: Container(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * .91,
          maxWidth: WtSize.sheet,
        ),
        decoration: BoxDecoration(
          gradient: palette.panel,
          borderRadius: const BorderRadius.vertical(
            top: Radius.circular(Radii.xl),
          ),
          border: palette.reflection,
          boxShadow: WtElevation.e3(palette.isDark),
        ),
        padding: const EdgeInsets.fromLTRB(20, 10, 20, 0),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              height: 4,
              width: 38,
              decoration: BoxDecoration(
                color: palette.borderStrong,
                borderRadius: BorderRadius.circular(4),
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Icon(icon, color: palette.accentStrong),
                const SizedBox(width: 10),
                Expanded(
                  child: Semantics(
                    header: true,
                    child: Text(title, style: context.type.h3),
                  ),
                ),
                WtIconButton(
                  icon: Icons.close_rounded,
                  tooltip: 'Close',
                  size: WtSize.target,
                  filled: false,
                  onPressed: () => Navigator.pop(context),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.only(bottom: 22),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (subtitle != null) ...[
                      Text(subtitle!, style: context.type.caption),
                      const SizedBox(height: 18),
                    ],
                    child,
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
