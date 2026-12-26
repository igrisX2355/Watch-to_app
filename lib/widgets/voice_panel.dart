import 'package:flutter/material.dart';

import '../theme/tokens.dart';
import '../theme/text_styles.dart';
import '../models/models.dart';
import '../state/app_state.dart';
import 'avatar.dart';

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
    final me = state.self;
    final muted =
        me?.voiceState == VoiceState.muted ||
        me?.voiceState == VoiceState.deafened;
    final deafened = state.remote ? !state.media.speaker : me?.voiceState == VoiceState.deafened;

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
            padding: const EdgeInsets.all(Spacing.s3),
            children: [
              if(state.remote)...[
                Text(state.media.error??(widget.room.allowVoice?'${state.media.status} · ${state.media.rtt} ms':'Voice disabled by host')),
                Wrap(children:[
                  TextButton(onPressed:!widget.room.allowVoice?null:state.media.connected?state.media.stopVoice:state.media.joinVoice,child:Text(state.media.connected?'Leave voice':'Join voice')),
                  if(state.isHost)TextButton(onPressed:()=>state.setAllowVoice(!widget.room.allowVoice),child:Text(widget.room.allowVoice?'End voice for all':'Enable voice')),
                ]),
              ],
              for (final person in widget.room.participants)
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
                          child: Slider(
                            value: _volume,
                            onChanged: (v) {setState(() => _volume = v);if(state.remote)state.media.setVolume(v);},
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
          padding: const EdgeInsets.all(Spacing.s3),
          decoration: BoxDecoration(
            border: Border(top: BorderSide(color: p.borderHairline)),
          ),
          child: Row(
            children: [
              Expanded(
                child: TextButton.icon(
                  onPressed: me?.blocked==true || !widget.room.allowVoice?null:state.toggleSelfMute,
                  icon: Icon(muted ? Icons.mic_off_rounded : Icons.mic_rounded),
                  label: Text(muted ? 'Unmute' : 'Mute'),
                  style: TextButton.styleFrom(
                    minimumSize: const Size(80, 46),
                    backgroundColor: (muted ? p.signalDanger : p.signalSync)
                        .withValues(alpha: .13),
                    foregroundColor: muted ? p.signalDanger : p.signalSync,
                    side: BorderSide(
                      color: (muted ? p.signalDanger : p.signalSync).withValues(
                        alpha: .48,
                      ),
                    ),
                    textStyle: t.label,
                  ),
                ),
              ),
              const SizedBox(width: Spacing.s2),
              IconButton(
                tooltip: deafened ? 'Undeafen' : 'Deafen',
                onPressed: state.toggleSelfDeafen,
                style: IconButton.styleFrom(
                  backgroundColor: p.glassRegular,
                  foregroundColor: deafened ? p.signalWarning : p.textSecondary,
                ),
                icon: Icon(
                  deafened ? Icons.headset_off_rounded : Icons.headset_rounded,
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
    final speaking = person.speaking;
    final p = context.palette;
    final t = context.type;
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: Spacing.s2,
        vertical: Spacing.s3,
      ),
      child: Row(
        children: [
          WtAvatar(
            seed: person.avatarSeed,
            name: person.name,
            size: 36,
            voiceState: person.voiceState,
            speaking: speaking && !muted,
          ),
          const SizedBox(width: Spacing.s3),
          Expanded(
            child: Text(
              person.name,
              style: t.label.copyWith(color: p.textPrimary),
            ),
          ),
          if (speaking && !muted)
            Icon(Icons.graphic_eq_rounded, size: 18, color: p.signalSync),
          if (muted)
            Icon(Icons.mic_off_rounded, size: 16, color: p.signalDanger),
        ],
      ),
    );
  }
}
