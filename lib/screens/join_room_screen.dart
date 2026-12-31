import 'package:flutter/material.dart';
import '../soul_night/living_motion.dart';
import '../soul_night/living_surfaces.dart';

import '../theme/tokens.dart';
import '../soul_night/appearance.dart';
import '../soul_night/souls.dart';
import '../theme/text_styles.dart';
import '../widgets/ambient_background.dart';
import '../widgets/wordmark.dart';
import '../widgets/buttons.dart';
import '../widgets/inputs.dart';
import '../widgets/misc.dart';
import '../models/models.dart';
import '../state/app_state.dart';
import '../routing/routes.dart';
import '../utils/utils.dart';
import 'room_screen.dart';

class JoinRoomScreen extends StatefulWidget {
  const JoinRoomScreen({super.key, this.initialCode});
  final String? initialCode;
  @override
  State<JoinRoomScreen> createState() => _JoinRoomScreenState();
}

class _JoinRoomScreenState extends State<JoinRoomScreen> {
  late final TextEditingController _code;
  Room? _preview;
  bool _resolving = false;
  bool _joining = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _code = TextEditingController(text: widget.initialCode ?? '');
    if (widget.initialCode != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _resolve());
    }
  }

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  Future<void> _resolve() async {
    if (!mounted || _resolving || _joining) return;
    final state = AppScope.of(context);
    final raw = _code.text.trim();
    if (raw.isEmpty) {
      setState(() => _error = 'Enter a room code or invite link.');
      return;
    }
    if (state.backendReady && parseRoomInvite(raw) == null) {
      setState(
        () => _error =
            'Enter the full 16-character room code or Watchto invite link.',
      );
      return;
    }
    setState(() {
      _resolving = true;
      _error = null;
      _preview = null;
    });
    Room? room;
    try {
      room = await state.resolveCode(raw);
    } catch (_) {
      if (mounted) {
        setState(() {
          _resolving = false;
          _error =
              'Could not reach online rooms. Check your connection and retry.';
        });
      }
      return;
    }
    if (!mounted) return;
    setState(() {
      _resolving = false;
      if (room == null) {
        _error = state.backendReady
            ? 'No room found for that code. Check it and try again.'
            : 'No local room found. Online rooms are unavailable on this build.';
      } else {
        _preview = room;
      }
    });
  }

  Future<void> _join() async {
    final state = AppScope.of(context);
    final room = _preview;
    if (room == null || _joining) return;
    setState(() => _joining = true);
    try {
      final joined = await state.confirmJoin(room);
      if (!mounted) return;
      state.openRoom(joined);
      Navigator.of(context).pushReplacement(fadeRoute(const RoomScreen(), stationaryPlayer: true));
    } catch (_) {
      if(mounted) setState(() { _joining=false; _error='Could not join room.'; _preview=null; });
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final t = context.type;
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: AmbientBackground(living:true,
        intensity: 1.8,
        child: SafeArea(
          child: Column(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: Spacing.s4,
                  vertical: Spacing.s3,
                ),
                child: Row(
                  children: [
                    LivingControl(child: WtIconButton(
                      icon: Icons.arrow_back_rounded,
                      tooltip: 'Back',
                      onPressed: () => Navigator.of(context).pop(),
                    )),
                    const SizedBox(width: Spacing.s3),
                    Expanded(
                      child: Text(
                        'Join a room',
                        style: t.h3,
                        textAlign: TextAlign.center,
                      ),
                    ),
                    const SizedBox(width: 52),
                  ],
                ),
              ),
              Expanded(
                child: Center(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(Spacing.s6),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 480),
                      child: LivingCard(panel:true,child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if(context.soulNight) Center(child:Momo(size:110,mood:_error!=null ? Mood.lost : _preview==null ? Mood.curious : Mood.wave)) else if (_preview == null)
                              const Center(child: OrbitMark(size: 78)),
                            const SizedBox(height: 24),
                            Text(
                              _preview == null
                                  ? 'Enter a code'
                                  : 'You\'re invited',
                              style: t.h2,
                              textAlign: TextAlign.center,
                            ),
                            const SizedBox(height: Spacing.s2),
                            Text(
                              _preview == null
                                  ? 'Ask the host for the room code or paste an invite link.'
                                  : 'Confirm and jump in — you\'ll join muted.',
                              textAlign: TextAlign.center,
                              style: t.body.copyWith(color: p.textSecondary),
                            ),
                            const SizedBox(height: Spacing.s6),
                            if (_preview == null) ...[
                              WtTextField(
                                controller: _code,
                                prefixIcon: Icons.tag_rounded,
                                label: 'Room code',
                                hint: AppScope.of(context).backendReady
                                    ? '16-character code or invite link'
                                    : 'Local room code',
                                enabled: !_resolving,
                                onSubmitted: (_) => _resolve(),
                              ),
                              if (_error != null) ...[
                                const SizedBox(height: Spacing.s3),
                                Text(
                                  _error!,
                                  style: t.caption.copyWith(
                                    color: p.signalDanger,
                                  ),
                                ),
                              ],
                              const SizedBox(height: Spacing.s5),
                              LivingControl(enabled:!_resolving,child: WtButton(
                                label: 'Find room',
                                icon: Icons.search_rounded,
                                expand: true,
                                size: WtButtonSize.lg,
                                loading: _resolving,
                                onPressed: _resolve,
                              )),
                            ] else ...[
                              LivingCard(index:1,child: Container(
                                decoration: BoxDecoration(
                                  gradient: p.panel,
                                  borderRadius: BorderRadius.circular(Radii.desktopPanel),
                                  border: p.reflection,
                                  boxShadow: WtElevation.e2(p.isDark),
                                ),
                                clipBehavior: Clip.antiAlias,
                                child: Column(
                                  children: [
                                    AspectRatio(
                                      aspectRatio: 16 / 7,
                                      child: PosterArt(
                                        seed: _preview!.video.posterSeed,
                                        thumbnail: _preview!.video.thumbnail,
                                        radius: 0,
                                        showPlay: true,
                                      ),
                                    ),
                                    Padding(
                                      padding: const EdgeInsets.all(Spacing.s4),
                                      child: Row(
                                        children: [
                                          Expanded(
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: [
                                                Text(
                                                  _preview!.name,
                                                  style: t.title,
                                                ),
                                                if (_preview!.host case final host?)
                                                  Text(
                                                    'Hosted by ${host.name}',
                                                    style: t.caption,
                                                  ),
                                              ],
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              )),
                              const SizedBox(height: Spacing.s5),
                              LivingControl(enabled:!_joining,child: WtButton(
                                label: 'Join room',
                                icon: Icons.login_rounded,
                                expand: true,
                                size: WtButtonSize.lg,
                                loading: _joining,
                                onPressed: _join,
                              )),
                              const SizedBox(height: Spacing.s2),
                              Center(
                                child: LivingControl(enabled:!_joining,child: TextButton(
                                  onPressed: _joining
                                      ? null
                                      : () => setState(() => _preview = null),
                                  child: Text(
                                    'Use a different code',
                                    style: t.label.copyWith(
                                      color: p.textSecondary,
                                    ),
                                  ),
                                )),
                              ),
                            ],
                          ],
                        ),
                      )),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
