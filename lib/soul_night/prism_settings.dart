import 'package:flutter/material.dart';

import 'appearance.dart';
import 'living_choice.dart';
import 'living_stage.dart';
import 'living_motion.dart';
import 'prism_lobby.dart';
import 'prism_widgets.dart';
import 'v2_tokens.dart';
import 'nightscape_lobby.dart';

class PrismSettings extends StatelessWidget {
  const PrismSettings({super.key, this.embedded = false, this.onProfile});
  final bool embedded;
  final VoidCallback? onProfile;

  @override
  Widget build(BuildContext context) {
    final controller = context.appearance!;
    final osReduced =
        MediaQuery.disableAnimationsOf(context) ||
        MediaQuery.accessibleNavigationOf(context);
    final highContrast = MediaQuery.highContrastOf(context);
    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!embedded)
          context.nightscape
              ? const NightscapeHero(settings: true)
              : const PrismHero(settings: true),
        LivingEntry(
          index: 1,
          child: PrismPane(
            cut: true,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  context.nightscape
                      ? 'AFTER HOURS / 04'
                      : 'OPTIONAL THEME / 03',
                  style: TextStyle(
                    color: context.glassInk,
                    fontFamily: 'monospace',
                    fontSize: 12,
                  ),
                ),
                const SizedBox(height: 14),
                Text(
                  context.nightscape ? 'Soul Nightscape' : 'Prism Glass',
                  style: TextStyle(
                    color: context.glassInk,
                    fontSize: 32,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  context.nightscape
                      ? 'A little light in the deep black.'
                      : 'Lavender. Ice. A little peach.',
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 26),
        Text(
          'CHOOSE YOUR ATMOSPHERE',
          style: TextStyle(
            fontSize: 12,
            fontFamily: 'monospace',
            color: context.glassInk,
          ),
        ),
        const SizedBox(height: 14),
        Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            for (final (experience, label) in const [
              (UiExperience.soulNight, 'Soul'),
              (UiExperience.classic, 'Classic'),
              (UiExperience.prismGlass, 'Prism'),
              (UiExperience.nightscape, 'Nightscape'),
            ])
              LivingChoice(
                label: experience == controller.experience
                    ? '$label / selected'
                    : label,
                selected: experience == controller.experience,
                onPressed: () => controller.update(experience: experience),
              ),
          ],
        ),
        const SizedBox(height: 26),
        LivingEntry(
          index: 2,
          child: PrismPane(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
            child: Column(
              children: [
                LivingControl(
                  card: true,
                  enabled: !osReduced,
                  selected: controller.prismMotion == SoulMotion.reduced,
                  child: SwitchListTile.adaptive(
                    key: const ValueKey('prism-reduced-motion'),
                    contentPadding: EdgeInsets.zero,
                    title: const Text(
                      'Reduced motion',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                    subtitle: Text(
                      osReduced
                          ? 'Your device requests static effects.'
                          : 'Static art. No drifting panes.',
                    ),
                    value:
                        osReduced ||
                        controller.prismMotion == SoulMotion.reduced,
                    onChanged: osReduced
                        ? null
                        : (value) => controller.update(
                            prismMotion: value
                                ? SoulMotion.reduced
                                : SoulMotion.balanced,
                          ),
                  ),
                ),
                const Divider(height: 28),
                LivingControl(
                  card: true,
                  enabled: !highContrast,
                  selected: controller.prismReadability,
                  child: SwitchListTile.adaptive(
                    key: const ValueKey('prism-readability'),
                    contentPadding: EdgeInsets.zero,
                    title: const Text(
                      'Readability',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                    subtitle: Text(
                      highContrast
                          ? 'Your device requests solid glass.'
                          : 'Solid glass for higher contrast.',
                    ),
                    value: highContrast || controller.prismReadability,
                    onChanged: highContrast
                        ? null
                        : (value) => controller.update(prismReadability: value),
                  ),
                ),
                const Divider(height: 28),
                const ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                    'Text size',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                  subtitle: Text('Follows your device setting.'),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 24),
        Text(
          'EFFECTS PROFILE',
          style: TextStyle(
            fontSize: 12,
            fontFamily: 'monospace',
            color: context.glassInk,
          ),
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            for (final (index, tier) in <LivingTier?>[
              null,
              ...LivingTier.values,
            ].indexed)
              LivingEntry(
                index: index,
                travel: 8,
                child: LivingChoice(
                  label: tier == LivingTier.reduced
                      ? 'Still'
                      : tier?.label ?? 'Automatic',
                  selected:
                      tier ==
                      (osReduced ? LivingTier.reduced : controller.livingTier),
                  onPressed: osReduced
                      ? null
                      : () => controller.selectLivingTier(tier),
                ),
              ),
          ],
        ),
        const SizedBox(height: 16),
        Text(
          'Active: ${(LivingStage.of(context)?.tier ?? controller.livingTier ?? LivingTier.balanced).label} · Still is reduced motion. Other tiers adapt to frame load up to your choice.',
          style: TextStyle(color: context.glassMuted),
        ),
        const SizedBox(height: 8),
        Text(
          'This device only. Your room and playback stay the same.',
          style: TextStyle(color: context.glassMuted),
        ),
        if (!embedded && onProfile != null) ...[
          const SizedBox(height: 24),
          PrismAction(
            label: 'Profile & preferences',
            icon: Icons.person_outline,
            onPressed: onProfile,
          ),
        ],
      ],
    );
    return embedded
        ? PrismLook(child: content)
        : SingleChildScrollView(
            key: const PageStorageKey('prism-settings'),
            padding: const EdgeInsets.fromLTRB(22, 24, 22, 30),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  maxWidth: PrismTokens.maxContentWidth,
                ),
                child: content,
              ),
            ),
          );
  }
}
