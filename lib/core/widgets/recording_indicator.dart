import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import '../theme/app_colors.dart';

/// Animated waveform visualizer shown during recording.
///
/// Displays animated bars that respond to audio amplitude,
/// a pulsing red dot, and a duration counter.
class RecordingIndicator extends StatefulWidget {
  final Stream<double> amplitudeStream;
  final Duration duration;

  const RecordingIndicator({
    super.key,
    required this.amplitudeStream,
    required this.duration,
  });

  @override
  State<RecordingIndicator> createState() => _RecordingIndicatorState();
}

class _RecordingIndicatorState extends State<RecordingIndicator> {
  double _currentAmplitude = 0.0;

  @override
  void initState() {
    super.initState();
    widget.amplitudeStream.listen((amp) {
      if (mounted) {
        setState(() => _currentAmplitude = amp);
      }
    });
  }

  String _formatDuration(Duration d) {
    final minutes = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final seconds = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '$minutes:$seconds';
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        // Waveform bars
        SizedBox(
          height: 40,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: List.generate(20, (index) {
              // Create varied bar heights based on amplitude + randomness
              final random = Random(index);
              final baseHeight = 0.2 + (random.nextDouble() * 0.3);
              final amplifiedHeight =
                  (baseHeight + _currentAmplitude * (0.5 + random.nextDouble() * 0.5))
                      .clamp(0.1, 1.0);

              return AnimatedContainer(
                duration: const Duration(milliseconds: 100),
                width: 3,
                height: 40 * amplifiedHeight,
                margin: const EdgeInsets.symmetric(horizontal: 1.5),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(2),
                  color: AppColors.error.withValues(
                    alpha: 0.5 + (amplifiedHeight * 0.5),
                  ),
                ),
              );
            }),
          ),
        ),

        const SizedBox(height: 16),

        // Recording indicator row
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            // Pulsing red dot
            Container(
              width: 10,
              height: 10,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: AppColors.error,
                boxShadow: [
                  BoxShadow(
                    color: AppColors.error.withValues(alpha: 0.5),
                    blurRadius: 8,
                    spreadRadius: 1,
                  ),
                ],
              ),
            )
                .animate(
                  onPlay: (controller) => controller.repeat(reverse: true),
                )
                .fadeIn(duration: 600.ms)
                .then()
                .fade(
                  begin: 1.0,
                  end: 0.3,
                  duration: 800.ms,
                ),

            const SizedBox(width: 10),

            // "Listening..." text
            Text(
              'Listening...',
              style: TextStyle(
                color: AppColors.error,
                fontSize: 14,
                fontWeight: FontWeight.w500,
              ),
            ),

            const SizedBox(width: 10),

            // Duration counter
            Text(
              _formatDuration(widget.duration),
              style: TextStyle(
                color: AppColors.textSecondary,
                fontSize: 14,
                fontWeight: FontWeight.w600,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
      ],
    ).animate().fadeIn(duration: 300.ms);
  }
}
