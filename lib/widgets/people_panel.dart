import 'package:flutter/material.dart';

import '../theme/tokens.dart';
import '../theme/text_styles.dart';
import '../models/models.dart';
import '../state/app_state.dart';
import 'avatar.dart';
import '../soul_night/appearance.dart';
import '../soul_night/living_motion.dart';
import '../soul_night/prism_social_activity.dart';
import 'feedback.dart';
import '../soul_night/prism_presence.dart';
import '../soul_night/prism_widgets.dart';

Future<void> _manage(
  BuildContext context,
  AppState state,
  String id,
  String action,
) async {
  if (action == 'transfer' || action == 'remove') {
    final transfer = action == 'transfer';
    final confirmed = await showDialog<bool>(
      context: context,
      animationStyle: context.appearance?.living == true && context.prismStill
          ? AnimationStyle.noAnimation
          : null,
      builder: (context) => LivingOverlay(
        child: AlertDialog(
          title: Text(
            transfer ? 'Transfer host controls?' : 'Kick participant?',
          ),
          content: Text(
            transfer
                ? 'You will become a member and lose playback and room controls.'
                : 'They will not be able to rejoin this room.',
          ),
          actions: [
            LivingControl(
              child: TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Cancel'),
              ),
            ),
            LivingControl(
              child: FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: Text(transfer ? 'Transfer' : 'Kick'),
              ),
            ),
          ],
        ),
      ),
    );
    if (confirmed != true) return;
  }
  try {
    await state.moderate(id, action);
  } catch (_) {
    if (context.mounted) showWtToast(context, 'Could not update participant');
  }
}

class PeoplePanel extends StatelessWidget {
  const PeoplePanel({super.key, required this.room, this.embedded = false});
  final Room room;
  final bool embedded;
  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final t = context.type;
    final state = AppScope.of(context);
    final host = room.participants.where((e) => e.isHost).toList();
    final others = room.participants.where((e) => !e.isHost).toList();

    return Column(
      children: [
        if (!embedded)
          Padding(
            padding: const EdgeInsets.fromLTRB(
              Spacing.s5,
              Spacing.s4,
              Spacing.s4,
              Spacing.s3,
            ),
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text('People', style: t.title),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 7,
                    vertical: 1,
                  ),
                  decoration: BoxDecoration(
                    color: p.glassRegular,
                    borderRadius: BorderRadius.circular(Radii.pill),
                  ),
                  child: Text('${room.participants.length}', style: t.caption),
                ),
                if (state.canManage)
                  LivingControl(
                    child: TextButton.icon(
                      onPressed: () =>
                          _manage(context, state, state.self!.id, 'mute_all'),
                      icon: Icon(
                        Icons.mic_off_rounded,
                        size: 16,
                        color: p.signalDanger,
                      ),
                      label: Text(
                        'Mute all',
                        style: t.caption.copyWith(color: p.signalDanger),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.symmetric(horizontal: Spacing.s3),
            children: [
              _groupLabel(context, 'HOST', p, t),
              for (final (index, person) in host.indexed)
                LivingEntry(
                  key: ValueKey(person.id),
                  index: index,
                  child: _ParticipantRow(participant: person, room: room),
                ),
              const SizedBox(height: Spacing.s3),
              _groupLabel(context, 'WATCHING · ${others.length}', p, t),
              for (final (index, person) in others.indexed)
                LivingEntry(
                  key: ValueKey(person.id),
                  index: index + host.length,
                  child: _ParticipantRow(participant: person, room: room),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _groupLabel(
    BuildContext context,
    String label,
    WatchtoPalette p,
    WtType t,
  ) => Padding(
    padding: const EdgeInsets.fromLTRB(
      Spacing.s3,
      Spacing.s3,
      Spacing.s3,
      Spacing.s2,
    ),
    child: Text(label, style: t.overline.copyWith(color: p.textTertiary)),
  );
}

class _ParticipantRow extends StatelessWidget {
  const _ParticipantRow({required this.participant, required this.room});
  final Participant participant;
  final Room room;
  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final t = context.type;
    final state = AppScope.of(context);
    final manageable =
        !participant.isHost &&
        (state.isHost || (state.canManage && participant.role != Role.leader));

    final content = Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: p.borderHairline, width: .5)),
      ),
      child: Row(
        children: [
          if (context.appearance?.living == true)
            VoiceMeterRegion(
              enabled: livingSpeaker(room, participant),
              builder: (context) => PrismPresence(
                name: participant.name,
                seed: participant.avatarSeed,
                status: participant.blocked
                    ? 'Mic locked'
                    : _status(context, participant),
                speaking: livingSpeaker(room, participant),
                level: participant.level,
                size: 34,
              ),
            )
          else
            WtAvatar(
              seed: participant.avatarSeed,
              name: participant.name,
              size: context.soulNight ? 44 : 35,
              voiceState: participant.voiceState,
              speaking: participant.speaking,
              isHost: participant.isHost,
            ),
          const SizedBox(width: Spacing.s3),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        participant.name + (participant.isYou ? ' (You)' : ''),
                        style: t.author.copyWith(
                          color: participant.isHost
                              ? p.accentStrong
                              : p.textPrimary,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    if (participant.sync == SyncState.buffering) ...[
                      const SizedBox(width: 6),
                      Icon(
                        Icons.hourglass_top_rounded,
                        size: 13,
                        color: p.signalWarning,
                      ),
                    ],
                  ],
                ),
                Text(
                  [
                    if (participant.isHost) 'Host',
                    if (participant.role == Role.leader) 'Co-leader',
                    if (participant.isHost && room.sharing != 'stopped')
                      'Sharing',
                    if (!participant.online) 'Away',
                    participant.blocked
                        ? 'Mic locked'
                        : _status(context, participant),
                  ].join(' · '),
                  style: t.caption,
                ),
              ],
            ),
          ),
          LivingChange(
            value: (
              participant.voiceState,
              participant.speaking,
              participant.blocked,
            ),
            child: _voiceIcon(context, participant),
          ),
          if (manageable && !participant.isYou)
            LivingControl(
              child: PopupMenuButton<String>(
                popUpAnimationStyle:
                    context.appearance?.living == true && context.prismStill
                    ? AnimationStyle.noAnimation
                    : null,
                icon: Icon(
                  Icons.more_horiz_rounded,
                  size: 18,
                  color: p.textTertiary,
                ),
                color: p.bgOverlay,
                onSelected: (action) =>
                    _manage(context, state, participant.id, action),
                itemBuilder: (context) => [
                  if (state.isHost)
                    _menuItem(
                      context,
                      participant.role == Role.leader ? 'demote' : 'promote',
                      Icons.shield_outlined,
                      participant.role == Role.leader
                          ? 'Make member'
                          : 'Make co-leader',
                    ),
                  if (state.isHost)
                    _menuItem(
                      context,
                      'transfer',
                      Icons.workspace_premium_rounded,
                      'Make host',
                    ),
                  _menuItem(
                    context,
                    participant.blocked ? 'release' : 'mute',
                    Icons.mic_off_rounded,
                    participant.blocked
                        ? 'Allow microphone'
                        : 'Mute microphone',
                  ),
                  _menuItem(
                    context,
                    'remove',
                    Icons.person_remove_rounded,
                    'Kick from room',
                    danger: true,
                  ),
                ],
              ),
            ),
        ],
      ),
    );
    return context.appearance?.living == true
        ? Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: PrismPane(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: content,
            ),
          )
        : content;
  }

  PopupMenuItem<String> _menuItem(
    BuildContext context,
    String value,
    IconData icon,
    String label, {
    bool danger = false,
  }) {
    final p = context.palette;
    final t = context.type;
    final color = danger ? p.signalDanger : p.textPrimary;
    return livingRoomMenuItem(
      context,
      value: value,
      height: WtSize.target,
      index: switch (value) {
        'transfer' => 1,
        'mute' || 'release' => 2,
        'remove' => 3,
        _ => 0,
      },
      child: Row(
        children: [
          Icon(icon, size: 18, color: color),
          const SizedBox(width: Spacing.s3),
          Flexible(
            child: Text(label, style: t.body.copyWith(color: color)),
          ),
        ],
      ),
    );
  }

  String _status(BuildContext context, Participant p) {
    switch (p.voiceState) {
      case VoiceState.live:
        final speaking = context.appearance?.living == true
            ? livingSpeaker(room, p)
            : p.speaking;
        return speaking ? 'Speaking' : 'In voice';
      case VoiceState.muted:
        return 'Muted';
      case VoiceState.deafened:
        return 'Deafened';
      case VoiceState.connecting:
        return 'Connecting…';
    }
  }

  Widget _voiceIcon(BuildContext context, Participant p) {
    final palette = context.palette;
    final prism = context.appearance?.living == true;
    if (prism && p.blocked) {
      return Icon(Icons.lock_rounded, size: 16, color: palette.signalDanger);
    }
    if (p.voiceState == VoiceState.deafened) {
      return Icon(
        Icons.volume_off_rounded,
        size: 16,
        color: palette.textTertiary,
      );
    }
    if (p.voiceState == VoiceState.muted) {
      return Icon(Icons.mic_off_rounded, size: 16, color: palette.signalDanger);
    }
    if (prism ? livingSpeaker(room, p) : p.speaking) {
      if (prism) return LivingVoiceSignal.equalizer(context, p, size: 18);
      return Icon(
        Icons.graphic_eq_rounded,
        size: 16,
        color: palette.signalSync,
      );
    }
    return Icon(Icons.mic_rounded, size: 16, color: palette.textTertiary);
  }
}
