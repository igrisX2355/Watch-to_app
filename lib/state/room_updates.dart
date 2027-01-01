import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import '../models/models.dart';
import '../soul_night/appearance.dart';
import 'app_state.dart';

enum RoomPart { layout, controls, surface, chat }

class RoomUpdates extends StatelessWidget {
  const RoomUpdates({super.key, required this.child});
  final Widget child;

  static AppState watch(BuildContext context, RoomPart part) {
    final snapshot = context.dependOnInheritedWidgetOfExactType<_RoomSnapshot>(
      aspect: part,
    );
    return snapshot?.state ?? AppScope.of(context);
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final room = state.activeRoom;
    final selective =
        room != null &&
        context.appearance?.living == true &&
        !state.solo &&
        room.sharing == 'stopped';
    return _RoomSnapshot(
      state: state,
      selective: selective,
      layout: !selective
          ? null
          : (
              room,
              room.video,
              room.video.title,
              room.name,
              room.isPublic,
              room.participants.length,
              state.isHost,
              state.connection,
              state.forceFullscreen,
              state.media.room,
              state.media.publishing,
              state.media.screenStarting,
              state.remote,
            ),
      controls: !selective
          ? null
          : (
              state.sourceRevision,
              state.seekRevision,
              state.playbackError,
              state.showAuto,
              state.youtubeHandoffId,
              state.buffering,
              state.resolver == null ? room.positionSec : null,
              state.bufferingProgress,
              state.connection,
              state.isHost,
              state.self?.voiceState,
              room.playing,
              room.allowVoice,
              room.scheduled,
              room.correction,
              room.pausedForPeer,
              room.video.durationSec,
              room.video.isLive,
              room.captionsOn,
              room.rate,
              room.quality,
            ),
      surface: !selective
          ? null
          : (
              state.sourceRevision,
              state.seekRevision,
              state.playbackError,
              state.acceleration,
              room.volume,
              room.effectiveRate,
              room.loopEnabled,
              room.shouldPlay,
            ),
      chat: !selective ? null : (room.unread, state.reactionFailed),
      messages: selective ? List.of(room.messages, growable: false) : const [],
      child: child,
    );
  }
}

class _RoomSnapshot extends InheritedModel<RoomPart> {
  const _RoomSnapshot({
    required this.state,
    required this.selective,
    required this.layout,
    required this.controls,
    required this.surface,
    required this.chat,
    required this.messages,
    required super.child,
  });

  final AppState state;
  final bool selective;
  final Record? layout, controls, surface, chat;
  final List<ChatMessage> messages;

  @override
  bool updateShouldNotify(_RoomSnapshot old) => true;

  @override
  bool updateShouldNotifyDependent(_RoomSnapshot old, Set<RoomPart> parts) {
    if (!selective ||
        !old.selective ||
        state != old.state ||
        layout != old.layout) {
      return true;
    }
    return parts.contains(RoomPart.controls) && controls != old.controls ||
        parts.contains(RoomPart.surface) && surface != old.surface ||
        parts.contains(RoomPart.chat) &&
            (chat != old.chat || !listEquals(messages, old.messages));
  }
}
