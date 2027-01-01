import 'package:flutter/material.dart';

import 'appearance.dart';
import 'living_motion.dart';
import 'living_stage.dart';
import 'v2_tokens.dart';

class LivingChoice extends StatefulWidget {
  const LivingChoice({
    super.key,
    required this.label,
    required this.selected,
    required this.onPressed,
  });

  final String label;
  final bool selected;
  final VoidCallback? onPressed;

  @override
  State<LivingChoice> createState() => _LivingChoiceState();
}

class _LivingChoiceState extends State<LivingChoice>
    with SingleTickerProviderStateMixin {
  AnimationController? _indicator;
  bool _active = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _active =
        LivingStage.of(context)?.running == true &&
        TickerMode.valuesOf(context).enabled;
    if (!_active) _indicator?.value = widget.selected ? 1 : 0;
  }

  @override
  void didUpdateWidget(LivingChoice oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.selected == oldWidget.selected) return;
    final target = widget.selected ? 1.0 : 0.0;
    if (!_active) {
      _indicator?.value = target;
      return;
    }
    final indicator = _indicator ??= AnimationController(
      vsync: this,
      value: oldWidget.selected ? 1 : 0,
    );
    indicator.animateTo(
      target,
      curve: Curves.easeOutCubic,
      duration: PrismTokens.transition,
    );
  }

  @override
  void dispose() {
    _indicator?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onPressed != null;
    return LivingControl(
      enabled: enabled,
      selected: widget.selected,
      onActivate: widget.onPressed,
      child: Semantics(
        button: true,
        enabled: enabled,
        selected: widget.selected,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onPressed,
          child: CustomPaint(
            painter: _ChoiceSurface(
              _active ? _indicator : null,
              widget.selected,
              context.nightscape,
            ),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 52, minWidth: 48),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 14,
                ),
                child: Center(
                  widthFactor: 1,
                  heightFactor: 1,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      widget.label,
                      style: Theme.of(context).textTheme.labelLarge?.copyWith(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: widget.selected
                            ? context.glassOnAccent
                            : context.glassInk,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ChoiceSurface extends CustomPainter {
  _ChoiceSurface(this.animation, this.selected, this.night)
    : super(repaint: animation);
  final Animation<double>? animation;
  final bool selected, night;
  late final _fill = Paint()
    ..color = selected
        ? (night ? Midnight.violet : PrismTokens.navy)
        : (night ? const Color(0xb91c1c30) : const Color(0x4dffffff));
  late final _rim = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = 1.5
    ..color = night ? Midnight.rim : Colors.white;
  late final _shine = Paint();
  static final _glint = const LinearGradient(
    colors: [
      Color(0x00ffffff),
      Color(0xbcafffff),
      Colors.white,
      Color(0xe5ffb5ec),
      Color(0x00ffffff),
    ],
  ).createShader(const Rect.fromLTRB(-1, 0, 1, 1));
  late final _edge = Paint()..shader = _glint;
  late final _ink = selected
      ? (night ? Midnight.black : PrismTokens.white)
      : (night ? Midnight.violet : PrismTokens.navy);

  @override
  void paint(Canvas canvas, Size size) {
    final capsule = RRect.fromRectAndRadius(
      Offset.zero & size,
      Radius.circular(size.height / 2),
    );
    canvas.drawRRect(capsule, _fill);
    if (!selected) canvas.drawRRect(capsule.deflate(.75), _rim);
    final progress = animation?.value ?? (selected ? 1.0 : 0.0);
    if (progress == 0) return;
    final flare = 4 * progress * (1 - progress);
    final bounds = Rect.fromCenter(
      center: Offset(size.width / 2, size.height - 4),
      width: 24 * progress + 9 * flare,
      height: 2,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(bounds, const Radius.circular(4)),
      _shine..color = _ink.withValues(alpha: progress),
    );
    if (flare > 0) {
      canvas.drawRRect(
        capsule.deflate(.75),
        _shine..color = Colors.white.withValues(alpha: .12 * flare),
      );
    }
    final span = size.width - size.height;
    if (span > 0) {
      canvas.save();
      canvas.translate(size.width / 2 + span * (progress - .5) * .62, 1);
      canvas.scale(span * .19, 1);
      canvas.drawRect(
        const Rect.fromLTRB(-1, 0, 1, 1.5),
        _edge
          ..color = Colors.white.withValues(
            alpha: .46 * progress + .54 * flare,
          ),
      );
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_ChoiceSurface old) =>
      old.animation != animation ||
      old.selected != selected ||
      old.night != night;
}
