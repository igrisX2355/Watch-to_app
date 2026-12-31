import 'package:flutter/material.dart';

import '../theme/tokens.dart';
import '../theme/text_styles.dart';
import '../models/models.dart';
import '../state/app_state.dart';
import 'avatar.dart';
import '../soul_night/appearance.dart';
import '../soul_night/prism_presence.dart';
import '../soul_night/prism_widgets.dart';
import '../soul_night/living_motion.dart';
import '../soul_night/prism_social_activity.dart';

class VoicePanel extends StatefulWidget {
  const VoicePanel({super.key, required this.room, this.embedded = false});
  final Room room;
  final bool embedded;
  @override
  State<VoicePanel> createState() => _VoicePanelState();
}

class _VoicePanelState extends State<VoicePanel> {
  double _volume = 0.8;
  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final t = context.type;
    final state = AppScope.of(context);
    final prism = context.appearance?.living == true;
    final compact = prism && widget.embedded;
    final me = state.self;
    final muted =
        me?.voiceState == VoiceState.muted ||
        me?.voiceState == VoiceState.deafened;
    final deafened = state.remote
        ? !state.media.speaker
        : me?.voiceState == VoiceState.deafened;

    final canMute = me?.blocked != true && widget.room.allowVoice;
    final mic = Icon(muted ? Icons.mic_off_rounded : Icons.mic_rounded);
    return Column(
      children: [
        if (!widget.embedded)
          Padding(
            padding: const EdgeInsets.fromLTRB(
              Spacing.s5,
              Spacing.s4,
              Spacing.s4,
              Spacing.s3,
            ),
            child: Row(
              children: [
                Text('Voice', style: t.title),
                const Spacer(),
                Icon(Icons.graphic_eq_rounded, size: 18, color: p.signalSync),
              ],
            ),
          ),
        Expanded(
          child: ListView(
            padding: EdgeInsets.all(compact ? 6 : Spacing.s3),
            children: [
              if (state.remote) ...[
                Padding(
                  padding: const EdgeInsets.all(8),
                  child: VoiceMeterRegion(
                    enabled: prism,
                    builder: (context) => Text(
                      state.media.error ??
                          (widget.room.allowVoice
                              ? '${state.media.status} · ${state.media.rtt} ms'
                              : 'Voice disabled by host'),
                      style: t.label.copyWith(
                        color: state.media.error != null
                            ? p.signalDanger
                            : !widget.room.allowVoice
                            ? p.textSecondary
                            : state.media.connected
                            ? p.signalSync
                            : p.signalWarning,
                      ),
                    ),
                  ),
                ),
                Wrap(
                  children: [
                    LivingControl(
                      enabled: widget.room.allowVoice,
                      selected: state.media.connected,
                      child: TextButton(
                        onPressed: !widget.room.allowVoice
                            ? null
                            : state.media.connected
                            ? state.media.stopVoice
                            : state.media.joinVoice,
                        child: Text(
                          state.media.connected ? 'Leave voice' : 'Join voice',
                        ),
                      ),
                    ),
                    if (state.isHost)
                      LivingControl(
                        selected: widget.room.allowVoice,
                        child: TextButton(
                          onPressed: () =>
                              state.setAllowVoice(!widget.room.allowVoice),
                          child: Text(
                            widget.room.allowVoice
                                ? 'End voice for all'
                                : 'Enable voice',
                          ),
                        ),
                      ),
                  ],
                ),
              ],
              if (prism) ...[
                Semantics(
                  liveRegion: true,
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Text(
                      widget.room.allowVoice
                          ? 'Your shared listening space'
                          : 'Voice disabled by host',
                      style: t.label.copyWith(
                        color: Theme.of(context).colorScheme.onSurface,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
              ],
              for (final (index, person) in widget.room.participants.indexed)
                if (prism)
                  LivingEntry(
                    key: ValueKey(person.id),
                    index: index,
                    child: Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: PrismPane(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        child: _voiceTile(context, person),
                      ),
                    ),
                  )
                else
                  _voiceTile(context, person),
              const SizedBox(height: Spacing.s4),
              Container(
                padding: const EdgeInsets.all(Spacing.s4),
                decoration: BoxDecoration(
                  color: p.glassRegular,
                  borderRadius: BorderRadius.circular(Radii.md),
                  border: Border.all(color: p.borderHairline),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          Icons.headset_rounded,
                          size: 16,
                          color: p.signalWarning,
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            'Wearing headphones avoids echo.',
                            style: t.caption,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: Spacing.s3),
                    Row(
                      children: [
                        Icon(
                          deafened
                              ? Icons.volume_off_rounded
                              : Icons.volume_up_rounded,
                          size: 18,
                          color: p.textSecondary,
                        ),
                        Expanded(
                          child: LivingControl(
                            fixed: true,
                            child: Slider(
                              value: _volume,
                              onChanged: (v) {
                                setState(() => _volume = v);
                                if (state.remote) state.media.setVolume(v);
                              },
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        Container(
          padding: EdgeInsets.all(compact ? 6 : Spacing.s3),
          decoration: BoxDecoration(
            color: p.glassThin,
            borderRadius: BorderRadius.circular(Radii.desktopPanel),
          ),
          margin: EdgeInsets.all(compact ? 4 : 8),
          child: Row(
            children: [
              Expanded(
                child: LivingControl(
                  selected: !muted,
                  enabled: canMute,
                  child: TextButton.icon(
                    onPressed: canMute ? state.toggleSelfMute : null,
                    icon: prism
                        ? VoiceMeterRegion(
                            enabled:
                                me != null && livingSpeaker(widget.room, me),
                            builder: (context) => LivingVoiceSignal(
                              speaking:
                                  me != null && livingSpeaker(widget.room, me),
                              level: me?.level ?? 0,
                              child: LivingChange(
                                value: muted,
                                direction: muted ? -1 : 1,
                                child: mic,
                              ),
                            ),
                          )
                        : mic,
                    label: Text(muted ? 'Unmute' : 'Mute'),
                    style: TextButton.styleFrom(
                      minimumSize: const Size(80, 48),
                      shape: const RoundedRectangleBorder(
                        borderRadius: BorderRadius.horizontal(
                          left: Radius.circular(24),
                          right: Radius.circular(10),
                        ),
                      ),
                      backgroundColor: (muted ? p.signalDanger : p.signalSync)
                          .withValues(alpha: .13),
                      foregroundColor: muted ? p.signalDanger : p.signalSync,
                      side: BorderSide(
                        color: (muted ? p.signalDanger : p.signalSync)
                            .withValues(alpha: .48),
                      ),
                      textStyle: t.label,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: Spacing.s2),
              LivingControl(
                selected: deafened,
                child: IconButton(
                  tooltip: deafened ? 'Undeafen' : 'Deafen',
                  onPressed: state.toggleSelfDeafen,
                  style: IconButton.styleFrom(
                    backgroundColor: p.glassRegular,
                    minimumSize: const Size.square(48),
                    shape: const RoundedRectangleBorder(
                      borderRadius: BorderRadius.horizontal(
                        left: Radius.circular(10),
                        right: Radius.circular(24),
                      ),
                    ),
                    foregroundColor: deafened
                        ? p.signalWarning
                        : p.textSecondary,
                  ),
                  icon: LivingChange(
                    value: deafened,
                    direction: deafened ? -1 : 1,
                    child: Icon(
                      deafened
                          ? Icons.headset_off_rounded
                          : Icons.headset_rounded,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _voiceTile(BuildContext context, Participant person) {
    final muted =
        person.voiceState == VoiceState.muted ||
        person.voiceState == VoiceState.deafened;
    final prism = context.appearance?.living == true;
    final speaking = prism
        ? livingSpeaker(widget.room, person)
        : person.speaking;
    final p = context.palette;
    final t = context.type;
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: Spacing.s2,
        vertical: Spacing.s3,
      ),
      child: Row(
        children: [
          if (prism)
            VoiceMeterRegion(
              enabled: speaking,
              builder: (context) => PrismPresence(
                level: person.level,
                name: person.name,
                seed: person.avatarSeed,
                status: person.blocked
                    ? 'Mic locked'
                    : switch (person.voiceState) {
                        VoiceState.connecting => 'Connecting',
                        VoiceState.deafened => 'Deafened',
                        VoiceState.muted => 'Muted',
                        VoiceState.live => speaking ? 'Speaking' : 'In voice',
                      },
                speaking: speaking && !muted && !person.blocked,
              ),
            )
          else
            WtAvatar(
              seed: person.avatarSeed,
              name: person.name,
              size: context.soulNight ? 48 : 35,
              voiceState: person.voiceState,
              speaking: speaking && !muted,
            ),
          const SizedBox(width: Spacing.s3),
          Expanded(child: Text(person.name, style: t.author)),
          LivingChange(
            value: (person.blocked, person.voiceState, speaking),
            child: person.blocked
                ? Icon(
                    Icons.lock_rounded,
                    color: p.signalDanger,
                    size: 18,
                    semanticLabel: 'Mic locked',
                  )
                : switch (person.voiceState) {
                    VoiceState.connecting => Icon(
                      Icons.hourglass_top_rounded,
                      color: p.signalWarning,
                      size: 18,
                      semanticLabel: 'Connecting',
                    ),
                    VoiceState.deafened => Icon(
                      Icons.headset_off_rounded,
                      color: p.signalWarning,
                      size: 18,
                      semanticLabel: 'Deafened',
                    ),
                    VoiceState.muted => Icon(
                      Icons.mic_off_rounded,
                      color: p.signalDanger,
                      size: 18,
                      semanticLabel: 'Muted',
                    ),
                    VoiceState.live =>
                      prism && speaking
                          ? LivingVoiceSignal.equalizer(
                              context,
                              person,
                              size: 20,
                            )
                          : Icon(
                              speaking
                                  ? Icons.graphic_eq_rounded
                                  : Icons.mic_rounded,
                              color: speaking ? p.signalSync : p.textSecondary,
                              size: 18,
                              semanticLabel: speaking ? 'Speaking' : 'In voice',
                            ),
                  },
          ),
        ],
      ),
    );
  }
}
