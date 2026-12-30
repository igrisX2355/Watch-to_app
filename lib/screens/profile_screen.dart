import 'package:flutter/material.dart';
import '../soul_night/living_motion.dart';
import '../soul_night/living_surfaces.dart';

import '../theme/tokens.dart';
import '../theme/text_styles.dart';
import '../widgets/glass_surface.dart';
import '../widgets/avatar.dart';
import '../soul_night/appearance.dart';
import '../soul_night/themes.dart';
import '../soul_night/prism_widgets.dart';
import '../widgets/social_sheet.dart';
import '../widgets/inputs.dart';
import '../state/app_state.dart';
import '../models/models.dart';

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});
  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  bool _autoplay = true;
  bool _captions = true;
  double _speed = 1.0;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final p = context.palette;
    final t = context.type;
    final compact = MediaQuery.sizeOf(context).width < 900;
    final user = state.user;

    return SingleChildScrollView(
      padding: context.pageInsets,
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 940),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(context.soulNight ? 'Your constellation' : 'Profile & preferences', style: compact ? t.h2 : t.h1),
              const SizedBox(height: 24),
              if(context.soulNight) Center(child:Column(children:[
                WtAvatar(seed:user?.avatarSeed??'you',name:user?.name??'You',size:112,showRing:false),
                Text(user?.name??'You',style:t.h2,textAlign:TextAlign.center),
                Text('Ready to watch',style:t.label.copyWith(color:p.signalInfo)),
              ])) else LivingCard(child: GlassSurface(
                gradient: p.panel,
                radius: BorderRadius.circular(Radii.xl),
                shadow: WtElevation.e2(p.isDark),
                padding: const EdgeInsets.all(20),
                child: Row(
                  children: [
                    if (context.appearance?.living == true)
                      HeroMode(enabled:!context.prismStill, child:Hero(tag:'living-profile',child:PrismAvatar(name:user?.name ?? 'You',seed:user?.avatarSeed ?? 'you',size:64)))
                    else WtAvatar(
                      seed: user?.avatarSeed ?? 'you',
                      name: user?.name ?? 'You',
                      size: 64,
                    ),
                    const SizedBox(width: Spacing.s5),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(user?.name ?? 'You', style: t.h2),
                          const SizedBox(height: 2),
                          Text(
                            'Ready to watch',
                            style: t.label.copyWith(color: p.accentStrong),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              )),
              const SizedBox(height: Spacing.s6),
              Wrap(children:[
                LivingControl(child: TextButton.icon(onPressed:()=>editGuest(context),icon:const Icon(Icons.edit),label:const Text('Edit profile'))),
                if(state.backendReady)LivingControl(child: TextButton.icon(onPressed:()=>showFriends(context),icon:Badge.count(count:state.notifications,isLabelVisible:state.notifications>0,child:const Icon(Icons.people_alt_outlined)),label:const Text('Friends & invites'))),
              ]),
              _section(context, 'Appearance', p, t, [
                const ThemeEntry(),
                if(!context.soulNight) Wrap(
                  spacing: 16,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text('Theme', style: t.body),
                    WtSegmented<ThemeMode>(
                      value: state.themeMode,
                      options: const [
                        (ThemeMode.dark, 'Dark'),
                        (ThemeMode.light, 'Light'),
                        (ThemeMode.system, 'System'),
                      ],
                      onChanged: state.setThemeMode,
                    ),
                  ],
                ),
              ]),
              const SizedBox(height: Spacing.s5),
              _section(context, 'Playback', p, t, [
                _toggleRow(
                  context,
                  'Force fullscreen',
                  state.forceFullscreen,
                  state.setForceFullscreen,
                ),
                Text(
                  'Zoom to fill the screen. Edges may be cropped.',
                  style: t.caption,
                ),
                Divider(color: p.borderHairline, height: Spacing.s6),
                _toggleRow(
                  context,
                  'Autoplay when the room starts',
                  _autoplay,
                  (v) => setState(() => _autoplay = v),
                ),
                Divider(color: p.borderHairline, height: Spacing.s6),
                _toggleRow(
                  context,
                  'Turn captions on by default',
                  _captions,
                  (v) => setState(() => _captions = v),
                ),
                Divider(color: p.borderHairline, height: Spacing.s6),
                Text(
                  'Default playback speed',
                  style: t.body.copyWith(color: p.textPrimary),
                ),
                const SizedBox(height: Spacing.s3),
                Align(
                  alignment: Alignment.centerLeft,
                  child: WtSegmented<double>(
                    value: _speed,
                    options: const [
                      (0.75, '0.75×'),
                      (1.0, '1×'),
                      (1.25, '1.25×'),
                      (1.5, '1.5×'),
                    ],
                    onChanged: (v) => setState(() => _speed = v),
                  ),
                ),
                Divider(color: p.borderHairline, height: Spacing.s6),
                Text(
                  'Default video quality',
                  style: t.body.copyWith(color: p.textPrimary),
                ),
                const SizedBox(height: Spacing.s3),
                Align(
                  alignment: Alignment.centerLeft,
                  child: WtSegmented<String>(
                    value: state.defaultQuality,
                    options: [
                      for (final quality in kVideoQualities) (quality, quality),
                    ],
                    onChanged: state.setDefaultQuality,
                  ),
                ),
                const SizedBox(height: Spacing.s2),
                Text(
                  'Fine-tune per room from the player’s settings menu.',
                  style: t.caption.copyWith(color: p.textTertiary),
                ),
              ]),
              const SizedBox(height: Spacing.s5),
              _section(context, 'Audio & voice', p, t, [
                _infoRow(context, 'Microphone', 'System default', p, t),
                Divider(color: p.borderHairline, height: Spacing.s6),
                _infoRow(context, 'Output', 'System default', p, t),
              ]),
              const SizedBox(height: Spacing.s6),
              Text('Watchto · v0.1 · design preview', style: t.caption),
            ],
          ),
        ),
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
    final icon = switch (title) {
      'Appearance' => Icons.dark_mode_outlined,
      'Playback' => Icons.play_circle_outline_rounded,
      _ => Icons.headphones_outlined,
    };
    final heading = Row(
      children: [
        Icon(icon, color: p.accentStrong, size: 22),
        const SizedBox(width: 10),
        Expanded(child: Text(title, style: t.title)),
      ],
    );
    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: children,
    );
    return LivingCard(index: switch(title) {'Appearance'=>1,'Playback'=>2,_=>3},child: GlassSurface(
      tier: GlassTier.thin,
      radius: BorderRadius.circular(Radii.desktopPanel),
      padding: EdgeInsets.all(context.isCompact ? 16 : 20),
      child: LayoutBuilder(
        builder: (context, bounds) => bounds.maxWidth >= 680
            ? Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(width: 216, child: heading),
                  Expanded(child: content),
                ],
              )
            : Column(children: [heading, const SizedBox(height: 16), content]),
      ),
    ));
  }

  Widget _toggleRow(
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

  Widget _infoRow(
    BuildContext context,
    String label,
    String value,
    WatchtoPalette p,
    WtType t,
  ) {
    return Row(
      children: [
        Expanded(
          child: Text(label, style: t.body.copyWith(color: p.textPrimary)),
        ),
        Flexible(
          child: Text(value, style: t.caption, textAlign: TextAlign.end),
        ),
      ],
    );
  }
}
