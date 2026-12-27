import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/tokens.dart';

enum WtButtonVariant { primary, secondary, ghost, danger }

enum WtButtonSize { sm, md, lg }

class WtButton extends StatefulWidget {
  const WtButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.variant = WtButtonVariant.primary,
    this.size = WtButtonSize.md,
    this.icon,
    this.trailing,
    this.loading = false,
    this.expand = false,
    this.tooltip,
  });

  final String label;
  final VoidCallback? onPressed;
  final WtButtonVariant variant;
  final WtButtonSize size;
  final IconData? icon;
  final IconData? trailing;
  final bool loading;
  final bool expand;
  final String? tooltip;

  @override
  State<WtButton> createState() => _WtButtonState();
}

class _WtButtonState extends State<WtButton> {
  bool _hover = false;
  bool _press = false;
  bool _focus = false;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final enabled = widget.onPressed != null && !widget.loading;
    final reduce = context.reduceMotion;

    final height = switch (widget.size) {
      WtButtonSize.sm => WtSize.target,
      WtButtonSize.md => WtSize.target,
      WtButtonSize.lg => 52.0,
    };
    final hPad = switch (widget.size) {
      WtButtonSize.sm => 12.0,
      WtButtonSize.md => 16.0,
      WtButtonSize.lg => 18.0,
    };
    final fontSize = switch (widget.size) {
      WtButtonSize.sm => 13.0,
      WtButtonSize.md => 14.0,
      WtButtonSize.lg => 15.0,
    };
    final iconSize = switch (widget.size) {
      WtButtonSize.sm => 16.0,
      WtButtonSize.md => 18.0,
      WtButtonSize.lg => 20.0,
    };

    Color fg;
    Gradient? gradient;
    Color? fill;
    Border? border;
    List<BoxShadow> shadow = const [];

    switch (widget.variant) {
      case WtButtonVariant.primary:
        fg = p.textOnAccent;
        gradient = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: _hover
              ? [
                  Color.lerp(p.accentGradientStart, Colors.white, 0.08)!,
                  Color.lerp(p.accentGradientEnd, Colors.white, 0.05)!,
                ]
              : [p.accentGradientStart, p.accentGradientEnd],
        );
        border = Border.all(color: Colors.white24);
        shadow = [
          BoxShadow(
            color: p.accentGradientStart.withValues(alpha: _hover ? .42 : .25),
            blurRadius: 18,
            offset: const Offset(0, 6),
            spreadRadius: -5,
          ),
        ];
        break;
      case WtButtonVariant.secondary:
        fg = p.textPrimary;
        fill = _hover ? p.glassThick : p.glassRegular;
        border = Border.all(color: _hover ? p.borderStrong : p.borderHairline);
        break;
      case WtButtonVariant.ghost:
        fg = _hover ? p.accentStrong : p.textSecondary;
        fill = _hover
            ? p.accentSoft.withValues(alpha: 0.5)
            : Colors.transparent;
        break;
      case WtButtonVariant.danger:
        fg = p.signalDanger;
        fill = _hover
            ? p.signalDanger.withValues(alpha: 0.20)
            : p.signalDanger.withValues(alpha: 0.12);
        border = Border.all(color: p.signalDanger.withValues(alpha: 0.45));
        break;
    }

    if (!enabled && !widget.loading) {
      shadow = const [];
      fg = p.textSecondary;
      gradient = gradient == null
          ? null
          : LinearGradient(
              colors: [
                p.accentGradientStart.withValues(alpha: 0.4),
                p.accentGradientEnd.withValues(alpha: 0.4),
              ],
            );
      fill = p.glassRegular;
    }

    final label = Text(
      widget.label,
      style: TextStyle(
        color: fg,
        fontSize: fontSize,
        fontWeight: FontWeight.w600,
        letterSpacing: 0.1,
      ),
    );

    final child = widget.loading
        ? SizedBox(
            width: iconSize + 2,
            height: iconSize + 2,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              valueColor: AlwaysStoppedAnimation(fg),
            ),
          )
        : Row(
            mainAxisSize: widget.expand ? MainAxisSize.max : MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (widget.icon != null) ...[
                Icon(widget.icon, size: iconSize, color: fg),
                SizedBox(width: widget.size == WtButtonSize.sm ? 6 : 8),
              ],
              Flexible(child: label),
              if (widget.trailing != null) ...[
                SizedBox(width: 6),
                Icon(widget.trailing, size: iconSize, color: fg),
              ],
            ],
          );

    Widget body = AnimatedContainer(
      duration: reduce ? Duration.zero : WtMotion.fast,
      curve: WtMotion.standard,
      key: ValueKey(p.isDark),
      constraints: BoxConstraints(minHeight: height),
      padding: EdgeInsets.symmetric(horizontal: hPad),
      decoration: BoxDecoration(
        color: gradient == null ? fill : null,
        gradient: gradient,
        borderRadius: BorderRadius.circular(Radii.pill),
        border: _focus ? Border.all(color: p.borderFocus, width: 2) : border,
        boxShadow: shadow,
      ),
      child: Center(
        widthFactor: widget.expand ? null : 1,
        heightFactor: 1,
        child: child,
      ),
    );

    body = AnimatedScale(
      scale: _press ? 0.97 : 1,
      duration: context.motion(_press ? WtMotion.press : WtMotion.fast),
      child: body,
    );

    Widget result = FocusableActionDetector(
      enabled: enabled,
      onShowFocusHighlight: (v) => setState(() => _focus = v),
      shortcuts: const {
        SingleActivator(LogicalKeyboardKey.enter): ActivateIntent(),
        SingleActivator(LogicalKeyboardKey.space): ActivateIntent(),
      },
      actions: {
        ActivateIntent: CallbackAction<ActivateIntent>(
          onInvoke: (_) {
            widget.onPressed?.call();
            return null;
          },
        ),
      },
      child: Semantics(
        button: true,
        enabled: enabled,
        label: widget.label,
        child: MouseRegion(
          cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
          onEnter: (_) => setState(() => _hover = true),
          onExit: (_) => setState(() => _hover = false),
          child: GestureDetector(
            onTapDown: enabled ? (_) => setState(() => _press = true) : null,
            onTapUp: enabled ? (_) => setState(() => _press = false) : null,
            onTapCancel: enabled ? () => setState(() => _press = false) : null,
            onTap: enabled ? widget.onPressed : null,
            child: body,
          ),
        ),
      ),
    );
    if (widget.tooltip != null) {
      result = Tooltip(message: widget.tooltip!, child: result);
    }
    return result;
  }
}

class WtIconButton extends StatefulWidget {
  const WtIconButton({
    super.key,
    required this.icon,
    required this.onPressed,
    required this.tooltip,
    this.size = 44,
    this.filled = true,
    this.active = false,
    this.activeColor,
  });

  final IconData icon;
  final VoidCallback? onPressed;
  final String tooltip;
  final double size;
  final bool filled;
  final bool active;
  final Color? activeColor;

  @override
  State<WtIconButton> createState() => _WtIconButtonState();
}

class _WtIconButtonState extends State<WtIconButton> {
  bool _hover = false;
  bool _focus = false;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final enabled = widget.onPressed != null;
    final accent = widget.activeColor ?? p.accentStrong;
    final bg = widget.active
        ? accent.withValues(alpha: 0.18)
        : (_hover && widget.filled
              ? p.glassThick
              : (widget.filled ? p.glassRegular : Colors.transparent));
    final fg = !enabled
        ? p.textDisabled
        : widget.active
        ? accent
        : (_hover ? p.textPrimary : p.textSecondary);

    return FocusableActionDetector(
      enabled: enabled,
      onShowFocusHighlight: (v) => setState(() => _focus = v),
      shortcuts: const {
        SingleActivator(LogicalKeyboardKey.enter): ActivateIntent(),
        SingleActivator(LogicalKeyboardKey.space): ActivateIntent(),
      },
      actions: {
        ActivateIntent: CallbackAction<ActivateIntent>(
          onInvoke: (_) {
            widget.onPressed?.call();
            return null;
          },
        ),
      },
      child: Tooltip(
        message: widget.tooltip,
        child: Semantics(
          button: true,
          enabled: enabled,
          label: widget.tooltip,
          child: MouseRegion(
            cursor: enabled
                ? SystemMouseCursors.click
                : SystemMouseCursors.basic,
            onEnter: (_) => setState(() => _hover = true),
            onExit: (_) => setState(() => _hover = false),
            child: GestureDetector(
              onTap: enabled ? widget.onPressed : null,
              child: AnimatedContainer(
                duration: context.motion(WtMotion.hover),
                width: widget.size,
                height: widget.size,
                decoration: BoxDecoration(
                  color: bg,
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: _focus
                        ? p.borderFocus
                        : (widget.filled
                              ? p.borderHairline
                              : Colors.transparent),
                    width: _focus ? 2 : 1,
                  ),
                ),
                child: Icon(widget.icon, size: widget.size * 0.5, color: fg),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
