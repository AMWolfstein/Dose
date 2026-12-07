import 'package:material_ui/material_ui.dart';

/// A Material 3 Expressive shape holding an icon. When [shape] or [color] change, the shape
/// morphs to the new one.
class ShapeBadge extends StatelessWidget {
  const ShapeBadge({
    super.key,
    required this.shape,
    required this.color,
    required this.iconColor,
    required this.icon,
    this.size = 48,
  });

  final RoundedPolygon shape;
  final Color color;
  final Color iconColor;
  final IconData icon;
  final double size;

  @override
  Widget build(BuildContext context) {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 450),
      curve: Curves.easeOutBack,
      width: size,
      height: size,
      decoration: ShapeDecoration(
        color: color,
        shape: MaterialShapeBorder(shape: shape),
      ),
      child: Icon(icon, size: size * 0.5, color: iconColor),
    );
  }
}

/// Each medication gets its own shape, icon and colour pair from the active colour scheme, so
/// the palette follows the wallpaper.
class MedAccent {
  const MedAccent({
    required this.shape,
    required this.icon,
    required this.container,
    required this.onContainer,
  });

  final RoundedPolygon shape;
  final IconData icon;
  final Color container;
  final Color onContainer;
}

MedAccent accentFor(ColorScheme s, int id) {
  final list = <MedAccent>[
    MedAccent(
      shape: MaterialShapes.flower,
      icon: Icons.medication_rounded,
      container: s.tertiaryContainer,
      onContainer: s.onTertiaryContainer,
    ),
    MedAccent(
      shape: MaterialShapes.pill,
      icon: Icons.medication_liquid_rounded,
      container: s.secondaryContainer,
      onContainer: s.onSecondaryContainer,
    ),
    MedAccent(
      shape: MaterialShapes.clover4Leaf,
      icon: Icons.vaccines_rounded,
      container: s.primaryContainer,
      onContainer: s.onPrimaryContainer,
    ),
    MedAccent(
      shape: MaterialShapes.sunny,
      icon: Icons.healing_rounded,
      container: s.errorContainer,
      onContainer: s.onErrorContainer,
    ),
  ];
  return list[id.abs() % list.length];
}
