/// Maps chart values to vertical positions. Pure, so it can be unit tested.
class ChartScale {
  const ChartScale._(this.min, this.max);

  final double min;
  final double max;

  /// Bars always start at zero; lines zoom in on the data range.
  factory ChartScale.forValues(
    Iterable<double> values, {
    required bool startAtZero,
  }) {
    final list = values.toList();
    if (list.isEmpty) return const ChartScale._(0, 1);
    var lo = list.reduce((a, b) => a < b ? a : b);
    var hi = list.reduce((a, b) => a > b ? a : b);
    if (startAtZero) {
      lo = 0;
      if (hi <= 0) hi = 1;
    } else {
      if (hi == lo) {
        lo -= 1;
        hi += 1;
      } else {
        final pad = (hi - lo) * 0.15;
        lo -= pad;
        hi += pad;
      }
    }
    return ChartScale._(lo, hi);
  }

  /// 0 at [min], 1 at [max].
  double fraction(double value) => (value - min) / (max - min);
}
