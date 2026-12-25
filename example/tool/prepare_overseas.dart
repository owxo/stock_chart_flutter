// Run from example/ with "dart tool/prepare_overseas.dart" before a local
// build. Store full Yahoo chart responses so playback uses the live parser.
import 'dart:convert';
import 'dart:io';

const _symbols = ['AAPL', 'TSLA', '^N225', '7203.T', '005930.KS'];
const _feeds = {'1m': '1d', '5m': '5d', '1d': '10y'};

Future<void> main(List<String> args) async {
  final folder =
      Directory.fromUri(Platform.script.resolve('../assets/overseas/'));
  if (!File('${folder.path}/.gitignore').existsSync() ||
      !File('${folder.path}/index.json').existsSync()) {
    throw StateError('Missing assets/overseas/.gitignore or index.json');
  }
  final client = HttpClient()
    ..userAgent = 'StockChartFlutterExample/1.0'
    ..connectionTimeout = const Duration(seconds: 12);
  final symbols = args.isEmpty ? _symbols : args;
  if (symbols.any((s) => !_symbols.contains(s))) {
    throw ArgumentError('Supported tickers: ${_symbols.join(", ")}');
  }
  try {
    for (final symbol in symbols) {
      for (final entry in _feeds.entries) {
        final interval = entry.key;
        final extended =
            (symbol == 'TSLA' || symbol == 'AAPL') && interval == '1m';
        final uri =
            Uri.https('query1.finance.yahoo.com', '/v8/finance/chart/$symbol', {
          'range': entry.value,
          'interval': interval,
          if (extended) 'includePrePost': 'true',
        });
        try {
          final request = await client.getUrl(uri);
          final response =
              await request.close().timeout(const Duration(seconds: 20));
          final body = await utf8.decoder
              .bind(response)
              .join()
              .timeout(const Duration(seconds: 20));
          if (response.statusCode != 200) {
            throw HttpException('HTTP ${response.statusCode}');
          }
          final chart = jsonDecode(body)['chart'];
          final result = chart['result'].single;
          final meta = result['meta'];
          final times = result['timestamp'] as List;
          final quote = result['indicators']['quote'].first;
          final fields = [
            'close',
            if (interval == '1d') ...['open', 'high', 'low']
          ];
          if (chart['error'] != null ||
              meta['symbol'] != symbol ||
              meta['dataGranularity'] != interval ||
              meta['range'] != entry.value ||
              meta['gmtoffset'] is! int ||
              times.isEmpty ||
              !fields.every((field) => quote[field].length == times.length) ||
              !(quote['close'] as List).any((v) => v is num && v > 0)) {
            throw const FormatException(
                'Invalid ticker, range or quote series');
          }
          if (extended) {
            final regular = meta['tradingPeriods']['regular'].last.last;
            final hours = [
              for (int i = 0; i < times.length; i++)
                if (quote['close'][i] != null) times[i] as int
            ];
            if (hours.first >= regular['start'] ||
                hours.last <= regular['end']) {
              throw const FormatException(
                  'No pre-market or after-hours points');
            }
          }
          final now = DateTime.now().toUtc();
          final snapshot = {
            'source': uri.toString(),
            'capturedAt': now.toIso8601String(),
            'result': result
          };
          final path =
              '${folder.path}/${symbol.replaceAll("^", "")}-$interval.json';
          final temp = File('$path.tmp');
          await temp.writeAsString(jsonEncode(snapshot), flush: true);
          await temp.rename(path);
          String local(int stamp) => DateTime.fromMillisecondsSinceEpoch(
                (stamp + (meta['gmtoffset'] as int)) * 1000,
                isUtc: true,
              ).toIso8601String().substring(0, 16);
          stdout.writeln(
              '$symbol $interval ${times.length} ${local(times.first)} – ${local(times.last)}');
        } catch (error) {
          stderr.writeln('$symbol $interval: $error');
          exitCode = 1;
        }
      }
    }
  } finally {
    client.close(force: true);
  }
}
