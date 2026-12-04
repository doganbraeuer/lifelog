import 'package:flutter/material.dart';

import '../l10n/l10n.dart';

/// Small badge in the app bar while the app runs with mock data.
/// That way nobody mistakes the sample data for real results.
class MockBanner extends StatelessWidget {
  const MockBanner({super.key, required this.visible});

  final bool visible;

  @override
  Widget build(BuildContext context) {
    if (!visible) return const SizedBox.shrink();
    final colors = Theme.of(context).colorScheme;
    final l10n = context.l10n;
    return Tooltip(
      message: l10n.mockTooltip,
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 8),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        decoration: BoxDecoration(
          color: colors.tertiaryContainer,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Text(
          l10n.mockBadge,
          style: TextStyle(color: colors.onTertiaryContainer, fontSize: 12),
        ),
      ),
    );
  }
}
