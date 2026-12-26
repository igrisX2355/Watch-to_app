import 'package:flutter/material.dart';

import '../theme/tokens.dart';
import '../theme/text_styles.dart';
import '../models/models.dart';
import '../state/app_state.dart';
import 'avatar.dart';
import 'reaction_picker.dart';

export 'reaction_picker.dart' show showReactions;

class ChatPanel extends StatefulWidget {
  const ChatPanel({super.key, required this.room, this.embedded = false});
  final Room room;
  final bool embedded;
  @override
  State<ChatPanel> createState() => _ChatPanelState();
}

class _ChatPanelState extends State<ChatPanel> {
  final _controller = TextEditingController();
  final _scroll = ScrollController();
  final _focus = FocusNode();
  ChatMessage? _reply;

  @override
  void dispose() {
    _controller.dispose();
    _scroll.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _send() {
    final text = _controller.text;
    if (text.trim().isEmpty) return;
    AppScope.of(context).sendMessage(text, replyTo: _reply);
    setState(() => _reply = null);
    _controller.clear();
    _scrollToLatest();
  }

  Future<void> _react() async {
    final sent = await showReactions(context, replyTo: _reply);
    if (!mounted || !sent) return;
    setState(() => _reply = null);
    _scrollToLatest();
  }

  void _scrollToLatest() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      final end = _scroll.position.minScrollExtent;
      if (context.reduceMotion) {
        _scroll.jumpTo(end);
      } else {
        _scroll.animateTo(
          end,
          duration: WtMotion.base,
          curve: WtMotion.standard,
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final t = context.type;
    final messages = widget.room.messages;
    if(widget.room.unread>0 && (!_scroll.hasClients || _scroll.offset<100)){
      widget.room.unread=0;
      _scrollToLatest();
    }
    return Column(
      children: [
        if (!widget.embedded)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
            child: Row(
              children: [
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    gradient: p.action,
                    borderRadius: BorderRadius.circular(12),
                    boxShadow: [BoxShadow(color: p.accentSoft, blurRadius: 14)],
                  ),
                  child: const Icon(Icons.forum_rounded, size: 18, color: Colors.white),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Live chat', style: t.title),
                      Text(
                        'Same moment, together',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: t.caption.copyWith(color: p.textTertiary),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: p.glassRegular,
                    borderRadius: BorderRadius.circular(Radii.pill),
                    border: Border.all(color: p.borderHairline),
                  ),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    Container(width: 7, height: 7, decoration: BoxDecoration(color: p.signalSync, shape: BoxShape.circle, boxShadow: [BoxShadow(color: p.signalSync.withValues(alpha: .65), blurRadius: 7)])),
                    const SizedBox(width: 7),
                    Text('${messages.length} messages', style: t.caption.copyWith(color: p.textSecondary)),
                  ]),
                ),
              ],
            ),
          ),
        Expanded(
          child: messages.isEmpty
              ? Center(
                  child: Text(
                    'Say hi 👋',
                    style: t.body.copyWith(color: p.textTertiary),
                  ),
                )
              : ListView.builder(
                  controller: _scroll,
                  reverse: true,
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 10,
                  ),
                  itemCount: messages.length,
                  itemBuilder: (context, index) {
                    final message = messages[messages.length - 1 - index];
                    return _MessageRow(
                      message: message,
                      onReply: () {
                        setState(() => _reply = message);
                        _focus.requestFocus();
                      },
                    );
                  },
                ),
        ),
        if (AppScope.of(context).reactionFailed)
          Semantics(
            liveRegion: true,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              child: Text('Could not sync reaction. Change undone.', style: context.type.caption),
            ),
          ),
        if (_reply case final target?)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 0),
            child: _ReplyComposerPreview(
              target: target,
              onCancel: () => setState(() => _reply = null),
            ),
          ),
        Container(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [p.bgBase.withValues(alpha: .72), p.bgBase],
            ),
            border: Border(top: BorderSide(color: p.borderHairline)),
            boxShadow: [BoxShadow(color: p.shadow.withValues(alpha: .18), blurRadius: 18, offset: const Offset(0, -5))],
          ),
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
          child: Row(
            children: [
              Expanded(
                child: Container(
                  decoration: BoxDecoration(
                    color: p.glassRegular,
                    borderRadius: BorderRadius.circular(Radii.pill),
                    border: Border.all(color: p.borderStrong),
                  ),
                  child: TextField(
                    focusNode: _focus,
                    onEditingComplete: () {},
                    controller: _controller,
                    onSubmitted: (_) => _send(),
                    textInputAction: TextInputAction.send,
                    style: t.body.copyWith(color: p.textPrimary),
                    cursorColor: p.accentBase,
                    decoration: InputDecoration(
                      isDense: true,
                      hintText: 'Type a message…',
                      prefixIcon: IconButton(
                        tooltip: 'Reactions',
                        onPressed: _react,
                        color: p.accentStrong,
                        icon: const Icon(Icons.add_reaction_outlined),
                      ),
                      hintStyle: t.body.copyWith(color: p.textTertiary),
                      border: InputBorder.none,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: Spacing.s4,
                        vertical: 12,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: Spacing.s2),
              DecoratedBox(
                decoration: BoxDecoration(
                  gradient: p.action,
                  borderRadius: BorderRadius.circular(Radii.md),
                  border: Border.all(color: Colors.white24),
                  boxShadow: [BoxShadow(color: p.accentSoft, blurRadius: 16)],
                ),
                child: IconButton(
                  tooltip: 'Send',
                  onPressed: _send,
                  icon: Icon(
                    Icons.send_rounded,
                    color: p.textOnAccent,
                    size: 21,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _ReplyComposerPreview extends StatelessWidget {
  const _ReplyComposerPreview({required this.target, required this.onCancel});

  final ChatMessage target;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final type = context.type;
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [palette.accentSoft, palette.glassRegular],
        ),
        border: Border.all(color: palette.borderStrong),
        borderRadius: BorderRadius.circular(Radii.md),
      ),
      child: Row(
        children: [
          const SizedBox(width: 12),
          Icon(Icons.reply_rounded, size: 20, color: palette.accentStrong),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Replying to ${target.authorName}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: type.label.copyWith(color: palette.accentStrong),
                ),
                Text(
                  target.text,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: type.caption.copyWith(color: palette.textSecondary),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: 'Cancel reply',
            onPressed: onCancel,
            icon: const Icon(Icons.close_rounded, size: 18),
          ),
        ],
      ),
    );
  }
}

class _Quote extends StatelessWidget {
  const _Quote(this.target);
  final ChatMessage target;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: palette.accentSoft,
        borderRadius: BorderRadius.circular(Radii.sm),
        border: Border.all(color: palette.borderStrong),
      ),
      child: Text(
        '${target.authorName} · ${target.text}',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: context.type.caption.copyWith(color: palette.textPrimary),
      ),
    );
  }
}

class _MessageRow extends StatelessWidget {
  const _MessageRow({required this.message, required this.onReply});
  final ChatMessage message;
  final VoidCallback onReply;
  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final t = context.type;
    if (message.isSystem) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: Spacing.s3),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Expanded(child: Divider(color: p.borderHairline)),
            Expanded(
              flex: 6,
              child: Text(
                message.text,
                textAlign: TextAlign.center,
                style: t.caption.copyWith(color: p.textTertiary, fontSize: 11),
              ),
            ),
            Expanded(child: Divider(color: p.borderHairline)),
          ],
        ),
      );
    }
    final mine = message.isOwn;
    Future<void> actions() async {
      final choice = await showModalBottomSheet<String>(
        context: context,
        backgroundColor: p.bgOverlay,
        showDragHandle: true,
        useSafeArea: true,
        isScrollControlled: true,
        sheetAnimationStyle: context.sheetMotion,
        builder: (sheet) => SafeArea(
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ListTile(
                  title: Text(
                    message.authorName,
                    style: t.label.copyWith(color: p.accentStrong),
                  ),
                  subtitle: Text(
                    message.text,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                ListTile(
                  leading: const Icon(Icons.reply_rounded),
                  title: const Text('Reply'),
                  onTap: () => Navigator.pop(sheet, 'reply'),
                ),
                ListTile(
                  leading: const Icon(Icons.add_reaction_outlined),
                  title: const Text('React to message'),
                  onTap: () => Navigator.pop(sheet, 'react'),
                ),
              ],
            ),
          ),
        ),
      );
      if (!context.mounted) return;
      if (choice == 'reply') onReply();
      if (choice == 'react') await showReactions(context, target: message);
    }

    return Semantics(
      hint: 'Tap for reply and reactions',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: actions,
        onLongPress: actions,
        onDoubleTap: () => AppScope.of(context).toggleReaction(message, '💜'),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: mine
                ? MainAxisAlignment.end
                : MainAxisAlignment.start,
            children: [
              if (!mine) ...[
                WtAvatar(
                  seed: message.avatarSeed,
                  name: message.authorName,
                  size: 34,
                ),
                const SizedBox(width: 12),
              ],
              Flexible(
                child: Column(
                  crossAxisAlignment: mine
                      ? CrossAxisAlignment.end
                      : CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Flexible(
                          child: Text(
                            mine ? 'You' : message.authorName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: t.caption.copyWith(
                              color: mine ? p.accentStrong : p.signalInfo,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          TimeOfDay.fromDateTime(message.time).format(context),
                          style: t.caption.copyWith(
                            fontSize: 12,
                            color: p.textTertiary,
                          ),
                        ),
                      ],
                    ),
                    if (message.replyTo case final target?) _Quote(target),
                    const SizedBox(height: 3),
                    reactionStickerFor(message.text) ??
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 15,
                            vertical: 11,
                          ),
                          decoration: BoxDecoration(
                            gradient: mine
                                ? LinearGradient(
                                    begin: Alignment.topLeft,
                                    end: Alignment.bottomRight,
                                    colors: [
                                      p.accentGradientStart.withValues(
                                        alpha: .95,
                                      ),
                                      p.accentGradientEnd.withValues(
                                        alpha: .86,
                                      ),
                                    ],
                                  )
                                : LinearGradient(
                                    begin: Alignment.topLeft,
                                    end: Alignment.bottomRight,
                                    colors: [
                                      Colors.white.withValues(alpha: .10),
                                      Colors.white.withValues(alpha: .035),
                                    ],
                                  ),
                            borderRadius: BorderRadius.only(
                              topLeft: const Radius.circular(Radii.lg),
                              topRight: const Radius.circular(Radii.lg),
                              bottomLeft: Radius.circular(mine ? Radii.lg : 6),
                              bottomRight: Radius.circular(mine ? 6 : Radii.lg),
                            ),
                            border: Border.all(
                              color: mine
                                  ? Colors.white.withValues(alpha: .32)
                                  : p.borderStrong,
                            ),
                            boxShadow: mine
                                ? [
                                    BoxShadow(
                                      color: p.accentGradientEnd.withValues(
                                        alpha: .48,
                                      ),
                                      blurRadius: 22,
                                      spreadRadius: -3,
                                      offset: const Offset(0, 7),
                                    ),
                                  ]
                                : [
                                    BoxShadow(
                                      color: p.shadow.withValues(alpha: .30),
                                      blurRadius: 18,
                                      spreadRadius: -8,
                                      offset: const Offset(0, 5),
                                    ),
                                  ],
                          ),
                          child: Text(
                            message.text,
                            style: t.body.copyWith(
                              color: mine ? Colors.white : p.textPrimary,
                              height: 1.32,
                            ),
                          ),
                        ),
                    if (message.reactions.isNotEmpty)
                      Wrap(
                        spacing: 4,
                        children: [
                          for (final entry in message.reactions.entries)
                            Semantics(
                              selected: entry.value.contains(
                                AppScope.of(context).self?.id ?? 'you',
                              ),
                              child: TextButton(
                                style: TextButton.styleFrom(
                                  backgroundColor:
                                      entry.value.contains(
                                        AppScope.of(context).self?.id ?? 'you',
                                      )
                                      ? p.accentSoft
                                      : p.glassRegular,
                                  foregroundColor: p.textPrimary,
                                ),
                                onPressed: () =>
                                    AppScope.of(context)
                                        .toggleReaction(message, entry.key),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    reactionStickerFor(entry.key, size: 22) ??
                                        Text(entry.key),
                                    const SizedBox(width: 4),
                                    Text('${entry.value.length}'),
                                  ],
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
      ),
    );
  }
}
