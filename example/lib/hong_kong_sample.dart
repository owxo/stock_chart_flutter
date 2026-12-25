import 'package:stock_chart_flutter/stock_chart_flutter.dart';

/// The time on each iPhone status bar is the capture minute, not an exchange
/// quote time. Sample mode is opt-in. The quote chart remains independent.
HongKongDepth? hongKongSample(String symbol) =>
    _books[TencentStockChartPage.normalizeSymbol(symbol)];

const _bands = '同花顺成交页显示的主动买卖分档，单位为万股。分档阈值和统计起止时刻未披露。量和占比均按原图保留，可能有舍入。';

final _books = <String, HongKongDepth>{
  'hk00700': HongKongDepth(
    symbol: 'hk00700',
    source: '同花顺',
    isSample: true,
    receivedAt: DateTime.utc(2026, 12, 25, 7, 2),
    previousClose: 360.600,
    sampleRows: const [
      ('11:59', 358.600, '100'),
      ('11:59', 358.600, '100'),
      ('11:59', 358.800, '200'),
      ('12:01', 359.200, '0'),
      ('12:01', 358.800, '0'),
      ('12:01', 359.200, '0'),
      ('12:01', 359.400, '0'),
      ('12:01', 359.000, '0'),
      ('12:01', 358.800, '0'),
      ('12:01', 359.000, '0'),
      ('12:01', 358.800, '0'),
      ('12:04', 359.000, '0'),
      ('12:05', 359.400, '0'),
      ('12:05', 359.600, '0'),
      ('12:06', 359.200, '0'),
      ('12:07', 359.000, '0'),
      ('12:07', 358.800, '0'),
      ('12:07', 359.000, '0'),
      ('12:08', 359.000, '47.57万')
    ],
    asks: const [
      HongKongDepthLevel.rounded(359.000, '10.50万'),
      HongKongDepthLevel(359.200, 46200),
      HongKongDepthLevel(359.400, 43800),
      HongKongDepthLevel(359.600, 46400),
      HongKongDepthLevel(359.800, 51900),
      HongKongDepthLevel.rounded(360.000, '10.90万'),
      HongKongDepthLevel(360.200, 46600),
      HongKongDepthLevel(360.400, 22200),
      HongKongDepthLevel(360.600, 17600),
      HongKongDepthLevel(360.800, 30700),
    ],
    bids: const [
      HongKongDepthLevel(358.800, 3500),
      HongKongDepthLevel(358.600, 9700),
      HongKongDepthLevel(358.400, 10700),
      HongKongDepthLevel(358.200, 25800),
      HongKongDepthLevel(358.000, 18600),
      HongKongDepthLevel(357.800, 29200),
      HongKongDepthLevel(357.600, 46000),
      HongKongDepthLevel(357.400, 30700),
      HongKongDepthLevel(357.200, 7300),
      HongKongDepthLevel(357.000, 42200),
    ],
    tradeBands: const [
      (
        name: '大单',
        buyWan: 232.74,
        sellWan: 221.57,
        buyPercent: 26,
        sellPercent: 24
      ),
      (
        name: '中单',
        buyWan: 186.98,
        sellWan: 165.63,
        buyPercent: 21,
        sellPercent: 18
      ),
      (
        name: '小单',
        buyWan: 41.59,
        sellWan: 59.58,
        buyPercent: 5,
        sellPercent: 7
      ),
    ],
    bandDescription: _bands,
  ),
  'hk01211': HongKongDepth(
      symbol: 'hk01211',
      source: '同花顺',
      isSample: true,
      receivedAt: DateTime.utc(2026, 12, 25, 7, 1),
      previousClose: 56.550,
      sampleRows: const [
        ('12:01', 56.750, '0'),
        ('12:01', 56.800, '0'),
        ('12:01', 56.750, '0'),
        ('12:01', 56.800, '0'),
        ('12:01', 56.650, '0'),
        ('12:02', 56.600, '0'),
        ('12:03', 56.650, '0'),
        ('12:04', 56.700, '0'),
        ('12:04', 56.650, '0'),
        ('12:05', 57.100, '0'),
        ('12:05', 57.150, '0'),
        ('12:07', 57.200, '0'),
        ('12:07', 57.150, '0'),
        ('12:07', 57.100, '0'),
        ('12:07', 57.050, '0'),
        ('12:08', 57.050, '42.91万')
      ],
      asks: const [
        HongKongDepthLevel(57.050, 92700),
        HongKongDepthLevel.rounded(57.100, '11.52万'),
        HongKongDepthLevel.rounded(57.150, '13.89万'),
        HongKongDepthLevel(57.200, 49300),
        HongKongDepthLevel(57.250, 55500),
        HongKongDepthLevel(57.300, 70900),
        HongKongDepthLevel(57.350, 37800),
        HongKongDepthLevel(57.400, 87100),
        HongKongDepthLevel(57.450, 67100),
        HongKongDepthLevel(57.500, 29300),
      ],
      bids: const [
        HongKongDepthLevel(57.000, 21300),
        HongKongDepthLevel(56.950, 5900),
        HongKongDepthLevel.rounded(56.900, '10.12万'),
        HongKongDepthLevel.rounded(56.850, '10.00万'),
        HongKongDepthLevel(56.800, 44000),
        HongKongDepthLevel(56.750, 32500),
        HongKongDepthLevel(56.700, 17500),
        HongKongDepthLevel(56.650, 74600),
        HongKongDepthLevel(56.600, 61100),
        HongKongDepthLevel(56.550, 44300),
      ],
      tradeBands: const [
        (
          name: '大单',
          buyWan: 214.16,
          sellWan: 157.44,
          buyPercent: 35,
          sellPercent: 25
        ),
        (
          name: '中单',
          buyWan: 95.36,
          sellWan: 115.07,
          buyPercent: 15,
          sellPercent: 19
        ),
        (
          name: '小单',
          buyWan: 11.01,
          sellWan: 26.44,
          buyPercent: 2,
          sellPercent: 4
        ),
      ],
      bandDescription: _bands),
  'hk00941': HongKongDepth(
      symbol: 'hk00941',
      source: '同花顺',
      isSample: true,
      receivedAt: DateTime.utc(2026, 12, 25, 7, 3),
      previousClose: 79.300,
      sampleRows: const [
        ('11:58', 79.100, '500'),
        ('11:59', 79.100, '1500'),
        ('11:59', 79.150, '29500'),
        ('11:59', 79.150, '2000'),
        ('11:59', 79.200, '49500'),
        ('11:59', 79.200, '500'),
        ('11:59', 79.200, '2000'),
        ('11:59', 79.200, '500'),
        ('11:59', 79.200, '500'),
        ('11:59', 79.200, '2000'),
        ('12:01', 79.100, '0'),
        ('12:01', 79.300, '0'),
        ('12:01', 79.250, '0'),
        ('12:01', 79.300, '0'),
        ('12:07', 79.200, '0'),
        ('12:08', 79.200, '39.10万')
      ],
      asks: const [
        HongKongDepthLevel(79.200, 67000),
        HongKongDepthLevel(79.250, 38000),
        HongKongDepthLevel.rounded(79.300, '25.50万'),
        HongKongDepthLevel(79.350, 80000),
        HongKongDepthLevel.rounded(79.400, '18.15万'),
        HongKongDepthLevel(79.450, 89000),
        HongKongDepthLevel.rounded(79.500, '52.45万'),
        HongKongDepthLevel(79.550, 34500),
        HongKongDepthLevel.rounded(79.600, '19.45万'),
        HongKongDepthLevel(79.650, 71000),
      ],
      bids: const [
        HongKongDepthLevel(79.150, 35500),
        HongKongDepthLevel(79.100, 26000),
        HongKongDepthLevel(79.050, 63500),
        HongKongDepthLevel.rounded(79.000, '23.45万'),
        HongKongDepthLevel.rounded(78.950, '22.00万'),
        HongKongDepthLevel(78.900, 91000),
        HongKongDepthLevel(78.850, 45500),
        HongKongDepthLevel(78.800, 56000),
        HongKongDepthLevel(78.750, 66500),
        HongKongDepthLevel(78.700, 41500),
      ],
      tradeBands: const [
        (
          name: '大单',
          buyWan: 262.9,
          sellWan: 177.2,
          buyPercent: 34,
          sellPercent: 23
        ),
        (
          name: '中单',
          buyWan: 109.65,
          sellWan: 203.4,
          buyPercent: 14,
          sellPercent: 26
        ),
        (
          name: '小单',
          buyWan: 10.16,
          sellWan: 5.26,
          buyPercent: 1,
          sellPercent: 1
        ),
      ],
      bandDescription: _bands),
};
