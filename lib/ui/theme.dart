import 'package:flutter/material.dart';

/// ألوان مستوحاة من حجر عمّان والطوب والدهان على حيطان اللويبدة.
class WallsColors {
  static const stone = Color(0xFF2B2420);
  static const stoneLight = Color(0xFF3D332D);
  static const terracotta = Color(0xFFE07A3F);
  static const sand = Color(0xFFF3E3C7);
  static const listening = Color(0xFFD64545);
  static const overlay = Color(0xB3000000);
}

ThemeData wallsTheme() {
  final scheme = ColorScheme.fromSeed(
    seedColor: WallsColors.terracotta,
    brightness: Brightness.dark,
  ).copyWith(primary: WallsColors.terracotta, surface: WallsColors.stone);
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: WallsColors.stone,
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: WallsColors.terracotta,
        foregroundColor: Colors.white,
        padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 16),
        textStyle: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
      ),
    ),
  );
}

/// شريط نص صغير فوق الكاميرا.
class Pill extends StatelessWidget {
  const Pill(this.text, {super.key, this.color = WallsColors.overlay, this.icon});

  final String text;
  final Color color;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(22)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 18, color: Colors.white),
            const SizedBox(width: 8),
          ],
          Flexible(
            child: Text(
              text,
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }
}
