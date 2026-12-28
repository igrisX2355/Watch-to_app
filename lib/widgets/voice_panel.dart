import 'package:flutter/material.dart';

import '../theme/tokens.dart';
import '../theme/text_styles.dart';
import '../models/models.dart';
import '../state/app_state.dart';
import '../utils/utils.dart' show isWindowsDesktop;
import 'avatar.dart';
import '../soul_night/appearance.dart';

class VoicePanel extends StatefulWidget {
  const VoicePanel({super.key, required this.room, this.embedded = false});
  final Room room;
  final bool embedded;
  @override
  State<VoicePanel> createState() => _VoicePanelState();
}

class _VoicePanelState extends State<VoicePanel> {
  double _volume = 0.8;
  Widget _devices(AppState state, bool mic) {
    final media = state.media;
    final selected = mic ? media.input : media.output;
    return PopupMenuButton<String>(
      initialValue: selected ?? '',
      onSelected: (value) => media.selectDevice(microphone: mic, name: value.isEmpty ? null : value),
      itemBuilder: (_) {
        final names = (media.devices()[mic ? 'inputs' : 'outputs'] as List? ?? const []).whereType<String>().toSet();
        return [
          const PopupMenuItem(value: '', child: Text('System default')),
          for (final name in names) PopupMenuItem(value: name, child: Text(name)),
        ];
      },
      child: ListTile(
        leading: Icon(mic ? Icons.mic_outlined : Icons.volume_up_outlined),
        title: Text(mic ? 'Voice microphone' : 'Voice output'),
        subtitle: Text(selected ?? 'System default', overflow: TextOverflow.ellipsis),
        trailing: const Icon(Icons.arrow_drop_down),
      ),
    );
  }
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
                Padding(
                  padding: const EdgeInsets.all(8),
                  child: Text(
                    state.media.error ?? (widget.room.allowVoice ? '${state.media.status} · ${state.media.rtt} ms' : 'Voice disabled by host'),
                    style: t.label.copyWith(color: state.media.error != null ? p.signalDanger : !widget.room.allowVoice ? p.textSecondary : state.media.connected ? p.signalSync : p.signalWarning),
                  ),
                ),
                Wrap(children:[
                  TextButton(onPressed:!widget.room.allowVoice?null:state.media.voiceJoined?state.media.stopVoice:state.media.joinVoice,child:Text(state.media.voiceJoined?'Leave voice':'Join voice')),
                  if(state.isHost)TextButton(onPressed:()=>state.setAllowVoice(!widget.room.allowVoice),child:Text(widget.room.allowVoice?'End voice for all':'Enable voice')),
                ]),
                if(isWindowsDesktop)...[_devices(state,true),_devices(state,false)],
                if(state.media.routes.isNotEmpty)Wrap(spacing:6,children:[
                  for(final route in state.media.routes)ChoiceChip(
                    label:Text(route),selected:route==state.media.route,
                    onSelected:(_)=>state.media.selectRoute(route),
                  ),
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
          decoration: BoxDecoration(color: p.glassThin, borderRadius: BorderRadius.circular(Radii.desktopPanel)),
          margin: const EdgeInsets.all(8),
          child: Row(
            children: [
              Expanded(
                child: TextButton.icon(
                  onPressed: me?.blocked==true || !widget.room.allowVoice?null:state.toggleSelfMute,
                  icon: Icon(muted ? Icons.mic_off_rounded : Icons.mic_rounded),
                  label: Text(muted ? 'Unmute' : 'Mute'),
                  style: TextButton.styleFrom(
                    minimumSize: const Size(80, 48),
                    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.horizontal(left: Radius.circular(24), right: Radius.circular(10))),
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
                  minimumSize: const Size.square(48),
                  shape: const RoundedRectangleBorder(borderRadius: BorderRadius.horizontal(left: Radius.circular(10), right: Radius.circular(24))),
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
            size: context.soulNight ? 48 : 35,
            voiceState: person.voiceState,
            speaking: speaking && !muted,
          ),
          const SizedBox(width: Spacing.s3),
          Expanded(
            child: Text(
              person.name,
              style: t.author,
            ),
          ),
          if (person.blocked)
            Icon(Icons.lock_rounded, color: p.signalDanger, size: 18, semanticLabel: 'Mic locked')
          else switch (person.voiceState) {
            VoiceState.connecting => Icon(Icons.hourglass_top_rounded, color: p.signalWarning, size: 18, semanticLabel: 'Connecting'),
            VoiceState.deafened => Icon(Icons.headset_off_rounded, color: p.signalWarning, size: 18, semanticLabel: 'Deafened'),
            VoiceState.muted => Icon(Icons.mic_off_rounded, color: p.signalDanger, size: 18, semanticLabel: 'Muted'),
            VoiceState.live => Icon(speaking ? Icons.graphic_eq_rounded : Icons.mic_rounded, color: speaking ? p.signalSync : p.textSecondary, size: 18, semanticLabel: speaking ? 'Speaking' : 'In voice'),
          },
        ],
      ),
    );
  }
}
