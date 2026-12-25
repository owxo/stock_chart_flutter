part of 'tencent_stock_chart_page.dart';

enum _MinuteStudy { volume, macd }

extension _MinuteControl on _TencentStockChartPageState {
  String _studyName(_MinuteStudy item) =>
      item == _MinuteStudy.macd ? 'MACDFS' : _tr(_isHkIndex ? '成交额' : '分时量');

  Widget _studyButton(_MinuteStudy item) => InkWell(
        onTap: _selectStudy,
        child: Container(
          height: 18,
          padding: const EdgeInsets.symmetric(horizontal: 4),
          color: const Color(0xEEF2F2F2),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Text(_studyName(item),
                style: const TextStyle(color: _marketInk, fontSize: 12)),
            const Icon(Icons.arrow_drop_down, size: 13, color: _marketLabel),
          ]),
        ),
      );

  void _selectStudy() {
    final symbol = _symbol;
    showModalBottomSheet<void>(
      context: _surfaceKey.currentContext ?? context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(14))),
      builder: (sheet) => Directionality(
          textDirection: _tr.direction,
          child: StatefulBuilder(builder: (context, refresh) {
            void change(_MinuteStudy first, bool both) {
              if (!mounted || symbol != _symbol) return;
              _setMinuteStudies(first, both);
              refresh(() {});
            }

            Widget button(String text, bool selected, VoidCallback action) =>
                Expanded(
                  child: Semantics(
                      selected: selected,
                      button: true,
                      child: InkWell(
                          onTap: action,
                          child: Container(
                            alignment: Alignment.center,
                            height: 36,
                            margin: const EdgeInsets.all(3),
                            decoration: BoxDecoration(
                                color: selected
                                    ? const Color(0xffffe9e8)
                                    : const Color(0xfff5f5f5),
                                borderRadius: BorderRadius.circular(4)),
                            child: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text(text,
                                    style: TextStyle(
                                        fontSize: 14,
                                        color: selected
                                            ? const Color(0xffff3333)
                                            : _marketLabel))),
                          ))),
                );
            return SafeArea(
                top: false,
                child: SizedBox(
                  height: min(MediaQuery.sizeOf(context).height * .62, 500),
                  child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 13),
                      child: Column(children: [
                        SizedBox(
                            height: 56,
                            child:
                                Stack(alignment: Alignment.center, children: [
                              Padding(
                                padding:
                                    const EdgeInsets.symmetric(horizontal: 48),
                                child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: Text(_tr('分时指标切换'),
                                      style: const TextStyle(
                                          fontSize: 18,
                                          fontWeight: FontWeight.w600)),
                                ),
                              ),
                              Align(
                                  alignment: Alignment.centerRight,
                                  child: IconButton(
                                      tooltip: _tr('关闭'),
                                      icon: const Icon(Icons.close,
                                          color: Colors.grey, size: 20),
                                      onPressed: () => Navigator.pop(sheet))),
                            ])),
                        Expanded(
                            child: ListView(children: [
                          for (final primary in [
                            true,
                            if (_twoStudies) false
                          ]) ...[
                            Padding(
                                padding: const EdgeInsets.fromLTRB(3, 14, 0, 8),
                                child: Text(_tr(primary ? '第一副图' : '第二副图'),
                                    style: const TextStyle(
                                        fontSize: 16,
                                        fontWeight: FontWeight.w600))),
                            Row(children: [
                              for (final item in _MinuteStudy.values)
                                button(
                                    _studyName(item),
                                    (_firstStudy == item) == primary,
                                    () => change(
                                        primary ? item : _otherStudy(item),
                                        _twoStudies)),
                              const Spacer(),
                            ]),
                          ],
                        ])),
                        Row(children: [
                          Text('${_tr('副图数量')}    ',
                              style: const TextStyle(fontSize: 15)),
                          button('1', !_twoStudies,
                              () => change(_firstStudy, false)),
                          button('2', _twoStudies,
                              () => change(_firstStudy, true)),
                          const Spacer(),
                        ]),
                        const SizedBox(height: 9)
                      ])),
                ));
          })),
    );
  }

  Widget _minutePane(_MinuteStudy study, Widget volume, List<LinePoint> data,
      int? index, Color grid, List<String>? fonts) {
    final macd = study == _MinuteStudy.macd;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => _setMinuteStudies(_otherStudy(_firstStudy), _twoStudies),
      child: !macd
          ? volume
          : CustomPaint(
              painter: _IntradayMacdPainter(
                  strings: _tr,
                  points: data,
                  market: _market,
                  focusIndex: index,
                  gridColor: grid,
                  fontFamilyFallback: fonts),
              child: Padding(
                  padding: const EdgeInsets.fromLTRB(4, 3, 48, 0),
                  child: Align(
                      alignment: Alignment.topLeft,
                      child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Row(mainAxisSize: MainAxisSize.min, children: [
                            _studyButton(_MinuteStudy.macd),
                            const Text('  (12, 26, 9)',
                                style: TextStyle(
                                    fontSize: 12, color: _marketLabel))
                          ])))),
            ),
    );
  }
}

_MinuteStudy _otherStudy(_MinuteStudy item) =>
    item == _MinuteStudy.volume ? _MinuteStudy.macd : _MinuteStudy.volume;
