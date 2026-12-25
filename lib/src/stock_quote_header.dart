import 'package:flutter/material.dart';

/// A compact quote above the period selector. Values are already formatted
/// in the instrument's units. Positive directions are red, negative green.
class StockQuoteHeader extends StatelessWidget {
  const StockQuoteHeader({
    super.key,
    required this.price,
    required this.change,
    required this.percent,
    required this.direction,
    required this.fields,
    this.onTap,
  }) : assert(fields.length == 4 || fields.length == 6 || fields.length == 9);

  static const double height = 70;

  /// Space between a visible quote and the period selector.
  static const double separatorHeight = 4;
  static const double heightWithSeparator = height + separatorHeight;
  static const separator = ColoredBox(
    color: Color(0xfff5f5f5),
    child: SizedBox(width: double.infinity, height: separatorHeight),
  );

  final String price;
  final String change;
  final String percent;
  final num? direction;

  /// Column-major order. Four and six fields use two rows, nine use three.
  final List<({String label, String value, num? direction})> fields;
  final VoidCallback? onTap;

  static const _numbers = TextStyle(
    fontFamily: 'DIN Alternate',
    fontWeight: FontWeight.w700,
    height: 1.05,
    fontSize: 16,
    fontFeatures: [FontFeature.tabularFigures()],
  );
  static const _label = TextStyle(
    color: Color(0xff666666),
    fontSize: 14,
    height: 1.05,
    fontWeight: FontWeight.w400,
    letterSpacing: 0,
  );

  static Color _color(num? value) => (value ?? 0) > 0
      ? const Color(0xffff0000)
      : (value ?? 0) < 0
          ? const Color(0xff009900)
          : const Color(0xff323232);

  Widget _field(int index) {
    final field = fields[index];
    final label = field.label == '市盈TTM'
        ? const Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('市盈', style: _label),
            Text('TTM', style: TextStyle(fontSize: 8, color: Color(0xff666666)))
          ])
        : Text(field.label, style: _label);
    return Expanded(
      child: LayoutBuilder(
          builder: (context, constraints) => Row(children: [
                ConstrainedBox(
                  constraints: BoxConstraints(
                      maxWidth: constraints.maxWidth *
                          (field.label.length > 2 ? .55 : .38)),
                  child: FittedBox(fit: BoxFit.scaleDown, child: label),
                ),
                const SizedBox(width: 2),
                Expanded(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerRight,
                    child: Text(field.value,
                        style:
                            _numbers.copyWith(color: _color(field.direction))),
                  ),
                ),
              ])),
    );
  }

  @override
  Widget build(BuildContext context) {
    final rows = fields.length == 9 ? 3 : 2;
    final number = _numbers.copyWith(color: _color(direction));
    return Material(
      color: Colors.white,
      child: InkWell(
        onTap: onTap,
        child: SizedBox(
          height: height,
          child: Stack(fit: StackFit.expand, children: [
            Row(children: [
              const Spacer(flex: 11),
              Expanded(
                flex: 90,
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const SizedBox(height: 4),
                      Expanded(
                          flex: 3,
                          child: FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: Alignment.centerLeft,
                              child: Text(price,
                                  style: number.copyWith(fontSize: 28)))),
                      Expanded(
                          flex: 2,
                          child: FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: Alignment.centerLeft,
                              child: Text('$change  $percent',
                                  style: number.copyWith(fontSize: 15)))),
                      const SizedBox(height: 5),
                    ]),
              ),
              const Spacer(flex: 7),
              for (var i = 0; i < fields.length; i += rows) ...[
                if (i > 0) const Spacer(flex: 13),
                Expanded(
                  flex: fields.length == 4 ? 133 : 84,
                  child: Padding(
                    padding: EdgeInsets.symmetric(vertical: rows == 2 ? 5 : 4),
                    child: Column(children: [
                      for (var j = 0; j < rows; j++) _field(i + j),
                    ]),
                  ),
                ),
              ],
              const Spacer(flex: 5),
            ]),
            if (onTap != null)
              const Positioned(
                  right: 2,
                  bottom: 2,
                  child: Icon(Icons.signal_cellular_4_bar,
                      size: 6, color: Color(0xffcccccc))),
          ]),
        ),
      ),
    );
  }
}
