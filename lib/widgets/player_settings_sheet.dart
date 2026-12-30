import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../theme/tokens.dart';
import '../theme/text_styles.dart';
import '../models/models.dart';
import '../state/app_state.dart';
import '../utils/utils.dart' show isWindowsDesktop;
import 'inputs.dart';
import 'panel_sheet.dart';
import 'share_stage.dart';
import '../soul_night/themes.dart';
import '../soul_night/living_motion.dart';

Future<void> showPlayerSettings(BuildContext context) async {
  final share = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    sheetAnimationStyle: context.sheetMotion,
    backgroundColor: Colors.transparent,
    builder: (c) => const _PlayerSettingsSheet(),
  );
  if (share == true && context.mounted)
    await startScreen(context, AppScope.of(context));
}

class _PlayerSettingsSheet extends StatefulWidget {
  const _PlayerSettingsSheet();
  @override
  State<_PlayerSettingsSheet> createState() => _PlayerSettingsSheetState();
}

class _PlayerSettingsSheetState extends State<_PlayerSettingsSheet> {
  bool _stats = false;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final p = context.palette;
    final t = context.type;
    final room = state.activeRoom;
    if (room == null) return const SizedBox.shrink();
    final host = state.isHost;
    final engine = defaultTargetPlatform == TargetPlatform.android
        ? 'Media3 (ExoPlayer)'
        : isWindowsDesktop
        ? 'Native player'
        : 'libmpv (media_kit)';

    return AnimatedBuilder(
      animation: state,
      builder: (context, _) {
        final room = state.activeRoom;
        if (room == null) return const SizedBox.shrink();
        return PanelSheet(
          icon: Icons.tune_rounded,
          title: 'Player',
          subtitle: host
              ? 'You control playback for the room'
              : 'Personal to you · ${room.host?.name ?? 'host'} controls playback',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const ThemeEntry(room: true),
              if (isWindowsDesktop) ...[
                _label(context, 'HARDWARE ACCELERATION'),
                _chipWrap<String>(
                  context,
                  items: [
                    for (final mode in AppState.accelerationModes.entries)
                      (mode.key, mode.value),
                  ],
                  selected: state.acceleration,
                  onPick: state.setAcceleration,
                ),
                _hint(
                  context,
                  'Compatibility uses software decoding and display. Try it for blocky or missing video.',
                ),
              ],
              if (state.canShareScreen)
                LivingControl(
                  card: true,
                  child: ListTile(
                    leading: const Icon(Icons.screen_share_outlined),
                    title: const Text('Share screen'),
                    onTap: () => Navigator.pop(context, true),
                  ),
                ),
              _label(context, 'PLAYBACK SPEED'),
              _chips(
                context,
                items: kPlaybackSpeeds
                    .map((s) => (s, '${_fmtSpeed(s)}×'))
                    .toList(),
                selected: room.rate,
                enabled: host && (!isWindowsDesktop || !room.video.isLive),
                onPick: (s) => state.setPlaybackRate(s),
              ),
              if (!host)
                _hint(
                  context,
                  'Only the host can change the speed — everyone stays in sync.',
                ),
              const SizedBox(height: Spacing.s5),
              _label(context, 'QUALITY'),
              _chipWrap(
                context,
                items:
                    (room.availableQualities.isNotEmpty
                            ? room.availableQualities
                            : const ['Auto'])
                        .map((q) => (q, q))
                        .toList(),
                selected: room.quality,
                onPick: (q) => state.setQuality(q),
              ),
              ListenableBuilder(
                listenable: state.playbackProgress,
                builder: (context, _) {
                  final stats = state.videoStats;
                  final cap = int.tryParse(room.quality.split('p').first);
                  if (stats == null ||
                      cap == null ||
                      (stats.height >= cap && stats.width >= cap)) {
                    return const SizedBox.shrink();
                  }
                  return Text(
                    'Playing ${stats.width} × ${stats.height} · ${room.quality} requested',
                    style: t.caption,
                  );
                },
              ),
              const SizedBox(height: Spacing.s5),
              _label(context, 'SOURCE'),
              Text(
                '${room.video.fromYouTube ? 'YouTube' : 'Direct stream'} · $engine',
                style: t.caption,
              ),
              const SizedBox(height: Spacing.s5),
              _label(context, 'EXPERIENCE'),
              _toggleRow(
                context,
                'Force fullscreen',
                state.forceFullscreen,
                state.setForceFullscreen,
                enabled: true,
              ),
              Text(
                'Zoom to fill the screen. Edges may be cropped.',
                style: t.caption,
              ),
              Divider(color: p.borderHairline, height: Spacing.s5),
              _toggleRow(
                context,
                'Captions',
                room.captionsOn,
                (_) => state.toggleCaptions(),
                enabled: !isWindowsDesktop,
              ),
              Divider(color: p.borderHairline, height: Spacing.s5),
              _toggleRow(
                context,
                'Loop video',
                room.loopEnabled,
                (_) => state.toggleLoop(),
                enabled: host,
              ),
              Divider(color: p.borderHairline, height: Spacing.s5),
              Row(
                children: [
                  Icon(
                    room.volume <= 0
                        ? Icons.volume_off_rounded
                        : Icons.volume_up_rounded,
                    size: 20,
                    color: p.textSecondary,
                  ),
                  const SizedBox(width: Spacing.s3),
                  Expanded(
                    child: LivingControl(
                      fixed: true,
                      child: Slider(
                        value: room.volume,
                        onChanged: state.setPlayerVolume,
                      ),
                    ),
                  ),
                  SizedBox(
                    width: 42,
                    child: Text(
                      '${(room.volume * 100).round()}%',
                      style: t.mono.copyWith(color: p.textSecondary),
                      textAlign: TextAlign.right,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: Spacing.s4),
              LivingControl(
                card: true,
                selected: _stats,
                child: GestureDetector(
                  onTap: () => setState(() => _stats = !_stats),
                  behavior: HitTestBehavior.opaque,
                  child: Row(
                    children: [
                      Icon(
                        _stats
                            ? Icons.expand_less_rounded
                            : Icons.expand_more_rounded,
                        size: 18,
                        color: p.textTertiary,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        'Stats for nerds',
                        style: t.label.copyWith(color: p.textSecondary),
                      ),
                    ],
                  ),
                ),
              ),
              AnimatedCrossFade(
                firstChild: const SizedBox(width: double.infinity),
                secondChild: Padding(
                  padding: const EdgeInsets.only(top: Spacing.s3),
                  child: Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(Spacing.s4),
                    decoration: BoxDecoration(
                      color: p.bgRaised,
                      borderRadius: BorderRadius.circular(Radii.md),
                      border: Border.all(color: p.borderHairline),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _statLine(context, 'Quality preference', room.quality),
                        _statLine(context, 'Source', engine),
                        ListenableBuilder(
                          listenable: state.playbackProgress,
                          builder: (context, _) {
                            final stats = state.videoStats;
                            return Column(
                              children: [
                                if (stats != null) ...[
                                  _statLine(
                                    context,
                                    'Video',
                                    '${stats.width} × ${stats.height}',
                                  ),
                                  if (stats.fps > 0)
                                    _statLine(
                                      context,
                                      'Source FPS',
                                      stats.fps.toStringAsFixed(2),
                                    ),
                                  if (stats.codec != null)
                                    _statLine(context, 'Codec', stats.codec!),
                                  if (stats.rendered >= 0)
                                    _statLine(
                                      context,
                                      'Rendered frames',
                                      '${stats.rendered}',
                                    ),
                                  _statLine(
                                    context,
                                    'Dropped frames',
                                    '${stats.dropped}',
                                  ),
                                ],
                                if (isWindowsDesktop) ...[
                                  for (final metric
                                      in state.desktopStats.entries)
                                    _statLine(
                                      context,
                                      metric.key,
                                      metric.value,
                                    ),
                                  if (state.playbackHistory.isNotEmpty)
                                    _statLine(
                                      context,
                                      'State',
                                      state.playbackHistory.last,
                                    ),
                                ],
                                if (isWindowsDesktop && !room.video.isLive)
                                  _statLine(
                                    context,
                                    'Buffered ahead',
                                    '${(state.bufferedUntilSec - room.positionSec).clamp(0, 86400)}s',
                                  ),
                                _statLine(
                                  context,
                                  'Position',
                                  '${room.positionSec}s · ${_fmtSpeed(room.rate)}×',
                                ),
                              ],
                            );
                          },
                        ),
                      ],
                    ),
                  ),
                ),
                crossFadeState: _stats
                    ? CrossFadeState.showSecond
                    : CrossFadeState.showFirst,
                duration: context.motion(),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _statLine(BuildContext context, String k, String v) {
    final t = context.type;
    final p = context.palette;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          SizedBox(
            width: 96,
            child: Text(k, style: t.caption.copyWith(color: p.textTertiary)),
          ),
          Expanded(
            child: Text(
              v,
              style: t.mono.copyWith(color: p.textPrimary, fontSize: 12),
            ),
          ),
        ],
      ),
    );
  }

  Widget _chips(
    BuildContext context, {
    required List<(double, String)> items,
    required double selected,
    required bool enabled,
    required ValueChanged<double> onPick,
  }) {
    return _chipWrap<double>(
      context,
      items: items,
      selected: selected,
      enabled: enabled,
      onPick: onPick,
    );
  }

  Widget _chipWrap<T>(
    BuildContext context, {
    required List<(T, String)> items,
    required T selected,
    bool enabled = true,
    required ValueChanged<T> onPick,
  }) {
    return WtSegmented<T>(
      value: selected,
      options: items,
      onChanged: enabled ? onPick : null,
    );
  }

  Widget _toggleRow(
    BuildContext context,
    String label,
    bool value,
    ValueChanged<bool> onChanged, {
    bool enabled = true,
  }) {
    final p = context.palette;
    final t = context.type;
    return Opacity(
      opacity: enabled ? 1 : 0.72,
      child: Row(
        children: [
          Expanded(
            child: Text(label, style: t.body.copyWith(color: p.textPrimary)),
          ),
          WtSwitch(value: value, onChanged: enabled ? onChanged : null),
        ],
      ),
    );
  }

  Widget _hint(BuildContext context, String s) => Padding(
    padding: const EdgeInsets.only(top: Spacing.s2),
    child: Row(
      children: [
        Icon(
          Icons.lock_outline_rounded,
          size: 13,
          color: context.palette.textTertiary,
        ),
        const SizedBox(width: 5),
        Expanded(
          child: Text(
            s,
            style: context.type.caption.copyWith(
              color: context.palette.textTertiary,
            ),
          ),
        ),
      ],
    ),
  );

  Widget _label(BuildContext context, String s) => Padding(
    padding: const EdgeInsets.only(bottom: Spacing.s3, top: Spacing.s2),
    child: Text(
      s,
      style: context.type.overline.copyWith(
        color: context.palette.accentStrong,
      ),
    ),
  );

  static String _fmtSpeed(double s) {
    final v = s == s.roundToDouble() ? s.toStringAsFixed(1) : s.toString();
    return v;
  }
}
