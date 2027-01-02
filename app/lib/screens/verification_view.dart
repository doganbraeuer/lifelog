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
//
// Since 2026-12-22 the words keep two things apart: „Abgleich“ is the
// automatic comparison (`verification`), „geprüft“ is only what the user did
// (`reviewedAt`). Once the user has checked the entry, nothing here asks for
// a check any more: the card says so and no line is red.

import 'package:flutter/material.dart';

import '../l10n/app_language.dart';
import '../l10n/formats.dart';
import '../l10n/l10n.dart';
import '../model/entry.dart';
import '../model/plain_date.dart';
import '../model/verification.dart';

/// Line under an unconfirmed value: red with „Bitte prüfen“, or neutral once
/// the user has checked the entry ([reviewed]). A value with a date of its
/// own ([withDate]) is searched together with it, so the date may be what was
/// not found.
String notFoundLabel(
  AppLocalizations l, {
  bool reviewed = false,
  bool withDate = false,
}) => switch ((withDate, reviewed)) {
  (false, false) => l.statusNotFoundInOriginal,
  (false, true) => l.verificationNotFoundReviewed,
  (true, false) => l.statusNotFoundWithDate,
  (true, true) => l.verificationNotFoundWithDateReviewed,
};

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

/// „Von dir geprüft am 03.11.2026“: the day in the device's local time;
/// `null` until the user has checked the entry.
String? reviewedText(AppLocalizations l, DateTime? reviewedAt) =>
    switch (reviewedAt) {
      final at? => l.verificationReviewedAt(
        formatDate(PlainDate.fromDateTime(at.toLocal()), l.locale),
      ),
      null => null,
    };

/// Last line of the summary: what was compared against (plus the number of
/// corrected values), or why the entry was not compared.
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

/// Why an entry was not compared. Neutral, not an error.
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

/// What the card asks for while [entry] waits for a review: one sentence per
/// reason, in the order of the backend. A reason about one field stands at
/// its row instead, and `not_checked` has its place after the reason why the
/// entry was not compared ([reviewRequestText]).
///
/// Whatever has no place of its own gets one general sentence, so that an
/// entry never asks for a review without a word: a reason the app does not
/// know, a field the entry does not show, or no reasons at all (an older
/// backend).
List<String> reviewReasonTexts(AppLocalizations l, Entry entry) {
  if (!entry.needsOpenReview) return const [];
  final reasons = entry.reviewReasons ?? const [];
  final rows = {
    'documentDate',
    'issuer',
    for (final fact in entry.facts) 'facts.${fact.id}',
  };
  return {
    if (reasons.isEmpty) l.reviewReasonGeneral,
    for (final reason in reasons)
      ?switch (reason.kind) {
        ReviewReasonKind.moreValues => l.reviewReasonMoreValues,
        ReviewReasonKind.noSecondReading => l.reviewReasonNoSecondReading,
        ReviewReasonKind.olderCheck => l.reviewReasonOlderCheck,
        ReviewReasonKind.nothingRecognized => l.reviewReasonNothingRecognized,
        ReviewReasonKind.notChecked => null,
        ReviewReasonKind.notFound || ReviewReasonKind.readDifferently
            when rows.contains(reason.field) =>
          null,
        ReviewReasonKind.notFound ||
        ReviewReasonKind.readDifferently ||
        ReviewReasonKind.unknown => l.reviewReasonGeneral,
      },
  }.toList();
}

/// The request below the reason why an entry was not compared; `null` if it
/// does not wait for a review because of that.
String? reviewRequestText(AppLocalizations l, Entry entry) =>
    entry.needsOpenReview &&
        (entry.reviewReasons ?? const []).any(
          (r) => r.kind == ReviewReasonKind.notChecked,
        )
    ? l.reviewReasonNotChecked
    : null;

/// Summary at the top of the entry, with the info button for the
/// explanation.
class VerificationSummary extends StatelessWidget {
  const VerificationSummary({super.key, required this.entry});

  final Entry entry;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final l = context.l10n;
    final verification = entry.verification;
    final checked = verification.isChecked;
    // Something to check: red, like the lines under those values, until the
    // user has checked the entry. That is whenever the entry waits for a
    // review, also if every value was found; and a value that was not found,
    // from a backend that knows no review.
    final open =
        entry.needsOpenReview ||
        (checked &&
            entry.reviewedAt == null &&
            verification.confirmed < verification.total);
    return Card(
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 4),
      elevation: 0,
      color: colors.surfaceContainerHigh,
      child: ListTile(
        contentPadding: const EdgeInsets.only(left: 16, right: 4),
        leading: Icon(
          open
              ? Icons.error_outline
              : checked
              ? Icons.fact_check_outlined
              : Icons.remove_done,
          color: open
              ? colors.error
              : checked
              ? colors.primary
              : colors.onSurfaceVariant,
        ),
        title: Text(verificationTitle(l, verification)),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (reviewedText(l, entry.reviewedAt) case final text?)
              _ReviewedLine(text),
            for (final text in reviewReasonTexts(l, entry)) _request(text),
            if (modelCountText(l, verification) case final text?) Text(text),
            Text(verificationDetail(l, verification, entry.file)),
            if (reviewRequestText(l, entry) case final text?) _request(text),
          ],
        ),
        trailing: IconButton(
          icon: const Icon(Icons.info_outline),
          tooltip: l.verificationExplanationTooltip,
          onPressed: () => showVerificationExplanation(context, entry),
        ),
      ),
    );
  }
}

/// A sentence of the card that asks for something, set apart from the lines
/// around it.
Widget _request(String text) => Padding(
  padding: const EdgeInsets.symmetric(vertical: 4),
  child: Text(text),
);

/// „Von dir geprüft am …“ with a check, like the button „Geprüft“. The icon
/// says nothing the text does not say.
class _ReviewedLine extends StatelessWidget {
  const _ReviewedLine(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Icon(Icons.check, size: 18, color: Theme.of(context).colorScheme.primary),
      const SizedBox(width: 4),
      Expanded(child: Text(text)),
    ],
  );
}

/// A short explanation of the comparison, as a bottom sheet. It names the
/// lines of [entry] as the entry shows them.
Future<void> showVerificationExplanation(BuildContext context, Entry entry) {
  final verification = entry.verification;
  final reviewed = entry.reviewedAt != null;
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    // A long explanation is as high as the screen: below the status bar.
    useSafeArea: true,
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
                icon: reviewed ? Icons.info_outline : Icons.error_outline,
                color: reviewed
                    ? theme.colorScheme.onSurfaceVariant
                    : theme.colorScheme.error,
                title: notFoundLabel(l, reviewed: reviewed),
                text: l.verificationNotFoundText,
              ),
              if (entry.facts.any(
                (fact) =>
                    fact.date != null &&
                    (verification.checkFor('facts.${fact.id}')?.status)
                            ?.isNotFound ==
                        true,
              ))
                _Meaning(
                  icon: reviewed ? Icons.info_outline : Icons.error_outline,
                  color: reviewed
                      ? theme.colorScheme.onSurfaceVariant
                      : theme.colorScheme.error,
                  title: notFoundLabel(l, reviewed: reviewed, withDate: true),
                  text: l.verificationNotFoundWithDateText,
                ),
              if (verification.fields.any(
                (f) => entry.isReadDifferently(f.field),
              ))
                _Meaning(
                  icon: Icons.error_outline,
                  color: theme.colorScheme.error,
                  title: l.verificationReadDifferentlyLabel,
                  text: l.verificationReadDifferentlyText,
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
