import 'package:flutter/material.dart';

import '../../components/app_section_header.dart';
import '../../tokens/app_tokens.dart';

/// Heading of one block on the listening screen, with what the chart under it
/// says at the end of the line.
class StatsHeading extends StatelessWidget {
  final String label;
  final String? readout;

  const StatsHeading(this.label, {super.key, this.readout});

  @override
  Widget build(BuildContext context) => AppSectionHeader(
        label: label,
        large: true,
        padding: const EdgeInsets.only(
          top: AppTokens.s6,
          bottom: AppTokens.s3,
        ),
        trailing: readout == null
            ? null
            : Text(readout!, style: AppTokens.rowSubtitle(context)),
      );
}

/// Heading of a list inside a block.
class StatsSubheading extends StatelessWidget {
  final String label;

  const StatsSubheading(this.label, {super.key});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: AppTokens.s4, bottom: AppTokens.s1),
        child: Text(label, style: AppTokens.sectionLabel(context)),
      );
}
