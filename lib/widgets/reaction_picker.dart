import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../models/models.dart';
import '../models/reaction_catalog.dart';
import '../state/app_state.dart';
import '../theme/text_styles.dart';
import '../theme/tokens.dart';
import 'glass_surface.dart';
import '../soul_night/appearance.dart';
import '../soul_night/living_motion.dart';
import '../soul_night/living_stage.dart';
import '../soul_night/prism_widgets.dart';
import '../soul_night/prism_social_activity.dart';
import '../soul_night/v2_tokens.dart';

enum _Badge {
  premiere(
    'Cinema',
    '🎬',
    'Roll it',
    Icons.movie_creation_rounded,
    0xff7561ff,
    0xff29136a,
  ),
  popcorn(
    'Cinema',
    '🍿',
    'Popcorn',
    Icons.local_movies_rounded,
    0xffff9769,
    0xffb22555,
  ),
  trophy(
    'Cinema',
    '🏆',
    'Peak cinema',
    Icons.emoji_events_rounded,
    0xffffbd5b,
    0xffa94332,
  ),
  diya(
    'Desi',
    '🪔',
    'Diya',
    Icons.local_fire_department_rounded,
    0xffffa348,
    0xffa53065,
  ),
  lotus('Desi', '🪷', 'Lotus', Icons.spa_rounded, 0xffff85cf, 0xff7720a5),
  chai(
    'Desi',
    '☕',
    'Chai break',
    Icons.local_cafe_rounded,
    0xff68dbc5,
    0xff126982,
  ),
  heart(
    'Afterglow',
    '💜',
    'You got me',
    Icons.favorite_rounded,
    0xffc68bff,
    0xff6031b0,
  ),
  moon(
    'Afterglow',
    '🌙',
    'Moon mood',
    Icons.nightlight_round,
    0xff5ca9ff,
    0xff362194,
  ),
  star(
    'Afterglow',
    '💫',
    'Starstruck',
    Icons.auto_awesome_rounded,
    0xffef79cb,
    0xff6d2eb6,
  );

  const _Badge(
    this.pack,
    this.emoji,
    this.label,
    this.icon,
    this.light,
    this.deep,
  );

  final String pack, emoji, label;
  final IconData icon;
  final int light, deep;
}

class _BadgeArt extends StatelessWidget {
  const _BadgeArt(this.badge, this.size);

  final _Badge badge;
  final double size;

  @override
  Widget build(BuildContext context) {
    final light = Color(badge.light);
    final deep = Color(badge.deep);
    return SizedBox.square(
      dimension: size,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Transform.rotate(
            angle: -.18,
            child: Container(
              height: size * .76,
              width: size * .76,
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [light, deep],
                ),
                borderRadius: BorderRadius.circular(size * .24),
                border: Border.all(
                  color: Colors.white70,
                  width: (size * .024).clamp(.8, 2),
                ),
                boxShadow: [
                  if (size >= 40)
                    BoxShadow(
                      color: light.withValues(alpha: .24),
                      blurRadius: size * .14,
                    ),
                ],
              ),
            ),
          ),
          Icon(
            badge.icon,
            color: Colors.white,
            size: size * (size < 32 ? .55 : .46),
            shadows: [
              Shadow(
                color: deep,
                blurRadius: size * .12,
                offset: Offset(0, size * .045),
              ),
            ],
          ),
          if (size >= 32)
            Positioned(
              top: size * .06,
              right: size * .04,
              child: Icon(
                Icons.auto_awesome,
                color: Colors.white,
                size: size * .24,
              ),
            ),
        ],
      ),
    );
  }
}

enum _Reaction {
  laugh('😂', 'LOL', 0xffffed82, 0xffff9328),
  love('😍', 'Love it', 0xffffb9c6, 0xffff5380),
  wow('😮', 'Whoa', 0xffa5faff, 0xff388bff),
  cool('😎', 'Smooth', 0xffbaffcf, 0xff21c3a6),
  cry('😭', 'Feels', 0xffcddaff, 0xff7888ee),
  rage('😡', 'Rage', 0xffffbd73, 0xffff4747);

  const _Reaction(this.emoji, this.label, this.light, this.deep);

  final String emoji;
  final String label;
  final int light;
  final int deep;
}

Future<bool> showReactions(
  BuildContext context, {
  ChatMessage? target,
  ChatMessage? replyTo,
}) async {
  final room = AppScope.read(context).activeRoom;
  if (room == null) return false;
  ChatMessage? currentTarget() {
    if (target == null) return null;
    final id = target.id.startsWith('pending-')
        ? target.id.substring(8)
        : target.id;
    return room.messages
        .where((message) => message.id == target.id || message.id == id)
        .firstOrNull;
  }

  final choice = await showModalBottomSheet<String>(
    context: context,
    useSafeArea: true,
    isScrollControlled: true,
    showDragHandle: context.appearance?.living != true,
    backgroundColor: context.appearance?.living == true
        ? Colors.transparent
        : context.palette.obsidian,
    sheetAnimationStyle: context.sheetMotion,
    builder: (context) {
      final prism = context.appearance?.living == true;
      final picker = target == null
          ? _ReactionPicker(target: null, prism: prism)
          : AppUpdates(
              select: (state) {
                final viewer = state.self?.id ?? 'you';
                final message = currentTarget();
                return <Object?>[
                  message,
                  viewer,
                  if (message != null)
                    for (final entry in message.reactions.entries)
                      if (entry.value.contains(viewer)) entry.key,
                ];
              },
              child: Builder(
                builder: (context) {
                  AppScope.of(context);
                  return _ReactionPicker(
                    target: currentTarget() ?? target,
                    prism: prism,
                  );
                },
              ),
            );
      return prism
          ? PrismRoomSheet(
              scrollableChild: true,
              title: target == null
                  ? 'Sticker studio'
                  : 'React to ${target.authorName}',
              child: picker,
            )
          : picker;
    },
  );
  if (choice == null || !context.mounted) return false;
  final state = AppScope.read(context);
  if (state.activeRoom != room) return false;
  if (target == null) {
    state.sendMessage(choice, replyTo: replyTo);
  } else {
    final message = currentTarget();
    if (message == null) return false;
    state.toggleReaction(message, choice);
  }
  return true;
}

Widget? reactionStickerFor(String text, {double size = 88}) {
  for (final badge in _Badge.values) {
    if (badge.emoji == text) {
      return Semantics(
        image: true,
        label: badge.label,
        child: _BadgeArt(badge, size),
      );
    }
  }
  for (final reaction in _Reaction.values) {
    if (reaction.emoji == text) {
      return Semantics(
        image: true,
        label: '${reaction.label} reaction',
        child: _Sticker(reaction, size: size),
      );
    }
  }
  return null;
}

class _ReactionPicker extends StatefulWidget {
  const _ReactionPicker({this.target, this.prism = false});
  final ChatMessage? target;
  final bool prism;

  @override
  State<_ReactionPicker> createState() => _ReactionPickerState();
}

class _ReactionPickerState extends State<_ReactionPicker>
    with TickerProviderStateMixin {
  static const packs = reactionPacks;
  static final _names = packs.keys.toList(growable: false);
  static final _badges = {
    for (final name in _names)
      name: _Badge.values
          .where((badge) => badge.pack == name)
          .toList(growable: false),
  };
  static final _symbols = <String, List<String>>{};
  final _selection = ValueNotifier('Stickers');
  SnapshotController? _badgeCache;
  String get selected => _selection.value;
  _PackGlide? _glide, _entrance;
  bool _active = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final active =
        widget.prism &&
        LivingStage.of(context)?.running == true &&
        TickerMode.valuesOf(context).enabled;
    if (active && _glide == null) {
      _glide = _PackGlide(this);
      _entrance = _PackGlide(this, tabs: true);
    }
    if (_active && !active) {
      _glide?.animation.value = 1;
      _entrance?.animation.value = 1;
    }
    _active = active;
  }

  void _select(String name) {
    if (selected == name) return;
    final reverse = _names.indexOf(name) < _names.indexOf(selected);
    _selection.value = name;
    if (_active) _glide!.restart(reverse);
  }

  @override
  void dispose() {
    _glide?.animation.dispose();
    _entrance?.animation.dispose();
    _badgeCache?.dispose();
    _selection.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.prism) return _content(context);
    return ValueListenableBuilder(
      valueListenable: _selection,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            for (final (index, name) in packs.keys.indexed)
              _PackCell(
                glide: _active ? _entrance : null,
                index: index,
                tab: true,
                child: _PrismPackTab(
                  name: name,
                  selection: _selection,
                  select: _select,
                ),
              ),
          ],
        ),
      ),
      builder: (context, value, child) =>
          RepaintBoundary(child: _content(context, tabs: child)),
    );
  }

  Widget _content(BuildContext context, {Widget? tabs}) {
    final palette = context.palette;
    final pack = selected;
    final badges = _badges[selected]!;
    final reacted = widget.target?.reactions;
    final viewer = reacted == null
        ? null
        : AppScope.read(context).self?.id ?? 'you';
    Widget cell(
      String symbol,
      Widget content, {
      required int index,
      Color? tint,
      bool compact = false,
    }) {
      final chosen = reacted?[symbol]?.contains(viewer) == true;
      void choose() {
        if (mounted &&
            selected == pack &&
            context.mounted &&
            ModalRoute.isCurrentOf(context) == true) {
          Navigator.pop(context, symbol);
        }
      }

      final fill = chosen ? palette.accentSoft : tint ?? palette.glassThin;
      final insets = compact
          ? EdgeInsets.zero
          : const EdgeInsets.symmetric(horizontal: 4, vertical: 10);
      final radius = BorderRadius.circular(compact ? 16 : 20);
      final border = BorderSide(
        color: chosen ? palette.accentBase : palette.borderHairline,
        width: chosen ? 2 : 1,
      );
      if (widget.prism) {
        return _PackCell(
          key: ValueKey((compact, index)),
          glide: _active ? _glide : null,
          index: index,
          child: LivingControl(
            selected: chosen,
            onActivate: choose,
            child: Semantics(
              button: true,
              selected: widget.target == null ? null : chosen,
              child: GestureDetector(
                key: ValueKey(symbol),
                behavior: HitTestBehavior.opaque,
                onTap: choose,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(
                    minWidth: 50,
                    minHeight: 50,
                  ),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: radius,
                      border: Border.fromBorderSide(border),
                      color: fill,
                    ),
                    child: Padding(
                      padding: insets,
                      child: Center(
                        widthFactor: 1,
                        heightFactor: 1,
                        child: content,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      }
      return MergeSemantics(
        child: Semantics(
          selected: widget.target == null ? null : chosen,
          child: TextButton(
            onPressed: choose,
            style:
                TextButton.styleFrom(
                  minimumSize: const Size.square(50),
                  foregroundColor: palette.textPrimary,
                  animationDuration: context.motion(WtMotion.feedback),
                  backgroundColor: fill,
                  padding: insets,
                  shape: RoundedRectangleBorder(borderRadius: radius),
                ).copyWith(
                  side: WidgetStateProperty.resolveWith((states) {
                    if (states.contains(WidgetState.focused)) {
                      return BorderSide(
                        color: palette.borderFocus,
                        width: WtSize.focus,
                      );
                    }
                    return border;
                  }),
                ),
            child: content,
          ),
        ),
      );
    }

    final emoji = _symbols.putIfAbsent(selected, () {
      final custom = badges.map((badge) => badge.emoji).toSet();
      return packs[selected]!
          .split(' ')
          .where((symbol) => !custom.contains(symbol))
          .toList(growable: false);
    });
    final stickers = selected == 'Stickers';
    final header = Column(
      children: [
        if (!widget.prism)
          Row(
            children: [
              Expanded(
                child: Semantics(
                  header: true,
                  child: Text(
                    widget.target == null
                        ? 'Sticker studio'
                        : 'React to ${widget.target!.authorName}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: context.type.h2,
                  ),
                ),
              ),
              const CloseButton(),
            ],
          ),
        tabs ??
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final name in packs.keys)
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: ChoiceChip(
                        label: Text(name),
                        selected: selected == name,
                        showCheckmark: false,
                        selectedColor: widget.prism
                            ? context.glassAccent
                            : context.palette.accentSoft,
                        padding: widget.prism
                            ? const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 14,
                              )
                            : null,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(Radii.lg),
                        ),
                        labelStyle: context.type.label.copyWith(
                          color: widget.prism
                              ? selected == name
                                    ? context.glassOnAccent
                                    : context.glassInk
                              : selected == name
                              ? palette.accentStrong
                              : palette.textSecondary,
                        ),
                        side: BorderSide(
                          color: selected == name
                              ? context.palette.accentBase
                              : context.palette.borderHairline,
                        ),
                        onSelected: (_) {
                          if (widget.prism) {
                            _selection.value = name;
                          } else {
                            setState(() => _selection.value = name);
                          }
                        },
                      ),
                    ),
                ],
              ),
            ),
        const SizedBox(height: Spacing.s4),
        if (badges.isNotEmpty) ...[
          GlassSurface(
            gradient: palette.panel,
            padding: const EdgeInsets.all(8),
            child: Row(
              children: [
                for (final (index, badge) in badges.indexed)
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.all(2),
                      child: cell(
                        badge.emoji,
                        index: index,
                        Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (_active)
                              SnapshotWidget(
                                autoresize: true,
                                key: ValueKey((
                                  badge,
                                  MediaQuery.devicePixelRatioOf(context),
                                )),
                                controller: _badgeCache ??= SnapshotController()
                                  ..allowSnapshotting = true,
                                child: _BadgeArt(badge, 50),
                              )
                            else
                              _BadgeArt(badge, 50),
                            Text(
                              badge.label,
                              textAlign: TextAlign.center,
                              style: context.type.caption,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: Spacing.s3),
        ],
      ],
    );
    Widget item(int index, double width) {
      if (!stickers) {
        final symbol = emoji[index];
        return cell(
          symbol,
          Text(symbol, style: const TextStyle(fontSize: 26)),
          index: badges.length + index,
          compact: true,
        );
      }
      final reaction = _Reaction.values[index];
      return SizedBox(
        width: width,
        child: cell(
          reaction.emoji,
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              RepaintBoundary(
                child: _Sticker(reaction, size: (width - 12).clamp(48, 76)),
              ),
              Text(
                reaction.label,
                semanticsLabel: widget.target == null
                    ? 'Send ${reaction.label} reaction'
                    : '${reaction.label} reaction',
                style: context.type.label,
              ),
            ],
          ),
          index: index,
          tint: Color(reaction.deep).withValues(alpha: .12),
        ),
      );
    }

    return SafeArea(
      top: false,
      child: LayoutBuilder(
        builder: (context, bounds) {
          final available = (bounds.maxWidth - 32).clamp(0.0, double.infinity);
          final scaler = MediaQuery.textScalerOf(context);
          final gap = stickers ? Spacing.s3 : 5.0;
          final count = stickers ? _Reaction.values.length : emoji.length;
          final columns = stickers
              ? (available < 148
                    ? 1
                    : scaler.scale(14) > 19 || available < 280
                    ? 2
                    : 3)
              : ((available + gap) /
                        (scaler.scale(26).clamp(50, double.infinity) + gap))
                    .floor()
                    .clamp(1, count);
          final width = (available - (columns - 1) * gap) / columns;
          return CustomScrollView(
            primary: false,
            shrinkWrap: true,
            scrollCacheExtent: const ScrollCacheExtent.pixels(24),
            slivers: [
              SliverPadding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                sliver: SliverToBoxAdapter(child: header),
              ),
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
                sliver: SliverList.builder(
                  itemCount: (count / columns).ceil(),
                  itemBuilder: (context, row) => Padding(
                    padding: EdgeInsets.only(
                      top: row == 0
                          ? 0
                          : stickers
                          ? gap
                          : 6,
                    ),
                    child: Wrap(
                      alignment: WrapAlignment.center,
                      spacing: gap,
                      runSpacing: 6,
                      children: [
                        for (
                          var index = row * columns;
                          index < count && index < (row + 1) * columns;
                          index++
                        )
                          item(index, width),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _PackGlide {
  _PackGlide(TickerProvider vsync, {this.tabs = false})
    : animation = AnimationController(
        vsync: vsync,
        duration: Duration(milliseconds: tabs ? 470 : 320),
      )..forward();

  final bool tabs;
  final AnimationController animation;
  final _matrices = List.generate(7, (_) => Matrix4.identity());
  final _samples = List.filled(7, -1.0);
  late final _curves = List.generate(
    7,
    (index) =>
        Interval(index * (tabs ? .065 : .05), 1, curve: Curves.easeOutBack),
  );
  double _direction = 1;

  void restart(bool reverse) {
    _direction = reverse ? -1 : 1;
    _samples.fillRange(0, _samples.length, -1);
    animation.forward(from: 0);
  }

  Matrix4 sample(int index) {
    final slot = index % 7;
    final value = animation.value;
    final matrix = _matrices[slot];
    if (_samples[slot] == value) return matrix;
    _samples[slot] = value;
    final phase = 1 - _curves[slot].transform(value);
    matrix.setIdentity();
    if (phase == 0) return matrix;
    matrix.setEntry(3, 2, -.001);
    if (tabs) {
      return matrix
        ..translateByDouble(0, phase * 7, 0, 1)
        ..rotateX(phase * .095);
    }
    return matrix
      ..translateByDouble(phase * _direction * 14, phase * 5, 0, 1)
      ..rotateY(phase * _direction * .42)
      ..scaleByDouble(1 - phase * .14, 1 - phase * .14, 1, 1);
  }
}

class _PackCell extends SingleChildRenderObjectWidget {
  const _PackCell({
    super.key,
    required this.glide,
    required this.index,
    this.tab = false,
    required super.child,
  });
  final _PackGlide? glide;
  final int index;
  final bool tab;

  @override
  _CellTransform createRenderObject(BuildContext context) =>
      _CellTransform()..configure(this);

  @override
  void updateRenderObject(BuildContext context, _CellTransform renderObject) =>
      renderObject.configure(this);
}

class _CellTransform extends RenderTransform {
  _CellTransform()
    : super(
        transform: Matrix4.identity(),
        alignment: Alignment.center,
        transformHitTests: false,
      );
  _PackGlide? _glide;
  int _index = -1;

  void configure(_PackCell cell) {
    transformHitTests = cell.tab;
    if (_glide == cell.glide && _index == cell.index) return;
    if (attached) _glide?.animation.removeListener(_update);
    _glide = cell.glide;
    _index = cell.index;
    if (attached) {
      _glide?.animation.addListener(_update);
      _update();
    }
  }

  void _update() {
    transform = _glide?.sample(_index) ?? Matrix4.identity();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _glide?.animation.addListener(_update);
    _update();
  }

  @override
  void detach() {
    _glide?.animation.removeListener(_update);
    super.detach();
  }
}

class _PrismPackTab extends StatefulWidget {
  const _PrismPackTab({
    required this.name,
    required this.selection,
    required this.select,
  });
  final String name;
  final ValueNotifier<String> selection;
  final ValueChanged<String> select;

  @override
  State<_PrismPackTab> createState() => _PrismPackTabState();
}

class _PrismPackTabState extends State<_PrismPackTab>
    with SingleTickerProviderStateMixin {
  late bool _selected;
  AnimationController? _indicator;
  bool _active = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _active =
        LivingStage.of(context)?.running == true &&
        TickerMode.valuesOf(context).enabled;
    if (!_active) _indicator?.value = _selected ? 1 : 0;
  }

  @override
  void initState() {
    super.initState();
    _selected = widget.selection.value == widget.name;
    widget.selection.addListener(_changed);
  }

  void _changed() {
    final selected = widget.selection.value == widget.name;
    if (selected == _selected) return;
    if (_active) {
      final indicator = _indicator ??= AnimationController(
        vsync: this,
        value: _selected ? 1 : 0,
      );
      indicator.animateTo(
        selected ? 1 : 0,
        curve: Curves.easeOutCubic,
        duration: PrismTokens.transition,
      );
    }
    setState(() => _selected = selected);
  }

  @override
  void dispose() {
    widget.selection.removeListener(_changed);
    _indicator?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(right: 6, bottom: 6),
    child: CustomPaint(
      foregroundPainter: _PackUnderline(
        _active ? _indicator : null,
        _selected,
        Theme.of(context).colorScheme.onPrimary,
      ),
      child: PrismAction(
        label: widget.name,
        selected: _selected,
        onPressed: () => widget.select(widget.name),
      ),
    ),
  );
}

class _PackUnderline extends CustomPainter {
  _PackUnderline(this.animation, this.selected, this.color)
    : super(repaint: animation);
  final Animation<double>? animation;
  final bool selected;
  final Color color;
  late final _paint = Paint()..color = color;

  @override
  void paint(Canvas canvas, Size size) {
    final width = 24.0 * (animation?.value ?? (selected ? 1.0 : 0.0));
    if (width == 0) return;
    final bounds = Rect.fromCenter(
      center: Offset(size.width / 2, size.height - 4),
      width: width,
      height: 2,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(bounds, const Radius.circular(4)),
      _paint,
    );
  }

  @override
  bool shouldRepaint(_PackUnderline old) =>
      old.animation != animation ||
      old.selected != selected ||
      old.color != color;
}

class _Sticker extends StatelessWidget {
  const _Sticker(this.reaction, {required this.size});

  final _Reaction reaction;
  final double size;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: size,
    child: CustomPaint(painter: _FacePainter(reaction)),
  );
}

class _FacePainter extends CustomPainter {
  const _FacePainter(this.reaction);

  final _Reaction reaction;
  static const _ink = Color(0xff291931);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 100, size.height / 100);
    canvas.translate(50, 52);
    canvas.rotate(reaction.index.isEven ? -0.12 : 0.12);
    final face = Path()
      ..moveTo(0, -39)
      ..cubicTo(25, -39, 41, -16, 41, 7)
      ..cubicTo(41, 29, 24, 38, 0, 38)
      ..cubicTo(-24, 38, -41, 29, -41, 7)
      ..cubicTo(-41, -16, -25, -39, 0, -39);
    if (size.width >= 40) {
      canvas.drawShadow(face, Color(reaction.deep), 3, false);
    }
    canvas.drawPath(
      face,
      Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = size.width < 32 ? 5 : 6,
    );
    canvas.drawPath(
      face,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(-0.28, -0.55),
          radius: 0.78,
          colors: [
            Color(reaction.light),
            Color(reaction.deep),
            Color.lerp(Color(reaction.deep), _ink, .18)!,
          ],
          stops: const [0, .83, 1],
        ).createShader(face.getBounds()),
    );
    final shine = Paint()..color = const Color(0xaaffffff);
    canvas.drawOval(const Rect.fromLTWH(-15, -34, 17, 5), shine);
    final line = Paint()
      ..color = _ink
      ..strokeWidth = 4.5
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke;
    if (reaction == _Reaction.cool) {
      canvas.drawLine(const Offset(-30, -10), const Offset(30, -10), line);
    }
    for (final side in [-1.0, 1.0]) {
      canvas.save();
      canvas.scale(side, 1);
      canvas.drawOval(
        const Rect.fromLTWH(19, 5, 15, 8),
        Paint()..color = const Color(0x66f73c64),
      );
      _drawEye(canvas, line);
      canvas.restore();
    }
    _drawMouth(canvas, line);
    final sparkle = Path()
      ..moveTo(0, -10)
      ..quadraticBezierTo(1, -1, 9, 0)
      ..quadraticBezierTo(1, 1, 0, 10)
      ..quadraticBezierTo(-1, 1, -9, 0)
      ..quadraticBezierTo(-1, -1, 0, -10)
      ..close();
    canvas.translate(34, -30);
    canvas.drawPath(sparkle, Paint()..color = Colors.white);
    canvas.scale(0.65);
    canvas.drawPath(sparkle, Paint()..color = Color(reaction.deep));
    canvas.restore();
  }

  void _drawEye(Canvas canvas, Paint line) {
    final dark = Paint()..color = _ink;
    final white = Paint()..color = Colors.white;
    final eye = Path();
    switch (reaction) {
      case _Reaction.love:
        eye
          ..moveTo(16, 6)
          ..cubicTo(12, 3, 0, -7, 6, -14)
          ..quadraticBezierTo(11, -19, 16, -13)
          ..quadraticBezierTo(21, -19, 26, -14)
          ..cubicTo(32, -7, 20, 3, 16, 6);
        canvas.drawPath(eye, Paint()..color = const Color(0xffbe084b));
        canvas.drawCircle(const Offset(10, -11), 2, white);
      case _Reaction.cool:
        eye
          ..moveTo(3, -11)
          ..lineTo(30, -11)
          ..quadraticBezierTo(31, 5, 17, 5)
          ..quadraticBezierTo(4, 5, 3, -11);
        canvas.drawPath(eye, dark);
        canvas.drawLine(
          const Offset(20, -8),
          const Offset(13, 0),
          white..strokeWidth = 2,
        );
      case _Reaction.wow:
        canvas.drawCircle(const Offset(16, -6), 9, white);
        canvas.drawCircle(const Offset(15, -5), 6, dark);
        canvas.drawCircle(const Offset(17, -8), 2, white);
      case _Reaction.rage:
        canvas.drawCircle(const Offset(15, -3), 5, dark);
        canvas.drawLine(const Offset(6, -3), const Offset(24, -14), line);
      case _Reaction.laugh:
      case _Reaction.cry:
        final crying = reaction == _Reaction.cry;
        eye
          ..moveTo(8, -4)
          ..quadraticBezierTo(16, crying ? 3 : -17, 24, -4);
        canvas.drawPath(eye, line);
        canvas.translate(20, -1);
        if (!crying) canvas.rotate(-0.75);
        final tear = Path()
          ..moveTo(0, 0)
          ..cubicTo(-21, 31, 21, 31, 0, 0);
        canvas.drawPath(tear, Paint()..color = const Color(0xff138aec));
        canvas.drawCircle(const Offset(-2, 15), 2, white);
    }
  }

  void _drawMouth(Canvas canvas, Paint line) {
    final mouth = Path();
    switch (reaction) {
      case _Reaction.wow:
        mouth.addOval(const Rect.fromLTWH(-8, 7, 16, 21));
      case _Reaction.laugh:
      case _Reaction.love:
        mouth
          ..moveTo(-17, 8)
          ..quadraticBezierTo(0, 12, 17, 8)
          ..cubicTo(15, 35, -15, 35, -17, 8);
      case _Reaction.cry:
        mouth
          ..moveTo(-11, 22)
          ..cubicTo(-11, 0, 11, 0, 11, 22)
          ..quadraticBezierTo(0, 19, -11, 22);
      case _Reaction.rage:
      case _Reaction.cool:
        final angry = reaction == _Reaction.rage;
        mouth
          ..moveTo(-10, 16)
          ..quadraticBezierTo(1, angry ? 4 : 25, 10, angry ? 16 : 10);
        canvas.drawPath(mouth, line);
        return;
    }
    canvas.drawPath(mouth, Paint()..color = _ink);
    canvas.save();
    canvas.clipPath(mouth);
    canvas.drawOval(
      const Rect.fromLTWH(-11, 17, 22, 16),
      Paint()..color = const Color(0xffff577e),
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_FacePainter oldDelegate) =>
      oldDelegate.reaction != reaction;
}
