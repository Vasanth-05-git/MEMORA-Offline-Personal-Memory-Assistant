import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import '../theme/app_colors.dart';

/// Circular button with animated pulsing glow ring.
///
/// Used as the main microphone / action button on the Home screen.
class GlowButton extends StatelessWidget {
  final IconData icon;
  final double size;
  final VoidCallback? onTap;
  final bool isActive;
  final Color color;

  const GlowButton({
    super.key,
    required this.icon,
    this.size = 80,
    this.onTap,
    this.isActive = false,
    this.color = AppColors.primary,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: SizedBox(
        width: size * 1.8,
        height: size * 1.8,
        child: Stack(
          alignment: Alignment.center,
          children: [
            // â”€â”€ Outer glow ring (animated pulse) â”€â”€
            Container(
              width: size * 1.6,
              height: size * 1.6,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: color.withValues(alpha: 0.3),
                  width: 1.5,
                ),
              ),
            )
                .animate(
                  onPlay: (controller) => controller.repeat(reverse: true),
                )
                .scaleXY(
                  begin: 0.9,
                  end: 1.05,
                  duration: 2000.ms,
                  curve: Curves.easeInOut,
                )
                .fadeIn(duration: 600.ms),

            // â”€â”€ Middle glow ring â”€â”€
            Container(
              width: size * 1.3,
              height: size * 1.3,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: color.withValues(alpha: 0.15),
                  width: 1,
                ),
              ),
            )
                .animate(
                  onPlay: (controller) => controller.repeat(reverse: true),
                )
                .scaleXY(
                  begin: 0.95,
                  end: 1.08,
                  duration: 2500.ms,
                  curve: Curves.easeInOut,
                )
                .fadeIn(duration: 800.ms),

            // â”€â”€ Core button â”€â”€
            Container(
              width: size,
              height: size,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: RadialGradient(
                  colors: [
                    color.withValues(alpha: 0.2),
                    AppColors.surface,
                  ],
                ),
                border: Border.all(
                  color: color.withValues(alpha: 0.5),
                  width: 2,
                ),
                boxShadow: [
                  BoxShadow(
                    color: color.withValues(alpha: 0.3),
                    blurRadius: 30,
                    spreadRadius: 2,
                  ),
                  BoxShadow(
                    color: color.withValues(alpha: 0.1),
                    blurRadius: 60,
                    spreadRadius: 10,
                  ),
                ],
              ),
              child: Icon(
                icon,
                color: color,
                size: size * 0.4,
              ),
            )
                .animate()
                .fadeIn(duration: 500.ms)
                .scaleXY(begin: 0.8, end: 1.0, duration: 500.ms, curve: Curves.elasticOut),
          ],
        ),
      ),
    );
  }
}
