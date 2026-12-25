import 'dart:ui' show Locale;

// Reuse the chart's period, field and unit labels in the example's own feeds.
// ignore: implementation_imports
import 'package:stock_chart_flutter/src/chart_strings.dart';

import 'l10n/ar.dart';
import 'l10n/cs.dart';
import 'l10n/da.dart';
import 'l10n/de.dart';
import 'l10n/el.dart';
import 'l10n/en.dart';
import 'l10n/es.dart';
import 'l10n/fi.dart';
import 'l10n/fr.dart';
import 'l10n/hant.dart';
import 'l10n/he.dart';
import 'l10n/hi.dart';
import 'l10n/id.dart';
import 'l10n/it.dart';
import 'l10n/ja.dart';
import 'l10n/ko.dart';
import 'l10n/ms.dart';
import 'l10n/nb.dart';
import 'l10n/nl.dart';
import 'l10n/pl.dart';
import 'l10n/pt.dart';
import 'l10n/ru.dart';
import 'l10n/sv.dart';
import 'l10n/th.dart';
import 'l10n/tr.dart';
import 'l10n/vi.dart';

const exampleFonts = [
  'ChartGreek',
  'ChartChinese',
  'ChartKorean',
  'ChartThai',
  'ChartArabic',
  'ChartDevanagari',
  'ChartHebrew',
];

enum ExampleLanguage {
  zh('简体', '选择语言', ChartStrings.zh, {}),
  hant('繁體', '選擇語言', ChartStrings.zhHant, hantLabels),
  en('English', 'Select language', ChartStrings.en, enLabels),
  ja('日本語', '言語を選択', ChartStrings.ja, jaLabels),
  ko('한국어', '언어 선택', ChartStrings.ko, koLabels),
  es('Español', 'Elegir idioma', ChartStrings.es, esLabels),
  pt('Português', 'Escolher idioma', ChartStrings.pt, ptLabels),
  it('Italiano', 'Scegli lingua', ChartStrings.it, itLabels),
  fr('Français', 'Choisir la langue', ChartStrings.fr, frLabels),
  de('Deutsch', 'Sprache auswählen', ChartStrings.de, deLabels),
  nl('Nederlands', 'Taal kiezen', ChartStrings.nl, nlLabels),
  ru('Русский', 'Выберите язык', ChartStrings.ru, ruLabels),
  id('Bahasa Indonesia', 'Pilih bahasa', ChartStrings.id, idLabels),
  ms('Bahasa Melayu', 'Pilih bahasa', ChartStrings.ms, msLabels),
  vi('Tiếng Việt', 'Chọn ngôn ngữ', ChartStrings.vi, viLabels),
  th('ไทย', 'เลือกภาษา', ChartStrings.th, thLabels),
  ar('العربية', 'اختر اللغة', ChartStrings.ar, arLabels),
  hi('हिन्दी', 'भाषा चुनें', ChartStrings.hi, hiLabels),
  tr('Türkçe', 'Dil seçin', ChartStrings.tr, trLabels),
  pl('Polski', 'Wybierz język', ChartStrings.pl, plLabels),
  he('עברית', 'בחירת שפה', ChartStrings.he, heLabels),
  sv('Svenska', 'Välj språk', ChartStrings.sv, svLabels),
  da('Dansk', 'Vælg sprog', ChartStrings.da, daLabels),
  nb('Norsk bokmål', 'Velg språk', ChartStrings.nb, nbLabels),
  fi('Suomi', 'Valitse kieli', ChartStrings.fi, fiLabels),
  cs('Čeština', 'Vyberte jazyk', ChartStrings.cs, csLabels),
  el('Ελληνικά', 'Επιλογή γλώσσας', ChartStrings.el, elLabels);

  const ExampleLanguage(this.name, this.pickerTitle, this.chart, this.labels);

  final String name;
  final String pickerTitle;
  final ChartStrings chart;
  final Map<String, String> labels;

  Locale? get locale => switch (this) {
        zh => null,
        hant =>
          const Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hant'),
        _ => Locale(chart.name),
      };

  static ExampleLanguage of(Locale? locale) {
    final strings = ChartStrings.of(locale);
    return values.firstWhere((language) => language.chart == strings);
  }

  // Keep security names and symbols out of the translation lookup.
  String call(String source, [List<Object?> args = const []]) {
    final label = labels[source];
    return label == null ? chart(source, args) : chart.interpolate(label, args);
  }

  static const instructions = '点选示例查看行情。沪深北可直接输入六位代码，其他市场请带前缀。美股也可简写为 usAAPL。';
}
