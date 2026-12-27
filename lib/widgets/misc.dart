import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/tokens.dart';
import '../theme/text_styles.dart';
import 'buttons.dart';
import '../soul_night/appearance.dart';
import '../soul_night/souls.dart';

List<Color> posterPalette(String seed) {
  const sets = [
    [Color(0xff19143c), Color(0xff973963), Color(0xffff9d63)],
    [Color(0xff090b32), Color(0xff3032aa), Color(0xff68dfff)],
    [Color(0xff190c29), Color(0xff8d1a46), Color(0xffff6a69)],
    [Color(0xff071b34), Color(0xff196387), Color(0xff66ffcf)],
    [Color(0xff180f44), Color(0xff7132b6), Color(0xfffe88cf)],
    [Color(0xff111035), Color(0xff404bb6), Color(0xffffb694)],
  ];
  return sets[seed.hashCode % sets.length];
}

class _Horizon extends CustomPainter {
  const _Horizon(this.seed);
  final String seed;
  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final random = math.Random(seed.hashCode);
    final colors = posterPalette(seed);
    final bounds = Offset.zero & size;
    final width = size.width;
    final height = size.height;
    final sun = Offset(
      width * (.54 + random.nextDouble() * .27),
      height * (.32 + random.nextDouble() * .22),
    );
    final radius = height * (.12 + random.nextDouble() * .14);
    final scene = (seed.hashCode ~/ 8) % 4;
    final paint = Paint();
    canvas.drawRect(
      bounds,
      paint
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [colors.first, colors[1], colors.last, colors.first],
          stops: const [0, .4, .67, 1],
        ).createShader(bounds),
    );
    canvas.drawCircle(
      sun,
      radius * 3,
      paint
        ..shader = RadialGradient(
          colors: [colors.last, colors.last.withValues(alpha: 0)],
        ).createShader(Rect.fromCircle(center: sun, radius: radius * 3)),
    );
    paint.shader = null;
    for (int star = 0; star < 74; star++) {
      canvas.drawCircle(
        Offset(random.nextDouble() * width, random.nextDouble() * height * .56),
        .3 + random.nextDouble() * .65,
        paint
          ..color = Colors.white.withValues(alpha: random.nextDouble() * .75),
      );
    }
    if (scene == 1) {
      canvas.save();
      canvas.translate(sun.dx, sun.dy);
      canvas.rotate(-.31);
      for (int ring = 0; ring < 4; ring++) {
        canvas.drawOval(
          Rect.fromCenter(
            center: Offset.zero,
            width: radius * (4.1 + ring * .16),
            height: radius * (.9 + ring * .05),
          ),
          paint
            ..style = PaintingStyle.stroke
            ..strokeWidth = height * .006
            ..color = colors.last.withValues(alpha: .55 - ring * .1),
        );
      }
      canvas.restore();
      paint.style = PaintingStyle.fill;
    }
    if (scene == 2 || scene == 3) {
      final streak = Offset(width * .36, height * .22);
      final tail = streak + Offset(height * .5, -height * .21);
      canvas.drawLine(
        streak,
        tail,
        paint
          ..strokeWidth = height * .007
          ..shader = const LinearGradient(
            colors: [Colors.white, Colors.transparent],
          ).createShader(Rect.fromPoints(streak, tail)),
      );
    }
    canvas.drawCircle(
      sun,
      radius,
      paint
        ..color = Colors.white
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [const Color(0xfffff1de), colors.last],
        ).createShader(Rect.fromCircle(center: sun, radius: radius)),
    );
    paint.shader = null;
    if (scene == 3) {
      canvas.drawCircle(sun, radius * .93, paint..color = colors.first);
    }
    for (int layer = 0; layer < 5; layer++) {
      if (layer >= 2 && scene == 2) {
        final block = height * .058;
        for (double left = 0; left < width; left += block) {
          final top = height * (.34 + .14 * layer - random.nextDouble() * .22);
          canvas.drawRect(
            Rect.fromLTRB(left, top, left + block + 1, height),
            paint
              ..color = Color.lerp(
                colors[1],
                const Color(0xff09081a),
                .22 * layer,
              )!,
          );
          for (double floor = top + 6; floor < height; floor += height * .034) {
            if (random.nextDouble() < .35) {
              canvas.drawRect(
                Rect.fromLTWH(
                  left + block * .23,
                  floor,
                  block * .26,
                  height * .01,
                ),
                paint..color = colors.last.withValues(alpha: .63),
              );
            }
          }
        }
        continue;
      }
      final ridge = Path()..moveTo(0, height);
      final phase = random.nextDouble() * 6;
      for (int step = 0; step <= 64; step++) {
        final fraction = step / 64;
        final altitude =
            .58 +
            .093 * layer -
            .26 * (fraction - .58).abs() +
            math.sin(fraction * 8 + phase) * .078 +
            math.cos(fraction * 18 + phase) * .034 +
            random.nextDouble() * .034;
        ridge.lineTo(fraction * width, height * altitude);
      }
      ridge.lineTo(width, height);
      canvas.drawPath(
        ridge,
        paint
          ..color = Color.lerp(
            colors[1],
            const Color(0xff09081a),
            .17 + .2 * layer,
          )!.withValues(alpha: .65 + .08 * layer),
      );
    }
  }

  @override
  bool shouldRepaint(_Horizon old) => seed != old.seed;
}

class PosterArt extends StatelessWidget {
  const PosterArt({
    super.key,
    required this.seed,
    this.radius = Radii.md,
    this.showPlay = false,
    this.playSize,
    this.child,
    this.thumbnail = '',
  });
  final String seed;
  final String thumbnail;
  final double radius;
  final bool showPlay;
  final double? playSize;
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    final fallback = RepaintBoundary(
      child: CustomPaint(painter: _Horizon(seed)),
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (thumbnail.isEmpty)
            fallback
          else
            LayoutBuilder(
              builder: (context, bounds) => Image.network(
                thumbnail,
                fit: BoxFit.cover,
                cacheWidth:
                    (bounds.maxWidth * MediaQuery.devicePixelRatioOf(context))
                        .ceil()
                        .clamp(128, 1920),
                frameBuilder: (_, image, frame, synchronous) =>
                    frame == null ? fallback : image,
                errorBuilder: (_, error, stack) => fallback,
              ),
            ),
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Colors.transparent, Colors.black26],
              ),
            ),
          ),
          if (showPlay)
            Center(
              child: Container(
                width: playSize ?? 56,
                height: playSize ?? 56,
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.35),
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.4),
                  ),
                ),
                child: Icon(
                  Icons.play_arrow_rounded,
                  color: Colors.white,
                  size: (playSize ?? 56) * .6,
                ),
              ),
            ),
          ?child,
        ],
      ),
    );
  }
}

class WtChip extends StatelessWidget {
  const WtChip({
    super.key,
    required this.label,
    this.selected = false,
    this.icon,
    this.onTap,
    this.tone,
  });
  final String label;
  final bool selected;
  final IconData? icon;
  final VoidCallback? onTap;
  final Color? tone;
  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final t = context.type;
    final color = tone ?? p.accentStrong;
    return Semantics(
      selected: selected,
      child: TextButton.icon(
        onPressed: onTap,
        icon: icon == null ? null : Icon(icon, size: 16),
        label: Text(label),
        style: TextButton.styleFrom(
          minimumSize: const Size(64, 42),
          textStyle: t.label,
          foregroundColor: selected ? color : p.textSecondary,
          backgroundColor: selected ? p.accentSoft : p.glassRegular,
          side: BorderSide(
            color: selected ? color.withValues(alpha: .45) : p.borderHairline,
          ),
          animationDuration: context.motion(WtMotion.fast),
        ),
      ),
    );
  }
}

class LiveBadge extends StatelessWidget {
  const LiveBadge({super.key, this.label = 'LIVE'});
  final String label;
  @override
  Widget build(BuildContext context) {
    final t = context.type;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: const Color(0xde0b0b17),
        borderRadius: BorderRadius.circular(Radii.sm),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(
              color: label == 'LIVE'
                  ? WatchtoPalette.dark.signalDanger
                  : WatchtoPalette.dark.signalWarning,
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 5),
          Text(
            label,
            style: t.overline.copyWith(color: Colors.white, fontSize: 11),
          ),
        ],
      ),
    );
  }
}

class SectionHeader extends StatelessWidget {
  const SectionHeader({
    super.key,
    required this.title,
    this.actionLabel,
    this.onAction,
  });
  final String title;
  final String? actionLabel;
  final VoidCallback? onAction;
  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final t = context.type;
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Expanded(
          child: Semantics(header: true, child: Text(title, style: t.h3)),
        ),
        if (actionLabel != null)
          InkWell(
            onTap: onAction,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  actionLabel!,
                  style: t.label.copyWith(color: p.accentStrong),
                ),
                const SizedBox(width: 2),
                Icon(
                  Icons.chevron_right_rounded,
                  size: 18,
                  color: p.accentStrong,
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    required this.icon,
    required this.title,
    required this.message,
    this.actionLabel,
    this.onAction,
    this.compact = false,
  });
  final IconData icon;
  final String title;
  final String message;
  final String? actionLabel;
  final VoidCallback? onAction;
  final bool compact;
  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final t = context.type;
    return Center(
      child: Padding(
        padding: EdgeInsets.symmetric(
          vertical: compact ? Spacing.s5 : Spacing.s8,
          horizontal: Spacing.s4,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (context.soulNight &&
                context.appearance!.enabled(SoulFeature.companion))
              const Momo(size: 64, mood: Mood.curious)
            else
              Container(
                width: 64,
                height: 64,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(Radii.desktopPanel),
                  gradient: p.sheen(p.accentSoft),
                  border: p.reflection,
                ),
                child: Icon(icon, size: 28, color: p.accentStrong),
              ),
            const SizedBox(height: Spacing.s5),
            Text(title, style: t.h3, textAlign: TextAlign.center),
            const SizedBox(height: Spacing.s2),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 320),
              child: Text(
                message,
                style: t.body.copyWith(color: p.textSecondary),
                textAlign: TextAlign.center,
              ),
            ),
            if (actionLabel != null) ...[
              const SizedBox(height: Spacing.s5),
              WtButton(label: actionLabel!, onPressed: onAction),
            ],
          ],
        ),
      ),
    );
  }
}

class Skeleton extends StatefulWidget {
  const Skeleton({
    super.key,
    this.width,
    this.height = 16,
    this.radius = Radii.sm,
  });
  final double? width;
  final double height;
  final double radius;
  @override
  State<Skeleton> createState() => _SkeletonState();
}

class _SkeletonState extends State<Skeleton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c;
  @override
  void initState() {
    super.initState();
    _c = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1200),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (context.reduceMotion) {
      _c.stop();
    } else if (!_c.isAnimating) {
      _c.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return AnimatedBuilder(
      animation: _c,
      builder: (context, _) {
        final o = context.reduceMotion ? 0.08 : (0.045 + 0.055 * _c.value);
        return Container(
          width: widget.width,
          height: widget.height,
          decoration: BoxDecoration(
            color: p.glassRegular.withValues(alpha: o),
            borderRadius: BorderRadius.circular(widget.radius),
          ),
        );
      },
    );
  }
}
