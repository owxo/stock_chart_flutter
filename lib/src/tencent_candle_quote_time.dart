import 'package:flutter/material.dart';

import 'chart_strings.dart';

/// Keep the chart's plot and crosshair stationary when quote lag changes.
class TencentCandleQuoteTime extends StatelessWidget {
  const TencentCandleQuoteTime({
    super.key,
    required this.time,
    this.tr = ChartStrings.zh,
    this.warning,
    this.label,
    this.details,
    this.highlight = false,
  });

  final DateTime time;
  final ChartStrings tr;
  final String? warning;
  final String? label;
  final String? details;
  final bool highlight;

  @override
  Widget build(BuildContext context) {
    const muted = Color(0xFF6B7785);
    final stamp =
        time.toIso8601String().substring(0, 19).replaceFirst('T', ' ');
    final flagged = warning != null || highlight;
    final row = Semantics(
      liveRegion: warning != null,
      child: SizedBox(
        height: 24,
        child: Row(
          children: [
            const SizedBox(width: 8),
            Icon(flagged ? Icons.info_outline : Icons.schedule,
                size: 14, color: flagged ? Colors.orange : muted),
            const SizedBox(width: 5),
            Flexible(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(warning ?? label ?? tr('K线报价 {0}', [stamp]),
                    maxLines: 1,
                    style: const TextStyle(fontSize: 12, color: muted)),
              ),
            ),
            const SizedBox(width: 8),
          ],
        ),
      ),
    );
    if (details == null || warning != null) return row;
    return Tooltip(
      message: details!,
      triggerMode: TooltipTriggerMode.tap,
      child: row,
    );
  }
}
