// Opt in with flutter test --platform chrome test/live/tencent_trade_panel_web.dart.
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:stock_chart_flutter/src/tencent_quote_data_source.dart';
import 'package:stock_chart_flutter/src/tencent_stock_chart_page.dart';

// Read the browser's actual responses without issuing a second set of
// requests that could see newer trades or a different market snapshot.
class _TapeClient extends http.BaseClient {
  final _browser = http.Client();
  int pending = 0;
  int? volume;
  String? minuteDate;
  bool closed = false;
  final pages = <String, ({String date, List<String> prints})>{};

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) =>
      _browser.send(request);

  @override
  Future<http.Response> get(Uri url, {Map<String, String>? headers}) async {
    pending++;
    try {
      final response = await super.get(url, headers: headers);
      final code = url.queryParameters['code'];
      if (url.path.endsWith('/UsMinute/query')) {
        final data = jsonDecode(response.body)['data'][code];
        volume = int.parse(data['qt'][code][6]);
        minuteDate = data['data']['date'];
        final end = (data['data']['data'] as List).last as String;
        closed =
            end.startsWith('1600 ') && int.parse(end.split(' ')[2]) == volume;
      } else if (url.path.endsWith('/dealinfo/getMingxiV2') &&
          response.statusCode == 200) {
        final body = jsonDecode(response.body);
        if (body['code'] == 0) {
          final data = body['data'];
          pages[url.queryParameters['limit']!] = (
            date: data['date'] as String,
            prints: (data['data'] as List).cast<String>(),
          );
        }
      }
      return response;
    } finally {
      pending--;
    }
  }

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 120 && pending > 0; i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 100)));
      await tester.pump();
    }
    await tester.pump();
    expect(pending, 0);
  }

  @override
  void close() => _browser.close();
}

void main() {
  test('Live US prints can advance inside the same second', () async {
    final source = TencentQuoteDataSource();
    addTearDown(source.close);
    final page = await source.fetchTrades('usAAPL.OQ', limit: 100);
    final rows = page.trades;
    // Compare consecutive windows of one live response so that both
    // windows have the exact same session and replica.
    final i = rows.asMap().keys.skip(1).firstWhere((i) =>
        rows[i - 1].time == rows[i].time &&
        (rows[i - 1].price != rows[i].price ||
            rows[i - 1].volume != rows[i].volume));
    TencentTradeBatch from(int start) => TencentTradeBatch(
          date: page.date,
          trades: rows.sublist(start),
          nextSequence: page.nextSequence,
        );
    final recent = from(i - 1);
    final prior = from(i);
    expect(recent.hasNewTradesSince(prior), isTrue);
    expect(prior.hasNewTradesSince(recent), isFalse);
    expect(recent.hasNewTradesSince(recent), isFalse);
  });

  testWidgets('Live trade paging keeps the last loaded row in place',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final client = _TapeClient();
    await http.runWithClient(() async {
      try {
        await tester.pumpWidget(MaterialApp(
          theme: ThemeData(platform: TargetPlatform.iOS),
          home: const TencentStockChartPage(
              symbol: 'sh600111', autoRefreshSeconds: 60),
        ));
        await client.settle(tester);
        await tester.tap(find.text('明细'));
        await tester.pump();
        await client.settle(tester);
        final tape = find.byKey(const ValueKey('tencent-expanded-trades'));
        final position = tester.widget<ListView>(tape).controller!.position;

        // Put the footer in the layout cache just before automatic paging.
        position.jumpTo(position.maxScrollExtent - 210);
        await tester.pump();
        expect(find.text('加载更多', skipOffstage: false), findsOneWidget);
        final end = position.maxScrollExtent;
        expect(position.physics.applyBoundaryConditions(position, end + 32),
            closeTo(32, 0.1));
        position.jumpTo(end);
        await tester.pump();
        expect(find.text('正在加载明细…'), findsOneWidget);
        expect(position.pixels, closeTo(end, 0.5));
        await client.settle(tester);
        expect(position.maxScrollExtent, greaterThan(end));
        expect(position.pixels, closeTo(end, 0.5));
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(seconds: 8));
      }
    }, () => client);
  });

  testWidgets('Live bj920651 preserves trade history across tabs and resizes',
      (tester) async {
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final client = _TapeClient();
    await http.runWithClient(() async {
      try {
        await tester.binding.setSurfaceSize(const Size(1280, 840));
        await tester.pumpWidget(const MaterialApp(
            home: TencentStockChartPage(
                symbol: 'bj920651', autoRefreshSeconds: 60)));
        await client.settle(tester);
        await tester.tap(find.text('成交'));
        await tester.pump();
        await tester.tap(find.text('明细'));
        await tester.pump();
        await client.settle(tester);
        expect(client.pages['100']?.prints, isNotEmpty);
        final tape = find.byKey(const ValueKey('tencent-expanded-trades'));
        ScrollPosition position() =>
            tester.widget<ListView>(tape).controller!.position;
        // Reach the end of the actual paginated tape, without assuming a
        // particular number of trades or a fixed row height.
        for (var page = 0; page < 12; page++) {
          position().jumpTo(position().maxScrollExtent);
          await tester.pumpAndSettle();
          await client.settle(tester);
          if (position().extentAfter == 0) break;
        }
        expect(position().pixels, greaterThan(0));
        expect(position().extentAfter, 0);
        expect(find.text('重试'), findsNothing);

        for (final size in [const Size(1280, 840), const Size(390, 844)]) {
          await tester.binding.setSurfaceSize(size);
          await tester.pumpAndSettle();
          for (final period in ['日K', '周K']) {
            for (final remaining in [0.0, 11.0]) {
              position().jumpTo(position().maxScrollExtent - remaining);
              await tester.pumpAndSettle();
              final before = position().pixels;
              for (final tab in [period, '分时']) {
                await tester.tap(find.text(tab));
                await tester.pumpAndSettle();
                await client.settle(tester);
              }
              expect(position().pixels, closeTo(before, 0.5),
                  reason: '$size $period');
              expect(position().extentAfter, closeTo(remaining, 0.5));
            }
          }
          final tall = Size(size.width, size.height + 120);
          for (final remaining in [0.0, 11.0]) {
            position().jumpTo(position().maxScrollExtent - remaining);
            await tester.pumpAndSettle();
            final before = position().pixels;
            await tester.tapAt(const Offset(100, 20));
            await tester.pumpAndSettle();
            expect(find.text('计价单位'), findsOneWidget);
            await tester.tapAt(const Offset(100, 20));
            await tester.pumpAndSettle();
            expect(position().pixels, closeTo(before, 0.5));
            await tester.binding.setSurfaceSize(tall);
            await tester.pumpAndSettle();
            expect(position().pixels, lessThan(before));
            await tester.binding.setSurfaceSize(size);
            await tester.pumpAndSettle();
            expect(position().pixels, closeTo(before, 0.5));
          }

          // Scrolling while the viewport is taller supersedes the former
          // reading position when shrinking back to the initial size.
          await tester.binding.setSurfaceSize(tall);
          await tester.pumpAndSettle();
          final bottom = position().pixels;
          await tester.drag(tape, const Offset(0, 86));
          await tester.pumpAndSettle();
          final scrolled = position().pixels;
          expect(scrolled, lessThan(bottom));
          await tester.binding.setSurfaceSize(size);
          await tester.pumpAndSettle();
          expect(position().pixels, closeTo(scrolled, 0.5));
        }
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(seconds: 8));
      }
    }, () => client);
  });

  for (final symbol in ['usBRK.A', 'usSBNY', 'usCOST']) {
    testWidgets('Live $symbol keeps price width and checks only complete tapes',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(320, 568));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final client = _TapeClient();
      await http.runWithClient(() async {
        try {
          await tester.pumpWidget(MaterialApp(
              home: TencentStockChartPage(
                  symbol: symbol, autoRefreshSeconds: 60)));
          await client.settle(tester);
          final notice = find.textContaining('成交量有差异');
          expect(notice, findsNothing);

          void checkColumn() {
            final labels = find.descendant(
                of: find.byType(ListView),
                matching: find.textContaining(RegExp(r'^\d{5,}\.\d+$')));
            expect(labels, findsWidgets);
            for (final el in labels.evaluate()) {
              final text = find.byElementPredicate((e) => e == el);
              final width =
                  tester.getTopRight(text).dx - tester.getTopLeft(text).dx;
              expect(width, greaterThanOrEqualTo(50));
            }
          }

          if (symbol == 'usBRK.A') checkColumn();
          await tester.tap(find.text('明细'));
          await tester.pump();
          await client.settle(tester);
          // A thinly traded listing can have positive minute volume but no
          // published prints. Distinguish that from a missing/failed request.
          expect(client.pages.keys, containsAll(['20', '100']));
          final full = client.pages['100']!;
          if (symbol != 'usSBNY') expect(full.prints, isNotEmpty);
          final tape = full.prints.isEmpty ? client.pages['20']! : full;
          final rows = tape.prints.map((p) => p.split('/')).toList();
          final sum = rows.fold<int>(0, (n, p) => n + int.parse(p[4]));
          if (client.closed &&
              tape.date == client.minuteDate &&
              rows.isNotEmpty &&
              rows.reversed.indexed.every((r) => r.$2.first == '${r.$1}') &&
              sum != client.volume) {
            expect(find.text('成交量有差异\n明细合计 $sum 股\n快照总量 ${client.volume} 股'),
                findsOneWidget);
          } else {
            expect(notice, findsNothing);
          }
          if (rows.isEmpty) {
            expect(find.text('暂无成交数据'), findsOneWidget);
            expect(find.text('量（股）'), findsNothing);
          } else if (symbol == 'usBRK.A') {
            checkColumn();
            await tester.binding.setSurfaceSize(const Size(390, 844));
            await tester.pump();
            checkColumn();
          } else {
            expect(find.text('量（股）'), findsOneWidget);
          }
          await tester.tap(find.text('明细'));
          await tester.pump();
          expect(notice, findsNothing);
          if (rows.isEmpty) expect(find.text('暂无成交数据'), findsOneWidget);
        } finally {
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pump(const Duration(seconds: 8));
        }
      }, () => client);
    });
  }
}
