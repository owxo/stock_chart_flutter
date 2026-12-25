import 'dart:math' as math;

/// Keep ticks on the instrument's price grid. A whole cent of movement can
/// be slightly more than a cent in binary floating point. Rounding that up
/// again would change both the apparent amplitude and the percentage label.
double intradayHalfRange(double center, double spread, int decimals,
    {bool fiveMinute = false}) {
  final scale = math.pow(10, decimals).toDouble();
  final range = spread > center * 1e-12 ? spread : center * .01;
  final ticks = range * scale;
  // For a flat or sub-tick quote, the painter can add decimal places.
  if (ticks < 1 || !ticks.isFinite) return range;
  // Five-minute closes omit intra-bucket extremes. Keep a small margin,
  // snapped to whole ticks so price and percentage still share a scale.
  if (fiveMinute && spread > 0) {
    return math.max(ticks.ceilToDouble(), (ticks * 1.06).roundToDouble()) /
        scale;
  }
  final nearest = ticks.roundToDouble();
  final tolerance = math.max(1.0, center.abs() * scale) * 1e-14;
  return ((ticks - nearest).abs() < tolerance
          ? nearest
          : ticks.ceilToDouble()) /
      scale;
}
