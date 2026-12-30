import 'package:flutter/material.dart';

import '../soul_night/living_motion.dart';
import '../soul_night/living_surfaces.dart';

import '../theme/tokens.dart';
import '../theme/text_styles.dart';

class WtTextField extends StatelessWidget {
  const WtTextField({
    super.key,
    this.controller,
    this.label,
    this.hint,
    this.prefixIcon,
    this.suffix,
    this.obscure = false,
    this.errorText,
    this.helperText,
    this.onChanged,
    this.onSubmitted,
    this.keyboardType,
    this.maxLength,
    this.autofocus = false,
    this.enabled = true,
  });

  final TextEditingController? controller;
  final String? label;
  final String? hint;
  final IconData? prefixIcon;
  final Widget? suffix;
  final bool obscure;
  final String? errorText;
  final String? helperText;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final TextInputType? keyboardType;
  final int? maxLength;
  final bool autofocus;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final t = context.type;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (label != null) ...[
          Text(label!, style: t.label.copyWith(color: p.textSecondary)),
          const SizedBox(height: Spacing.s3),
        ],
        LivingControl(
          search: true,
          enabled: enabled,
          child: TextField(
            contextMenuBuilder: livingTextMenu,
            controller: controller,
            obscureText: obscure,
            enabled: enabled,
            autofocus: autofocus,
            keyboardType: keyboardType,
            maxLength: maxLength,
            onChanged: onChanged,
            onSubmitted: onSubmitted,
            style: t.bodyL.copyWith(color: p.textPrimary),
            cursorColor: p.accentBase,
            decoration: InputDecoration(
              hintText: hint,
              hintStyle: t.bodyL.copyWith(color: p.textTertiary),
              counterText: '',
              filled: true,
              fillColor: p.glassRegular,
              prefixIcon: prefixIcon == null
                  ? null
                  : Icon(prefixIcon, size: 20, color: p.textTertiary),
              suffixIcon: suffix,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: Spacing.s5,
                vertical: Spacing.s4,
              ),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(Radii.md),
                borderSide: BorderSide(color: p.borderHairline),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(Radii.md),
                borderSide: BorderSide(color: p.borderStrong),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(Radii.md),
                borderSide: BorderSide(
                  color: p.borderFocus,
                  width: WtSize.focus,
                ),
              ),
              errorBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(Radii.md),
                borderSide: BorderSide(color: p.signalDanger),
              ),
              focusedErrorBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(Radii.md),
                borderSide: BorderSide(
                  color: p.signalDanger,
                  width: WtSize.focus,
                ),
              ),
              errorText: errorText,
              errorStyle: t.caption.copyWith(color: p.signalDanger),
              helperText: helperText,
              helperStyle: t.caption,
            ),
          ),
        ),
      ],
    );
  }
}

class WtSearchField extends StatelessWidget {
  const WtSearchField({
    super.key,
    this.controller,
    this.hint = 'Search videos and rooms',
    this.onChanged,
    this.onSubmitted,
  });
  final TextEditingController? controller;
  final String hint;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final t = context.type;
    return LivingSearch(
      child: Container(
        constraints: const BoxConstraints(minHeight: WtSize.target),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(Radii.composer),
          gradient: p.sheen(p.smoked),
          boxShadow: WtElevation.e2(p.isDark),
        ),
        child: TextField(
          contextMenuBuilder: livingTextMenu,
          controller: controller,
          onChanged: onChanged,
          onSubmitted: onSubmitted,
          style: t.body.copyWith(color: p.textPrimary),
          cursorColor: p.accentBase,
          decoration: InputDecoration(
            isDense: true,
            filled: true,
            fillColor: p.glassRegular,
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(Radii.composer),
              borderSide: BorderSide(color: p.borderStrong),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(Radii.composer),
              borderSide: BorderSide(color: p.borderFocus, width: WtSize.focus),
            ),
            hintText: hint,
            hintStyle: t.body.copyWith(color: p.textTertiary),
            prefixIcon: Icon(
              Icons.search_rounded,
              size: 20,
              color: p.textTertiary,
            ),
            border: InputBorder.none,
            contentPadding: const EdgeInsets.symmetric(vertical: 14),
          ),
        ),
      ),
    );
  }
}

class WtSegmented<T> extends StatelessWidget {
  const WtSegmented({
    super.key,
    required this.value,
    required this.options,
    required this.onChanged,
  });
  final T value;
  final List<(T, String)> options;
  final ValueChanged<T>? onChanged;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final t = context.type;
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      children: [
        for (final option in options)
          Semantics(
            selected: option.$1 == value,
            child: LivingControl(
              enabled: onChanged != null,
              selected: option.$1 == value,
              child: TextButton(
                key: ValueKey((p.isDark, option.$1)),
                style: TextButton.styleFrom(
                  disabledForegroundColor: p.textTertiary,
                  minimumSize: const Size(58, 44),
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  backgroundColor: option.$1 == value
                      ? p.accentSoft
                      : p.glassRegular,
                  foregroundColor: option.$1 == value
                      ? p.accentStrong
                      : p.textSecondary,
                  side: BorderSide(
                    color: option.$1 == value ? p.accentBase : p.borderHairline,
                  ),
                  animationDuration: context.motion(WtMotion.fast),
                  textStyle: t.label,
                ),
                onPressed: onChanged == null
                    ? null
                    : () => onChanged!(option.$1),
                child: Text(option.$2),
              ),
            ),
          ),
      ],
    );
  }
}

class WtSwitch extends StatelessWidget {
  const WtSwitch({super.key, required this.value, required this.onChanged});
  final bool value;
  final ValueChanged<bool>? onChanged;
  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return LivingControl(
      enabled: onChanged != null,
      selected: value,
      child: Switch(
        value: value,
        onChanged: onChanged,
        activeThumbColor: p.textOnAccent,
        activeTrackColor: p.accentGradientStart,
        inactiveTrackColor: p.glassThick,
        inactiveThumbColor: p.textTertiary,
      ),
    );
  }
}
