import 'dart:ui' show Locale, TextDirection;

import 'l10n/ar.dart';
import 'l10n/charts_en.dart';
import 'l10n/cs.dart';
import 'l10n/da.dart';
import 'l10n/de.dart';
import 'l10n/el.dart';
import 'l10n/es.dart';
import 'l10n/fi.dart';
import 'l10n/fr.dart';
import 'l10n/he.dart';
import 'l10n/hi.dart';
import 'l10n/id.dart';
import 'l10n/it.dart';
import 'l10n/ja.dart';
import 'l10n/ko.dart';
import 'l10n/ms.dart';
import 'l10n/nb.dart';
import 'l10n/nl.dart';
import 'l10n/page_en.dart';
import 'l10n/pl.dart';
import 'l10n/pt.dart';
import 'l10n/quotes_en.dart';
import 'l10n/ru.dart';
import 'l10n/sv.dart';
import 'l10n/th.dart';
import 'l10n/tr.dart';
import 'l10n/trades_en.dart';
import 'l10n/vi.dart';
import 'l10n/zh_hant.dart';

/// Chart-owned copy only. Never look up names, symbols or other feed values.
enum ChartStrings {
  zh({}),
  zhHant(traditionalChinese),
  en(_english),
  ja(japanese),
  ko(korean),
  es(esChart),
  pt(ptChart),
  it(itChart),
  fr(frChart),
  de(deChart),
  nl(nlChart),
  ru(ruChart),
  id(idChart),
  ms(msChart),
  vi(viChart),
  th(thChart),
  ar(arChart),
  hi(hiChart),
  tr(trChart),
  pl(plChart),
  he(heChart),
  sv(svChart),
  da(daChart),
  nb(nbChart),
  fi(fiChart),
  cs(csChart),
  el(elChart);

  const ChartStrings(this.messages);
  final Map<String, String> messages;

  static final _byLanguage = {
    for (final tr in values)
      if (tr != zhHant) tr.name: tr,
    'no': nb, // Generic Norwegian uses the Bokmål catalog.
  };

  static ChartStrings of(Locale? locale) {
    if (locale == null) return zh;
    if (locale.languageCode != 'zh') {
      return _byLanguage[locale.languageCode] ?? zh;
    }
    if (locale.scriptCode != null) {
      return locale.scriptCode == 'Hant' ? zhHant : zh;
    }
    return switch (locale.countryCode) {
      'TW' || 'HK' || 'MO' => zhHant,
      _ => zh,
    };
  }

  bool get _isRtl => this == ar || this == he;

  TextDirection get direction => _isRtl ? TextDirection.rtl : TextDirection.ltr;

  bool get isCjk => this == zh || this == zhHant || this == ja || this == ko;

  static const _english = <String, String>{
    ...pageEn,
    ...chartsEn,
    ...quotesEn,
    ...tradesEn,
  };
  static final _placeholder = RegExp(r'\{(\d+)\}');

  // Isolate substitutions in RTL text, keeping signs, percentages and
  // ratios together. FSI lets each argument keep its own direction.
  static final _rtlPlaceholder = RegExp(r'[+\-−]?\{\d+\}(?:/\{\d+\})*[%٪]?');

  /// Use the original Simplified Chinese copy as the fallback. Substitute
  /// arguments in one pass so values never become part of another lookup.
  String call(String source, [List<Object?> args = const []]) {
    return interpolate(messages[source] ?? source, args);
  }

  String interpolate(String message, List<Object?> args) {
    if (args.isEmpty) return message;
    String value(Match match) => args[int.parse(match[1]!)].toString();
    if (!_isRtl) return message.replaceAllMapped(_placeholder, value);
    return message.replaceAllMapped(_rtlPlaceholder, (match) {
      final part = match[0]!.replaceAllMapped(_placeholder, value);
      return part.isEmpty ? '' : '\u2068$part\u2069';
    });
  }

  /// Keep each signed financial reading intact inside a right-to-left legend.
  String ltrValue(String value) =>
      _isRtl && value.isNotEmpty ? '\u2066$value\u2069' : value;

  String unitSuffix(String unit) =>
      unit.isEmpty ? '' : '${isCjk ? '' : ' '}${call(unit)}';

  /// CJK markets use powers of 10,000 with field-specific precision.
  /// Other languages share the international K/M/B/T chart notation.
  String? compactThousands(num value) {
    if (isCjk || value < 1000) return null;
    final (scale, suffix) = switch (value) {
      >= 1e12 => (1e12, 'T'),
      >= 1e9 => (1e9, 'B'),
      >= 1e6 => (1e6, 'M'),
      _ => (1e3, 'K'),
    };
    return (value / scale).toStringAsFixed(2) + suffix;
  }
}

/// Keep delayed notices in the language-neutral quote cache. The chart
/// resolves them when building, even if the language changed after loading.
class ChartMessage {
  const ChartMessage(this.source, [this.args = const []]);

  final String source;
  final List<Object?> args;

  String format(ChartStrings tr) => tr(source, args);
}
