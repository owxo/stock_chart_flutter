part of 'tencent_stock_chart_page.dart';

extension _ExtendedSessions on _TencentStockChartPageState {
  Widget _usSessionMenu(Widget label) {
    final regular = _snapshot;
    final after = _extendedQuote;
    if (regular == null || after == null) return label;
    final width = min(284.0, MediaQuery.sizeOf(context).width - 32);
    final regularChange = _change(regular);
    final delta = after.change;
    final pct = after.changePercent;
    String signed(double value, int digits) =>
        '${value > 0 ? '+' : ''}${(value == 0 ? 0.0 : value).toStringAsFixed(digits)}';
    // Rebuild the open menu with the current quote. Removing its anchor on
    // a session change also removes the previous session's prices.
    return MenuAnchor(
      key: ValueKey((after.code, _dateLabel(after.time))),
      alignmentOffset: const Offset(0, 5),
      style: const MenuStyle(
        backgroundColor: WidgetStatePropertyAll(Colors.white),
        surfaceTintColor: WidgetStatePropertyAll(Colors.transparent),
        padding: WidgetStatePropertyAll(EdgeInsets.zero),
        shape: WidgetStatePropertyAll(RoundedRectangleBorder(
            borderRadius: BorderRadius.all(Radius.circular(6)))),
      ),
      builder: (context, controller, _) => Tooltip(
        message: _tr('美股时段报价'),
        child: InkWell(
          onTap: controller.isOpen ? controller.close : controller.open,
          child: SizedBox(
            height: 34,
            width: 48,
            child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              Flexible(child: FittedBox(fit: BoxFit.scaleDown, child: label)),
              Icon(
                  controller.isOpen
                      ? Icons.arrow_drop_up
                      : Icons.arrow_drop_down,
                  size: 14,
                  color: _marketLabel),
            ]),
          ),
        ),
      ),
      menuChildren: [
        SizedBox(
          width: width,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 8),
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              spacing: 8,
              children: [
                Text('${after.code} · USD', style: _sessionNote),
                Text(_tr('{0} · 延迟行情', [_dateLabel(after.time)]),
                    style: _sessionNote),
              ],
            ),
          ),
        ),
        const Divider(height: 1),
        MenuItemButton(
          style: MenuItemButton.styleFrom(padding: EdgeInsets.zero),
          onPressed: () => _tabController.animateTo(0),
          child: _SessionRow(
            width: width,
            title: _tr('盘中分时'),
            time: regular.time,
            zone: after.timeZone,
            price: _quotePrice(after.regularClose),
            detail: regularChange.detail,
            ink: _quoteInk(after.regularClose, _orderBook?.previousClose),
            active: true,
          ),
        ),
        const Divider(height: 1),
        _SessionRow(
          width: width,
          title: _tr('盘后快照'),
          time: after.time,
          zone: after.timeZone,
          price: after.last.toStringAsFixed(after.decimals),
          detail:
              '${signed(delta, after.decimals)}   ${signed(pct, after.percentDecimals)}%',
          ink: _quoteInk(after.last, after.regularClose),
        ),
        if (widget.onExtendedHours != null)
          MenuItemButton(
            onPressed: widget.onExtendedHours,
            trailingIcon: const Icon(Icons.chevron_right, size: 18),
            child: Text(_tr('盘前 / 盘后 / 全日走势'),
                style: const TextStyle(fontSize: 14)),
          )
        else
          SizedBox(
            width: width,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
              child: Text(_tr('盘后仅提供报价快照，涨跌以收盘价为准。'), style: _sessionNote),
            ),
          ),
      ],
    );
  }
}

const _sessionNote =
    TextStyle(fontSize: 12, letterSpacing: 0, color: _marketLabel);

class _SessionRow extends StatelessWidget {
  const _SessionRow(
      {required this.width,
      required this.title,
      required this.time,
      required this.zone,
      required this.price,
      required this.detail,
      required this.ink,
      this.active = false});
  final double width;
  final String title;
  final DateTime time;
  final String zone;
  final String price;
  final String detail;
  final Color ink;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final clock = time.toIso8601String().substring(11, 19);
    return SizedBox(
      width: width,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: Row(children: [
          Expanded(
            child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title,
                          style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w500,
                              color: active
                                  ? const Color(0xFFF93C31)
                                  : _marketInk)),
                      const SizedBox(height: 4),
                      Text('$clock $zone', style: _sessionNote),
                    ])),
          ),
          const SizedBox(width: 10),
          Expanded(
              child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerRight,
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(price,
                            style: _panelNumber.copyWith(
                                fontSize: 18, color: ink)),
                        if (detail.isNotEmpty) ...[
                          const SizedBox(height: 4),
                          Text(detail,
                              style: TextStyle(
                                  fontSize: 13,
                                  letterSpacing: 0,
                                  color: ink,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures()
                                  ])),
                        ],
                      ]))),
        ]),
      ),
    );
  }
}
