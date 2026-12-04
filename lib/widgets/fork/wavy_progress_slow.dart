part of '../wavy_progress_indicator.dart';

/// [WavyProgressIndicator] with its wave stepped 30 times a second (see
/// [ForkSlowMotion]) instead of on every screen refresh. Home shows it for as
/// long as a book plays. It draws with upstream's painter, so the look
/// follows upstream's.
class ForkSlowWavyProgress extends StatelessWidget {
  const ForkSlowWavyProgress({
    super.key,
    required this.value,
    this.color,
    this.trackColor,
    this.height = 12,
    this.amplitude = 2.5,
    this.wavelength = 36,
    this.strokeWidth = 4,
    this.gap = 6,
  });

  final double? value;
  final Color? color;
  final Color? trackColor;
  final double height;
  final double amplitude;
  final double wavelength;
  final double strokeWidth;
  final double gap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return SizedBox(
      height: height,
      child: RepaintBoundary(
        child: ForkSlowMotion(
          period: const Duration(milliseconds: 1400),
          active: true,
          builder: (context, phase) => ListenableBuilder(
            listenable: phase,
            builder: (_, __) => CustomPaint(
              painter: _WavyPainter(
                value: value,
                color: color ?? cs.primary,
                trackColor: trackColor ?? cs.surfaceContainerHighest,
                phase: phase.value * 2 * math.pi,
                amplitude: amplitude,
                wavelength: wavelength,
                strokeWidth: strokeWidth,
                gap: gap,
                indeterminate: value == null,
              ),
              size: Size.infinite,
            ),
          ),
        ),
      ),
    );
  }
}
