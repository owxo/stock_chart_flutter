import 'models/line_point.dart';
import 'tencent_quote_data_source.dart';

const _open = 9 * 60 + 30;
const _lunch = 11 * 60 + 30;
const _resume = 13 * 60;
const _close = 15 * 60;

int _minute(DateTime time) => time.hour * 60 + time.minute;

bool _sameDay(DateTime a, DateTime b) =>
    a.day == b.day && a.month == b.month && a.year == b.year;

int? _end(int minute) {
  if (minute < _open ||
      minute > _close ||
      (minute > _lunch && minute < _resume)) {
    return null;
  }
  // The 13:00 print belongs to the first afternoon interval, not a
  // second opening bar. The 09:30 opening print stands on its own.
  return minute == _resume ? _resume + 5 : ((minute + 4) ~/ 5) * 5;
}

int _start(int end) => switch (end) {
      _open => _open,
      const (_resume + 5) => _resume,
      _ => end - 4,
    };

// End timestamps alone cannot tell whether a minute inside a bar was absent.
class _FiveMinutePoint extends TencentMinutePoint {
  _FiveMinutePoint(
    LinePoint end,
    TencentMinutePoint? quote, {
    required this.unbroken,
    required super.volume,
    required super.volumeRevised,
    required super.volumeCorrected,
  }) : super(
          time: end.time,
          value: end.value.isFinite && end.value > 0 ? end.value : 0,
          priceDecimals: quote?.priceDecimals ?? 0,
          sessionPreviousClose: quote?.sessionPreviousClose,
          cumulativeVolume: quote?.cumulativeVolume,
          cumulativeTurnover: quote?.cumulativeTurnover,
          isReference: quote?.isReference ?? false,
          averagePrice: end.value.isFinite &&
                  end.value > 0 &&
                  quote?.averagePriceWithheld != true
              ? quote?.averagePrice
              : null,
          averagePriceWithheld: quote?.averagePriceWithheld ?? false,
        );

  final bool unbroken;
}

/// Samples chronologically ordered mainland stock minutes. A live interval
/// retains the last observed timestamp, never its future five-minute boundary.
List<LinePoint> fiveMinuteSeries(List<LinePoint> source) {
  final result = <LinePoint>[];
  final group = <LinePoint>[];
  int? boundary;

  void emit([DateTime? next]) {
    if (group.isEmpty) return;
    final last = group.last;
    final quote = last is TencentMinutePoint ? last : null;
    // A later observation makes a missing bucket end distinguishable from
    // an in-progress bucket. Keep the actual price time, omit a partial sum.
    final truncated = next != null &&
        _sameDay(last.time, next) &&
        _minute(last.time) != boundary;
    var expected = _start(boundary!);
    var unbroken = true;
    var revised = false;
    var corrected = false;
    double? volume = 0;
    for (final point in group) {
      final minute = point is TencentMinutePoint ? point : null;
      final consecutive = _minute(point.time) == expected++;
      if (!consecutive ||
          !point.value.isFinite ||
          point.value <= 0 ||
          minute?.isReference != quote?.isReference) {
        unbroken = false;
      }
      revised |= minute?.volumeRevised ?? false;
      corrected |= minute?.volumeCorrected ?? false;
      // Use normalized increments. STAR cumulative counters are shares,
      // while the plotted increments are lots. Missing is distinct from zero.
      final amount = minute?.volume;
      if (!consecutive || amount == null || !amount.isFinite || amount < 0) {
        volume = null;
      } else if (volume != null) {
        volume += amount;
      }
    }
    result.add(_FiveMinutePoint(last, quote,
        unbroken: unbroken,
        volume: revised || truncated ? null : volume,
        volumeRevised: revised,
        volumeCorrected: corrected));
    group.clear();
  }

  for (final point in source) {
    final end = _end(_minute(point.time));
    if (end == null) continue;
    if (end != boundary ||
        (group.isNotEmpty && !_sameDay(group.last.time, point.time))) {
      emit(point.time);
      boundary = end;
    }
    group.add(point);
  }
  emit();
  return result;
}

/// True only for neighboring five-minute samples within one trading day.
/// A gap inside the later interval also breaks the segment leading into it.
bool connectsFiveMinute(LinePoint before, LinePoint after) {
  if (!_sameDay(before.time, after.time) ||
      !before.value.isFinite ||
      before.value <= 0 ||
      !after.value.isFinite ||
      after.value <= 0 ||
      (after is _FiveMinutePoint && !after.unbroken)) {
    return false;
  }
  final from = _minute(before.time);
  final to = _minute(after.time);
  if (_end(from) != from || to <= from) return false;
  return _end(to) == (from == _lunch ? _resume + 5 : from + 5);
}
