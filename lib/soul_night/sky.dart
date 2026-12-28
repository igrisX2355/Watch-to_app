import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';

import '../models/models.dart';
import '../widgets/misc.dart';
import 'appearance.dart';

class SoulClock extends InheritedWidget {
  const SoulClock({super.key, required this.time, required super.child});
  final ValueListenable<double> time;
  static ValueListenable<double>? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<SoulClock>()?.time;
  @override
  bool updateShouldNotify(SoulClock oldWidget) => oldWidget.time != time;
}

class NightSky extends StatefulWidget {
  const NightSky({
    super.key,
    required this.child,
    this.festoon = false,
    this.conserveFrames = false,
  });
  final Widget child;
  final bool festoon;
  final bool conserveFrames;
  @override
  State<NightSky> createState() => _NightSkyState();
}

class _NightSkyState extends State<NightSky>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  final _time = ValueNotifier(0.0);
  late final Ticker _ticker = createTicker(_tick);
  int _last = 0, _slow = 0, _budget = 33333;
  bool _enabled = false, _throttled = false;
  bool _foreground = true;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    _sync();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _enabled = !context.soulStill && TickerMode.valuesOf(context).enabled;
    _budget = context.appearance?.motion == SoulMotion.full ? 16666 : 33333;
    _sync();
  }

  void _sync() {
    if (_enabled && _foreground) {
      if (!_ticker.isActive) _ticker.start();
    } else {
      _ticker.stop();
      _last = 0;
    }
  }

  void _tick(Duration elapsed) {
    final delta = elapsed.inMicroseconds - _last;
    final interval = _throttled || widget.conserveFrames ? 50000 : _budget;
    if (delta < interval - 500) return;
    _last = elapsed.inMicroseconds;
    if (!_throttled) {
      _slow = delta > 52000 ? _slow + 1 : math.max(0, _slow - 1);
      if (_slow >= 10) setState(() => _throttled = true);
    }
    _time.value += math.min(delta, 80000) / 1e6;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _ticker.dispose();
    _time.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final settings = context.appearance!;
    return SoulClock(
      time: _time,
      child: Stack(
        fit: StackFit.expand,
        children: [
          RepaintBoundary(
            child: CustomPaint(
              painter: _Galaxy(
                _time,
                settings.enabled(SoulFeature.stars),
                settings.enabled(SoulFeature.winter),
                widget.festoon,
                settings.intensity,
                _throttled || widget.conserveFrames
                    ? 0
                    : settings.motion == SoulMotion.full
                    ? 2
                    : 1,
              ),
            ),
          ),
          widget.child,
        ],
      ),
    );
  }
}

void glow(
  Canvas canvas,
  Offset center,
  double radius,
  Color color,
  double opacity,
) {
  if (radius <= 0) return;
  final bounds = Rect.fromCircle(center: center, radius: radius);
  canvas.drawRect(
    bounds,
    Paint()
      ..shader = RadialGradient(
        colors: [
          color.withValues(alpha: opacity),
          color.withValues(alpha: 0),
        ],
      ).createShader(bounds),
  );
}

class _Galaxy extends CustomPainter {
  _Galaxy(
    this.clock,
    this.stars,
    this.winter,
    this.festoon,
    this.intensity,
    this.quality,
  ) : super(repaint: stars || winter ? clock : null);
  final ValueListenable<double> clock;
  final bool stars, winter, festoon;
  final double intensity;
  final int quality;
  static final _random = math.Random(147);
  static final _points = List.generate(
    162,
    (_) => Offset(_random.nextDouble(), _random.nextDouble()),
  );
  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final width = size.width, height = size.height, time = clock.value;
    final bounds = Offset.zero & size;
    canvas.clipRect(bounds);
    canvas.drawColor(const Color(0xff070b19), BlendMode.srcOver);
    final drift = stars ? math.sin(time * .23) : 0.0;
    glow(
      canvas,
      Offset(width * (.16 + .09 * drift), height * .13),
      size.longestSide * .69,
      const Color(0xff5841ad),
      .18 + .22 * intensity,
    );
    glow(
      canvas,
      Offset(width * .96, height * (.8 + .1 * drift)),
      size.longestSide * .62,
      const Color(0xff2286aa),
      .1 + .17 * intensity,
    );
    final paint = Paint();
    final count = [32, 60, 110][quality];
    for (var index = 0; index < count; index++) {
      final point = _points[index];
      final center = Offset(width * point.dx, height * point.dy);
      final pulse = stars ? math.sin(index + time * (1 + point.dy)) : 0.0;
      paint.color = const Color(0xffdaeaff)
          .withValues(alpha: .24 + intensity * (.28 + pulse * .23));
      canvas.drawCircle(center, .45 + point.dy * .92, paint);
      if (index % 13 == 0) {
        canvas.drawOval(
          Rect.fromCenter(center: center, width: 1, height: 9),
          paint,
        );
        canvas.drawOval(
          Rect.fromCenter(center: center, width: 7, height: 1),
          paint,
        );
      }
    }
    final flight = time % 23 - 12;
    if (stars && flight >= 0 && flight < 1.2) {
      final head = Offset(
        width * (1.1 - flight),
        height * (.05 + flight * .28),
      );
      final tail = head + Offset(width * .17, -height * .0476);
      canvas.drawLine(
        tail,
        head,
        Paint()
          ..strokeWidth = 1.5
          ..shader = ui.Gradient.linear(tail, head, [
            Colors.transparent,
            Colors.white70,
          ]),
      );
    }
    if (!winter) return;
    for (var index = 0; index < [10, 24, 48][quality]; index++) {
      final point = _points[110 + index];
      final depth = .4 + point.dx;
      final center = Offset(
        point.dx * width + math.sin(time * .48 + index) * 14,
        (point.dy * height + time * 16 * depth) % height,
      );
      canvas.drawCircle(
        center,
        depth * 1.55,
        paint
          ..color = Colors.white.withValues(
            alpha: .12 + intensity * .27 * depth,
          ),
      );
    }
    if (!festoon) return;
    final wire = Path()..moveTo(0, 0);
    for (double left = 0; left < width + 24; left += 24) {
      final bulb = Offset(left, 7 + 11 * math.sin(left * math.pi / 192).abs());
      wire.lineTo(bulb.dx, bulb.dy);
      final color = (left ~/ 24).isEven
          ? const Color(0xffffd58a)
          : const Color(0xffbaf5ff);
      glow(canvas, bulb, 12, color, .31);
      canvas.drawCircle(bulb, 2.1, paint..color = color);
    }
    canvas.drawPath(
      wire,
      Paint()
        ..style = PaintingStyle.stroke
        ..color = Colors.white24,
    );
  }

  @override
  bool shouldRepaint(_Galaxy old) =>
      old.clock != clock ||
      old.stars != stars ||
      old.winter != winter ||
      old.festoon != festoon ||
      old.intensity != intensity ||
      old.quality != quality;
}

class AmbientPaletteController {
  static final _cache = <String, Future<Color?>>{};
  static Future<Color?> sample(String url) {
    if (_cache.length >= 24 && !_cache.containsKey(url))
      _cache.remove(_cache.keys.first);
    return _cache.putIfAbsent(url, () async {
      final stream = ResizeImage(
        NetworkImage(url),
        width: 20,
        height: 12,
      ).resolve(ImageConfiguration.empty);
      final result = Completer<ImageInfo?>();
      final listener = ImageStreamListener(
        (image, _) {
          if (result.isCompleted) {
            image.dispose();
          } else {
            result.complete(image);
          }
        },
        onError: (_, _) {
          if (!result.isCompleted) result.complete(null);
        },
      );
      stream.addListener(listener);
      ImageInfo? info;
      try {
        info = await result.future.timeout(const Duration(seconds: 6));
        final pixels = await info?.image.toByteData();
        if (pixels == null) return null;
        double red = 0, green = 0, blue = 0, weight = 0;
        for (var offset = 0; offset < pixels.lengthInBytes; offset += 4) {
          final pixel = HSLColor.fromColor(
            Color.fromARGB(
              255,
              pixels.getUint8(offset),
              pixels.getUint8(offset + 1),
              pixels.getUint8(offset + 2),
            ),
          );
          if (pixel.lightness < .12 ||
              pixel.lightness > .89 ||
              pixel.saturation < .14)
            continue;
          final importance = pixel.saturation * pixel.saturation;
          weight += importance;
          red += importance * pixels.getUint8(offset);
          green += importance * pixels.getUint8(offset + 1);
          blue += importance * pixels.getUint8(offset + 2);
        }
        if (weight == 0) return null;
        return HSLColor.fromColor(
          Color.fromARGB(
            255,
            (red / weight).round(),
            (green / weight).round(),
            (blue / weight).round(),
          ),
        ).withSaturation(.77).withLightness(.6).toColor();
      } catch (_) {
        return null;
      } finally {
        stream.removeListener(listener);
        info?.dispose();
      }
    });
  }
}

class ChatLight extends StatefulWidget {
  const ChatLight({
    super.key,
    required this.room,
    required this.buffering,
    required this.child,
  });
  final Room room;
  final bool buffering;
  final Widget child;
  @override
  State<ChatLight> createState() => _ChatLightState();
}

class _ChatLightState extends State<ChatLight> {
  String _url = '';
  Color? _sample;
  @override
  Widget build(BuildContext context) {
    final room = widget.room;
    final art = room.video;
    final enabled =
        context.appearance!.enabled(SoulFeature.lighting) &&
        room.sharing == 'stopped';
    final url = enabled ? art.thumbnail : '';
    if (_url != url) {
      _url = url;
      _sample = null;
      if (url.isNotEmpty) {
        AmbientPaletteController.sample(url).then((color) {
          if (mounted && _url == url && color != null)
            setState(() => _sample = color);
        });
      }
    }
    final color = enabled
        ? _sample ?? posterPalette(art.posterSeed).last
        : const Color(0xffa99bff);
    final clock = SoulClock.of(context);
    final moving =
        enabled && !context.soulStill && room.playing && !widget.buffering;
    final intensity = context.appearance!.intensity;
    return Stack(
      fit: StackFit.expand,
      children: [
        RepaintBoundary(
          child: TweenAnimationBuilder<Color?>(
            tween: ColorTween(end: color),
            duration: context.soulStill
                ? Duration.zero
                : const Duration(milliseconds: 1400),
            builder: (_, hue, _) => CustomPaint(
              painter: _LightField(
                hue ?? color,
                moving ? clock : null,
                clock?.value ?? 0,
                enabled && !context.soulStill ? room.positionSec : 0,
                intensity,
              ),
            ),
          ),
        ),
        widget.child,
      ],
    );
  }
}

class _LightField extends CustomPainter {
  _LightField(this.hue, this.clock, this.rest, this.position, this.intensity)
    : super(repaint: clock);
  final Color hue;
  final ValueListenable<double>? clock;
  final double rest, intensity;
  final int position;
  @override
  void paint(Canvas canvas, Size size) {
    canvas.clipRect(Offset.zero & size);
    final phase = (clock?.value ?? rest) * .24 + position * .012;
    canvas.drawColor(const Color(0x8c070b19), BlendMode.srcOver);
    glow(
      canvas,
      Offset(size.width * (.5 + .45 * math.sin(phase)), -10),
      size.shortestSide,
      hue,
      .12 + intensity * .19,
    );
    glow(
      canvas,
      Offset(size.width * (.45 + .52 * math.cos(phase)), size.height),
      size.shortestSide * .82,
      Color.lerp(hue, const Color(0xff70e5f5), .56)!,
      .08 + .12 * intensity,
    );
  }

  @override
  bool shouldRepaint(_LightField old) =>
      old.hue != hue ||
      old.clock != clock ||
      old.intensity != intensity ||
      old.position != position;
}
