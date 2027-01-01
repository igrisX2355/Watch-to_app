import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/tokens.dart';
import '../theme/text_styles.dart';
import '../models/models.dart';
import '../state/app_state.dart';
import '../utils/utils.dart' show parseRoomInvite;
import 'feedback.dart';
import 'inputs.dart';
import 'panel_sheet.dart';
import 'buttons.dart';
import '../soul_night/appearance.dart';
import '../soul_night/living_motion.dart';
import '../soul_night/themes.dart';

Future<void> copyRoomInvite(
  BuildContext context,
  String code, {
  bool link = false,
}) async {
  final text = link ? 'https://watchto.app/r/$code' : code;
  try {
    await Clipboard.setData(ClipboardData(text: text));
  } catch (_) {
    if (context.mounted) {
      showWtToast(context, 'Could not copy invite', icon: Icons.error_outline);
    }
    return;
  }
  if (context.mounted) {
    showWtToast(context, link ? 'Invite link copied' : 'Room code copied');
  }
}

Future<void> showRoomSettings(BuildContext context, Room room) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    sheetAnimationStyle: context.sheetMotion,
    backgroundColor: Colors.transparent,
    builder: (context) => AppUpdates(
      select: (state) {
        final room = state.activeRoom;
        return (
          room,
          state.isHost,
          state.remote,
          state.solo,
          state.backendReady,
          room?.code,
          room?.name,
          room?.locked,
          room?.allowVoice,
          room?.preserveHistory,
          room?.participants.length,
        );
      },
      child: const LivingOverlay(child: _RoomSettingsSheet()),
    ),
  );
}

class _RoomSettingsSheet extends StatelessWidget {
  const _RoomSettingsSheet();

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final p = context.palette;
    final t = context.type;
    final room = state.activeRoom;
    if (room == null) return const SizedBox.shrink();
    final host = state.isHost;
    final code = state.remote
        ? parseRoomInvite(room.code)
        : !state.backendReady && !state.solo
        ? room.code
        : null;

    return PanelSheet(
      icon: Icons.meeting_room_outlined,
      title: host ? 'Room settings' : 'Room info',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const ThemeEntry(room: true),
          _label(context, 'ROOM'),
          _row(
            context,
            0,
            'Room name',
            Flexible(
              flex: 2,
              child: Text(
                room.name,
                style: t.body.copyWith(color: p.textPrimary),
                textAlign: TextAlign.end,
              ),
            ),
          ),
          const SizedBox(height: Spacing.s3),
          if (code != null)
            _row(
              context,
              1,
              state.remote ? 'Code' : 'Local code',
              Flexible(
                flex: 3,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(
                      child: Text(
                        code,
                        textAlign: TextAlign.end,
                        overflow: TextOverflow.ellipsis,
                        maxLines: 1,
                        style: t.mono.copyWith(
                          color: p.accentStrong,
                          letterSpacing: 2,
                        ),
                      ),
                    ),
                    const SizedBox(width: Spacing.s2),
                    LivingControl(
                      child: WtIconButton(
                        icon: Icons.copy_rounded,
                        tooltip: 'Copy code',
                        size: WtSize.target,
                        filled: false,
                        onPressed: () => copyRoomInvite(context, code),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          const SizedBox(height: Spacing.s3),
          _row(
            context,
            2,
            'Lock room',
            WtSwitch(
              value: room.locked,
              onChanged: host ? state.setRoomLocked : (_) {},
            ),
          ),
          const SizedBox(height: Spacing.s3),
          _row(
            context,
            3,
            'Allow voice',
            WtSwitch(
              value: room.allowVoice,
              onChanged: host ? state.setAllowVoice : (_) {},
            ),
          ),
          const SizedBox(height: Spacing.s5),
          _row(
            context,
            4,
            'Preserve chat history',
            WtSwitch(
              value: room.preserveHistory,
              onChanged: host ? (enabled) async {
                try {
                  await state.setPreserveHistory(enabled);
                } catch (_) {
                  if (context.mounted) {
                    showWtToast(context, 'Could not update chat history setting', icon: Icons.error_outline);
                  }
                }
              } : (_) {},
            ),
          ),
          const SizedBox(height: Spacing.s2),
          Text(
            room.preserveHistory
                ? 'New members can see earlier messages until this room ends. Turning this off clears saved chat.'
                : 'Messages are live only. Turning this on saves new messages until this room ends.',
            style: t.caption.copyWith(color: p.textSecondary),
          ),
          const SizedBox(height: Spacing.s5),
          _label(context, 'PARTICIPANTS'),
          _row(
            context,
            4,
            '${room.participants.length} in the room',
            LivingControl(
              enabled: host,
              child: WtButton(
                label: 'Mute all',
                size: WtButtonSize.sm,
                variant: WtButtonVariant.secondary,
                onPressed: host ? () {} : null,
              ),
            ),
          ),
          const SizedBox(height: Spacing.s5),
          if (host) ...[
            _label(context, 'DANGER ZONE'),
            Container(
              decoration: BoxDecoration(
                color: p.signalDanger.withValues(alpha: .075),
                border: Border.all(
                  color: p.signalDanger.withValues(alpha: .25),
                ),
                borderRadius: BorderRadius.circular(Radii.lg),
              ),
              padding: const EdgeInsets.all(12),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'End the party for everyone.',
                      style: t.caption.copyWith(color: p.textSecondary),
                    ),
                  ),
                  LivingControl(
                    child: WtButton(
                      label: 'End room',
                      variant: WtButtonVariant.danger,
                      size: WtButtonSize.sm,
                      icon: Icons.stop_circle_outlined,
                      onPressed: () => _endRoom(context, state),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: Spacing.s5),
          ],
          _label(context, 'DIAGNOSTICS'),
          Row(
            children: [
              Expanded(
                child: Text(
                  'Simulate a network drop',
                  style: t.caption.copyWith(color: p.textSecondary),
                ),
              ),
              LivingControl(
                child: WtButton(
                  label: 'Simulate',
                  variant: WtButtonVariant.ghost,
                  size: WtButtonSize.sm,
                  icon: Icons.wifi_off_rounded,
                  onPressed: () {
                    Navigator.of(context).pop();
                    state.simulateDrop();
                  },
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _label(BuildContext context, String s) => Padding(
    padding: const EdgeInsets.only(bottom: Spacing.s2, top: Spacing.s2),
    child: Text(
      s,
      style: context.type.overline.copyWith(
        color: context.palette.accentStrong,
      ),
    ),
  );

  Widget _row(BuildContext context, int index, String label, Widget trailing) {
    final t = context.type;
    final p = context.palette;
    return LivingEntry(
      index: index,
      child: Row(
        children: [
          Expanded(
            child: Text(label, style: t.body.copyWith(color: p.textPrimary)),
          ),
          trailing,
        ],
      ),
    );
  }

  void _endRoom(BuildContext context, AppState state) {
    showDialog<void>(
      context: context,
      animationStyle: context.appearance?.living == true && context.prismStill
          ? AnimationStyle.noAnimation
          : null,
      builder: (c) => LivingOverlay(
        child: AlertDialog(
          icon: Icon(
            Icons.stop_circle_outlined,
            color: context.palette.signalDanger,
            size: 32,
          ),
          backgroundColor: context.appearance?.living == true
              ? Theme.of(context).colorScheme.surface
              : context.palette.obsidian,
          title: Text('End this party?', style: context.type.title),
          content: Text(
            'Everyone will be disconnected from the room.',
            style: context.type.body,
          ),
          actions: [
            LivingControl(
              child: TextButton(
                onPressed: () => Navigator.pop(c),
                child: Text(
                  'Cancel',
                  style: context.type.label.copyWith(
                    color: context.palette.textSecondary,
                  ),
                ),
              ),
            ),
            LivingControl(
              child: TextButton(
                onPressed: () {
                  Navigator.pop(c);
                  Navigator.of(context).popUntil((r) => r.isFirst);
                  state.leaveRoom();
                },
                child: Text(
                  'End room',
                  style: context.type.label.copyWith(
                    color: context.palette.signalDanger,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
