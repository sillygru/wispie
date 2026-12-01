import 'package:flutter/material.dart';

import '../../l10n/l10n.dart';
import '../components/app_settings.dart';
import '../tokens/app_icons.dart';

class ShuffleDiscoverySlider extends StatefulWidget {
  final double value;
  final ValueChanged<double> onChanged;
  final String? searchId;

  const ShuffleDiscoverySlider({
    super.key,
    required this.value,
    required this.onChanged,
    this.searchId,
  });

  @override
  State<ShuffleDiscoverySlider> createState() => _ShuffleDiscoverySliderState();
}

class _ShuffleDiscoverySliderState extends State<ShuffleDiscoverySlider> {
  double? _draft;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final value = _draft ?? widget.value;
    final label = value < 0.34
        ? l10n.profileFamiliar
        : value > 0.66
            ? l10n.profileDiscover
            : l10n.appearanceIntensityBalanced;
    return AppSettingsSlider(
      icon: AppIcons.tune,
      searchId: widget.searchId,
      title: l10n.profileFamiliarToDiscover,
      valueLabel: label,
      value: value,
      min: 0,
      max: 1,
      divisions: 10,
      onChanged: (value) => setState(() => _draft = value),
      onChangeEnd: (value) {
        setState(() => _draft = null);
        widget.onChanged(value);
      },
    );
  }
}
