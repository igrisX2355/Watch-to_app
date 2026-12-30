import 'package:flutter/material.dart';

import '../models/models.dart';
import '../soul_night/appearance.dart';
import '../soul_night/souls.dart';
import '../soul_night/nightscape_world.dart';
import '../theme/tokens.dart';
import '../theme/text_styles.dart';

class WtAvatar extends StatelessWidget {
  const WtAvatar({
    super.key,
    required this.seed,
    required this.name,
    this.size = 36,
    this.voiceState,
    this.speaking = false,
    this.isHost = false,
    this.showRing = true,
  });

  final String seed;
  final String name;
  final double size;
  final VoiceState? voiceState;
  final bool speaking;
  final bool isHost;
  final bool showRing;

  Color? _ringColor(WatchtoPalette p) {
    if (!showRing) return null;
    if (voiceState == VoiceState.deafened) return p.textTertiary;
    if (voiceState == VoiceState.muted) {
      return p.signalDanger.withValues(alpha: 0.8);
    }
    if (voiceState == VoiceState.connecting) return p.signalWarning;
    if (speaking) return p.signalSync;
    return p.borderHairline;
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final colors = avatarGradient(seed);
    final ring = _ringColor(p);
    final ringWidth = speaking ? 2.5 : 1.5;

    Widget core = context.nightscape
        ? NightscapeSoul(identity: seed.isEmpty ? name : seed, size: size, speaking: speaking)
        : context.soulNight
        ? SoulAvatar(
            Soul.fromSeed(seed, name),
            size: size,
            animate: speaking || size >= 44,
            speaking: speaking,
          )
        : Container(
            width: size,
            height: size,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  colors.first,
                  Color.lerp(colors.last, const Color(0xff1b103d), .46)!,
                ],
              ),
            ),
            alignment: Alignment.center,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                initials(name),
                style: TextStyle(
                  color: Colors.white,
                  fontSize: size * 0.38,
                  shadows: const [Shadow(color: Colors.black54, blurRadius: 4)],
                  fontWeight: FontWeight.w600,
                  height: 1,
                ),
              ),
            ),
          );

    if (ring != null) {
      core = AnimatedContainer(
        duration: context.motion(WtMotion.fast),
        padding: EdgeInsets.all(3.5 - ringWidth),
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: speaking
              ? p.signalSync.withValues(alpha: 0.16)
              : Colors.transparent,
          border: Border.all(color: ring, width: ringWidth),
        ),
        child: core,
      );
    }

    if (isHost) {
      core = Stack(
        clipBehavior: Clip.none,
        children: [
          core,
          Positioned(
            right: -2,
            top: -2,
            child: Container(
              padding: const EdgeInsets.all(2),
              decoration: BoxDecoration(
                color: p.signalWarning,
                shape: BoxShape.circle,
                border: Border.all(color: p.bgBase, width: 1.5),
              ),
              child: Icon(
                Icons.workspace_premium_rounded,
                size: size * 0.3,
                color: p.isDark ? p.bgBase : Colors.white,
              ),
            ),
          ),
        ],
      );
    }

    return Semantics(label: name, image: true, child: core);
  }
}

class AvatarStack extends StatelessWidget {
  const AvatarStack({
    super.key,
    required this.participants,
    this.size = 28,
    this.max = 4,
  });
  final List<Participant> participants;
  final double size;
  final int max;
  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final t = context.type;
    final shown = participants.take(max).toList();
    final extra = participants.length - shown.length;
    final double stackWidth = shown.isEmpty
        ? size
        : (shown.length - 1) * (size * 0.66) +
              size +
              (extra > 0 ? size * 0.66 : 0) +
              4;
    return SizedBox(
      width: stackWidth,
      height: size + 6,
      child: Stack(
        children: [
          for (var i = 0; i < shown.length; i++)
            Positioned(
              left: i * (size * 0.66),
              child: Container(
                padding: const EdgeInsets.all(1.5),
                decoration: BoxDecoration(
                  color:
                      shown[i].speaking &&
                          shown[i].voiceState == VoiceState.live
                      ? p.signalSync
                      : p.bgRaised,
                  shape: BoxShape.circle,
                ),
                child: WtAvatar(
                  seed: shown[i].avatarSeed,
                  name: shown[i].name,
                  size: size,
                  showRing: false,
                ),
              ),
            ),
          if (extra > 0)
            Positioned(
              left: shown.length * (size * 0.66),
              child: Container(
                width: size + 3,
                height: size + 3,
                decoration: BoxDecoration(
                  color: p.frost,
                  shape: BoxShape.circle,
                  border: Border.all(color: p.borderHairline),
                ),
                alignment: Alignment.center,
                child: Text(
                  '+$extra',
                  style: t.caption.copyWith(
                    color: p.textSecondary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class StatusDot extends StatelessWidget {
  const StatusDot({
    super.key,
    required this.color,
    this.size = 8,
    this.glow = false,
  });
  final Color color;
  final double size;
  final bool glow;
  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: color,
        shape: BoxShape.circle,
        boxShadow: glow
            ? [BoxShadow(color: color.withValues(alpha: 0.6), blurRadius: size)]
            : null,
      ),
    );
  }
}
