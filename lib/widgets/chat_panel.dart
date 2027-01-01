import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/tokens.dart';
import '../theme/text_styles.dart';
import '../models/models.dart';
import '../state/app_state.dart';
import '../state/room_updates.dart';
import 'avatar.dart';
import 'glass_surface.dart';
import 'reaction_picker.dart';
import '../soul_night/appearance.dart';
import '../soul_night/celebrations.dart';
import '../soul_night/souls.dart';
import '../soul_night/chat_atmosphere.dart';
import '../soul_night/living_chat.dart';
import '../soul_night/living_motion.dart';
import '../soul_night/living_surfaces.dart';
import '../soul_night/prism_widgets.dart';
import '../soul_night/prism_social_activity.dart';
import '../soul_night/v2_tokens.dart';

export 'reaction_picker.dart' show showReactions;

class ChatDraft {
  final controller = TextEditingController();
  ChatMessage? reply;
  void dispose() => controller.dispose();
}

class ChatPanel extends StatefulWidget {
  const ChatPanel({
    super.key,
    required this.room,
    this.embedded = false,
    this.draft,
  });
  final ChatDraft? draft;
  final Room room;
  final bool embedded;
  @override
  State<ChatPanel> createState() => _ChatPanelState();
}

class _ChatPanelState extends State<ChatPanel> {
  late final _draft = widget.draft ?? ChatDraft();
  TextEditingController get _controller => _draft.controller;
  final _scroll = ScrollController();
  final _focus = FocusNode();
  final _rows = Expando<Widget>();
  ChatMessage? get _reply => _draft.reply;
  set _reply(ChatMessage? message) => _draft.reply = message;
  String? _latestId;
  int _historyLength = -1;
  bool _active = true;

  @override
  void dispose() {
    if (widget.draft == null) _draft.dispose();
    _scroll.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _send() {
    if (!_active) return;
    final text = _controller.text;
    if (text.trim().isEmpty) return;
    AppScope.read(context).sendMessage(text, replyTo: _reply);
    if (_reply != null) setState(() => _reply = null);
    _controller.clear();
    _scrollToLatest();
  }

  Future<void> _react() async {
    final sent = await showReactions(context, replyTo: _reply);
    if (!mounted || !sent) return;
    if (_reply != null) setState(() => _reply = null);
    _scrollToLatest();
  }

  void _scrollToLatest() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_active || !_scroll.hasClients) return;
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

  void _readVisibleMessages() {
    if (_active && widget.room.unread > 0 &&
        (!_scroll.hasClients || _scroll.offset < 100)) {
      widget.room.unread = 0;
      _scrollToLatest();
    }
  }

  @override
  Widget build(BuildContext context) {
    RoomUpdates.watch(context, RoomPart.chat);
    final living = context.appearance?.living == true;
    if (!living) _active = true;
    final messages = widget.room.messages;
    final arriving =
        _active &&
        messages.isNotEmpty &&
        messages.length == _historyLength + 1 &&
        (_historyLength == 0 ||
            messages[messages.length - 2].id == _latestId) &&
        (!_scroll.hasClients || _scroll.offset < 100) &&
        !context.reduceMotion;
    _historyLength = messages.length;
    _latestId = messages.lastOrNull?.id;
    if (!living) {
      _readVisibleMessages();
      return LayoutBuilder(
        builder: (context, bounds) => _conversation(context, bounds, arriving),
      );
    }
    (double, bool)? layout;
    Widget? content;
    final conversation = LayoutBuilder(
      builder: (context, bounds) {
        final next = (bounds.maxWidth, bounds.maxHeight < 200);
        if (layout != next) {
          layout = next;
          content = Builder(
            builder: (context) => _conversation(context, bounds, arriving),
          );
        }
        return content!;
      },
    );
    return Builder(builder: (context) {
      _active = TickerMode.valuesOf(context).enabled &&
          (ModalRoute.isCurrentOf(context) ?? true);
      _readVisibleMessages();
      return conversation;
    });
  }

  Widget _conversation(
    BuildContext context,
    BoxConstraints bounds,
    bool arriving,
  ) {
    final p = context.palette;
    final t = context.type;
    final messages = widget.room.messages;
    final short = bounds.maxHeight < 200;
    final night = context.soulNight;
    final prism = context.appearance?.living == true;
    String identity(ChatMessage message) => message.id.startsWith('pending-')
        ? message.id.substring(8)
        : message.id;
    late final messageIndices = <String, int>{
      for (var index = 0; index < messages.length; index++)
        identity(messages[index]): messages.length - 1 - index,
    };
    final showMomo =
        night &&
        widget.draft != null &&
        !short &&
        bounds.maxWidth >= 306 &&
        context.appearance!.enabled(SoulFeature.companion);
    final right = context.appearance?.dockRight ?? false;
    Widget mascot() {
      final state = AppScope.of(context);
      final last = widget.room.messages.lastOrNull;
      return ListenableBuilder(
        listenable: _controller,
        builder: (context, _) => Momo(
          draggable: true,
          people: widget.room.participants.length,
          sentId: last != null && last.isOwn && last.showBarrage
              ? last.id.replaceFirst('pending-', '')
              : null,
          mood: state.connection != ConnectionStatus.connected
              ? Mood.lost
              : state.buffering
              ? Mood.surprised
              : _controller.text.isNotEmpty
              ? Mood.curious
              : !widget.room.playing
              ? Mood.sleepy
              : Mood.calm,
        ),
      );
    }

    final conversation = Column(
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
                  child: const Icon(
                    Icons.forum_rounded,
                    size: 18,
                    color: Colors.white,
                  ),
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
                Flexible(
                  child: GlassSurface(
                    tier: GlassTier.thin,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                    child: Text('${messages.length} messages', style: t.count),
                  ),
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
                  key: widget.draft == null
                      ? null
                      : PageStorageKey(widget.draft),
                  controller: _scroll,
                  reverse: true,
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  padding: EdgeInsets.symmetric(
                    horizontal: WtSize.conversationInset(bounds.maxWidth),
                    vertical: 6,
                  ),
                  itemCount: messages.length,
                  findChildIndexCallback: prism
                      ? (key) {
                          if (key is! ValueKey<String>) return null;
                          return messageIndices[key.value];
                        }
                      : null,
                  itemBuilder: (context, index) {
                    final message = messages[messages.length - 1 - index];
                    final cached = prism ? _rows[message] : null;
                    if (cached != null) return cached;
                    final previous = index + 1 < messages.length
                        ? messages[messages.length - 2 - index]
                        : null;
                    final row = _MessageRow(
                      grouped:
                          night &&
                          previous != null &&
                          !previous.isSystem &&
                          previous.authorId == message.authorId &&
                          message.time.difference(previous.time).inMinutes < 3,
                      message: message,
                      latest: index == 0,
                      arriving: index == 0 && arriving,
                      onReply: () {
                        setState(() => _reply = message);
                        _focus.requestFocus();
                      },
                    );
                    if (!prism) return row;
                    return _rows[message] = LivingEntry(
                      key: ValueKey(identity(message)),
                      index: index,
                      travel: index == 0 && arriving ? 26 : 11,
                      child: row,
                    );
                  },
                ),
        ),
        if ((night || prism) && !short && widget.room.unread > 0)
          LivingEntry(
            child: LivingControl(
              child: TextButton.icon(
                onPressed: () {
                  setState(() => widget.room.unread = 0);
                  _scrollToLatest();
                },
                icon: const Icon(Icons.arrow_downward_rounded),
                label: Text('${widget.room.unread} new'),
              ),
            ),
          ),
        if (AppScope.read(context).reactionFailed)
          Semantics(
            liveRegion: true,
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: 12,
                vertical: short ? 0 : 4,
              ),
              child: Text(
                'Could not sync reaction. Change undone.',
                style: t.caption.copyWith(color: p.signalDanger),
              ),
            ),
          ),
        AnimatedSwitcher(
          duration: context.motion(WtMotion.arrival),
          switchInCurve: WtMotion.standard,
          layoutBuilder: prism
              ? (current, previous) => Stack(
                  alignment: Alignment.center,
                  children: [
                    for (final old in previous)
                      IgnorePointer(child: ExcludeSemantics(child: old)),
                    ?current,
                  ],
                )
              : AnimatedSwitcher.defaultLayoutBuilder,
          transitionBuilder: (child, animation) => SizeTransition(
            sizeFactor: animation,
            child: FadeTransition(opacity: animation, child: child),
          ),
          child: _reply == null
              ? null
              : Padding(
                  key: prism ? ValueKey(_reply!.id) : null,
                  padding: EdgeInsets.fromLTRB(12, short ? 0 : 4, 12, 0),
                  child: LivingEntry(
                    travel: 9,
                    child: _ReplyComposerPreview(
                      target: _reply!,
                      onCancel: () => setState(() => _reply = null),
                    ),
                  ),
                ),
        ),
        Padding(
          padding: EdgeInsets.symmetric(
            horizontal: 12,
            vertical: short
                ? 3
                : prism && widget.embedded
                ? 5
                : 10,
          ),
          child: Row(
            children: [
              if (showMomo && !right) mascot(),
              Expanded(
                child: ListenableBuilder(
                  listenable: _focus,
                  builder: (context, child) => AnimatedContainer(
                    duration: context.motion(WtMotion.feedback),
                    curve: WtMotion.standard,
                    foregroundDecoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(Radii.composer),
                      border: Border.all(
                        width: WtSize.focus,
                        color: _focus.hasFocus
                            ? p.borderFocus
                            : Colors.transparent,
                      ),
                    ),
                    child: child,
                  ),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(
                      minHeight: WtSize.composer,
                    ),
                    child: _ComposerSurface(
                      child: TextField(
                        contextMenuBuilder: livingTextMenu,
                        focusNode: _focus,
                        onEditingComplete: () {},
                        controller: _controller,
                        onSubmitted: (_) => _send(),
                        textInputAction: TextInputAction.send,
                        textAlignVertical: TextAlignVertical.center,
                        style: t.bodyL,
                        cursorColor: p.accentBase,
                        decoration: InputDecoration(
                          isDense: true,
                          hintText: 'Type a message…',
                          prefixIcon: LivingControl(
                            child: IconButton(
                              tooltip: 'Reactions',
                              onPressed: _react,
                              color: p.accentStrong,
                              icon: const Icon(
                                Icons.add_reaction_outlined,
                                size: WtSize.glyph,
                              ),
                            ),
                          ),
                          hintStyle: t.bodyL.copyWith(color: p.textSecondary),
                          border: InputBorder.none,
                          contentPadding: EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: short ? 6 : 14,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              LivingControl(
                child: _SendButton(onSend: _send, controller: _controller),
              ),
              if (showMomo && right) mascot(),
            ],
          ),
        ),
      ],
    );
    if (prism) {
      return LivingChatAtmosphere(
        room: widget.room,
        controller: _controller,
        child: conversation,
      );
    }
    return night ? SoulChatBackdrop(child: conversation) : conversation;
  }
}

class _ComposerSurface extends StatelessWidget {
  const _ComposerSurface({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (context.appearance?.living == true) {
      return LivingControl(
        search: true,
        child: PrismPane(padding: EdgeInsets.zero, child: child),
      );
    }
    return GlassSurface(
      tier: GlassTier.liquid,
      blur: context.soulNight && !context.soulStill ? 6 : 0,
      radius: BorderRadius.circular(Radii.composer),
      shadow: WtElevation.e1(context.palette.isDark),
      child: child,
    );
  }
}

class _PrismMessageFocus extends StatefulWidget {
  const _PrismMessageFocus({required this.onActivate, required this.child});
  final VoidCallback onActivate;
  final Widget child;

  @override
  State<_PrismMessageFocus> createState() => _PrismMessageFocusState();
}

class _PrismMessageFocusState extends State<_PrismMessageFocus> {
  bool _focused = false;
  bool _hovered = false;

  @override
  Widget build(BuildContext context) => FocusableActionDetector(
    mouseCursor: SystemMouseCursors.click,
    onShowFocusHighlight: (value) => setState(() => _focused = value),
    onShowHoverHighlight: (value) => setState(() => _hovered = value),
    shortcuts: const {
      SingleActivator(LogicalKeyboardKey.enter): ActivateIntent(),
      SingleActivator(LogicalKeyboardKey.space): ActivateIntent(),
    },
    actions: {
      ActivateIntent: CallbackAction<ActivateIntent>(
        onInvoke: (_) {
          widget.onActivate();
          return null;
        },
      ),
    },
    child: AnimatedContainer(
      duration: PrismEffects.of(context).duration,
      constraints: const BoxConstraints(minHeight: 48),
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: _hovered
            ? PrismTokens.white.withValues(alpha: .24)
            : Colors.transparent,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: _focused
              ? Theme.of(context).colorScheme.onSurface
              : Colors.transparent,
          width: 2,
        ),
      ),
      child: widget.child,
    ),
  );
}

class _SendButton extends StatefulWidget {
  const _SendButton({required this.onSend, required this.controller});
  final VoidCallback onSend;
  final TextEditingController controller;

  @override
  State<_SendButton> createState() => _SendButtonState();
}

class _SendButtonState extends State<_SendButton> {
  final _states = WidgetStatesController();

  @override
  void dispose() {
    _states.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final scheme = Theme.of(context).colorScheme;
    final prism = context.appearance?.living == true;
    return ValueListenableBuilder(
      valueListenable: _states,
      builder: (context, states, child) {
        final pressed = states.contains(WidgetState.pressed);
        final duration = context.motion(
          pressed ? WtMotion.press : WtMotion.fast,
        );
        return AnimatedScale(
          duration: duration,
          scale: pressed ? .96 : 1,
          child: AnimatedContainer(
            duration: duration,
            width: WtSize.composer,
            height: WtSize.composer,
            decoration: BoxDecoration(
              gradient: prism
                  ? LinearGradient(
                      colors: [
                        scheme.primary,
                        Color.lerp(scheme.primary, scheme.onSurface, .36)!,
                      ],
                    )
                  : palette.action,
              borderRadius: BorderRadius.circular(pressed ? 14 : Radii.send),
              border: states.contains(WidgetState.focused)
                  ? Border.all(color: palette.borderFocus, width: WtSize.focus)
                  : Border.all(
                      color: pressed ? Colors.white54 : Colors.white24,
                    ),
              boxShadow: WtElevation.e2(palette.isDark),
            ),
            child: child,
          ),
        );
      },
      child: IconButton(
        statesController: _states,
        tooltip: 'Send',
        onPressed: widget.onSend,
        icon: prism
            ? _SendGlyph(widget.controller)
            : const Icon(
                Icons.send_rounded,
                color: Colors.white,
                size: WtSize.glyph,
              ),
      ),
    );
  }
}

class _SendGlyph extends StatefulWidget {
  const _SendGlyph(this.controller);
  final TextEditingController controller;

  @override
  State<_SendGlyph> createState() => _SendGlyphState();
}

class _SendGlyphState extends State<_SendGlyph> {
  late String _text;
  late bool _ready;

  void _listen() {
    _text = widget.controller.text;
    _ready = _text.trim().isNotEmpty;
    widget.controller.addListener(_edited);
  }

  void _edited() {
    if (_text == widget.controller.text) return;
    _text = widget.controller.text;
    final ready = _text.trim().isNotEmpty;
    if (ready != _ready) setState(() => _ready = ready);
  }

  @override
  void initState() {
    super.initState();
    _listen();
  }

  @override
  void didUpdateWidget(_SendGlyph oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.controller == oldWidget.controller) return;
    oldWidget.controller.removeListener(_edited);
    _listen();
  }

  @override
  void dispose() {
    widget.controller.removeListener(_edited);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LivingChange(
    value: _ready,
    child: Icon(
      _ready ? Icons.send_rounded : Icons.send_outlined,
      color: Theme.of(context).colorScheme.onPrimary,
      size: WtSize.glyph,
    ),
  );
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
        borderRadius: BorderRadius.circular(Radii.quote),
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
          LivingControl(
            child: IconButton(
              tooltip: 'Cancel reply',
              constraints: const BoxConstraints.tightFor(width: 48, height: 48),
              onPressed: onCancel,
              icon: const Icon(Icons.close_rounded, size: 18),
            ),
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
      margin: const EdgeInsets.only(top: 4, bottom: 2),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: palette.glassThin,
        borderRadius: BorderRadius.circular(Radii.quote),
      ),
      child: Container(
        padding: const EdgeInsetsDirectional.only(start: 8),
        decoration: BoxDecoration(
          border: BorderDirectional(
            start: BorderSide(color: palette.accentBase, width: 2),
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              target.authorName,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: context.type.author.copyWith(color: palette.accentStrong),
            ),
            reactionStickerFor(target.text, size: 24) ??
                Text(
                  target.text,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: context.type.caption,
                ),
          ],
        ),
      ),
    );
  }
}

class _MessageRow extends StatelessWidget {
  const _MessageRow({
    required this.grouped,
    required this.message,
    required this.onReply,
    required this.latest,
    required this.arriving,
  });
  final ChatMessage message;
  final VoidCallback onReply;
  final bool latest;
  final bool arriving;
  final bool grouped;
  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final t = context.type;
    final prism = context.appearance?.living == true;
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
                style: t.caption.copyWith(color: p.textTertiary),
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
        backgroundColor: prism ? Colors.transparent : p.obsidian,
        showDragHandle: !prism,
        useSafeArea: true,
        isScrollControlled: true,
        sheetAnimationStyle: context.sheetMotion,
        builder: (sheet) {
          final content = SafeArea(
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
                  LivingEntry(
                    index: 1,
                    child: LivingControl(
                      card: true,
                      child: ListTile(
                        leading: const Icon(Icons.reply_rounded),
                        title: const Text('Reply'),
                        onTap: () => Navigator.pop(sheet, 'reply'),
                      ),
                    ),
                  ),
                  LivingEntry(
                    index: 2,
                    child: LivingControl(
                      card: true,
                      child: ListTile(
                        leading: const Icon(Icons.add_reaction_outlined),
                        title: const Text('React to message'),
                        onTap: () => Navigator.pop(sheet, 'react'),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
          return prism
              ? PrismRoomSheet(title: 'Message', child: content)
              : content;
        },
      );
      if (!context.mounted) return;
      if (choice == 'reply') onReply();
      if (choice == 'react') await showReactions(context, target: message);
    }

    final body = Semantics(
      hint: 'Tap for reply and reactions',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: actions,
        onLongPress: actions,
        onDoubleTap: () => AppScope.read(context).toggleReaction(message, '💜'),
        child: Padding(
          padding: EdgeInsets.symmetric(
            vertical: grouped
                ? 1
                : prism
                ? 4
                : 6,
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: mine
                ? MainAxisAlignment.end
                : MainAxisAlignment.start,
            children: [
              if (!mine) ...[
                if (grouped)
                  const SizedBox(width: 34)
                else if (prism)
                  PrismAvatar(
                    name: message.authorName,
                    seed: message.avatarSeed,
                    size: 34,
                  )
                else if (context.soulNight)
                  SoulAnchor(
                    actor: message.authorId,
                    child: WtAvatar(
                      seed: message.avatarSeed,
                      name: message.authorName,
                      size: 34,
                      showRing: false,
                    ),
                  )
                else
                  WtAvatar(
                    seed: message.avatarSeed,
                    name: message.authorName,
                    size: 34,
                    showRing: false,
                  ),
                const SizedBox(width: 10),
              ],
              Flexible(
                child: Column(
                  crossAxisAlignment: mine
                      ? CrossAxisAlignment.end
                      : CrossAxisAlignment.start,
                  children: [
                    if (!grouped)
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Flexible(
                            child: Text(
                              mine ? 'You' : message.authorName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: t.author.copyWith(
                                color: prism
                                    ? Theme.of(context).colorScheme.onSurface
                                    : context.soulNight
                                    ? Color(
                                        Soul.fromSeed(
                                          message.avatarSeed,
                                          message.authorName,
                                        ).light,
                                      )
                                    : mine
                                    ? p.accentStrong
                                    : p.signalInfo,
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          Text(
                            TimeOfDay.fromDateTime(message.time)
                                .format(context),
                            style: t.timestamp.copyWith(color: p.textTertiary),
                          ),
                        ],
                      ),
                    if (message.replyTo case final target?)
                      LivingEntry(index: 1, travel: 7, child: _Quote(target)),
                    const SizedBox(height: 3),
                    reactionStickerFor(message.text) ?? _MessageText(message),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
    final row = Column(
      crossAxisAlignment: mine
          ? CrossAxisAlignment.end
          : CrossAxisAlignment.start,
      children: [
        if (prism)
          LivingControl(
            card: true,
            child: _PrismMessageFocus(onActivate: actions, child: body),
          )
        else
          body,
        AppUpdates(
          select: (state) {
            if (message.reactions.isEmpty) return const <Object?>[];
            final viewer = state.self?.id ?? 'you';
            return <Object?>[
              for (final entry in message.reactions.entries)
                (entry.key, entry.value.length, entry.value.contains(viewer)),
            ];
          },
          child: _MessageReactions(message),
        ),
      ],
    );
    if (prism || !latest || context.reduceMotion) return row;
    return TweenAnimationBuilder<double>(
      key: ValueKey(message.id),
      duration: context.soulNight
          ? const Duration(milliseconds: 220)
          : WtMotion.arrival,
      tween: Tween(begin: arriving ? 0 : 1, end: 1),
      curve: WtMotion.standard,
      child: row,
      builder: (context, progress, child) => Transform.translate(
        offset: Offset(0, (1 - progress) * (context.soulNight ? 10 : 4)),
        child: Opacity(opacity: .7 + .3 * progress, child: child),
      ),
    );
  }
}

class _MessageText extends StatelessWidget {
  const _MessageText(this.message);
  final ChatMessage message;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    if (context.appearance?.living == true) {
      return PrismPane(
        cut: message.isOwn,
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
        child: Text(
          message.text,
          style: context.type.body.copyWith(
            color: Theme.of(context).colorScheme.onSurface,
            fontSize: 14,
            height: 1.35,
          ),
        ),
      );
    }
    final body = Text(
      message.text,
      style: context.soulNight
          ? context.type.body.copyWith(
              height: 1.48,
              letterSpacing: .1,
              fontFamilyFallback: const ['NotoColorEmoji', 'Segoe UI Emoji'],
            )
          : context.type.body,
    );
    final night = context.soulNight;
    if (!message.isOwn && !night) return body;
    final mine = message.isOwn;
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: night ? 14 : 12,
        vertical: night ? 10 : 8,
      ),
      decoration: BoxDecoration(
        gradient: palette.sheen(mine ? palette.accentSoft : palette.glassThin),
        borderRadius: BorderRadius.only(
          topLeft: Radius.circular(night && !mine ? 6 : 18),
          topRight: const Radius.circular(18),
          bottomLeft: const Radius.circular(18),
          bottomRight: Radius.circular(mine ? 7 : 18),
        ),
        border: night
            ? Border.all(
                color: mine
                    ? palette.accentBase.withValues(alpha: .35)
                    : palette.borderHairline,
              )
            : Border(top: BorderSide(color: palette.borderStrong)),
        boxShadow: night && mine
            ? [
                BoxShadow(
                  color: palette.accentBase.withValues(alpha: .06),
                  blurRadius: 14,
                  offset: const Offset(0, 4),
                ),
              ]
            : null,
      ),
      child: body,
    );
  }
}

class _MessageReactions extends StatelessWidget {
  const _MessageReactions(this.message);
  final ChatMessage message;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    if (message.reactions.isEmpty) return const SizedBox.shrink();
    final viewer = state.self?.id ?? 'you';
    return Padding(
      padding: EdgeInsetsDirectional.only(
        start: message.isOwn ? 0 : 44,
        bottom: 4,
      ),
      child: Wrap(
        spacing: 5,
        alignment: message.isOwn ? WrapAlignment.end : WrapAlignment.start,
        children: [
          for (final entry in message.reactions.entries)
            _ReactionCapsule(
              key: ValueKey(entry.key),
              symbol: entry.key,
              count: entry.value.length,
              selected: entry.value.contains(viewer),
              onToggle: () => state.toggleReaction(message, entry.key),
            ),
        ],
      ),
    );
  }
}

class _ReactionCapsule extends StatelessWidget {
  const _ReactionCapsule({
    super.key,
    required this.symbol,
    required this.count,
    required this.selected,
    required this.onToggle,
  });
  final String symbol;
  final int count;
  final bool selected;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final prism = context.appearance?.living == true;
    final scheme = Theme.of(context).colorScheme;
    final label = Text(
      '$count',
      key: ValueKey(count),
      style: context.type.count.copyWith(
        color: prism
            ? selected
                  ? scheme.onPrimary
                  : scheme.onSurface
            : selected
            ? palette.accentStrong
            : palette.textSecondary,
      ),
    );
    return LivingControl(
      selected: selected,
      child: MergeSemantics(
        child: Semantics(
          selected: selected,
          child: TextButton(
            onPressed: onToggle,
            style:
                TextButton.styleFrom(
                  foregroundColor: selected
                      ? palette.accentStrong
                      : palette.textSecondary,
                  backgroundColor: prism
                      ? selected
                            ? scheme.primary
                            : scheme.surface.withValues(alpha: .8)
                      : selected
                      ? palette.accentSoft
                      : palette.glassThin,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 9,
                    vertical: 3,
                  ),
                  minimumSize: Size(48, prism ? 48 : 30),
                  tapTargetSize: MaterialTapTargetSize.padded,
                  animationDuration: context.motion(WtMotion.feedback),
                ).copyWith(
                  side: WidgetStateProperty.resolveWith((states) {
                    if (states.contains(WidgetState.focused)) {
                      return BorderSide(
                        color: palette.borderFocus,
                        width: WtSize.focus,
                      );
                    }
                    return BorderSide(
                      color: selected
                          ? palette.accentBase
                          : palette.borderHairline,
                    );
                  }),
                ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                AnimatedScale(
                  duration: context.motion(WtMotion.feedback),
                  scale: selected ? 1.08 : 1,
                  child:
                      reactionStickerFor(symbol, size: 20) ??
                      Text(
                        symbol,
                        style: const TextStyle(fontSize: 19, height: 1.1),
                      ),
                ),
                const SizedBox(width: 4),
                Flexible(
                  child: prism
                      ? LivingChange(value: count, child: label)
                      : context.soulNight
                      ? AnimatedSwitcher(
                          duration: context.motion(
                            const Duration(milliseconds: 160),
                          ),
                          child: label,
                        )
                      : label,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
