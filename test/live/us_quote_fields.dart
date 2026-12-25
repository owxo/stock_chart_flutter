// Both UsMinute and dayus can supply the displayed US stock quote. Resolve
// the original response fields independently of the production data source.
bool acceptsUsQuote(List? prior, List next) {
  if (prior == null || next[2] != prior[2]) return true;
  final order = (next[30] as String).compareTo(prior[30]);
  if (order != 0) return order > 0;
  if (next[35] != 'USD' ||
      next[35] != prior[35] ||
      next[40] != prior[40] ||
      ['C', 'D', 'S'].contains(next[40]) ||
      (double.tryParse(next[3]) ?? 0) <= 0 ||
      (double.tryParse(prior[3]) ?? 0) <= 0) {
    return true;
  }
  final time = DateTime.parse(next[30]);
  final minute = time.hour * 60 + time.minute;
  if (minute < 570 || minute >= 960) return true;
  final oldVolume = int.tryParse(prior[6]);
  final volume = int.tryParse(next[6]);
  return oldVolume == null || volume == null || volume >= oldVolume;
}
