import 'package:flutter/material.dart';

import '../api/api_client.dart';
import '../l10n/l10n.dart';
import '../platform/pdf_viewer.dart';
import 'entry_screen.dart';

/// How a review series ended: how many were marked and how many skipped.
class ReviewSeriesResult {
  const ReviewSeriesResult({required this.reviewed, required this.skipped});

  final int reviewed;
  final int skipped;

  /// The message after the series, e.g. „3 geprüft, 2 übersprungen.“
  String message(AppLocalizations l) => l.reviewSeriesResult(reviewed, skipped);
}

/// „Alle prüfen (n)“: the entries that ask for a review, one after another
/// in **one** page. Each is an [EntryScreen] with „Überspringen“ and
/// „Geprüft“ at the bottom and „2 von 5“ in the title. After the last one
/// the page closes with a [ReviewSeriesResult]; „Zurück“ ends the series
/// early (without a result).
class ReviewSeriesScreen extends StatefulWidget {
  const ReviewSeriesScreen({
    super.key,
    required this.api,
    required this.entryIds,
    this.onChanged,
    this.pdfViewer = const PdfxViewer(),
  });

  final ApiClient api;
  final List<String> entryIds;
  final VoidCallback? onChanged;

  /// Shows and renders PDFs; replaced by a fake viewer in tests.
  final PdfViewer pdfViewer;

  @override
  State<ReviewSeriesScreen> createState() => _ReviewSeriesScreenState();
}

class _ReviewSeriesScreenState extends State<ReviewSeriesScreen> {
  var _index = 0;
  var _reviewed = 0;
  var _skipped = 0;

  void _next({required bool reviewed}) {
    if (reviewed) {
      _reviewed++;
    } else {
      _skipped++;
    }
    if (_index + 1 >= widget.entryIds.length) {
      Navigator.of(context)
          .pop(ReviewSeriesResult(reviewed: _reviewed, skipped: _skipped));
      return;
    }
    setState(() => _index++);
  }

  @override
  Widget build(BuildContext context) {
    final id = widget.entryIds[_index];
    // A new key per entry: a fresh screen that loads the next entry.
    return EntryScreen(
      key: ValueKey(id),
      api: widget.api,
      entryId: id,
      series: (_index + 1, widget.entryIds.length),
      onSkip: () => _next(reviewed: false),
      onReviewed: () => _next(reviewed: true),
      onChanged: widget.onChanged,
      pdfViewer: widget.pdfViewer,
    );
  }
}
