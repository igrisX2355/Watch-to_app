import 'package:flutter/material.dart';

import '../state/app_state.dart';
import '../theme/tokens.dart';
import '../theme/text_styles.dart';
import 'misc.dart';

Future<void> showRoomQueue(BuildContext context) => showModalBottomSheet<void>(
  context: context,
  showDragHandle: true,
  useSafeArea: true,
  isScrollControlled: true,
  sheetAnimationStyle: context.sheetMotion,
  builder: (context) {
    final state = AppScope.of(context);
    final room = state.activeRoom;
    if (room == null) return const SizedBox.shrink();
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * .7,
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            Spacing.s5,
            0,
            Spacing.s5,
            Spacing.s5,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text('Up next', style: context.type.h3),
                subtitle: Text(
                  'Current video: ${room.video.title}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                trailing: state.isHost && room.queue.isNotEmpty
                    ? TextButton(
                        onPressed: state.playNext,
                        child: const Text('Skip to next'),
                      )
                    : null,
              ),
              if (room.queue.isEmpty)
                const Flexible(
                  child: SingleChildScrollView(
                    child: EmptyState(
                      icon: Icons.queue_play_next_rounded,
                      title: 'Queue is empty.',
                      message: 'Add videos from Search & play.',
                      compact: true,
                    ),
                  ),
                )
              else
                Flexible(
                  child: ListView.builder(
                    shrinkWrap: true,
                    itemCount: room.queue.length,
                    itemBuilder: (context, index) {
                      final video = room.queue[index];
                      return ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: SizedBox(
                          width: 60,
                          height: 42,
                          child: PosterArt(
                            seed: video.posterSeed,
                            radius: Radii.quote,
                            child: Center(
                              child: Text(
                                '${index + 1}',
                                style: context.type.mono.copyWith(
                                  color: Colors.white,
                                  shadows: const [
                                    Shadow(color: Colors.black, blurRadius: 5),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                        title: Text(
                          video.title,
                          style: context.type.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        subtitle: Text(
                          video.channel,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        onTap: state.isHost
                            ? () => state.changeVideo(video, play: true)
                            : null,
                        trailing: state.isHost
                            ? IconButton(
                                tooltip: 'Remove from queue',
                                icon: const Icon(Icons.close_rounded),
                                onPressed: () => state.removeQueuedVideo(video),
                              )
                            : null,
                      );
                    },
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  },
);
