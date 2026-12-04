import 'package:flutter/material.dart';

import '../api/api_exception.dart';
import '../l10n/error_texts.dart';
import '../l10n/l10n.dart';

/// Shows an [ApiException] with its text in the app's language (from
/// error_texts.dart) and a button to try again.
class ErrorView extends StatelessWidget {
  const ErrorView({super.key, required this.error, this.onRetry});

  final ApiException error;

  /// Called when „Erneut versuchen“ (try again) is tapped. Without a
  /// callback there is no button.
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final offline = error.code == ErrorCode.networkError;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              offline ? Icons.cloud_off_outlined : Icons.error_outline,
              size: 48,
              color: Theme.of(context).colorScheme.error,
            ),
            const SizedBox(height: 12),
            Text(errorText(context.l10n, error), textAlign: TextAlign.center),
            if (onRetry != null) ...[
              const SizedBox(height: 16),
              FilledButton.tonal(
                onPressed: onRetry,
                child: Text(context.l10n.commonTryAgain),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
