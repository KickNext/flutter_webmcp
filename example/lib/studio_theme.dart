import 'package:flutter/widgets.dart';

/// KickNext Studio color tokens for pure-`widgets.dart` dark and light themes.
final class StudioPalette {
  const StudioPalette({
    required this.isDark,
    required this.bg,
    required this.surface,
    required this.surfaceRaised,
    required this.inset,
    required this.border,
    required this.borderStrong,
    required this.text,
    required this.muted,
    required this.faint,
    required this.blue,
    required this.green,
    required this.amber,
    required this.red,
    required this.purple,
  });

  final bool isDark;
  final Color bg;
  final Color surface;
  final Color surfaceRaised;
  final Color inset;
  final Color border;
  final Color borderStrong;
  final Color text;
  final Color muted;
  final Color faint;
  final Color blue;
  final Color green;
  final Color amber;
  final Color red;
  final Color purple;

  static const dark = StudioPalette(
    isDark: true,
    bg: Color(0xFF000000),
    surface: Color(0xFF0B0B0C),
    surfaceRaised: Color(0xFF121316),
    inset: Color(0xFF1A1C20),
    border: Color(0xFF282B30),
    borderStrong: Color(0xFF3E424A),
    text: Color(0xFFF1F3F4),
    muted: Color(0xFF9AA0A6),
    faint: Color(0xFF6B7078),
    blue: Color(0xFF8AB4F8),
    green: Color(0xFF81C995),
    amber: Color(0xFFFDD663),
    red: Color(0xFFF28B82),
    purple: Color(0xFFD7AEFB),
  );

  static const light = StudioPalette(
    isDark: false,
    bg: Color(0xFFF8F9FA),
    surface: Color(0xFFFFFFFF),
    surfaceRaised: Color(0xFFF1F3F4),
    inset: Color(0xFFE8EAED),
    border: Color(0xFFDADCE0),
    borderStrong: Color(0xFFBDC1C6),
    text: Color(0xFF202124),
    muted: Color(0xFF5F6368),
    faint: Color(0xFF80868B),
    blue: Color(0xFF1A73E8),
    green: Color(0xFF188038),
    amber: Color(0xFFB06000),
    red: Color(0xFFD93025),
    purple: Color(0xFF8430CE),
  );

  Color get onAccent =>
      isDark ? const Color(0xFF0B0B0C) : const Color(0xFFFFFFFF);

  Color wash(Color accent, [double? alpha]) =>
      accent.withValues(alpha: alpha ?? (isDark ? 0.12 : 0.10));

  Color stroke(Color accent, [double? alpha]) =>
      accent.withValues(alpha: alpha ?? (isDark ? 0.42 : 0.35));

  TextStyle sans({
    double size = 13.5,
    FontWeight weight = FontWeight.w400,
    Color? color,
    double height = 1.45,
    double letterSpacing = 0,
  }) {
    return TextStyle(
      fontSize: size,
      fontWeight: weight,
      color: color ?? text,
      height: height,
      letterSpacing: letterSpacing,
      fontFamilyFallback: const [
        'Inter',
        'Segoe UI',
        '-apple-system',
        'BlinkMacSystemFont',
        'sans-serif',
      ],
    );
  }

  TextStyle mono({
    double size = 12,
    FontWeight weight = FontWeight.w400,
    Color? color,
    double height = 1.45,
    double letterSpacing = 0,
  }) {
    return TextStyle(
      fontSize: size,
      fontWeight: weight,
      color: color ?? muted,
      height: height,
      letterSpacing: letterSpacing,
      fontFamilyFallback: const [
        'JetBrains Mono',
        'Cascadia Mono',
        'Consolas',
        'Menlo',
        'monospace',
      ],
    );
  }
}

/// Interactive bordered pill button with hover feedback in pure `widgets.dart`.
class StudioButton extends StatefulWidget {
  const StudioButton({
    super.key,
    required this.palette,
    required this.label,
    required this.onTap,
    this.accent,
    this.filled = false,
    this.enabled = true,
    this.compact = false,
    this.leadingDot,
    this.mono = true,
  });

  final StudioPalette palette;
  final String label;
  final VoidCallback? onTap;
  final Color? accent;
  final bool filled;
  final bool enabled;
  final bool compact;
  final Color? leadingDot;
  final bool mono;

  @override
  State<StudioButton> createState() => _StudioButtonState();
}

class _StudioButtonState extends State<StudioButton> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    final active = widget.enabled && widget.onTap != null;
    final accent = widget.accent ?? p.blue;

    final Color bg;
    final Color border;
    final Color fg;

    if (!active) {
      bg = p.inset.withValues(alpha: 0.45);
      border = p.border;
      fg = p.faint;
    } else if (widget.filled) {
      bg = _hovered ? accent.withValues(alpha: 0.88) : accent;
      border = accent;
      fg = p.onAccent;
    } else if (widget.accent != null) {
      bg = p.wash(accent, _hovered ? 0.20 : 0.11);
      border = p.stroke(accent, _hovered ? 0.65 : 0.38);
      fg = accent;
    } else {
      bg = _hovered ? p.inset : p.surfaceRaised;
      border = _hovered ? p.borderStrong : p.border;
      fg = p.text;
    }

    return MouseRegion(
      cursor: active ? SystemMouseCursors.click : SystemMouseCursors.basic,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        onTap: active ? widget.onTap : null,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 120),
          padding: EdgeInsets.symmetric(
            horizontal: widget.compact ? 10 : 12,
            vertical: widget.compact ? 6 : 8,
          ),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: border),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (widget.leadingDot != null) ...[
                Container(
                  width: 7,
                  height: 7,
                  decoration: BoxDecoration(
                    color: widget.leadingDot,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 7),
              ],
              Text(
                widget.label,
                style: widget.mono
                    ? p.mono(
                        size: widget.compact ? 11.5 : 12,
                        weight: FontWeight.w600,
                        color: fg,
                        height: 1.15,
                      )
                    : p.sans(
                        size: widget.compact ? 12 : 12.5,
                        weight: FontWeight.w600,
                        color: fg,
                        height: 1.15,
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Compact non-interactive status or metadata tag.
class StudioBadge extends StatelessWidget {
  const StudioBadge({
    super.key,
    required this.palette,
    required this.label,
    this.accent,
    this.dotColor,
  });

  final StudioPalette palette;
  final String label;
  final Color? accent;
  final Color? dotColor;

  @override
  Widget build(BuildContext context) {
    final p = palette;
    final color = accent ?? p.muted;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: accent != null ? p.wash(accent!) : p.inset,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(
          color: accent != null ? p.stroke(accent!, 0.35) : p.border,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (dotColor != null) ...[
            Container(
              width: 6,
              height: 6,
              decoration: BoxDecoration(
                color: dotColor,
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: 6),
          ],
          Text(
            label,
            style: p.mono(
              size: 11,
              weight: FontWeight.w600,
              color: color,
              height: 1.1,
            ),
          ),
        ],
      ),
    );
  }
}

/// Framed surface container used for studio panels.
class StudioPanel extends StatelessWidget {
  const StudioPanel({
    super.key,
    required this.palette,
    required this.child,
    this.padding = const EdgeInsets.all(18),
  });

  final StudioPalette palette;
  final Widget child;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: palette.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: palette.border),
      ),
      child: child,
    );
  }
}
