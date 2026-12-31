import 'package:flutter/material.dart';

import '../soul_night/living_motion.dart';
import '../soul_night/living_surfaces.dart';

import '../theme/tokens.dart';
import '../soul_night/appearance.dart';
import '../soul_night/souls.dart';
import '../theme/text_styles.dart';
import '../widgets/ambient_background.dart';
import '../widgets/glass_surface.dart';
import '../widgets/buttons.dart';
import '../widgets/inputs.dart';
import '../widgets/misc.dart';
import '../models/models.dart';
import '../services/stream_resolver.dart';
import '../state/app_state.dart';
import '../routing/routes.dart';
import 'room_screen.dart';
import '../widgets/room_search_sheet.dart';

class CreateRoomScreen extends StatefulWidget {
  const CreateRoomScreen({super.key, this.initialVideo});
  final VideoItem? initialVideo;
  @override
  State<CreateRoomScreen> createState() => _CreateRoomScreenState();
}

class _CreateRoomScreenState extends State<CreateRoomScreen> {
  final _url = TextEditingController();
  final _name = TextEditingController();
  VideoItem? _video;
  bool _sharing = false;
  bool get _ready => !_creating && !_parsing && (_sharing || _video != null);

  void _select(VideoItem video) {
    if (_name.text.trim().isEmpty || _name.text == _video?.title) {
      _name.text = video.title;
    }
    _video = video;
    _error = null;
  }

  Future<void> _search() async {
    final video = await pickRoomVideo(context);
    if (mounted && video != null) setState(() => _select(video));
  }

  bool _parsing = false;
  bool _creating = false;
  String? _error;
  bool _isPublic = false;
  bool _locked = false;
  bool _allowVoice = true;

  @override
  void initState() {
    super.initState();
    if (widget.initialVideo != null) {
      _video = widget.initialVideo;
      _name.text = widget.initialVideo!.title;
    }
  }

  @override
  void dispose() {
    _url.dispose();
    _name.dispose();
    super.dispose();
  }

  Future<void> _parse() async {
    if (_sharing || _parsing || _creating) return;
    final state = AppScope.of(context);
    if (_url.text.trim().isEmpty) {
      setState(() => _error = 'Paste a YouTube link to start.');
      return;
    }
    setState(() {
      _parsing = true;
      _error = null;
    });
    final VideoItem? v;
    try {
      v = await state.parseVideo(_url.text);
    } on StreamFailure catch (error) {
      if (!mounted) return;
      setState(() {
        _parsing = false;
        _error = error.message;
      });
      return;
    }
    if (!mounted) return;
    setState(() {
      _parsing = false;
      if (v == null) {
        _error = 'That doesn\'t look like a playable YouTube link. Try copying it again.';
      } else {
        _select(v);
      }
    });
  }

  Future<void> _create() async {
    final state = AppScope.of(context);
    if (!_ready || (_sharing && !state.backendReady)) return;
    final source = _sharing
        ? const VideoItem(
            id: '',
            title: 'Screen share',
            channel: '',
            durationSec: 0,
            posterSeed: 'screen',
          )
        : _video!;
    setState(() => _creating = true);
    try {
      final room = await state.createRoom(
        video: source,
        name: _name.text.trim().isEmpty ? source.title : _name.text.trim(),
        isPublic: _isPublic,
        locked: _locked,
        allowVoice: _allowVoice,
      );
      if (!mounted) return;
      state.openRoom(room);
      Navigator.of(context).pushReplacement(
        fadeRoute(RoomScreen(promptShare: _sharing), stationaryPlayer: true),
      );
    } catch (_) {
      if (mounted)
        setState(() {
          _creating = false;
          _error = 'Could not create room. Check connection and try again.';
        });
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final t = context.type;
    final compact = MediaQuery.sizeOf(context).width < 840;
    final content = [
      _section(context, 'Video', p, t, [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final share in [false, true])
              LivingControl(
                child: ChoiceChip(
                  selected: _sharing == share,
                  label: Text(share ? 'Share screen' : 'YouTube'),
                  onSelected: _creating || _parsing
                      ? null
                      : (_) => setState(() {
                          if (share && _name.text == _video?.title)
                            _name.clear();
                          _sharing = share;
                          _error = null;
                        }),
                ),
              ),
          ],
        ),
        const SizedBox(height: Spacing.s3),
        if (_sharing) ...[
          Text(
            AppScope.of(context).backendReady
                ? 'Confirm screen sharing after the room opens.'
                : 'Screen sharing requires an online room.',
          ),
          if (_error != null) Text(_error!),
        ] else ...[
          LivingControl(
            child: WtButton(
              label: 'Search YouTube',
              icon: Icons.search,
              onPressed: _creating || _parsing ? null : _search,
            ),
          ),
          const SizedBox(height: Spacing.s3),
          WtTextField(
            controller: _url,
            hint: 'https://youtube.com/watch?v=…',
            label: 'YouTube link',
            prefixIcon: Icons.link_rounded,
            onSubmitted: (_) => _parse(),
          ),
          const SizedBox(height: Spacing.s3),
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            runSpacing: 8,
            children: [
              LivingControl(
                enabled: !_parsing,
                child: WtButton(
                  label: 'Detect video',
                  icon: Icons.search_rounded,
                  size: WtButtonSize.sm,
                  variant: WtButtonVariant.secondary,
                  loading: _parsing,
                  onPressed: _parse,
                ),
              ),
              if (_error != null) ...[
                const SizedBox(width: Spacing.s3),
                Text(_error!, style: t.caption.copyWith(color: p.signalDanger)),
              ],
            ],
          ),
          if (_video != null) ...[
            const SizedBox(height: Spacing.s4),
            LivingCard(child: _detectedCard(context, _video!, p, t)),
          ],
        ],
      ]),
      const SizedBox(height: Spacing.s5),
      _section(context, 'Room', p, t, [
        WtTextField(controller: _name, label: 'Room name', hint: 'Friday Noir'),
        const SizedBox(height: Spacing.s4),
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 12,
          runSpacing: 8,
          children: [
            Text('Privacy', style: t.label.copyWith(color: p.textSecondary)),
            WtSegmented<bool>(
              value: _isPublic,
              options: const [(false, 'Private'), (true, 'Public')],
              onChanged: (v) => setState(() => _isPublic = v),
            ),
          ],
        ),
        Divider(color: p.borderHairline, height: Spacing.s6),
        _switchRow(
          context,
          'Lock room (approve guests)',
          _locked,
          (v) => setState(() => _locked = v),
        ),
        const SizedBox(height: Spacing.s3),
        _switchRow(
          context,
          'Allow voice chat',
          _allowVoice,
          (v) => setState(() => _allowVoice = v),
        ),
      ]),
    ];

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: AmbientBackground(
        living: true,
        child: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1140),
              child: Column(
                children: [
                  _topBar(context, p, t, 'Create a room'),
                  Expanded(
                    child: compact
                        ? ListView(
                            padding: const EdgeInsets.all(Spacing.s5),
                            children: [
                              if (context.soulNight) _preview(context, p, t),
                              ...content,
                              const SizedBox(height: Spacing.s5),
                              if (!context.soulNight) _preview(context, p, t),
                            ],
                          )
                        : Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                flex: 6,
                                child: ListView(
                                  padding: const EdgeInsets.all(Spacing.s8),
                                  children: content,
                                ),
                              ),
                              SizedBox(
                                width: 380,
                                child: SingleChildScrollView(
                                  padding: const EdgeInsets.all(Spacing.s5),
                                  child: _preview(context, p, t),
                                ),
                              ),
                            ],
                          ),
                  ),
                  _bottomBar(context, p, t),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _topBar(
    BuildContext context,
    WatchtoPalette p,
    WtType t,
    String title,
  ) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: Spacing.s4,
        vertical: Spacing.s3,
      ),
      child: Row(
        children: [
          LivingControl(
            child: WtIconButton(
              icon: Icons.arrow_back_rounded,
              tooltip: 'Back',
              onPressed: () => Navigator.of(context).pop(),
            ),
          ),
          const SizedBox(width: Spacing.s3),
          Expanded(
            child: Text(title, style: t.h3, textAlign: TextAlign.center),
          ),
          const SizedBox(width: 52),
        ],
      ),
    );
  }

  Widget _section(
    BuildContext context,
    String title,
    WatchtoPalette p,
    WtType t,
    List<Widget> children,
  ) {
    return LivingCard(
      panel: true,
      index: title == 'Video' ? 0 : 1,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: Spacing.s3),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  title == 'Video'
                      ? Icons.movie_outlined
                      : Icons.groups_outlined,
                  color: p.accentStrong,
                ),
                const SizedBox(width: 10),
                Text(title, style: t.h3),
              ],
            ),
            const SizedBox(height: Spacing.s4),
            ...children,
          ],
        ),
      ),
    );
  }

  Widget _switchRow(
    BuildContext context,
    String label,
    bool value,
    ValueChanged<bool> onChanged,
  ) {
    final t = context.type;
    return Row(
      children: [
        Expanded(
          child: Text(
            label,
            style: t.body.copyWith(color: context.palette.textPrimary),
          ),
        ),
        WtSwitch(value: value, onChanged: onChanged),
      ],
    );
  }

  Widget _detectedCard(
    BuildContext context,
    VideoItem v,
    WatchtoPalette p,
    WtType t,
  ) {
    return Container(
      decoration: BoxDecoration(
        color: p.bgRaised,
        borderRadius: BorderRadius.circular(Radii.md),
        border: Border.all(color: p.borderHairline),
      ),
      clipBehavior: Clip.antiAlias,
      child: Row(
        children: [
          SizedBox(
            width: 120,
            child: AspectRatio(
              aspectRatio: 16 / 9,
              child: PosterArt(
                seed: v.posterSeed,
                thumbnail: v.thumbnail,
                radius: 0,
                showPlay: true,
                playSize: 28,
              ),
            ),
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.all(Spacing.s3),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    v.title,
                    style: t.label.copyWith(color: p.textPrimary),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  Text(v.channel, style: t.caption),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(right: Spacing.s3),
            child: Icon(
              Icons.check_circle_rounded,
              color: p.signalSync,
              size: 20,
            ),
          ),
        ],
      ),
    );
  }

  Widget _preview(BuildContext context, WatchtoPalette p, WtType t) {
    final v = _sharing ? null : _video;
    return LivingCard(
      index: 2,
      child: GlassSurface(
        gradient: p.panel,
        shadow: WtElevation.e2(p.isDark),
        radius: BorderRadius.circular(Radii.xl),
        padding: const EdgeInsets.all(Spacing.s4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (context.soulNight)
              Row(
                children: [
                  const Momo(mood: Mood.wave),
                  Expanded(child: Text('Your screening', style: t.h3)),
                ],
              )
            else
              Text(
                'PREVIEW',
                style: t.overline.copyWith(color: p.accentStrong),
              ),
            const SizedBox(height: Spacing.s3),
            AspectRatio(
              aspectRatio: 16 / 9,
              child: _sharing
                  ? const Icon(Icons.screen_share_rounded, size: 56)
                  : PosterArt(
                      seed: v?.posterSeed ?? 'watchto',
                      thumbnail: v?.thumbnail ?? '',
                      showPlay: true,
                    ),
            ),
            const SizedBox(height: Spacing.s4),
            ValueListenableBuilder<TextEditingValue>(
              valueListenable: _name,
              builder: (context, name, _) => Text(
                name.text.isEmpty
                    ? (v?.title ?? (_sharing ? 'Screen share' : 'Your room'))
                    : name.text,
                style: t.h3,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              '${_isPublic ? 'Public' : 'Private'} · ${_locked ? 'Locked' : 'Open'} · ${_allowVoice ? 'Voice on' : 'Voice off'}',
              style: t.caption,
            ),
            const SizedBox(height: Spacing.s3),
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: p.accentSoft,
                    borderRadius: BorderRadius.circular(Radii.sm),
                  ),
                  child: Text(
                    'You · Host',
                    style: t.caption.copyWith(color: p.accentStrong),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _bottomBar(BuildContext context, WatchtoPalette p, WtType t) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: p.bgRaised.withValues(alpha: 0.6),
        border: Border(top: BorderSide(color: p.borderHairline)),
      ),
      child: Row(
        children: [
          LivingControl(
            child: WtButton(
              label: 'Cancel',
              variant: WtButtonVariant.ghost,
              onPressed: () => Navigator.of(context).pop(),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: LivingControl(
              enabled: _ready,
              child: WtButton(
                expand: true,
                label: 'Create room',
                icon: Icons.play_arrow_rounded,
                size: WtButtonSize.lg,
                loading: _creating,
                onPressed:
                    _ready && (!_sharing || AppScope.of(context).backendReady)
                    ? _create
                    : null,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
