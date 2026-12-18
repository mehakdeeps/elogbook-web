import 'dart:ui' show FontFeature;
import 'package:flutter/material.dart';
import 'holo.dart';

final themeMode = ValueNotifier<ThemeMode>(ThemeMode.light);

/// Rotating two-sided hologram behind every screen (can be turned off in Settings).
final showHolo = ValueNotifier<bool>(true);

class C {
  static const cyan = Color(0xFF2FD5FF);
  static const blue = Color(0xFF4C7DFF);
  static const amber = Color(0xFFFFB020);
  static const red = Color(0xFFFF5470);
  static const green = Color(0xFF38E8A0);
  static const violet = Color(0xFFB07CFF);
  static const pink = Color(0xFFFF5CA8);
  static const orange = Color(0xFFFF8A3D);
  static const lime = Color(0xFF9BE564);
  static const teal = Color(0xFF19C3B1);
  static const indigo = Color(0xFF6C63FF);
}

/// Bright game-style colour pairs used by [GameTile] (first = start, second = end of the gradient).
class Tiles {
  static const sky = [Color(0xFF1FB6FF), Color(0xFF3D5AFE)];
  static const grape = [Color(0xFFB07CFF), Color(0xFFFF5CA8)];
  static const sunset = [Color(0xFFFFB020), Color(0xFFFF6B3D)];
  static const mint = [Color(0xFF19C3B1), Color(0xFF38C172)];
  static const berry = [Color(0xFFFF5CA8), Color(0xFFD6336C)];
  static const night = [Color(0xFF6C63FF), Color(0xFF2B2F8F)];
  static const lava = [Color(0xFFFF7A59), Color(0xFFE0245E)];
  static const lime = [Color(0xFF9BE564), Color(0xFF2FA84F)];
}

ThemeData buildTheme(Brightness b) {
  final dark = b == Brightness.dark;
  final fg = dark ? Colors.white : const Color(0xFF14264F);
  final cs = ColorScheme.fromSeed(seedColor: C.blue, brightness: b).copyWith(
    primary: dark ? C.cyan : const Color(0xFF1E7BFF),
    surface: dark ? const Color(0xFF222F66) : Colors.white,
  );
  const stadium = StadiumBorder();
  return ThemeData(
    useMaterial3: true,
    colorScheme: cs,
    scaffoldBackgroundColor: dark ? const Color(0xFF0F1741) : const Color(0xFFDDF1FF),
    appBarTheme: AppBarTheme(
      backgroundColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: true,
      foregroundColor: fg,
      titleTextStyle: TextStyle(fontSize: 20, letterSpacing: 1.2, fontWeight: FontWeight.w900, color: fg),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: Colors.transparent,
      indicatorColor: cs.primary.withValues(alpha: .20),
      labelTextStyle: const WidgetStatePropertyAll(TextStyle(fontSize: 10, letterSpacing: .8, fontWeight: FontWeight.w800)),
    ),
    filledButtonTheme: FilledButtonThemeData(style: FilledButton.styleFrom(shape: stadium, padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 14), textStyle: const TextStyle(fontWeight: FontWeight.w800))),
    outlinedButtonTheme: OutlinedButtonThemeData(style: OutlinedButton.styleFrom(shape: stadium, padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12))),
    textButtonTheme: TextButtonThemeData(style: TextButton.styleFrom(shape: stadium)),
    chipTheme: const ChipThemeData(shape: StadiumBorder()),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      backgroundColor: cs.primary,
      foregroundColor: dark ? const Color(0xFF021018) : Colors.white,
    ),
    snackBarTheme: SnackBarThemeData(behavior: SnackBarBehavior.floating, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18))),
    bottomSheetTheme: const BottomSheetThemeData(shape: RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28)))),
  );
}

InputDecoration dec(String label, {String? hint, Widget? suffix}) => InputDecoration(
      labelText: label,
      hintText: hint,
      suffixIcon: suffix,
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(18)),
    );

TextStyle bigStyle(BuildContext c, {double size = 40, Color? color}) => TextStyle(
      fontSize: size,
      fontWeight: FontWeight.w800,
      letterSpacing: .5,
      color: color,
      fontFeatures: const [FontFeature.tabularFigures()],
    );

Color _deep(Color c) {
  final h = HSLColor.fromColor(c);
  return h.withLightness((h.lightness * .62).clamp(0.0, 1.0)).toColor();
}

/// Chunky candy card: a solid rounded card with a thick darker edge underneath.
class Panel extends StatelessWidget {
  final Widget child;
  final EdgeInsets padding;
  final VoidCallback? onTap;
  final Color? accent;
  const Panel({super.key, required this.child, this.padding = const EdgeInsets.all(16), this.onTap, this.accent});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final dark = cs.brightness == Brightness.dark;
    final col = accent ?? cs.primary;
    final r = BorderRadius.circular(28);
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: DecoratedBox(
        decoration: BoxDecoration(borderRadius: r, color: _deep(col).withValues(alpha: dark ? .9 : .55)),
        child: Padding(
          padding: const EdgeInsets.only(bottom: 5),
          child: Material(
            color: dark ? const Color(0xFF222F66) : Colors.white,
            borderRadius: r,
            clipBehavior: Clip.antiAlias,
            child: InkWell(onTap: onTap, child: Padding(padding: padding, child: child)),
          ),
        ),
      ),
    );
  }
}

class Caps extends StatelessWidget {
  final String t;
  final Color? color;
  const Caps(this.t, {super.key, this.color});
  @override
  Widget build(BuildContext context) => Text(t.toUpperCase(),
      style: TextStyle(fontSize: 12, letterSpacing: 1.2, fontWeight: FontWeight.w900, color: color ?? Theme.of(context).colorScheme.primary));
}

/// Page scaffold on a bright gradient sky.
class HudPage extends StatelessWidget {
  final PreferredSizeWidget? appBar;
  final Widget body;
  final Widget? fab;
  final Widget? bottom;
  const HudPage({super.key, this.appBar, required this.body, this.fab, this.bottom});

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Stack(children: [
      Positioned.fill(
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: dark ? const [Color(0xFF2B2F8F), Color(0xFF0F1741)] : const [Color(0xFF8FD3FF), Color(0xFFEAF7FF)],
            ),
          ),
        ),
      ),
      Positioned.fill(
        child: ValueListenableBuilder<bool>(
          valueListenable: showHolo,
          builder: (_, on, __) => on ? const IgnorePointer(child: Opacity(opacity: .4, child: RepaintBoundary(child: HoloCoin()))) : const SizedBox.shrink(),
        ),
      ),
      Scaffold(
        backgroundColor: Colors.transparent,
        appBar: appBar,
        body: body,
        floatingActionButton: fab,
        bottomNavigationBar: bottom,
      ),
    ]);
  }
}

/// Big candy button for the one main action on a screen.
class CandyButton extends StatelessWidget {
  final String label;
  final IconData? icon;
  final List<Color> colors;
  final VoidCallback? onTap;
  const CandyButton({super.key, required this.label, required this.colors, this.icon, this.onTap});

  @override
  Widget build(BuildContext context) {
    final r = BorderRadius.circular(40);
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: DecoratedBox(
        decoration: BoxDecoration(borderRadius: r, color: _deep(colors.last)),
        child: Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: DecoratedBox(
            decoration: BoxDecoration(borderRadius: r, gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: colors)),
            child: Material(
              color: Colors.transparent,
              borderRadius: r,
              child: InkWell(
                borderRadius: r,
                onTap: onTap,
                child: SizedBox(
                  height: 64,
                  child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                    if (icon != null) ...[Icon(icon, color: Colors.white, size: 30), const SizedBox(width: 10)],
                    Text(label, style: const TextStyle(color: Colors.white, fontSize: 21, fontWeight: FontWeight.w900, letterSpacing: 1)),
                  ]),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Big colourful tile: icon, title and (optionally) one big value. Nothing else.
class GameTile extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? value, sub;
  final List<Color> colors;
  final VoidCallback? onTap;
  final bool compact;
  const GameTile({super.key, required this.icon, required this.title, required this.colors, this.value, this.sub, this.onTap, this.compact = false});

  @override
  Widget build(BuildContext context) {
    final r = BorderRadius.circular(28);
    return DecoratedBox(
      decoration: BoxDecoration(borderRadius: r, color: _deep(colors.last)),
      child: Padding(
        padding: const EdgeInsets.only(bottom: 5),
        child: DecoratedBox(
          decoration: BoxDecoration(borderRadius: r, gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: colors)),
          child: Material(
            color: Colors.transparent,
            borderRadius: r,
            child: InkWell(
              borderRadius: r,
              onTap: onTap,
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: compact ? 104 : 124),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(8, 12, 8, 12),
                  child: Column(mainAxisAlignment: MainAxisAlignment.center, mainAxisSize: MainAxisSize.min, children: [
                    Container(
                      padding: EdgeInsets.all(compact ? 9 : 11),
                      decoration: BoxDecoration(color: Colors.white.withValues(alpha: .28), shape: BoxShape.circle),
                      child: Icon(icon, size: compact ? 26 : 32, color: Colors.white),
                    ),
                    if (value != null) ...[
                      const SizedBox(height: 6),
                      FittedBox(fit: BoxFit.scaleDown, child: Text(value!, style: const TextStyle(color: Colors.white, fontSize: 28, fontWeight: FontWeight.w900, fontFeatures: [FontFeature.tabularFigures()]))),
                    ],
                    const SizedBox(height: 6),
                    Text(title, maxLines: 2, textAlign: TextAlign.center, overflow: TextOverflow.ellipsis, style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: compact ? 14 : 16)),
                  ]),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Lays tiles out two (or [columns]) per row, each the same width.
class TileGrid extends StatelessWidget {
  final List<Widget> children;
  final int columns;
  const TileGrid({super.key, required this.children, this.columns = 2});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: LayoutBuilder(builder: (context, c) {
          const gap = 12.0;
          final w = (c.maxWidth - gap * (columns - 1)) / columns;
          return Wrap(spacing: gap, runSpacing: gap, children: [for (final k in children) SizedBox(width: w, child: k)]);
        }),
      );
}

/// Small heading used between groups of tiles.
class SectionTitle extends StatelessWidget {
  final String t;
  final Color color;
  const SectionTitle(this.t, {super.key, this.color = C.cyan});
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(6, 8, 6, 10),
        child: Text(t, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900, color: Theme.of(context).brightness == Brightness.dark ? Colors.white : const Color(0xFF14264F))),
      );
}

/// A card that is closed until tapped. Keeps rarely used options out of the way.
class Fold extends StatelessWidget {
  final String title;
  final IconData icon;
  final Color? color;
  final bool open;
  final Widget child;
  const Fold({super.key, required this.title, required this.icon, required this.child, this.color, this.open = false});

  @override
  Widget build(BuildContext context) {
    final col = color ?? Theme.of(context).colorScheme.primary;
    return Panel(
      padding: EdgeInsets.zero,
      accent: col,
      child: Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          initiallyExpanded: open,
          leading: Icon(icon, color: col, size: 28),
          title: Text(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w900)),
          childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
          expandedCrossAxisAlignment: CrossAxisAlignment.start,
          children: [child],
        ),
      ),
    );
  }
}
