import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'domain.dart';
import 'room_canvas.dart';

const dwellioSeed = Color(0xff685585);
ThemeData dwellioTheme(Brightness brightness) {
  final dark = brightness == Brightness.dark;
  final colors = ColorScheme.fromSeed(
    seedColor: dwellioSeed,
    brightness: brightness,
  ).copyWith(surface: dark ? const Color(0xff171519) : const Color(0xfffaf8f5));
  final base = ThemeData(
    useMaterial3: true,
    colorScheme: colors,
    brightness: brightness,
  );
  return base.copyWith(
    scaffoldBackgroundColor: colors.surface,
    textTheme: base.textTheme.copyWith(
      headlineLarge: base.textTheme.headlineLarge?.copyWith(
        fontWeight: FontWeight.w600,
        letterSpacing: -.8,
      ),
      headlineMedium: base.textTheme.headlineMedium?.copyWith(
        fontWeight: FontWeight.w600,
        letterSpacing: -.6,
      ),
      titleLarge: base.textTheme.titleLarge?.copyWith(
        fontWeight: FontWeight.w600,
        letterSpacing: -.3,
      ),
      titleMedium: base.textTheme.titleMedium?.copyWith(
        fontWeight: FontWeight.w600,
      ),
      bodyMedium: base.textTheme.bodyMedium?.copyWith(height: 1.4),
    ),
    appBarTheme: AppBarTheme(
      backgroundColor: colors.surface,
      surfaceTintColor: Colors.transparent,
      centerTitle: false,
      titleTextStyle: base.textTheme.titleLarge?.copyWith(
        color: colors.onSurface,
        fontWeight: FontWeight.w600,
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: colors.surfaceContainerLowest,
      contentPadding: const EdgeInsets.all(16),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: colors.outlineVariant),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(48, 50),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        textStyle: base.textTheme.labelLarge?.copyWith(
          fontWeight: FontWeight.w600,
        ),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(48, 50),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: colors.surfaceContainerLow,
      indicatorColor: colors.primaryContainer,
      labelTextStyle: WidgetStatePropertyAll(
        base.textTheme.labelMedium?.copyWith(fontWeight: FontWeight.w600),
      ),
    ),
    dividerTheme: DividerThemeData(
      color: colors.outlineVariant.withValues(alpha: .65),
    ),
  );
}

class StudioTag extends StatelessWidget {
  final String text;
  final IconData? icon;
  final bool active;
  const StudioTag(this.text, {super.key, this.icon, this.active = false});
  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: active ? c.primaryContainer : c.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(
              icon,
              size: 14,
              color: active ? c.onPrimaryContainer : c.onSurfaceVariant,
            ),
            const SizedBox(width: 5),
          ],
          Flexible(
            child: Text(
              text,
              style: Theme.of(context).textTheme.labelMedium?.copyWith(
                color: active ? c.onPrimaryContainer : c.onSurfaceVariant,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class ProductShape extends StatelessWidget {
  final Product product;
  const ProductShape({super.key, required this.product});
  @override
  Widget build(BuildContext context) {
    final w = product.width ?? 800, d = product.depth ?? 700;
    final spec = RoomSpec(
      name: 'Dimension preview',
      width: math.max(1600.0, w * 1.6),
      length: math.max(1400.0, d * 1.6),
    );
    final item = SceneItem.product(
      product,
      x: (spec.width - w) / 2,
      z: (spec.length - d) / 2,
    );
    return ExcludeSemantics(
      child: IgnorePointer(
        child: RepaintBoundary(
          child: Room3D(spec: spec, items: [item]),
        ),
      ),
    );
  }
}
