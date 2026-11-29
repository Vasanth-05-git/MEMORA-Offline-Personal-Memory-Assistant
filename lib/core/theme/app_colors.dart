import 'dart:ui';

/// MEMORA Design System â€” Color Palette
///
/// Dark, futuristic theme with cyan/teal accents and glassmorphism.
class AppColors {
  AppColors._();

  // â”€â”€ Background Gradient â”€â”€
  static const Color backgroundDark = Color(0xFF0A0E1A);
  static const Color backgroundLight = Color(0xFF0F1628);

  // â”€â”€ Surface / Card â”€â”€
  static const Color surface = Color(0xFF141B2D);
  static const Color surfaceLight = Color(0xFF1A2338);
  static const Color surfaceBorder = Color(0xFF1E2A42);

  // â”€â”€ Glass Effect â”€â”€
  static const Color glassBackground = Color(0x33141B2D); // 20% opacity
  static const Color glassBorder = Color(0x2AFFFFFF);      // 16% white
  static const Color glassHighlight = Color(0x0DFFFFFF);   // 5% white

  // â”€â”€ Primary Accent (Cyan/Teal) â”€â”€
  static const Color primary = Color(0xFF00E5CC);
  static const Color primaryDim = Color(0xFF00B8A3);
  static const Color primaryGlow = Color(0x4D00E5CC);      // 30% opacity
  static const Color primarySubtle = Color(0x1A00E5CC);    // 10% opacity

  // â”€â”€ Secondary Accent (Purple) â”€â”€
  static const Color secondary = Color(0xFF6C63FF);
  static const Color secondaryDim = Color(0xFF5549DB);
  static const Color secondaryGlow = Color(0x4D6C63FF);

  // â”€â”€ Status Colors â”€â”€
  static const Color success = Color(0xFF00D68F);
  static const Color warning = Color(0xFFFFAA00);
  static const Color error = Color(0xFFFF4757);
  static const Color info = Color(0xFF3B82F6);

  // â”€â”€ Text â”€â”€
  static const Color textPrimary = Color(0xFFE8ECF4);
  static const Color textSecondary = Color(0xFF8892A7);
  static const Color textTertiary = Color(0xFF5A6478);
  static const Color textOnPrimary = Color(0xFF0A0E1A);

  // â”€â”€ Navigation â”€â”€
  static const Color navBarBackground = Color(0xE6101829); // 90% opacity
  static const Color navBarInactive = Color(0xFF5A6478);
  static const Color navBarActive = Color(0xFF00E5CC);

  // â”€â”€ Divider â”€â”€
  static const Color divider = Color(0xFF1E2A42);
  static const Color border = Color(0xFF1E2A42);
}

