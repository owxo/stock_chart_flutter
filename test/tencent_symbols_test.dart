import 'package:flutter_test/flutter_test.dart';
import 'package:stock_chart_flutter/stock_chart_flutter.dart';

void main() {
  test('HK index codes are distinct from numeric HK shares', () {
    const normalize = TencentStockChartPage.normalizeSymbol;
    for (final index in [
      'HSI',
      'HSTECH',
      'HSCEI',
      'HSCCI',
      'HSF',
      'HSU',
      'HSP',
      'HSC',
      'VHSI',
    ]) {
      expect(normalize('HK ${index.toLowerCase()}'), 'hk$index');
      expect(normalize('hk$index'), 'hk$index');
      expect(normalize(index), isEmpty);
    }
    expect(normalize('hkHSI.N'), isEmpty);
    expect(normalize('hkHSI1'), isEmpty);
    expect(normalize('hkVHSI.HK'), isEmpty);
    expect(normalize('hkHSCX'), isEmpty);
    expect(normalize('hk5'), 'hk00005');
  });

  test('US tickers retain share classes and explicit venues', () {
    const normalize = TencentStockChartPage.normalizeSymbol;
    expect(normalize('usAAPL'), 'usAAPL');
    expect(normalize('US brk.b.n'), 'usBRK.B.N');
    expect(normalize('usbrk.b'), 'usBRK.B');
    expect(normalize('usaapl.oq'), 'usAAPL.OQ');
    expect(normalize('US bac-l.n'), 'usBAC-L.N');
    expect(normalize('usjpm-m'), 'usJPM-M');
  });

  test('Only verified US index and UK share aliases change punctuation', () {
    const normalize = TencentStockChartPage.normalizeSymbol;
    for (final (input, code) in [
      ('US .nbi', 'usNBI'),
      ('usnbi', 'usNBI'),
      ('UK bp', 'ukBP.'),
      ('ukrr', 'ukRR.'),
      ('ukBA', 'ukBA.'),
      ('UK ng', 'ukNG.'),
      ('ukav', 'ukAV.'),
      ('ukUU', 'ukUU.'),
      ('UK tw', 'ukTW.'),
      ('ukSn', 'ukSN.'),
      ('ukjd', 'ukJD.'),
      ('usJD', 'usJD'),
      ('ukJDG', 'ukJDG'),
      ('ukSN.A', 'ukSN.A'),
      ('usBA', 'usBA'),
      ('ukBA.A', 'ukBA.A'),
      ('ukBT', 'ukBT'),
      ('ukRR.A', 'ukRR.A'),
      ('usBP', 'usBP'),
    ]) {
      expect(normalize(input), code);
      expect(normalize(code), code);
    }
    for (final invalid in [
      'us.NBI.N',
      'us.AAPL',
      'ukBP..',
      'RR',
      'JD',
      'NBI'
    ]) {
      expect(normalize(invalid), isEmpty, reason: invalid);
    }
  });

  test('Keep ambiguous local numbers on their requested exchange', () {
    const normalize = TencentStockChartPage.normalizeSymbol;
    expect(normalize('000660'), 'sz000660');
    expect(normalize('KR 000660'), 'kr000660');
    expect(normalize('KR 00088k'), 'kr00088K');
    expect(normalize('920982'), 'bj920982');
    expect(normalize('sh920982'), 'sh920982');
    expect(normalize('BJ920047'), 'bj920047');
    expect(normalize('HK700'), 'hk00700');
    expect(normalize('ukhsba'), 'ukHSBA');
    expect(normalize('ukbp.'), 'ukBP.');
    expect(normalize('jp7203'), 'jp7203');
    expect(normalize('JP 285a'), 'jp285A');
    for (final code in [
      '7203',
      'abc',
      'kr001',
      'kr00k880',
      'usBAC--L',
      'us-BAC.N',
      'hk123456',
      'usA..N',
      'usA,day',
      'jp1',
      'deSAP'
    ]) {
      expect(normalize(code), isEmpty, reason: code);
    }
  });
}
