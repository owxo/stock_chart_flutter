import 'package:flutter/material.dart';

import 'example_language.dart';

// Names stay in their own scripts, even when the current language is unfamiliar.
class LanguageBar extends StatefulWidget {
  const LanguageBar(
      {super.key, required this.selected, required this.onChanged});

  final ExampleLanguage selected;
  final ValueChanged<ExampleLanguage> onChanged;

  @override
  State<LanguageBar> createState() => _LanguageBarState();
}

class _LanguageBarState extends State<LanguageBar> {
  static const _visibleShortcuts = 5;
  final _keys = {
    for (final language in ExampleLanguage.values) language: GlobalKey()
  };

  Future<void> _chooseLanguage() async {
    final next = await showModalBottomSheet<ExampleLanguage>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      builder: (_) => Directionality(
          textDirection: widget.selected.chart.direction,
          child: _LanguagePicker(selected: widget.selected)),
    );
    if (!mounted || next == null) return;
    _select(next, reveal: true);
  }

  void _select(ExampleLanguage language, {bool reveal = false}) {
    widget.onChanged(language);
    if (!reveal) return;
    final target = _keys[language]!.currentContext;
    if (target != null) {
      Scrollable.ensureVisible(target,
          alignment: .5,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOut);
    }
  }

  Widget _shortcut(ExampleLanguage language, double width, ColorScheme colors) {
    final active = language == widget.selected;
    final compact = language.index < _visibleShortcuts;
    return Semantics(
      key: _keys[language],
      selected: active,
      button: true,
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: () =>
            _select(language, reveal: language.index >= _visibleShortcuts),
        child: Container(
          height: 34,
          constraints:
              BoxConstraints(minWidth: width, maxWidth: compact ? width : 176),
          margin: const EdgeInsets.symmetric(vertical: 5),
          padding: EdgeInsets.symmetric(horizontal: compact ? 3 : 10),
          decoration: active
              ? BoxDecoration(
                  color: const Color(0xFFEAF1FF),
                  borderRadius: BorderRadius.circular(8),
                )
              : null,
          child: Center(
              widthFactor: 1,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(language.name,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: active ? FontWeight.w600 : FontWeight.w400,
                      color: active ? colors.primary : colors.onSurfaceVariant,
                    )),
              )),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
      child: Row(children: [
        Expanded(
          child: LayoutBuilder(builder: (context, constraints) {
            final width =
                (constraints.maxWidth / _visibleShortcuts).clamp(44.0, 95.0);
            return SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(children: [
                for (final language in ExampleLanguage.values)
                  _shortcut(language, width, colors),
              ]),
            );
          }),
        ),
        const SizedBox(height: 20, child: VerticalDivider(width: 10)),
        Tooltip(
          message: widget.selected.pickerTitle,
          child: InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: _chooseLanguage,
            child: SizedBox(
              width: 57,
              height: 44,
              child:
                  Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                Icon(Icons.language_rounded, color: colors.primary, size: 18),
                const SizedBox(width: 3),
                Flexible(
                    child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text('${ExampleLanguage.values.length}',
                      style: TextStyle(
                          color: colors.primary,
                          fontWeight: FontWeight.w600,
                          fontSize: 14)),
                )),
                Icon(Icons.expand_more_rounded,
                    color: colors.primary, size: 16),
              ]),
            ),
          ),
        ),
      ]),
    );
  }
}

class _LanguagePicker extends StatelessWidget {
  const _LanguagePicker({required this.selected});
  final ExampleLanguage selected;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return SafeArea(
      top: false,
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(18, 6, 6, 4),
          child: Row(children: [
            Expanded(
                child: Text(selected.pickerTitle,
                    style: const TextStyle(
                        fontSize: 18, fontWeight: FontWeight.w600))),
            IconButton(
              tooltip: selected('关闭'),
              icon: const Icon(Icons.close_rounded),
              onPressed: () => Navigator.pop(context),
            ),
          ]),
        ),
        Flexible(
          child: GridView.count(
            shrinkWrap: true,
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
            crossAxisCount: 2,
            mainAxisSpacing: 4,
            crossAxisSpacing: 6,
            mainAxisExtent: 44,
            children: [
              for (final language in ExampleLanguage.values)
                Semantics(
                  selected: language == selected,
                  button: true,
                  child: Material(
                    color: language == selected
                        ? const Color(0xFFEAF1FF)
                        : const Color(0xFFF7F9FC),
                    borderRadius: BorderRadius.circular(10),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: () => Navigator.pop(context, language),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        child: Row(children: [
                          Expanded(
                              child: Align(
                            alignment: AlignmentDirectional.centerStart,
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(language.name,
                                        style: TextStyle(
                                            fontSize: 15,
                                            fontWeight: FontWeight.w600,
                                            color: language == selected
                                                ? colors.primary
                                                : colors.onSurface)),
                                    Text(
                                        language.locale?.toLanguageTag() ??
                                            'zh-Hans',
                                        style: TextStyle(
                                            fontSize: 12,
                                            color: colors.onSurfaceVariant)),
                                  ]),
                            ),
                          )),
                          if (language == selected)
                            Icon(Icons.check_rounded,
                                color: colors.primary, size: 19),
                        ]),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ]),
    );
  }
}
