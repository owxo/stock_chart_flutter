import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:stock_chart_flutter/stock_chart_flutter.dart';

const _symbol = 'sz000001';
const _date = '20261225';

Future<http.Response> _quotes(http.Request request,
    {int newest = 121,
    bool depth = true,
    bool bestOnly = false,
    String date = _date,
    List<String>? minutes}) async {
  final path = request.url.path;
  final params = request.url.queryParameters;
  final data = <String, Object>{};
  if (path.endsWith('/getMingxiV2')) {
    final last = int.tryParse(params['id'] ?? '') ?? newest;
    final count = int.parse(params['limit']!);
    String trade(int id) {
      final time =
          DateTime(2026, 12, 25, 9, 30, id).toIso8601String().substring(11, 19);
      final side = ['S', 'B', 'M', 'X'][id % 4];
      final volume = id == 119 ? 0 : 2000 + id;
      return '$id/$time/12.10/0/$volume/1000/$side';
    }

    data['date'] = _date;
    data['data'] = [
      for (int i = last; i >= 0 && i > last - count; i--) trade(i)
    ];
  } else if ((path.endsWith('/UsMinute/query') ||
          path.endsWith('/minute/query')) &&
      params['code'] != _symbol) {
    final symbol = params['code']!;
    final fields = List.filled(36, '')
      ..[2] = symbol.startsWith('us') ? 'AAPL.OQ' : symbol.substring(2)
      ..[3] = '359.200'
      ..[4] = '350.000'
      ..[30] = '${date}093100';
    if (depth) {
      fields[9] = '358.800';
      fields[10] = '3500';
      fields[19] = '359.000';
      fields[20] = '4500';
      if (!bestOnly) {
        fields[21] = '359.200';
        fields[22] = '4600';
      }
    }
    data[symbol] = {
      'data': {
        'date': date,
        'data': minutes ?? ['0930 359.000 40 14360', '0931 359.200 100 35912']
      },
      'qt': {symbol: fields},
    };
  } else if (path.endsWith('/minute/query')) {
    final fields = List.filled(31, '')
      ..[4] = '12.00'
      ..[30] = '${_date}093201';
    for (int i = 0; i < 10; i++) {
      fields[9 + i * 2] =
          (12.10 + (i < 5 ? -i : i - 4) * .01).toStringAsFixed(2);
      fields[10 + i * 2] = '${(i + 1) * 10}';
    }
    data[_symbol] = {
      'data': {
        'date': _date,
        'data': ['0930 12.10 10 12100.00']
      },
      'qt': {_symbol: fields},
    };
  }
  return http.Response(jsonEncode({'code': 0, 'data': data}), 200);
}

Future<void> _run(WidgetTester tester, Future<void> Function() verify,
    {String symbol = _symbol,
    double inset = 0,
    double width = 390,
    double? height,
    Future<http.Response> Function(http.Request) respond = _quotes}) async {
  await http.runWithClient(() async {
    try {
      await tester.pumpWidget(MaterialApp(
          home: Center(
        child: SizedBox(
            width: width,
            child: TencentStockChartPage.embedded(
                symbol: symbol,
                height: height,
                autoRefreshSeconds: 3,
                postSessionInset: inset)),
      )));
      await tester.pumpAndSettle();
      await verify();
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
    }
  }, () => MockClient(respond));
}

void main() {
  testWidgets(
      'repeated HK afternoon can be restored and a changed counter must be retained',
      (tester) async {
    for (final changed in [false, true]) {
      await _run(tester, () async {
        await tester.tap(find.byTooltip('图表设置'));
        await tester.pumpAndSettle();
        expect(find.text('显示重复报价时段'), changed ? findsNothing : findsOneWidget);
        if (!changed) {
          await tester.tapAt(tester.getCenter(find.text('显示重复报价时段')));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
        }
      },
          symbol: 'hk00700',
          respond: (r) => _quotes(r, date: '20261224', minutes: [
                '1159 359.000 40 14360',
                '1200 359.100 80 28724',
                for (int m = 780; m <= 960; m++)
                  '${m ~/ 60}${(m % 60).toString().padLeft(2, "0")} 359.100 80 ${changed && m == 960 ? 28725 : 28724}'
              ]));
    }
  });

  testWidgets('regular close is visible before the optional late prints',
      (tester) async {
    await _run(tester, () async {
      Finder label(String price) =>
          find.textContaining('最新: $price', findRichText: true);
      expect(label('359.10'), findsOneWidget);
      expect(tester.getSize(find.byType(TencentStockChartPage)).height, 487);
      await tester.tap(find.byTooltip('图表设置'));
      await tester.pumpAndSettle();
      await tester.tapAt(tester.getCenter(find.text('显示盘后时段')));
      await tester.pumpAndSettle();
      expect(label('359.20'), findsOneWidget);
    },
        symbol: 'sh600519',
        inset: 30,
        respond: (r) => _quotes(r, minutes: [
              '1459 359.000 40 14360',
              '1500 359.100 80 28724',
              '1515 359.200 100 35908'
            ]));
  });

  testWidgets(
      'embedded indices leave room for the price series, without an empty book',
      (tester) async {
    await _run(tester, () async {
      expect(find.text('五档'), findsNothing);
      expect(find.text('明细'), findsNothing);
      await tester.tap(find.byTooltip('图表设置'));
      await tester.pumpAndSettle();
      expect(find.text('均价线'), findsNothing);
      expect(find.text('显示盘后时段'), findsNothing);
    }, symbol: 'sz399006');
  });

  testWidgets('English depth, trade statistics and tape keep lots and sides',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 700));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    Future<void> show(Locale locale) async {
      await tester.pumpWidget(MaterialApp(
        home: Center(
            child: TencentStockChartPage.embedded(
          symbol: _symbol,
          locale: locale,
          autoRefreshSeconds: 0,
        )),
      ));
      await tester.pumpAndSettle();
    }

    Future<void> tap(String text) async {
      await tester.tap(find.text(text));
      await tester.pumpAndSettle();
    }

    await http.runWithClient(() async {
      try {
        await show(const Locale('en', 'US'));
        expect(find.text('Ask 5'), findsOneWidget);
        expect(find.text('Bid 5'), findsOneWidget);
        expect(
            find.byTooltip('09:32:01  12.10  Buy  2121 lots'), findsOneWidget);
        await tap('Trades');
        expect(find.text('Active vol (lots)'), findsOneWidget);
        await tap('Latest 20');
        expect(find.textContaining('21125 lots'), findsOneWidget);
        expect(find.textContaining('XL ≥ 500 lots'), findsOneWidget);
        await tester.tap(find.byTooltip('Close'));
        await tester.pumpAndSettle();
        await tap('Side');
        expect(find.text('Vol (lots)'), findsOneWidget);
        await tap('Depth');
        await tap('Details');
        expect(find.text('Ask 1'), findsOneWidget);
        expect(find.text('Bid 1'), findsOneWidget);
        expect(find.text('Bid 5'), findsNothing);
        await tap('View trades');
        expect(find.text('Volume (lots)'), findsOneWidget);
        expect(find.text('<1 lot'), findsOneWidget);
        await tap('Trade time');
        expect(find.text('Jump to'), findsOneWidget);
        expect(find.text('09:31'), findsOneWidget);
        await tap('Cancel');
        await tester.tap(find.byTooltip('Pause updates'));
        await tester.pumpAndSettle();
        await show(const Locale('zh', 'HK'));
        expect(find.text('逐筆明細'), findsOneWidget);
        expect(find.textContaining('已暫停'), findsOneWidget);
        expect(find.text('09:32:01'), findsOneWidget);
        await tester.pageBack();
        await tester.pumpAndSettle();
        expect(find.text('買1'), findsOneWidget);
        expect(find.text('查看逐筆明細'), findsOneWidget);
        expect(tester.takeException(), isNull);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
      }
    }, () => MockClient(_quotes));
  });

  testWidgets('Embedded depth, best levels and latest-at-bottom paging',
      (tester) async {
    await _run(tester, () async {
      double y(String text) => tester.getCenter(find.text(text)).dy;
      expect(y('卖4') - y('卖5'), closeTo(31.5, 1));
      final bidBar = find.byWidgetPredicate(
          (w) => w is ColoredBox && w.color == const Color(0xFFE73030));
      final panel =
          find.byKey(const PageStorageKey(('tencent-market', _symbol, true)));
      expect(tester.getSize(bidBar).height, 2);
      expect(tester.getSize(bidBar).width,
          closeTo(tester.getSize(panel).width * 150 / 550, .01));
      expect(y('五档卖量'), lessThan(y('卖5')));
      expect(y('五档买量'), greaterThan(y('买5')));
      expect(find.text('400'), findsOneWidget);
      expect(find.text('150'), findsOneWidget);
      final price = tester.widget<Text>(find.text('12.15'));
      expect(price.style!.color, const Color(0xFFFF0000));
      expect(price.style!.fontSize, 14);
      expect(tester.widget<Text>(find.text('400')).style!.color,
          const Color(0xFF323232));
      expect(tester.widget<Text>(find.text('五档卖量')).style!.color,
          const Color(0xFF009900));
      expect(find.text('09:32'), findsOneWidget);
      expect(y('2121'), greaterThan(y('明细')));
      expect(find.byTooltip('09:32:01  12.10  主动买  2121手'), findsOneWidget);
      await tester.tap(find.text('明细'));
      await tester.pumpAndSettle();
      expect(find.text('卖5'), findsNothing);
      expect(y('买1') - y('卖1'), closeTo(25, .1));
      expect(y('2121') - y('2120'), closeTo(20, .1));
      expect(y('2105') - y('明细'), closeTo(20, 1));
      final tape = tester.widget<ListView>(
          find.byKey(const ValueKey('tencent-expanded-trades')));
      expect(tape.reverse, isTrue);
      final controller = tape.controller!;
      controller.jumpTo(1600);
      await tester.pumpAndSettle();
      expect(controller.position.maxScrollExtent, greaterThan(2000));
      expect(controller.offset, 1600);
      expect(y('2039'), greaterThan(y('2038')));
    });
  });

  testWidgets(
      'Recent breakdown tracks unknown and sub-lot prints without extrapolation',
      (tester) async {
    await _run(tester, () async {
      await tester.tap(find.text('成交'));
      await tester.pumpAndSettle();
      expect(find.text('主动量占比（手）'), findsOneWidget);
      for (final name in ['特大', '大单', '中单', '小单']) {
        expect(find.text(name), findsNWidgets(2));
      }
      expect(find.text('10565'), findsOneWidget);
      expect(find.text('10560'), findsOneWidget);
      expect(find.text('50.0%'), findsNWidgets(2));
      await tester.tap(find.text('近期 20 笔'));
      await tester.pumpAndSettle();
      expect(find.textContaining('10 笔，共 21125 手'), findsOneWidget);
      expect(find.textContaining('特大 ≥ 500 手'), findsOneWidget);
      await tester.tap(find.byTooltip('关闭'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('方向'));
      await tester.pumpAndSettle();
      for (final label in [
        '近期 20 笔',
        '主动买',
        '主动卖',
        '中性',
        '未知',
        '量（手）',
        '—',
        '2121'
      ]) {
        expect(find.text(label), findsOneWidget);
      }
      expect(find.text('5'), findsNWidgets(4));
      expect(find.text('10565'), findsOneWidget);
      expect(find.text('大单'), findsNothing);
      expect(find.text('<1手'), findsNothing);
      expect(find.text('2120'), findsNothing);
      final pie = find.byKey(const ValueKey('trade-pie'));
      expect(find.text('笔数占比'), findsOneWidget);
      expect(tester.getSize(pie), const Size.square(64));
      expect(tester.getCenter(pie).dx,
          closeTo(tester.getCenter(find.text('笔数占比')).dx, 1));
      await tester.tap(find.text('明细'));
      await tester.pumpAndSettle();
      expect(find.text('卖1'), findsNothing);
      expect(pie, findsOneWidget);
      expect(find.text('方向'), findsNothing);
      expect(find.text('查看逐笔明细'), findsOneWidget);
      expect(find.text('<1手'), findsOneWidget);
      expect(find.text('2107').hitTestable(), findsOneWidget);
      expect(find.text('2106').hitTestable(), findsNothing);
      await tester.tap(find.text('五档'));
      await tester.pumpAndSettle();
      expect(find.text('买5'), findsOneWidget);
      expect(find.text('查看逐笔明细'), findsNothing);
    });
  });

  testWidgets(
      'Full trade tape locates loaded minutes and retains both scroll positions',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    int newest = 121;
    await _run(tester, () async {
      Future<void> tap(String text) async {
        await tester.tap(find.text(text));
        await tester.pumpAndSettle();
      }

      await tap('明细');
      final compact = tester
          .widget<ListView>(
              find.byKey(const ValueKey('tencent-expanded-trades')))
          .controller!;
      compact.jumpTo(80);
      await tester.pumpAndSettle();
      await tap('查看逐笔明细');
      for (final text in [
        '逐笔明细',
        '腾讯分笔',
        '成交时间',
        '成交价',
        '成交量（手）',
        '方向',
        '09:32:01',
        '09:32:00',
        '<1手'
      ]) {
        expect(find.text(text), findsOneWidget);
      }
      expect(tester.getCenter(find.text('09:32:01')).dy,
          lessThan(tester.getCenter(find.text('09:32:00')).dy));
      final headerY = tester.getCenter(find.text('成交时间')).dy;
      await tap('分时');
      expect(
          tester.getCenter(find.text('成交时间')).dy - headerY, closeTo(204, .1));
      await tap('分时');
      await tap('成交时间');
      expect(find.text('定位至'), findsOneWidget);
      expect(find.text('09:31'), findsOneWidget);
      expect(find.text('09:29'), findsNothing);
      await tester.drag(find.byType(ListWheelScrollView), const Offset(0, -44));
      await tester.pumpAndSettle();
      await tap('确定');
      final full = tester
          .widget<ListView>(find.byKey(const ValueKey('trade-tape')))
          .controller!;
      expect(full.offset, greaterThan(0));
      full.jumpTo(full.position.maxScrollExtent);
      await tester.pumpAndSettle();
      await tap('加载更多');
      expect(find.textContaining('122 条'), findsOneWidget);
      newest = 122;
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();
      expect(find.textContaining('122 条'), findsOneWidget);
      await tester.tap(find.byTooltip('恢复刷新'));
      await tester.pumpAndSettle();
      expect(full.offset, 0);
      expect(find.text('09:32:02'), findsOneWidget);
      expect(find.textContaining('123 条'), findsOneWidget);
      await tester.tap(find.byTooltip('暂停刷新'));
      await tester.pumpAndSettle();
      expect(find.textContaining('已暂停'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(compact.offset, 80);
      expect(find.text('查看逐笔明细'), findsOneWidget);
      expect(find.text('回到最新'), findsOneWidget);
    }, respond: (request) => _quotes(request, newest: newest));
  });

  testWidgets(
      'Full tape rejects a page from another date without losing its cursor',
      (tester) async {
    final cursors = <String>[];
    await _run(tester, () async {
      await tester.tap(find.text('明细'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('查看逐笔明细'));
      await tester.pumpAndSettle();
      final scroll = tester
          .widget<ListView>(find.byKey(const ValueKey('trade-tape')))
          .controller!;
      scroll.jumpTo(scroll.position.maxScrollExtent);
      await tester.pumpAndSettle();
      final offset = scroll.offset;
      await tester.tap(find.text('加载更多'));
      await tester.pumpAndSettle();
      expect(find.textContaining('100 条'), findsOneWidget);
      expect(scroll.offset, offset);
      await tester.tap(find.text('重试'));
      await tester.pumpAndSettle();
      expect(cursors, ['42', '42']);
      expect(find.textContaining('122 条'), findsOneWidget);
      expect(scroll.offset, offset);
      await tester.pageBack();
      await tester.pumpAndSettle();
    }, respond: (request) async {
      final response = await _quotes(request);
      final cursor = request.url.queryParameters['id'];
      if (cursor == null) return response;
      cursors.add(cursor);
      if (cursors.length > 1) return response;
      return http.Response(response.body.replaceAll(_date, '20261224'), 200);
    });
  });

  testWidgets(
      'US detail and recent prints are separate, with no extra disclosure bar',
      (tester) async {
    await _run(tester, () async {
      expect(find.text('卖1'), findsOneWidget);
      expect(find.text('卖2'), findsNothing);
      expect(find.text('2121'), findsOneWidget);
      expect(find.text('明细'), findsOneWidget);
      expect(find.text('五档'), findsNothing);
      await tester.tap(find.text('成交'));
      await tester.pumpAndSettle();
      expect(find.text('近期 20 笔'), findsOneWidget);
      expect(find.text('主动量占比（股）'), findsOneWidget);
      await tester.tap(find.text('方向'));
      await tester.pumpAndSettle();
      expect(find.text('量（股）'), findsOneWidget);
      expect(find.text('卖1'), findsNothing);
      expect(find.text('2121'), findsNothing);
      await tester.tap(find.text('明细'));
      await tester.pumpAndSettle();
      expect(find.text('2121'), findsOneWidget);
      expect(find.text('明细'), findsOneWidget);
      expect(find.text('查看逐笔明细'), findsNothing);
    }, symbol: 'usAAPL');
  });

  for (final depth in [true, false]) {
    testWidgets(
        'HK uses only genuine minute records and optional depth (depth=$depth)',
        (tester) async {
      await _run(tester, () async {
        expect(find.text('分时明细'), findsOneWidget);
        if (depth) {
          expect(find.text('盘口（股）'), findsOneWidget);
          expect(find.text('卖2'), findsOneWidget);
          await tester.tap(find.text('卖1'));
          await tester.pumpAndSettle();
          expect(find.text('卖1'), findsOneWidget);
        }
        expect(find.text('卖2'), findsNothing);
        expect(find.text('09:30'), findsOneWidget);
        expect(find.text('09:31'), findsOneWidget);
        expect(find.text('60'), findsOneWidget);
        expect(find.text('量(股)'), findsOneWidget);
        expect(find.text('查看逐笔明细'), findsNothing);
        expect(find.text('成交'), findsNothing);
        if (depth) {
          await tester.tap(find.text('分时明细'));
          await tester.pumpAndSettle();
          expect(find.text('卖2'), findsOneWidget);
        }
      },
          symbol: 'hk00700',
          respond: (request) => _quotes(request, depth: depth));
    });
  }

  testWidgets(
      'HK minutes show reference quotes and suppress uncertain interval volume',
      (tester) async {
    await _run(tester, () async {
      expect(find.text('09:30'), findsOneWidget);
      expect(find.text('09:31'), findsOneWidget);
      expect(find.text('09:33'), findsOneWidget);
      expect(find.text('参考'), findsOneWidget);
      expect(find.text('40'), findsOneWidget);
      expect(find.text('—'), findsOneWidget);
      expect(find.text('60'), findsNothing);
      expect(find.text('100'), findsNothing);
    },
        symbol: 'hk00700',
        respond: (request) => _quotes(request, depth: false, minutes: const [
              '0930 358.000 0 0',
              '0931 359.000 40 14360',
              '0933 359.200 100 35912',
            ]));
  });

  List<String> quietMinutes({int zeros = 10, bool positive = true}) => [
        '0930 358.000 0 0',
        if (positive) '0931 359.000 40 14360',
        // The missing 09:32 prevents attribution of 09:33's cumulative change.
        '0933 359.200 100 35912',
        for (var i = 0; i < zeros; i++) '09${34 + i} 359.200 100 35912',
      ];

  for (final symbol in ['hk00700', 'ukHSBA']) {
    testWidgets(
        '$symbol keeps both top levels and minute details on a sparse book',
        (tester) async {
      await _run(tester, () async {
        expect(find.text('卖1'), findsOneWidget);
        expect(find.text('买1'), findsOneWidget);
        expect(find.text('09:31'), findsOneWidget);
        // The UK sample includes a bid and ask even during an extended
        // run of zero-volume minutes. All records must remain accessible.
        if (symbol == 'ukHSBA') {
          expect(find.text('09:43'), findsNothing);
          await tester.tap(find.text('全部'));
          await tester.pumpAndSettle();
        }
        expect(find.text('09:43'), findsOneWidget);
        await tester.tap(find.text('有量'));
        await tester.pumpAndSettle();
        expect(find.text('09:43'), findsNothing);
        await tester.tap(find.text('卖1'));
        await tester.pumpAndSettle();
        expect(find.text('盘口（股）'), findsOneWidget);
        expect(find.text('有量'), findsNothing);
        await tester.pump(const Duration(seconds: 3));
        await tester.pumpAndSettle();
        expect(find.text('盘口（股）'), findsOneWidget);
        await tester.tap(find.text('分时明细'));
        await tester.pumpAndSettle();
        expect(find.text('09:31'), findsOneWidget);
        expect(find.text('09:43'), findsNothing);
        await tester.tap(find.text('全部'));
        await tester.pumpAndSettle();
        expect(find.text('09:43'), findsOneWidget);
      },
          symbol: symbol,
          respond: (request) =>
              _quotes(request, bestOnly: true, minutes: quietMinutes()));
    });
    testWidgets(
        '$symbol quiet tail starts with positive minutes and allows restoring all',
        (tester) async {
      await _run(tester, () async {
        expect(find.text('分时明细'), findsOneWidget);
        expect(find.text('09:31'), findsOneWidget);
        expect(find.text('40'), findsOneWidget);
        expect(find.text('09:43'), findsNothing);
        expect(find.text('参考'), findsNothing);
        expect(find.text('09:33'), findsNothing);
        await tester.tap(find.text('全部'));
        await tester.pumpAndSettle();
        expect(find.text('09:43'), findsOneWidget);
        expect(find.text('09:33'), findsOneWidget);
        expect(find.text('—'), findsOneWidget);
        expect(find.text('参考'), findsOneWidget);
        await tester.pump(const Duration(seconds: 3));
        await tester.pumpAndSettle();
        expect(find.text('09:43'), findsOneWidget);
        await tester.tap(find.text('有量'));
        await tester.pumpAndSettle();
        expect(find.text('09:31'), findsOneWidget);
        expect(find.text('09:43'), findsNothing);
      },
          symbol: symbol,
          respond: (request) =>
              _quotes(request, depth: false, minutes: quietMinutes()));
    });
  }

  for (final (depth, zeros, positive) in [
    (false, 9, true),
    (true, 10, true),
    (false, 10, false)
  ]) {
    testWidgets(
        'Minutes default to all (depth=$depth, zeros=$zeros, active=$positive)',
        (tester) async {
      await _run(tester, () async {
        if (depth) {
          await tester.tap(find.text('卖1'));
          await tester.pumpAndSettle();
        }
        expect(find.text('09:${33 + zeros}'), findsOneWidget);
        await tester.tap(find.text('有量'));
        await tester.pumpAndSettle();
        expect(find.text('09:${33 + zeros}'), findsNothing);
        expect(find.text(positive ? '09:31' : '暂无有量记录'), findsOneWidget);
        if (depth) {
          await tester.tap(find.text('分时明细'));
          await tester.pumpAndSettle();
          expect(find.text('卖2'), findsOneWidget);
        }
      },
          symbol: 'hk00700',
          respond: (request) => _quotes(request,
              depth: depth,
              minutes: quietMinutes(zeros: zeros, positive: positive)));
    });
  }

  for (final symbol in ['sh113001', 'sh019740', 'sh510300']) {
    testWidgets('Bond and ETF depth controls for $symbol', (tester) async {
      final etf = symbol == 'sh510300';
      await _run(
          tester,
          () async {
            expect(find.text('成交'), etf ? findsOneWidget : findsNothing);
            expect(find.text('五档'), etf ? findsOneWidget : findsNothing);
            expect(find.text('五档买量'), etf ? findsOneWidget : findsNothing);
            expect(find.text('买5'), findsOneWidget);
            expect(find.text('卖5'), findsOneWidget);
            if (!etf) {
              await tester.tap(find.byTooltip('横屏查看'));
              await tester.pumpAndSettle();
              await tester.tap(find.text('成交'));
              await tester.pumpAndSettle();
              await tester.tap(find.byTooltip('退出全屏'));
              await tester.pumpAndSettle();
              expect(find.text('买5'), findsOneWidget);
              expect(find.text('卖5'), findsOneWidget);
            }
            await tester.tap(find.text('明细'));
            await tester.pumpAndSettle();
            expect(find.text('卖1'), findsOneWidget);
            expect(find.text('买1'), findsOneWidget);
            expect(find.text('买5'), findsNothing);
            expect(find.text('2121'), findsOneWidget);
            expect(find.text('查看逐笔明细'), etf ? findsOneWidget : findsNothing);
          },
          symbol: symbol,
          respond: (request) async {
            final source = await _quotes(http.Request(request.method,
                Uri.parse(request.url.toString().replaceAll(symbol, _symbol))));
            return http.Response(source.body.replaceAll(_symbol, symbol), 200);
          });
    });
  }

  testWidgets('Narrow embedded panel keeps the depth and tape controls visible',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 568));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await _run(tester, () async {
      for (final label in ['五档', '成交', '明细', '五档']) {
        await tester.tap(find.text(label));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.text('明细').hitTestable(), findsOneWidget);
        if (label == '五档') {
          for (final row in ['五档卖量', '卖5', '卖1', '买1', '买5', '五档买量']) {
            expect(find.text(row).hitTestable(), findsOneWidget);
          }
        }
      }
    });
  });

  testWidgets('A limit-up book keeps five ask slots and fills a tall panel',
      (tester) async {
    const symbol = 'sz300340';
    await tester.binding.setSurfaceSize(const Size(393, 852));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await _run(
        tester,
        () async {
          double y(String name) => tester.getCenter(find.text(name)).dy;
          for (final name in [
            '五档卖量',
            '卖5',
            '卖4',
            '卖3',
            '卖2',
            '卖1',
            '买1',
            '买2',
            '买3',
            '买4',
            '买5',
            '五档买量'
          ]) {
            expect(find.text(name).hitTestable(), findsOneWidget);
          }
          final panel = find
              .byKey(const PageStorageKey(('tencent-market', symbol, true)));
          final missing = find.descendant(of: panel, matching: find.text('--'));
          expect(missing, findsNWidgets(11));
          for (final text in tester.widgetList<Text>(missing)) {
            expect(text.style!.color, const Color(0xFF999999));
          }
          expect(y('卖5'), lessThan(y('卖1')));
          expect(y('买1') - y('卖1'), closeTo(y('买2') - y('买1') + 6, .1));
          expect(y('买5'), closeTo(y('8.16'), 2));
          expect(y('买1'), closeTo(y('20761'), 2));
          expect(y('五档买量'), closeTo(y('21452'), 2));
          expect(y('明细') - y('五档买量'), inInclusiveRange(20, 35));
          expect(find.text('8.17'), findsNothing);
          await tester.tap(find.text('明细'));
          await tester.pumpAndSettle();
          expect(find.text('卖1'), findsOneWidget);
          expect(find.text('买1'), findsOneWidget);
          expect(find.text('卖2'), findsNothing);
          expect(find.text('买2'), findsNothing);
          await tester.tap(find.text('成交'));
          await tester.pumpAndSettle();
          await tester.tap(find.text('五档'));
          await tester.pumpAndSettle();
          expect(find.text('21452').hitTestable(), findsOneWidget);
          await tester.tap(find.byTooltip('横屏查看'));
          await tester.pumpAndSettle();
          expect(find.text('卖5'), findsOneWidget);
          expect(find.text('买5'), findsOneWidget);
          expect(find.text('20761'), findsOneWidget);
          await tester.tap(find.byTooltip('退出全屏'));
          await tester.pumpAndSettle();
          expect(find.text('21452').hitTestable(), findsOneWidget);
        },
        symbol: symbol,
        width: 393,
        height: 640,
        respond: (request) async {
          if (!request.url.path.endsWith('/minute/query')) {
            return _quotes(request);
          }
          // 科恒股份, 2026-12-25. Buy 5 is 8.16 despite the two-tick gap.
          final fields = List.filled(31, '')
            ..[4] = '6.84'
            ..[30] = '${_date}161415'
            ..setRange(
                9, 19, '8.21 20761 8.20 57 8.19 573 8.18 46 8.16 15'.split(' '))
            ..fillRange(19, 29, '0');
          return http.Response(
              jsonEncode({
                'code': 0,
                'data': {
                  symbol: {
                    'data': {
                      'date': _date,
                      'data': ['1500 8.21 428102 334659882.45']
                    },
                    'qt': {symbol: fields}
                  }
                }
              }),
              200);
        });
  });

  for (final mode in ['asks only', 'missing bid 3', 'empty']) {
    testWidgets('Mainland depth with $mode', (tester) async {
      await _run(tester, () async {
        if (mode == 'empty') {
          expect(find.text('暂无五档数据'), findsOneWidget);
          expect(find.text('卖1'), findsNothing);
          expect(find.text('买1'), findsNothing);
          return;
        }
        expect(find.text('400'), findsOneWidget);
        expect(find.text('150'), findsNothing);
        expect(find.text('买5').hitTestable(), findsOneWidget);
        final blanks = find.text('--');
        expect(blanks, findsNWidgets(mode == 'asks only' ? 11 : 3));
        final bidBar = find.byWidgetPredicate(
            (w) => w is ColoredBox && w.color == const Color(0xFFE73030));
        expect(tester.getSize(bidBar).width, 0);
        if (mode == 'missing bid 3') {
          double y(String name) => tester.getCenter(find.text(name)).dy;
          expect(y('买4'), closeTo(y('12.07'), 2));
          expect(y('买3'), closeTo((y('买2') + y('买4')) / 2, .1));
          expect(find.text('12.08'), findsNothing);
          expect(find.text('120'), findsNothing);
        }
      }, respond: (request) async {
        final response = await _quotes(request);
        if (!request.url.path.endsWith('/minute/query')) return response;
        final result = jsonDecode(response.body);
        final fields = result['data'][_symbol]['qt'][_symbol] as List;
        if (mode == 'missing bid 3') {
          fields.fillRange(13, 15, '');
        } else {
          fields.fillRange(9, mode == 'empty' ? 29 : 19, '0');
        }
        return http.Response(jsonEncode(result), 200);
      });
    });
  }
}
