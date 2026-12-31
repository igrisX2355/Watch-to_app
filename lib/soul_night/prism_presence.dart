import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../models/models.dart';
import '../state/app_state.dart';
import 'appearance.dart';
import 'living_stage.dart';
import 'prism_widgets.dart';
import 'v2_tokens.dart';

bool livingSpeaker(Room room, Participant person) =>
    room.allowVoice &&
    person.online &&
    !person.blocked &&
    person.voiceState == VoiceState.live &&
    person.speaking;

class VoiceMeterRegion extends StatelessWidget {
  const VoiceMeterRegion({
    super.key,
    required this.builder,
    this.enabled = true,
  });
  final WidgetBuilder builder;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    if (!enabled ||
        !TickerMode.valuesOf(context).enabled ||
        ModalRoute.isCurrentOf(context) == false)
      return builder(context);
    return ListenableBuilder(
      listenable: AppScope.of(context).voiceMeters,
      builder: (context, _) => builder(context),
    );
  }
}

class PrismPresence extends StatelessWidget {
  const PrismPresence({
    super.key,
    required this.name,
    required this.seed,
    required this.status,
    required this.speaking,
    this.level = 0,
    this.size = 44,
  });
  final String name, seed, status;
  final bool speaking;
  final double size, level;

  @override
  Widget build(BuildContext context) => Semantics(
    label: '$name, $status',
    child: LivingVoiceSignal(
      speaking: speaking,
      level: level,
      child: AnimatedContainer(
        duration: PrismEffects.of(context).duration,
        padding: const EdgeInsets.all(3),
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: speaking
              ? Theme.of(context).colorScheme.primary.withValues(alpha: .22)
              : Colors.transparent,
          border: Border.all(
            width: 2,
            color: speaking
                ? Theme.of(context).colorScheme.primary
                : Theme.of(context).colorScheme.onSurface.withValues(alpha: .2),
          ),
        ),
        child: ExcludeSemantics(
          child: AnimatedScale(
            duration:
                LivingStage.of(context)?.running == true &&
                    TickerMode.valuesOf(context).enabled
                ? const Duration(milliseconds: 125)
                : Duration.zero,
            curve: Curves.easeOutCubic,
            scale:
                speaking &&
                    level.isFinite &&
                    LivingStage.of(context)?.running == true &&
                    !PrismEffects.of(context).solid
                ? 1 + .08 * math.sqrt(level.clamp(0, 1))
                : 1,
            child: PrismAvatar(
              name: name,
              seed: seed,
              status: status,
              speaking: speaking,
              level: speaking ? level : 0,
              size: size,
            ),
          ),
        ),
      ),
    ),
  );
}

class LivingVoiceSignal extends StatelessWidget {
  const LivingVoiceSignal({
    super.key,
    required this.speaking,
    required this.level,
    required this.child,
    this.wave = false,
  });
  final bool speaking, wave;
  final double level;
  final Widget child;

  static Widget equalizer(
    BuildContext context,
    Participant? speaker, {
    double size = 28,
  }) {
    final moving =
        speaker != null &&
        LivingStage.of(context)?.running == true &&
        TickerMode.valuesOf(context).enabled &&
        !PrismEffects.of(context).solid;
    return VoiceMeterRegion(
      enabled: moving,
      builder: (context) => LivingVoiceSignal(
        speaking: speaker != null,
        level: speaker?.level ?? 0,
        wave: true,
        child: SizedBox.square(
          dimension: size,
          child: moving
              ? Semantics(label: 'Speaking')
              : Icon(
                  Icons.graphic_eq_rounded,
                  size: math.min(size, 24),
                  semanticLabel: speaker == null ? null : 'Speaking',
                ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final night = context.nightscape;
    final scheme = Theme.of(context).colorScheme;
    final enabled = speaking && !PrismEffects.of(context).solid;
    return LivingPaint(
      foreground: true,
      painter: (clock) => _VoicePainter(
        enabled ? clock : null,
        level.isFinite ? level.clamp(0, 1) : 0,
        scheme.primary,
        night,
        wave,
      ),
      child: RepaintBoundary(child: child),
    );
  }
}

class _VoicePainter extends CustomPainter {
  _VoicePainter(this.clock, this.level, this.color, this.night, this.wave)
    : super(repaint: clock);
  final LivingClock? clock;
  final Color color;
  final double level;
  final bool night, wave;
  final _brush = Paint()..strokeCap = StrokeCap.round;

  @override
  void paint(Canvas canvas, Size size) {
    final stage = clock;
    if (stage == null || size.isEmpty) return;
    final time = stage.seconds;
    final center = size.center(Offset.zero);
    final energy = math.sqrt(level);
    final detail = stage.tier.index;
    final tint = night
        ? const Color(0xff80f7ff)
        : Color.lerp(color, const Color(0xff786ce9), .46)!;
    if (wave) {
      final spacing = size.width / 7;
      _brush
        ..color = tint
        ..strokeWidth = spacing * .55;
      for (var index = -3; index <= 3; index++) {
        final beat = .5 + .5 * math.sin(time * 11 + index * 1.4);
        final height = (1 + (2 + energy * 6) * beat) * (1 - index.abs() * .12);
        final point = center + Offset(index * spacing, 0);
        canvas.drawLine(
          point - Offset(0, height),
          point + Offset(0, height),
          _brush,
        );
      }
      return;
    }
    final radius = size.shortestSide / 2;
    final pulse = .5 + .5 * math.sin(time * 7);
    _brush.style = PaintingStyle.stroke;
    for (var band = 0; band < detail; band++) {
      final phase = (time * .84 + band / detail) % 1;
      _brush
        ..color = tint.withValues(alpha: .44 * (1 - phase))
        ..strokeWidth = (night ? 2.4 : 1.4) + energy;
      canvas.drawCircle(center, radius + phase * (3 + 5 * energy), _brush);
    }
    final orbit = radius + 1 + pulse * (1 + energy * 2);
    _brush
      ..color = tint
      ..strokeWidth = 1.7;
    for (var arm = 0; arm < 2; arm++) {
      final angle = time * 2.5 + arm * math.pi;
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: orbit),
        angle,
        .68 + energy,
        false,
        _brush,
      );
      if (night) {
        canvas.drawCircle(
          center + Offset.fromDirection(angle, orbit),
          1.2,
          _brush,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_VoicePainter old) =>
      old.clock != clock ||
      old.level != level ||
      old.night != night ||
      old.color != color ||
      old.wave != wave;
}
