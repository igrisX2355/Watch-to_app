import 'package:flutter/material.dart';

import '../models/models.dart';
import '../state/app_state.dart';
import '../theme/text_styles.dart';
import '../theme/tokens.dart';
import 'glass_surface.dart';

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
                border: Border.all(color: Colors.white70, width: size * .024),
                boxShadow: [
                  BoxShadow(
                    color: light.withValues(alpha: .38),
                    blurRadius: size * .21,
                  ),
                ],
              ),
            ),
          ),
          Icon(
            badge.icon,
            color: Colors.white,
            size: size * .44,
            shadows: [
              Shadow(
                color: deep,
                blurRadius: size * .12,
                offset: Offset(0, size * .045),
              ),
            ],
          ),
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
  final room = AppScope.of(context).activeRoom;
  if (room == null) return false;
  final choice = await showModalBottomSheet<String>(
    context: context,
    useSafeArea: true,
    isScrollControlled: true,
    showDragHandle: true,
    backgroundColor: context.palette.bgOverlay,
    sheetAnimationStyle: context.sheetMotion,
    builder: (context) => _ReactionPicker(target: target),
  );
  if (choice == null || !context.mounted) return false;
  final state = AppScope.of(context);
  if (state.activeRoom != room) return false;
  if (target == null) {
    state.sendMessage(choice, replyTo: replyTo);
  } else {
    state.toggleReaction(target, choice);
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
  const _ReactionPicker({this.target});
  final ChatMessage? target;

  @override
  State<_ReactionPicker> createState() => _ReactionPickerState();
}

class _ReactionPickerState extends State<_ReactionPicker> {
  static const packs = {
    'Stickers': '',
    'Cinema': '🍿 🎥 🎬 🎞️ 🎟️ 🏆 👏 🤌 🔥 👀 💯 😱 🤯 🫣 🥱 💀 🎭 📽️',
    'Desi': '🪔 🪷 🦚 🪈 🥁 🛺 🏏 🥭 🫓 🍛 ☕ 🙏 🧿 💃 🕺 🧡 🤍 💚',
    'Afterglow': '💖 💜 🫶 🥹 💌 🦋 🌙 ⭐ 🌸 💫 🧸 💗 🥰 😘 💘 ❤️‍🔥 🌹 💞',
    'Chaos': '🤡 🫠 🥴 🫡 👽 👾 🛸 ⚡ 🧨 🫨 🤪 😵‍💫 👻 🥶 🗿 😈 🤨 🤣',
  };
  String selected = 'Stickers';

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final badges = _Badge.values.where((badge) => badge.pack == selected);
    final custom = badges.map((badge) => badge.emoji).toSet();
    final reacted = widget.target?.reactions;
    final viewer = AppScope.of(context).self?.id ?? 'you';
    final emoji = packs[selected]!
        .split(' ')
        .where((emoji) => !custom.contains(emoji));
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
        child: Column(
          children: [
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
                      style: context.type.h3,
                    ),
                  ),
                ),
                const CloseButton(),
              ],
            ),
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
                        selectedColor: context.palette.accentSoft,
                        side: BorderSide(
                          color: selected == name
                              ? context.palette.accentBase
                              : context.palette.borderHairline,
                        ),
                        onSelected: (_) => setState(() => selected = name),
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
                    for (final badge in badges)
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.all(2),
                          child: TextButton(
                            onPressed: () =>
                                Navigator.pop(context, badge.emoji),
                            style: TextButton.styleFrom(
                              padding: const EdgeInsets.symmetric(
                                vertical: 8,
                                horizontal: 2,
                              ),
                              backgroundColor:
                                  reacted?[badge.emoji]?.contains(viewer) ==
                                      true
                                  ? palette.accentSoft
                                  : palette.glassThin,
                              foregroundColor: palette.textPrimary,
                            ),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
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
            if (selected != 'Stickers')
              Wrap(
                alignment: WrapAlignment.center,
                spacing: 5,
                runSpacing: 6,
                children: [
                  for (final symbol in emoji)
                    TextButton(
                      style: TextButton.styleFrom(
                        minimumSize: const Size.square(50),
                        backgroundColor:
                            reacted?[symbol]?.contains(viewer) == true
                            ? palette.accentSoft
                            : palette.glassRegular,
                        padding: EdgeInsets.zero,
                      ),
                      onPressed: () => Navigator.pop(context, symbol),
                      child: Text(symbol, style: const TextStyle(fontSize: 26)),
                    ),
                ],
              )
            else
              Wrap(
                alignment: WrapAlignment.center,
                spacing: Spacing.s3,
                runSpacing: Spacing.s3,
                children: [
                  for (final reaction in _Reaction.values)
                    TextButton(
                      onPressed: () => Navigator.pop(context, reaction.emoji),
                      style: TextButton.styleFrom(
                        padding: const EdgeInsets.all(Spacing.s3),
                        backgroundColor: Color(reaction.deep)
                            .withValues(alpha: .14),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(Radii.lg),
                        ),
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          _Sticker(reaction, size: 72),
                          Text(
                            reaction.label,
                            semanticsLabel: 'Send ${reaction.label} reaction',
                            style: context.type.label,
                          ),
                        ],
                      ),
                    ),
                ],
              ),
          ],
        ),
      ),
    );
  }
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
    canvas.drawShadow(face, Color(reaction.deep), 5, false);
    canvas.drawPath(
      face,
      Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 7,
    );
    canvas.drawPath(
      face,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(-0.28, -0.55),
          radius: 0.78,
          colors: [Color(reaction.light), Color(reaction.deep)],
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
