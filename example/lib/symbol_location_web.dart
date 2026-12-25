import 'dart:ui_web' as web;

void replaceSymbol(String symbol) {
  const location = web.BrowserPlatformLocation();
  final params = {...Uri.base.queryParametersAll};
  final previous = params.remove('symbol');
  if (symbol.isEmpty) {
    if (previous == null) return;
  } else {
    if (previous?.singleOrNull == symbol) return;
    params['symbol'] = [symbol];
  }
  // Retain Flutter's routing state and avoid adding a back entry per search.
  final query = params.isEmpty ? '' : '?${Uri(queryParameters: params).query}';
  location.replaceState(
      location.state, '', '${location.pathname}$query${location.hash}');
}
