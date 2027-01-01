import 'package:flutter/material.dart';

import 'appearance.dart';
import 'living_motion.dart';
import 'living_stage.dart';
import 'liquid_light.dart';
import 'prism_widgets.dart';
import 'v2_tokens.dart';

class LivingPage extends StatelessWidget {
  const LivingPage({super.key, required this.child, required this.active});
  final Widget child;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final animate = LivingStage.of(context)?.running == true;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: active ? 1 : 0),
      duration: animate && active
          ? const Duration(milliseconds: 390)
          : Duration.zero,
      curve: Curves.easeOutCubic,
      child: child,
      builder: (context, value, body) {
        final phase = animate ? 1 - value : 0.0;
        return Transform(
          alignment: Alignment.center,
          transform: phase == 0
              ? Matrix4.identity()
              : (Matrix4.identity()
                  ..setEntry(3, 2, -.00085)
                  ..translateByDouble(24 * phase, 16 * phase, 0, 1)
                  ..rotateY(.075 * phase)),
          child: body,
        );
      },
    );
  }
}

class LivingCard extends StatelessWidget {
  const LivingCard({
    super.key,
    required this.child,
    this.index = 0,
    this.panel = false,
    this.interactive = false,
  });
  final Widget child;
  final int index;
  final bool panel, interactive;

  @override
  Widget build(BuildContext context) {
    if (LivingStage.of(context) == null) return child;
    final surface = panel
        ? PrismPane(padding: const EdgeInsets.all(14), child: child)
        : LiquidEdge(
            enabled: !PrismEffects.of(context).solid,
            radius: 22,
            shape: const RoundedRectangleBorder(
              borderRadius: BorderRadius.all(Radius.circular(22)),
            ),
            child: RepaintBoundary(child: child),
          );
    return LivingEntry(
      index: index,
      child: interactive ? LivingControl(card: true, child: surface) : surface,
    );
  }
}

class LivingSearch extends StatefulWidget {
  const LivingSearch({super.key, required this.child});
  final Widget child;
  @override
  State<LivingSearch> createState() => _LivingSearchState();
}

class _LivingSearchState extends State<LivingSearch> {
  bool _expanded = false;
  @override
  Widget build(BuildContext context) {
    final stage = LivingStage.of(context);
    if (stage == null) return widget.child;
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onFocusChange: (focused) {
        if (mounted) setState(() => _expanded = focused);
      },
      child: AnimatedPadding(
        padding: EdgeInsets.symmetric(
          horizontal: _expanded ? 0 : 14,
          vertical: _expanded ? 6 : 0,
        ),
        curve: Curves.easeOutCubic,
        duration: stage.running ? PrismTokens.transition : Duration.zero,
        child: LivingControl(search: true, child: widget.child),
      ),
    );
  }
}

Widget livingTextMenu(BuildContext context, EditableTextState editable) {
  final stage = LivingStage.of(editable.context);
  if (stage == null) {
    return AdaptiveTextSelectionToolbar.editableText(
      editableTextState: editable,
    );
  }
  final buttons = AdaptiveTextSelectionToolbar.getAdaptiveButtons(
    context,
    editable.contextMenuButtonItems,
  );
  return LivingStage(
    requested: stage.tier,
    enabled: stage.running,
    child: AdaptiveTextSelectionToolbar(
      anchors: editable.contextMenuAnchors,
      children: [
        for (final (index, button) in buttons.indexed)
          LivingEntry(
            index: index,
            travel: 7,
            child: LivingControl(child: button),
          ),
      ],
    ),
  );
}

class LivingSkeleton extends StatelessWidget {
  const LivingSkeleton({super.key, this.label = 'Loading results'});
  final String label;
  @override
  Widget build(BuildContext context) => Semantics(
    label: label,
    liveRegion: true,
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: SizedBox(
        width: double.infinity,
        height: 104,
        child: LivingPaint(painter: (clock) => _Shimmer(clock)),
      ),
    ),
  );
}

class _Shimmer extends CustomPainter {
  _Shimmer(this.clock) : super(repaint: clock);
  final LivingClock? clock;
  @override
  void paint(Canvas canvas, Size size) {
    final phase = ((clock?.seconds ?? .55) * .7 % 1) * 3 - 1;
    final paint = Paint()
      ..shader =
          const LinearGradient(
            colors: [Color(0x416f8fc9), Color(0xcaffffff), Color(0x416f8fc9)],
          ).createShader(
            Rect.fromLTWH(size.width * phase, 0, size.width, size.height),
          );
    for (final rect in [
      Rect.fromLTWH(0, 0, size.width * .33, 98),
      Rect.fromLTWH(size.width * .37, 10, size.width * .6, 22),
      Rect.fromLTWH(size.width * .37, 44, size.width * .42, 14),
      Rect.fromLTWH(size.width * .37, 72, size.width * .26, 14),
    ]) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(rect, const Radius.circular(16)),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_Shimmer oldDelegate) => oldDelegate.clock != clock;
}

class LivingIndicator extends StatefulWidget {
  const LivingIndicator({
    super.key,
    this.count = 3,
    required this.index,
    required this.rail,
    required this.child,
  });
  final int index, count;
  final bool rail;
  final Widget child;

  @override
  State<LivingIndicator> createState() => _LivingIndicatorState();
}

class _LivingIndicatorState extends State<LivingIndicator>
    with SingleTickerProviderStateMixin {
  late final _progress = AnimationController(
    vsync: this,
    value: 1,
    duration: const Duration(milliseconds: 360),
  );
  Alignment get _target {
    final position = (2 * widget.index + 1) / widget.count - 1;
    return widget.rail ? Alignment(-1, position) : Alignment(position, 1);
  }

  late Alignment _from = _target, _to = _target;
  Alignment get _current => Alignment.lerp(
    _from,
    _to,
    Curves.easeOutBack.transform(_progress.value),
  )!;
  bool _active = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _active =
        LivingStage.of(context)?.running == true &&
        TickerMode.valuesOf(context).enabled;
    if (!_active && _progress.isAnimating) _progress.value = 1;
  }

  @override
  void didUpdateWidget(LivingIndicator oldWidget) {
    super.didUpdateWidget(oldWidget);
    final target = _target;
    if (_to == target) return;
    _from = _current;
    _to = target;
    if (_active) {
      _progress.forward(from: 0);
    } else {
      _progress.value = 1;
    }
  }

  @override
  void dispose() {
    _progress.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Stack(
    children: [
      widget.child,
      Positioned.fill(
        child: IgnorePointer(
          child: RepaintBoundary(
            child: CustomPaint(
              painter: _IndicatorPainter(_progress, _from, _to, widget.rail),
            ),
          ),
        ),
      ),
    ],
  );
}

class _IndicatorPainter extends CustomPainter {
  _IndicatorPainter(this.progress, this.from, this.to, this.rail)
    : super(repaint: progress);
  final Animation<double> progress;
  final Alignment from, to;
  final bool rail;
  static const _gradient = LinearGradient(
    colors: [PrismTokens.navy, Color(0xff9275e4), PrismTokens.ice],
  );
  final _paint = Paint();
  Size? _extent;
  late RRect _shape;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final extent = Size(
      (rail ? 3.0 : 28.0).clamp(0, size.width),
      (rail ? 28.0 : 3.0).clamp(0, size.height),
    );
    if (extent != _extent) {
      _extent = extent;
      final bounds = Offset.zero & extent;
      _paint.shader = _gradient.createShader(bounds);
      _shape = RRect.fromRectAndRadius(bounds, const Radius.circular(8));
    }
    final alignment = Alignment.lerp(
      from,
      to,
      Curves.easeOutBack.transform(progress.value),
    )!;
    final offset = alignment.inscribe(extent, Offset.zero & size).topLeft;
    canvas.save();
    canvas.translate(offset.dx, offset.dy);
    canvas.drawRRect(_shape, _paint);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_IndicatorPainter old) =>
      old.from != from ||
      old.to != to ||
      old.rail != rail ||
      old.progress != progress;
}

class LivingQualityMenu extends StatefulWidget {
  const LivingQualityMenu({super.key});
  @override
  State<LivingQualityMenu> createState() => _LivingQualityMenuState();
}

class _LivingQualityMenuState extends State<LivingQualityMenu> {
  final _anchor = MenuController();
  bool _open = false;
  @override
  Widget build(BuildContext context) {
    final settings = context.appearance!;
    final system =
        MediaQuery.disableAnimationsOf(context) ||
        MediaQuery.accessibleNavigationOf(context);
    return MenuAnchor(
      controller: _anchor,
      style: MenuStyle(
        padding: const WidgetStatePropertyAll(EdgeInsets.zero),
        side: const WidgetStatePropertyAll(BorderSide.none),
        shape: const WidgetStatePropertyAll(
          RoundedRectangleBorder(
            borderRadius: BorderRadius.all(Radius.circular(PrismTokens.radius)),
          ),
        ),
        backgroundColor: WidgetStatePropertyAll(context.glassBase),
      ),
      onOpen: () => setState(() => _open = true),
      onClose: () {
        if (mounted) setState(() => _open = false);
      },
      menuChildren: [
        LivingOverlay(
          child: PrismPane(
            padding: const EdgeInsets.all(8),
            backed: true,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final (index, tier) in <LivingTier?>[
                  null,
                  ...LivingTier.values,
                ].indexed)
                  LivingEntry(
                    index: index,
                    child: LivingControl(
                      enabled: !system,
                      selected: settings.livingTier == tier,
                      child: MenuItemButton(
                        leadingIcon: Icon(
                          (system ? LivingTier.reduced : settings.livingTier) ==
                                  tier
                              ? Icons.check_circle
                              : Icons.circle_outlined,
                        ),
                        onPressed: system
                            ? null
                            : () {
                                _anchor.close();
                                settings.selectLivingTier(tier);
                              },
                        child: Text(tier?.label ?? 'Automatic'),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ],
      builder: (context, controller, child) => GestureDetector(
        excludeFromSemantics: true,
        onSecondaryTap: () => controller.open(),
        child: LivingControl(
          child: IconButton(
            tooltip: 'Effects quality',
            style: IconButton.styleFrom(minimumSize: const Size.square(48)),
            onPressed: () =>
                controller.isOpen ? controller.close() : controller.open(),
            icon: TweenAnimationBuilder<double>(
              tween: Tween(end: _open ? 1 : 0),
              duration: context.prismStill
                  ? Duration.zero
                  : PrismTokens.transition,
              builder: (context, value, child) => AnimatedIcon(
                icon: AnimatedIcons.menu_close,
                progress: AlwaysStoppedAnimation(value),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
