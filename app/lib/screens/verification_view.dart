// Display of the verification in the entry: a calm summary at the top and
// an explanation behind an info button. The marks per value are drawn by
// the rows of the entry view (entry_screen.dart).
//
// Since 16.11. (wish of Prof. Pree): no check marks for found values; only
// what does not match is marked, in red, as „Bitte prüfen: nicht im
// Original gefunden“, and a fully confirmed entry says so at the top. The
// wording stays careful on purpose: "not found" means the value could not
// be found in the original, not that it is wrong.
//
// Since 2026-12-13: a value that text recognition did not find but two AI
// models read the same (`source: model`) is neither of both. It has a
// neutral grey line and does not count as found in the original.

import 'package:flutter/material.dart';

import '../l10n/app_language.dart';
import '../l10n/formats.dart';
import '../l10n/l10n.dart';
import '../model/entry.dart';
import '../model/verification.dart';

/// Red line under an unconfirmed value.
String notFoundLabel(AppLocalizations l) => l.statusNotFoundInOriginal;

/// Headline of the summary, e.g. „5 von 6 Werten im Original gefunden
/// (83 %)“. It counts only what is in the original, not the values that only
/// a second model confirmed ([modelCountText]). The percentage is
/// `matchPercent` from the backend, not computed here; without it (`null`)
/// only the sentence is shown, and also if it includes values of the models.
String verificationTitle(AppLocalizations l, Verification verification) {
  if (!verification.isChecked) return l.verificationNotChecked;
  final total = verification.total;
  if (total == 0) return l.verificationNoValues;
  final found = verification.foundInOriginal;
  if (found == total) return l.verificationAllFound(total);
  final sentence = l.verificationSomeFound(found, total);
  return switch (verification.matchPercent) {
    final percent? when found == verification.confirmed =>
      l.verificationWithPercent(sentence, formatPercent(percent, l.locale)),
    _ => sentence,
  };
}

/// Line below the headline, e.g. „2 weitere Werte von zwei KI-Modellen
/// gleich gelesen“; `null` if the entry has no such values.
String? modelCountText(AppLocalizations l, Verification verification) =>
    switch (verification.modelConfirmed) {
      0 => null,
      final count => l.verificationModelCount(count),
    };

/// Last line of the summary: what was compared against (plus the number of
/// corrected values), or why the entry was not checked.
String verificationDetail(
  AppLocalizations l,
  Verification verification,
  File file,
) {
  if (!verification.isChecked) return reasonText(l, verification.reason);
  final source = sourceText(l, verification.source, file);
  final corrected = verification.corrected;
  return corrected > 0
      ? l.verificationSourceCorrected(source, corrected)
      : source;
}

/// What the values were compared against, in plain words.
String sourceText(AppLocalizations l, VerificationSource? source, File file) =>
    switch (source) {
      VerificationSource.pdfText => l.verificationSourcePdfText,
      VerificationSource.ocr when file.isPdf => l.verificationSourceOcrPdf,
      VerificationSource.ocr when file.isImage => l.verificationSourceOcrPhoto,
      VerificationSource.ocr => l.verificationSourceOcr,
      VerificationSource.text => l.verificationSourceText,
      VerificationSource.mixed => l.verificationSourceMixed,
      // `model` is only the source of a field, never of the entry.
      VerificationSource.model ||
      VerificationSource.unknown ||
      null => l.verificationSourceUnknown,
    };

/// Why an entry was not checked. Neutral, not an error.
String reasonText(AppLocalizations l, VerificationReason? reason) =>
    switch (reason) {
      VerificationReason.ocrUnavailable => l.verificationReasonOcrUnavailable,
      VerificationReason.ocrFailed => l.verificationReasonOcrFailed,
      VerificationReason.unsupportedFileType =>
        l.verificationReasonUnsupportedFileType,
      VerificationReason.tooManyPages => l.verificationReasonTooManyPages,
      VerificationReason.imageTooLarge => l.verificationReasonImageTooLarge,
      VerificationReason.noText => l.verificationReasonNoText,
      VerificationReason.notRun ||
      VerificationReason.unknown ||
      null => l.verificationReasonNotRun,
    };

/// Summary at the top of the entry, with the info button for the
/// explanation.
class VerificationSummary extends StatelessWidget {
  const VerificationSummary({
    super.key,
    required this.verification,
    required this.file,
  });

  final Verification verification;
  final File file;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final l = context.l10n;
    final checked = verification.isChecked;
    // Something to check: red, like the lines under those values. A value
    // two models read the same is not one of them (docs/API.md, "When an
    // entry needs a review").
    final open = checked && verification.confirmed < verification.total;
    return Card(
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 4),
      elevation: 0,
      color: colors.surfaceContainerHigh,
      child: ListTile(
        contentPadding: const EdgeInsets.only(left: 16, right: 4),
        leading: Icon(
          !checked
              ? Icons.remove_done
              : open
              ? Icons.error_outline
              : Icons.fact_check_outlined,
          color: !checked
              ? colors.onSurfaceVariant
              : open
              ? colors.error
              : colors.primary,
        ),
        title: Text(verificationTitle(l, verification)),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (modelCountText(l, verification) case final text?) Text(text),
            Text(verificationDetail(l, verification, file)),
          ],
        ),
        trailing: IconButton(
          icon: const Icon(Icons.info_outline),
          tooltip: l.verificationExplanationTooltip,
          onPressed: () => showVerificationExplanation(context, verification),
        ),
      ),
    );
  }
}

/// A short explanation of the check, as a bottom sheet.
Future<void> showVerificationExplanation(
  BuildContext context,
  Verification verification,
) {
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (sheet) {
      final theme = Theme.of(sheet);
      final l = sheet.l10n;
      final small = theme.textTheme.bodySmall?.copyWith(
        color: theme.colorScheme.onSurfaceVariant,
      );
      final engine = verification.engine;
      final checkedAt = switch (verification.checkedAt) {
        final at? => formatDateTime(at, sheet.appLocale),
        null => null,
      };
      final program = switch ((engine, checkedAt)) {
        (final engine?, final at?) => l.verificationEngineCheckedAt(engine, at),
        (final engine?, null) => l.verificationEngine(engine),
        (null, final at?) => l.verificationCheckedAt(at),
        (null, null) => null,
      };
      return SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                l.verificationExplanationTitle,
                style: theme.textTheme.titleLarge,
              ),
              const SizedBox(height: 12),
              Text(l.verificationExplanationIntro),
              const SizedBox(height: 16),
              _Meaning(
                icon: Icons.check_circle_outline,
                color: theme.colorScheme.primary,
                title: l.verificationFoundLabel,
                text: l.verificationFoundText,
              ),
              _Meaning(
                icon: Icons.error_outline,
                color: theme.colorScheme.error,
                title: notFoundLabel(l),
                text: l.verificationNotFoundText,
              ),
              if (verification.modelConfirmed > 0)
                _Meaning(
                  icon: Icons.info_outline,
                  color: theme.colorScheme.onSurfaceVariant,
                  title: l.verificationModelTitle,
                  text: l.verificationModelText,
                ),
              const SizedBox(height: 8),
              Text(l.verificationAfterCorrection),
              const SizedBox(height: 8),
              Text(l.verificationNotMedical),
              if (program != null) ...[
                const SizedBox(height: 16),
                Text(program, style: small),
              ],
            ],
          ),
        ),
      );
    },
  );
}

class _Meaning extends StatelessWidget {
  const _Meaning({
    required this.icon,
    required this.color,
    required this.title,
    required this.text,
  });

  final IconData icon;
  final Color color;
  final String title;
  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 20, color: color),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: theme.textTheme.titleSmall),
                const SizedBox(height: 2),
                Text(text),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
