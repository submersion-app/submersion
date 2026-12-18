import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/number_input.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/unit_converter/domain/converter_category.dart';
import 'package:submersion/features/unit_converter/domain/unit_pair.dart';
import 'package:submersion/features/unit_converter/presentation/unit_converter_labels.dart';
import 'package:submersion/features/unit_converter/presentation/widgets/converter_number_field.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/forms/number_input_validation.dart';

/// Two linked fields for one plain category: metric first, imperial second,
/// whatever the diver's settings, so the layout never moves. Typing in either
/// rewrites only the other.
class UnitPairConverter extends ConsumerStatefulWidget {
  const UnitPairConverter({super.key, required this.category});

  final ConverterCategory category;

  @override
  ConsumerState<UnitPairConverter> createState() => _UnitPairConverterState();
}

class _UnitPairConverterState extends ConsumerState<UnitPairConverter> {
  final _metric = TextEditingController();
  final _imperial = TextEditingController();
  String? _metricError;
  String? _imperialError;

  UnitPair get _pair => unitPairFor(widget.category);

  @override
  void dispose() {
    _metric.dispose();
    _imperial.dispose();
    super.dispose();
  }

  void _onMetric(String text) => _convert(
    text,
    target: _imperial,
    convert: _pair.toImperial,
    decimals: _pair.imperialDecimals,
    setError: (e) => _metricError = e,
  );

  void _onImperial(String text) => _convert(
    text,
    target: _metric,
    convert: _pair.toMetric,
    decimals: _pair.metricDecimals,
    setError: (e) => _imperialError = e,
  );

  void _convert(
    String text, {
    required TextEditingController target,
    required double Function(double) convert,
    required int decimals,
    required void Function(String?) setError,
  }) {
    if (isPendingNumber(text)) {
      setState(() {
        _metricError = null;
        _imperialError = null;
      });
      return;
    }
    final error = converterInputError(
      context,
      text,
      allowNegative: _pair.allowNegative,
    );
    setState(() {
      _metricError = null;
      _imperialError = null;
      setError(error);
    });
    if (error != null) return;
    final read = readNumber(text, allowNegative: _pair.allowNegative);
    target.text = read is NumberValue
        ? formatRoundedForInput(convert(read.value), decimals)
        : '';
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(settingsProvider);
    final pair = _pair;
    final names = converterUnitNames(context, widget.category);
    final quantity = converterCategoryLabel(context, widget.category);
    final metricYours = pair.isMetricYours(settings);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ConverterNumberField(
          controller: _metric,
          unitLabel: pair.metricSymbol,
          semanticLabel: context.l10n.unitConverter_fieldSemantics(
            quantity,
            names.metric,
          ),
          isYourUnit: metricYours,
          errorText: _metricError,
          allowNegative: pair.allowNegative,
          onChanged: _onMetric,
        ),
        const Padding(
          padding: EdgeInsets.symmetric(vertical: Spacing.s8),
          child: ExcludeSemantics(child: Icon(Icons.swap_vert)),
        ),
        ConverterNumberField(
          controller: _imperial,
          unitLabel: pair.imperialSymbol,
          semanticLabel: context.l10n.unitConverter_fieldSemantics(
            quantity,
            names.imperial,
          ),
          isYourUnit: !metricYours,
          errorText: _imperialError,
          allowNegative: pair.allowNegative,
          onChanged: _onImperial,
        ),
      ],
    );
  }
}
