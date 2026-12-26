import 'package:flutter/material.dart';

import '../models/models.dart';
import '../theme/tokens.dart';
import '../theme/text_styles.dart';

class SyncBadge extends StatelessWidget {
  const SyncBadge({
    super.key,
    required this.state,
    this.bufferingPercent,
    this.onTap,
    this.dense = false,
  });
  final SyncState state;
  final double? bufferingPercent;
  final VoidCallback? onTap;
  final bool dense;

  @override
  Widget build(BuildContext context) {
    const p = WatchtoPalette.dark;
    final t = context.type;
    late Color color;
    late String label;
    late Widget leading;

    switch (state) {
      case SyncState.inSync:
        color = p.signalSync;
        label = 'In sync';
        leading = StatusDotProxy(color: color, glow: true);
        break;
      case SyncState.buffering:
        color = p.signalWarning;
        label =
            'Buffering${bufferingPercent != null ? ' ${(bufferingPercent! * 100).round()}%' : '…'}';
        leading = SizedBox(
          width: 12,
          height: 12,
          child: CircularProgressIndicator(
            strokeWidth: 2,
            valueColor: AlwaysStoppedAnimation(color),
          ),
        );
        break;
      case SyncState.drift:
        color = p.signalWarning;
        label = 'Syncing…';
        leading = SizedBox(
          width: 12,
          height: 12,
          child: CircularProgressIndicator(
            strokeWidth: 2,
            valueColor: AlwaysStoppedAnimation(color),
          ),
        );
        break;
    }

    final content = Container(
      padding: EdgeInsets.symmetric(
        horizontal: dense ? 8 : 10,
        vertical: dense ? 4 : 6,
      ),
      decoration: BoxDecoration(
        color: p.bgCanvas.withValues(alpha: .82),
        borderRadius: BorderRadius.circular(Radii.pill),
        border: Border.all(color: color.withValues(alpha: 0.4)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          leading,
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: t.caption.copyWith(
                color: color,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );

    return Semantics(
      label: 'Playback status: $label',
      button: onTap != null,
      child: onTap == null
          ? content
          : GestureDetector(onTap: onTap, child: content),
    );
  }
}

class StatusDotProxy extends StatelessWidget {
  const StatusDotProxy({super.key, required this.color, this.glow = false});
  final Color color;
  final bool glow;
  @override
  Widget build(BuildContext context) {
    return Container(
      width: 8,
      height: 8,
      decoration: BoxDecoration(
        color: color,
        shape: BoxShape.circle,
        boxShadow: glow
            ? [BoxShadow(color: color.withValues(alpha: 0.6), blurRadius: 6)]
            : null,
      ),
    );
  }
}
