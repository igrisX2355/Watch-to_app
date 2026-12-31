import 'package:flutter/material.dart';

import '../state/app_state.dart';
import '../theme/text_styles.dart';
import '../theme/tokens.dart';
import '../widgets/panel_sheet.dart';
import 'appearance.dart';
import 'sky.dart';
import 'souls.dart';
import 'prism_settings.dart';
import 'prism_widgets.dart';
import 'living_motion.dart';
import 'living_stage.dart';
import 'nightscape_world.dart';
import 'obsidian.dart';

Future<void> showThemes(BuildContext context) => showModalBottomSheet<void>(
  context: context,
  useSafeArea: true,
  isScrollControlled: true,
  backgroundColor: Colors.transparent,
  barrierColor: context.appearance?.living == true
      ? const Color(0x99050918)
      : null,
  sheetAnimationStyle: context.sheetMotion,
  builder: (context) => ListenableBuilder(
    listenable: AppScope.read(context).appearance,
    builder: (context, _) => context.appearance?.living == true
        ? const LivingOverlay(
            child: PrismSheet(title: 'Appearance', frosted: true, child: _Themes()),
          )
        : const PanelSheet(
            icon: Icons.auto_awesome_rounded,
            title: 'Themes',
            subtitle: 'Only changes how Soul Watch looks on this device.',
            child: _Themes(),
          ),
  ),
);

class ThemeEntry extends StatelessWidget {
  const ThemeEntry({super.key, this.room = false});
  final bool room;
  @override
  Widget build(BuildContext context) => Material(
    type: MaterialType.transparency,
    child: LivingControl(
      card: true,
      child: ListTile(
        contentPadding: EdgeInsets.zero,
        onTap: () => showThemes(context),
        leading: Icon(
          Icons.auto_awesome_rounded,
          color: context.palette.accentStrong,
        ),
        title: Text(room ? 'My appearance' : 'Themes'),
        subtitle: Text(
          context.nightscape
              ? 'Soul Nightscape'
              : context.appearance?.prism == true
              ? 'Prism Glass'
              : context.soulNight
              ? 'Soul Night'
              : 'Classic',
        ),
        trailing: const Icon(Icons.chevron_right_rounded),
      ),
    ),
  );
}

class _Themes extends StatefulWidget {
  const _Themes();
  @override
  State<_Themes> createState() => _ThemesState();
}

class _ThemesState extends State<_Themes> {
  double? _drag;
  @override
  Widget build(BuildContext context) {
    final controller = AppScope.read(context).appearance;
    return Material(
      type: MaterialType.transparency,
      child: ListenableBuilder(
        listenable: controller,
        builder: (context, _) => controller.living
            ? const PrismSettings(embedded: true)
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  LivingStage(
                    requested:
                        context.soulStill ||
                            context.prismStill ||
                            controller.night && !context.animateSouls
                        ? LivingTier.reduced
                        : LivingTier.balanced,
                    child: LayoutBuilder(
                      builder: (context, bounds) => Wrap(
                        children: [
                          for (final experience in UiExperience.values)
                            SizedBox(
                              width:
                                  bounds.maxWidth /
                                  (bounds.maxWidth < 600 ? 2 : 4),
                              child: Padding(
                                padding: const EdgeInsets.all(4),
                                child: _Preview(experience, controller),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                  if (controller.night) ...[
                    const SizedBox(height: 18),
                    Text('Customize your universe', style: context.type.title),
                    for (final feature in SoulFeature.values)
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(feature.label),
                        subtitle: feature == SoulFeature.animations
                            ? const Text(
                                'Stop character movement and pop-out dances without changing the sky.',
                              )
                            : null,
                        value: controller.enabled(feature),
                        onChanged:
                            !controller.enabled(SoulFeature.animations) &&
                                (feature == SoulFeature.reactions ||
                                    feature == SoulFeature.avatars)
                            ? null
                            : (_) => controller.update(toggle: feature),
                        secondary: Icon(feature.icon),
                      ),
                    const Text('Effects intensity'),
                    Slider(
                      value: _drag ?? controller.intensity,
                      divisions: 10,
                      onChanged: (value) => setState(() => _drag = value),
                      onChangeEnd: (value) {
                        _drag = null;
                        controller.update(intensity: value);
                      },
                    ),
                    const Text('Motion'),
                    Wrap(
                      spacing: 6,
                      children: [
                        for (final motion in SoulMotion.values)
                          ChoiceChip(
                            label: Text(switch (motion) {
                              SoulMotion.reduced => 'Reduced',
                              SoulMotion.balanced => 'Balanced',
                              SoulMotion.full => 'Full',
                            }),
                            selected: motion == controller.motion,
                            onSelected: (_) =>
                                controller.update(motion: motion),
                          ),
                      ],
                    ),
                    if (MediaQuery.disableAnimationsOf(context))
                      const Text('System reduced motion is active.'),
                    TextButton(
                      onPressed: () => controller.update(reset: true),
                      child: const Text('Reset to defaults'),
                    ),
                  ],
                ],
              ),
      ),
    );
  }
}

class _Preview extends StatelessWidget {
  const _Preview(this.experience, this.controller);
  final UiExperience experience;
  final AppearanceController controller;
  @override
  Widget build(BuildContext context) {
    final night = experience == UiExperience.soulNight;
    final selected = experience == controller.experience;
    final prism = experience == UiExperience.prismGlass;
    final sky = experience == UiExperience.nightscape;
    final label = sky
        ? 'Soul Nightscape'
        : prism
        ? 'Prism Glass'
        : night
        ? 'Soul Night'
        : 'Classic';
    final sample = Padding(
      padding: const EdgeInsets.all(10),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          if (night)
            const SoulAvatar(Soul.momo, size: 54)
          else
            const Icon(
              Icons.play_circle_fill_rounded,
              color: Color(0xffbf9aff),
              size: 42,
            ),
          if (!night) const SizedBox(height: 10),
          Row(
            children: [
              for (var index = 0; index < (night ? 3 : 2); index++)
                Expanded(
                  child: Container(
                    margin: const EdgeInsets.all(2),
                    height: night ? 19 : 27,
                    decoration: BoxDecoration(
                      color: index == 1 ? Colors.white24 : Colors.white12,
                      borderRadius: BorderRadius.circular(6),
                    ),
                  ),
                ),
            ],
          ),
          if (night)
            Container(
              margin: const EdgeInsets.only(top: 6),
              width: 52,
              height: 5,
              decoration: const ShapeDecoration(
                color: Colors.white54,
                shape: StadiumBorder(),
              ),
            ),
        ],
      ),
    );
    final choice = Semantics(
      selected: selected,
      button: true,
      child: InkWell(
        onTap: () => controller.update(experience: experience),
        child: Column(
          children: [
            Container(
              height: 124,
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(
                color: const Color(0xff141425),
                border: Border.all(
                  width: 2,
                  color: selected
                      ? context.palette.borderFocus
                      : context.palette.borderHairline,
                ),
                borderRadius: BorderRadius.circular(20),
              ),
              child: sky
                  ? const Stack(
                      fit: StackFit.expand,
                      children: [
                        NightscapeWorld(),
                        ObsidianOrbit(),
                        Positioned(
                          bottom: 6,
                          right: 8,
                          child: NightscapeSoul(identity: 'nova', size: 32),
                        ),
                      ],
                    )
                  : prism
                  ? const PrismScene(
                      child: Padding(
                        padding: EdgeInsets.all(4),
                        child: PrismSculpture(),
                      ),
                    )
                  : night && context.appearance != null
                  ? NightSky(child: sample)
                  : sample,
            ),
            const SizedBox(height: 8),
            Wrap(
              alignment: WrapAlignment.center,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 4,
              children: [
                Icon(
                  selected ? Icons.check_circle : Icons.circle_outlined,
                  size: 18,
                ),
                Text(label, style: context.type.label),
              ],
            ),
          ],
        ),
      ),
    );
    if (!sky && !prism) return choice;
    return LivingEntry(
      index: sky ? 1 : 0,
      child: LivingControl(card: true, selected: selected, child: choice),
    );
  }
}
