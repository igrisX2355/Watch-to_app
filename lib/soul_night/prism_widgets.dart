import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'v2_tokens.dart';
import 'appearance.dart';
import 'living_stage.dart';
import 'texture_pool.dart';
import 'living_motion.dart';
import 'liquid_mesh.dart';
import 'liquid_light.dart';
import 'nightscape_world.dart';
import 'obsidian.dart';

class PrismScene extends StatelessWidget {
  const PrismScene({
    super.key,
    required this.child,
    this.living = false,
    this.stationary = false,
  });
  final Widget child;
  final bool living, stationary;

  @override
  Widget build(BuildContext context) {
    final active = living && context.appearance?.living == true;
    final sky = active && context.nightscape;
    final scene = PrismLook(
      child: Stack(
        fit: StackFit.expand,
        children: [
          _SceneBackdrop(
            sky: sky,
            cinema: active && stationary,
            liquid: active && !sky && !PrismEffects.of(context).solid,
          ),
          KeyedSubtree(key: const ValueKey('living-content'), child: child),
        ],
      ),
    );
    return active
        ? LivingStage(
            playbackScene: stationary,
            profileScene: sky ? 'night' : 'prism',
            requested: context.prismStill
                ? LivingTier.reduced
                : context.appearance?.livingTier,
            child: stationary ? scene : LivingRouteMotion(child: scene),
          )
        : scene;
  }
}

class _SceneBackdrop extends StatefulWidget {
  const _SceneBackdrop({
    required this.sky,
    required this.cinema,
    required this.liquid,
  });

  final bool sky, cinema, liquid;

  @override
  State<_SceneBackdrop> createState() => _SceneBackdropState();
}

class _SceneBackdropState extends State<_SceneBackdrop>
    with WidgetsBindingObserver {
  final _cache = SnapshotController();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didHaveMemoryPressure() => _cache.allowSnapshotting = false;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) _cache.allowSnapshotting = false;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _cache.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final background = widget.sky
        ? NightscapeWorld(arrival: !widget.cinema)
        : Stack(
            fit: StackFit.expand,
            children: [
              const RepaintBoundary(child: ClipRect(child: _PrismBackdrop())),
              if (widget.liquid) const ClipRect(child: LiquidLight()),
            ],
          );
    if (!widget.cinema) return background;
    final screen = MediaQuery.sizeOf(context);
    final ratio = MediaQuery.devicePixelRatioOf(context);
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    _cache.allowSnapshotting =
        ModalRoute.isCurrentOf(context) == false &&
        (lifecycle == null || lifecycle == AppLifecycleState.resumed) &&
        screen.width * screen.height * ratio * ratio <= 4194304;
    return SnapshotWidget(
      key: ValueKey((widget.sky, widget.liquid)),
      controller: _cache,
      autoresize: true,
      child: background,
    );
  }
}

class _PrismBackdrop extends StatefulWidget {
  const _PrismBackdrop();
  @override
  State<_PrismBackdrop> createState() => _PrismBackdropState();
}

class _PrismBackdropState extends State<_PrismBackdrop> {
  final light = _PrismLight();

  @override
  Widget build(BuildContext context) => CustomPaint(painter: light);

  @override
  void dispose() {
    light.texture?.dispose();
    super.dispose();
  }
}

class _PrismLight extends CustomPainter {
  ui.Image? texture;
  final _filter = Paint()..filterQuality = FilterQuality.low;

  ui.Image _bake(int width, int height) {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    final bounds = Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble());

    canvas.drawRect(bounds, Paint()..color = const Color(0xffecedfb));
    for (final (center, radius, color) in const [
      (Alignment(-.9, -.95), 1.1, Color(0xffb1acf0)),
      (Alignment(1, -.25), .85, Color(0xffacdef4)),
      (Alignment(.5, .5), .7, Color(0xffffbfa4)),
      (Alignment(-1, 1), .8, Color(0xffa4ccf5)),
    ]) {
      canvas.drawRect(
        bounds,
        Paint()
          ..shader = RadialGradient(
            center: center,
            radius: radius,
            colors: [color, color.withValues(alpha: 0)],
          ).createShader(bounds),
      );
    }
    final picture = recorder.endRecording();
    try {
      return picture.toImageSync(width, height);
    } finally {
      picture.dispose();
    }
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final scale = 64 / size.longestSide;
    final width = math.max(1, (size.width * scale).round()) * 8;
    final height = math.max(1, (size.height * scale).round()) * 8;
    if (texture?.width != width || texture?.height != height) {
      final previous = texture;
      texture = _bake(width, height);
      previous?.dispose();
    }
    canvas.drawImageRect(
      texture!,
      Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
      Offset.zero & size,
      _filter,
    );
    final reflection = Path()
      ..moveTo(-size.width * .1, size.height * .84)
      ..cubicTo(
        size.width * .4,
        size.height * .7,
        size.width * .5,
        size.height * .5,
        size.width * 1.1,
        size.height * .35,
      );
    canvas.drawPath(
      reflection,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 10
        ..color = Colors.white.withValues(alpha: .07),
    );
    canvas.drawPath(
      reflection,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..color = Colors.white.withValues(alpha: .3),
    );
  }

  @override
  bool shouldRepaint(_PrismLight oldDelegate) => false;
}

class PrismPane extends StatelessWidget {
  const PrismPane({
    super.key,
    required this.child,
    this.frosted = false,
    this.frostHeight,
    this.shielded = false,
    this.cut = false,
    this.backed = false,
    this.padding = const EdgeInsets.all(22),
  });
  final Widget child;
  final bool frosted;
  final double? frostHeight;
  final bool cut;
  final bool shielded;
  final bool backed;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final effects = PrismEffects.of(context);
    final sky = context.nightscape;
    final frost = frosted && effects.blurSigma > 0;
    final fade = frost && shielded && frostHeight != null;
    final shape = cut && !sky
        ? const _PrismShape(cut: true)
        : const _PrismShape(cut: false);
    final content = DecoratedBox(
      key: const ValueKey('prism-pane-content'),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors:
              (effects.solid
                      ? [context.glassBase, context.glassBase]
                      : sky
                      ? const [
                          Color(0xce232039),
                          Color(0xc2080a16),
                          Color(0xb0131929),
                        ]
                      : [
                          Colors.white.withValues(alpha: .57),
                          PrismTokens.white.withValues(alpha: .28),
                          PrismTokens.peach.withValues(alpha: .35),
                        ])
                  .map(
                    (color) => backed
                        ? Color.alphaBlend(color, context.glassBase)
                        : shielded
                        ? Color.alphaBlend(
                            context.glassBase.withValues(alpha: .68),
                            color,
                          )
                        : color,
                  )
                  .toList(),
        ),
      ),
      child: Padding(padding: padding, child: child),
    );
    return RepaintBoundary(
      child: DecoratedBox(
        decoration: _PaneShadow(shape, sky),
        child: CustomPaint(
          foregroundPainter: _PrismEdge(shape, sky),
          child: _PaneClip(
            shape: shape,
            child: Stack(
              fit: StackFit.passthrough,
              children: [
                if (frost)
                  Positioned(
                    top: 0,
                    left: 0,
                    right: 0,
                    bottom: frostHeight == null ? 0 : null,
                    height: frostHeight,
                    child: ClipRect(
                      child: BackdropFilter(
                        filter: ui.ImageFilter.blur(
                          sigmaX: effects.blurSigma,
                          sigmaY: effects.blurSigma,
                        ),
                        child: fade
                            ? DecoratedBox(
                                decoration: BoxDecoration(
                                  gradient: LinearGradient(
                                    begin: Alignment.topCenter,
                                    end: Alignment.bottomCenter,
                                    stops: const [0.42, 1],
                                    colors: [
                                      context.glassBase.withValues(alpha: 0),
                                      context.glassBase,
                                    ],
                                  ),
                                ),
                              )
                            : const SizedBox.expand(),
                      ),
                    ),
                  ),
                if (fade)
                  Positioned.fill(
                    child: Padding(
                      padding: EdgeInsets.only(top: frostHeight!),
                      child: ColoredBox(color: context.glassBase),
                    ),
                  ),
                content,
                if (effects.tier != null && !effects.solid)
                  Positioned.fill(
                    child: IgnorePointer(
                      child: LiquidEdge(
                        shape: shape,
                        radius: PrismTokens.radius,
                        facet: shape.cut ? _PrismShape.maxFacet : 0,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _PaneShadow extends ShapeDecoration {
  _PaneShadow(_PrismShape shape, bool sky)
    : super(
        shape: shape,
        shadows: [
          BoxShadow(
            color: sky
                ? const Color(0x6000000c)
                : PrismTokens.navy.withValues(alpha: .12),
            blurRadius: 22,
            offset: const Offset(0, 12),
          ),
        ],
      );

  @override
  BoxPainter createBoxPainter([VoidCallback? onChanged]) =>
      _ShadowSlices(shadows!.single, shape as _PrismShape);
}

typedef _ShadowKey = ({BoxShadow shadow, bool cut, int width, int height});

class _ShadowSlices extends BoxPainter {
  _ShadowSlices(this.shadow, this.shape);
  final BoxShadow shadow;
  final _PrismShape shape;
  static const _padding = 42;
  static const _margin = _padding * 1.0;
  static const _extent = 2 * (40 + _margin) + 4;
  static final _images = TexturePool<_ShadowKey>();
  static final _filter = Paint()..filterQuality = FilterQuality.low;
  _ShadowKey? _key;
  ui.Image? _image;
  late Rect _center;

  ui.Image _bake(_ShadowKey key) {
    final recorder = ui.PictureRecorder();
    final bounds = Rect.fromLTWH(
      _margin,
      _margin,
      key.width.toDouble(),
      key.height.toDouble(),
    );
    Canvas(recorder).drawPath(shape.getOuterPath(bounds), shadow.toPaint());
    final picture = recorder.endRecording();
    try {
      return picture.toImageSync(
        key.width + 2 * _padding,
        key.height + 2 * _padding,
      );
    } finally {
      picture.dispose();
    }
  }

  @override
  void paint(Canvas canvas, Offset offset, ImageConfiguration configuration) {
    final size = configuration.size!;
    if (size.isEmpty) return;
    final key = (
      shadow: shadow,
      cut: shape.cut,
      width: math.min(size.width, _extent).ceil(),
      height: math.min(size.height, _extent).ceil(),
    );
    if (_key != key) {
      final image = _images.acquire(key, () => _bake(key));
      if (_key case final old?) _images.release(old);
      _key = key;
      _image = image;
      _center = Rect.fromCenter(
        center: Offset(image.width / 2, image.height / 2),
        width: 4,
        height: 4,
      );
    }
    final destination = (offset & size).shift(shadow.offset).inflate(_margin);
    canvas.drawImageNine(_image!, _center, destination, _filter);
  }

  @override
  void dispose() {
    if (_key case final key?) _images.release(key);
    super.dispose();
  }
}

class _PaneClip extends StatelessWidget {
  const _PaneClip({required this.shape, required this.child});
  final _PrismShape shape;
  final Widget child;

  @override
  Widget build(BuildContext context) => shape.cut
      ? ClipPath(
          clipper: ShapeBorderClipper(shape: shape),
          child: child,
        )
      : ClipRRect(
          borderRadius: const BorderRadius.all(
            Radius.circular(PrismTokens.radius),
          ),
          child: child,
        );
}

class PrismSheet extends StatelessWidget {
  const PrismSheet({
    super.key,
    this.scrollableChild = false,
    required this.title,
    required this.child,
    this.backed = false,
    this.frosted = false,
  });
  final bool frosted;
  final String title;
  final bool scrollableChild;
  final Widget child;
  final bool backed;

  @override
  Widget build(BuildContext context) => PrismLook(
    child: SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * .91,
          maxWidth: 640,
        ),
        child: PrismPane(
          cut: true,
          frosted: frosted,
          frostHeight: frosted ? 144 : null,
          shielded: frosted,
          backed:
              backed || (frosted && PrismEffects.of(context).blurSigma == 0),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Semantics(
                      header: true,
                      child: Text(
                        title,
                        style: TextStyle(
                          color: context.glassInk,
                          fontSize: 24,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ),
                  LivingControl(
                    child: IconButton(
                      tooltip: 'Close',
                      constraints: const BoxConstraints(
                        minWidth: 48,
                        minHeight: 48,
                      ),
                      onPressed: () => Navigator.of(context).pop(),
                      icon: Icon(Icons.close, color: context.glassInk),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Flexible(
                child: scrollableChild
                    ? child
                    : SingleChildScrollView(child: child),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class _PrismShape extends ShapeBorder {
  const _PrismShape({required this.cut});
  static const maxFacet = 40.0;
  final bool cut;
  @override
  EdgeInsetsGeometry get dimensions => EdgeInsets.zero;
  @override
  ShapeBorder scale(double factor) => this;
  @override
  Path getInnerPath(Rect rect, {TextDirection? textDirection}) =>
      getOuterPath(rect, textDirection: textDirection);
  @override
  Path getOuterPath(Rect rect, {TextDirection? textDirection}) {
    if (!cut) {
      return Path()..addRRect(
        RRect.fromRectAndRadius(
          rect,
          const Radius.circular(PrismTokens.radius),
        ),
      );
    }
    final radius = math.min(PrismTokens.radius, rect.shortestSide / 3);
    final facet = math.min(maxFacet, rect.shortestSide / 3);
    return Path()
      ..moveTo(rect.left + radius, rect.top)
      ..lineTo(rect.right - facet, rect.top)
      ..lineTo(rect.right, rect.top + facet)
      ..lineTo(rect.right, rect.bottom - radius)
      ..quadraticBezierTo(
        rect.right,
        rect.bottom,
        rect.right - radius,
        rect.bottom,
      )
      ..lineTo(rect.left + radius, rect.bottom)
      ..quadraticBezierTo(
        rect.left,
        rect.bottom,
        rect.left,
        rect.bottom - radius,
      )
      ..lineTo(rect.left, rect.top + radius)
      ..quadraticBezierTo(rect.left, rect.top, rect.left + radius, rect.top)
      ..close();
  }

  @override
  void paint(Canvas canvas, Rect rect, {TextDirection? textDirection}) {}
}

class _PrismEdge extends CustomPainter {
  const _PrismEdge(this.shape, this.sky);
  final _PrismShape shape;
  final bool sky;
  @override
  void paint(Canvas canvas, Size size) {
    final bounds = (Offset.zero & size).deflate(1);
    canvas.drawPath(
      shape.getOuterPath(bounds),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = sky ? .85 : 1.5
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: sky
              ? const [
                  Color(0x919fc8ff),
                  Color(0x337857ba),
                  Color(0x12abcfef),
                  Color(0x559de9ff),
                ]
              : const [
                  Colors.white,
                  Color(0x88ffffff),
                  Color(0x8895abcc),
                  Colors.white,
                ],
        ).createShader(bounds),
    );
  }

  @override
  bool shouldRepaint(_PrismEdge oldDelegate) =>
      shape.cut != oldDelegate.shape.cut || sky != oldDelegate.sky;
}

class PrismAction extends StatefulWidget {
  const PrismAction({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.destination,
    this.compact = false,
    this.primary = false,
    this.selected,
    this.focusNode,
  });
  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final int? destination;
  final bool compact;
  final bool primary;
  final bool? selected;
  final FocusNode? focusNode;

  @override
  State<PrismAction> createState() => _PrismActionState();
}

class _PrismActionState extends State<PrismAction> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final primary = widget.primary;
    final selected = widget.selected;
    final label = widget.label;
    final icon = widget.icon;
    final filled = primary || selected == true;
    final sky = context.nightscape;
    final fill = filled
        ? context.glassAccent
        : sky
        ? const Color(0xb91c1c30)
        : Colors.white.withValues(alpha: .3);
    return LivingControl(
      enabled: widget.onPressed != null,
      selected: selected,
      child: Semantics(
        selected: selected,
        child: CustomPaint(
          foregroundPainter: _PrismFocusRim(_focused, context.glassInk),
          child: TextButton(
            focusNode: widget.focusNode,
            onFocusChange: (focused) => setState(() => _focused = focused),
            onPressed: widget.onPressed,
            style: ButtonStyle(
              minimumSize: WidgetStatePropertyAll(
                Size(48, widget.compact ? 48 : 52),
              ),
              tapTargetSize: widget.compact
                  ? MaterialTapTargetSize.padded
                  : null,
              visualDensity: widget.compact ? VisualDensity.standard : null,
              padding: WidgetStatePropertyAll(
                widget.compact
                    ? const EdgeInsets.symmetric(horizontal: 5, vertical: 4)
                    : widget.destination == null
                    ? const EdgeInsets.symmetric(horizontal: 20, vertical: 14)
                    : const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
              ),
              animationDuration: PrismEffects.of(context).still
                  ? Duration.zero
                  : PrismTokens.press,
              splashFactory:
                  PrismEffects.of(context).still ||
                      LivingStage.tierOf(context) != null
                  ? NoSplash.splashFactory
                  : InkRipple.splashFactory,
              foregroundColor: WidgetStatePropertyAll(
                filled ? context.glassOnAccent : context.glassInk,
              ),
              backgroundColor: WidgetStatePropertyAll(
                widget.compact ? Colors.transparent : fill,
              ),
              backgroundBuilder: widget.compact
                  ? (context, states, child) => Stack(
                      alignment: Alignment.center,
                      children: [
                        Positioned.fill(
                          top: 7,
                          bottom: 7,
                          child: DecoratedBox(
                            decoration: ShapeDecoration(
                              color: fill,
                              shape: StadiumBorder(
                                side: filled
                                    ? BorderSide.none
                                    : BorderSide(
                                        color: sky
                                            ? Midnight.rim
                                            : Colors.white,
                                      ),
                              ),
                            ),
                          ),
                        ),
                        if (child != null) child,
                      ],
                    )
                  : null,
              overlayColor: WidgetStateProperty.resolveWith(
                (states) => states.contains(WidgetState.pressed)
                    ? PrismTokens.lavender.withValues(alpha: .18)
                    : PrismTokens.ice.withValues(alpha: .12),
              ),
              side: WidgetStateProperty.resolveWith(
                (states) => BorderSide(
                  color: states.contains(WidgetState.focused)
                      ? filled
                            ? context.glassOnAccent
                            : context.glassInk
                      : filled || widget.compact
                      ? Colors.transparent
                      : sky
                      ? Midnight.rim
                      : Colors.white,
                  width: states.contains(WidgetState.focused) ? 3 : 1.5,
                ),
              ),
              shape: const WidgetStatePropertyAll(StadiumBorder()),
            ),
            child: Flex(
              direction: widget.destination == null
                  ? Axis.horizontal
                  : Axis.vertical,
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (widget.destination case final destination?)
                  TweenAnimationBuilder<double>(
                    tween: Tween(end: filled ? 1 : 0),
                    duration: context.prismStill
                        ? Duration.zero
                        : PrismTokens.transition,
                    curve: Curves.easeOutBack,
                    builder: (context, progress, _) => CustomPaint(
                      size: const Size.square(22),
                      painter: _DockGlyph(
                        destination,
                        progress,
                        filled ? context.glassOnAccent : context.glassInk,
                      ),
                    ),
                  ),
                if (icon != null) ...[
                  Icon(icon, size: widget.compact ? 16 : 22),
                  SizedBox(width: widget.compact ? 3 : 8),
                ],
                Flexible(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      label,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: widget.compact
                            ? 12
                            : widget.destination == null
                            ? 16
                            : 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _DockGlyph extends CustomPainter {
  const _DockGlyph(this.slot, this.progress, this.color);
  final int slot;
  final double progress;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final line = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeJoin = StrokeJoin.round
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 1.5;
    canvas.translate(size.width / 2, size.height / 2);
    if (slot == 3) {
      canvas.rotate(-.38 * progress);
      canvas.drawCircle(const Offset(-2, -2), 5.8 + progress, line);
      canvas.drawLine(
        const Offset(3, 3),
        Offset(7 + progress, 7 + progress),
        line,
      );
      return;
    }
    if (slot == 1) {
      for (final side in [-1, 1]) {
        final center = Offset(side * (3.5 - progress), -side * 1.7);
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(
              center: center,
              width: 10 + progress * 3,
              height: 10,
            ),
            Radius.circular(3 + progress * 2),
          ),
          line,
        );
      }
      return;
    }
    canvas.rotate(progress * (slot == 0 ? .72 : -.55));
    final points = slot == 0 ? 4 : 8;
    final shape = Path();
    for (var index = 0; index < points * 2; index++) {
      final radius = index.isEven
          ? 8.6
          : (slot == 0 ? 6 - 2.7 * progress : 5.8);
      final point = Offset.fromDirection(math.pi * index / points, radius);
      if (index == 0) {
        shape.moveTo(point.dx, point.dy);
      } else {
        shape.lineTo(point.dx, point.dy);
      }
    }
    canvas.drawPath(shape..close(), line);
    canvas.drawCircle(
      Offset.zero,
      1.4 + progress,
      line..style = PaintingStyle.fill,
    );
  }

  @override
  bool shouldRepaint(_DockGlyph old) =>
      old.progress != progress || old.color != color || old.slot != slot;
}

class _PrismFocusRim extends CustomPainter {
  const _PrismFocusRim(this.focused, this.color);
  final bool focused;
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    if (!focused) {
      return;
    }
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        (Offset.zero & size).inflate(3),
        Radius.circular(size.height / 2 + 3),
      ),
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );
  }

  @override
  bool shouldRepaint(_PrismFocusRim oldDelegate) =>
      focused != oldDelegate.focused || color != oldDelegate.color;
}

class PrismAvatar extends StatelessWidget {
  const PrismAvatar({
    super.key,
    required this.name,
    this.seed = '',
    this.size = 44,
    this.status,
    this.speaking = false,
    this.level = 0,
    this.excited = false,
  });
  final String name;
  final String seed;
  final double size;
  final String? status;
  final bool speaking, excited;
  final double level;
  @override
  Widget build(BuildContext context) {
    if (context.nightscape) {
      return Semantics(
        label: status == null ? name : '$name, $status',
        child: ExcludeSemantics(
          child: NightscapeSoul(
            identity: seed.isEmpty ? name : seed,
            size: size,
            level: level,
            speaking: speaking,
            excited: excited,
          ),
        ),
      );
    }
    final index =
        (seed.isEmpty ? name : seed).runes.fold(
          0,
          (total, value) => total + value,
        ) %
        3;
    const colors = [PrismTokens.peach, PrismTokens.ice, PrismTokens.lavender];
    return Semantics(
      label: status == null ? name : '$name, $status',
      child: Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Colors.white, colors[index]],
          ),
          border: Border.all(color: Colors.white, width: 1.5),
          boxShadow: [
            BoxShadow(
              color: PrismTokens.navy.withValues(alpha: .1),
              offset: const Offset(0, 3),
              blurRadius: 6,
            ),
          ],
        ),
        child: ExcludeSemantics(
          child: Text(
            name.trim().isEmpty
                ? '?'
                : name.trim().characters.first.toUpperCase(),
            textScaler: TextScaler.noScaling,
            style: TextStyle(
              color: PrismTokens.ink,
              fontWeight: FontWeight.w800,
              fontSize: size * .4,
            ),
          ),
        ),
      ),
    );
  }
}

class PrismReveal extends StatefulWidget {
  const PrismReveal({super.key, required this.child});
  final Widget child;
  @override
  State<PrismReveal> createState() => _PrismRevealState();
}

class _PrismRevealState extends State<PrismReveal>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: PrismTokens.reveal,
  );
  bool _foreground = true;
  double _distance = 6;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _foreground =
        WidgetsBinding.instance.lifecycleState == null ||
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _synchronize();
  }

  void _synchronize() {
    final effects = PrismEffects.of(context);
    _distance = effects.revealDistance;
    if (effects.still ||
        !_foreground ||
        !TickerMode.valuesOf(context).enabled ||
        ModalRoute.isCurrentOf(context) == false) {
      _controller.stop();
      _controller.value = 1;
    } else if (!_controller.isCompleted && !_controller.isAnimating) {
      _controller.forward();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    _synchronize();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _controller,
    child: widget.child,
    builder: (context, child) => Transform.translate(
      offset: Offset(
        0,
        _distance * (1 - Curves.easeOutCubic.transform(_controller.value)),
      ),
      child: child,
    ),
  );
}

class PrismSculpture extends StatefulWidget {
  const PrismSculpture({super.key});
  @override
  State<PrismSculpture> createState() => _PrismSculptureState();
}

class _PrismSculptureState extends State<PrismSculpture> {
  LiquidMesh? _mesh;
  LivingTier? _tier;

  @override
  Widget build(BuildContext context) {
    if (context.nightscape) return const ObsidianOrbit();
    final reduced = LivingStage.tierOf(context) == LivingTier.reduced;
    return ExcludeSemantics(
      child: LivingPaint(
        retainPose: true,
        painter: (clock) {
          final tier = reduced
              ? LivingTier.reduced
              : clock?.tier ?? _tier ?? LivingTier.reduced;
          if (_tier != tier) {
            _tier = tier;
            _mesh = LiquidMesh(tier);
          }
          return LiquidSculpturePainter(_mesh!, clock);
        },
      ),
    );
  }
}
