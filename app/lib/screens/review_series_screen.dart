import 'dart:async';

import 'package:flutter/material.dart';

import '../api/api_client.dart';
import '../l10n/l10n.dart';
import '../platform/pdf_viewer.dart';
import '../widgets/navigation.dart';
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
    this.onLateAnswer,
    this.pdfViewer = const PdfxViewer(),
  });

  final ApiClient api;
  final List<String> entryIds;
  final VoidCallback? onChanged;

  /// See [EntryScreen.onLateAnswer].
  final ValueChanged<String>? onLateAnswer;

  /// Shows and renders PDFs; replaced by a fake viewer in tests.
  final PdfViewer pdfViewer;

  @override
  State<ReviewSeriesScreen> createState() => _ReviewSeriesScreenState();
}

class _ReviewSeriesScreenState extends State<ReviewSeriesScreen> {
  var _index = 0;
  var _reviewed = 0;
  var _skipped = 0;
  var _closed = false;

  /// The step from entry number [index] to the next one. It belongs to that
  /// entry: a second call for the same one does nothing.
  void _next(int index, {required bool reviewed}) {
    if (_closed || index != _index) return;
    if (reviewed) {
      _reviewed++;
    } else {
      _skipped++;
    }
    if (_index + 1 >= widget.entryIds.length) {
      _closed = true;
      _ignoreTapsBelow();
      closePage(
        context,
        ReviewSeriesResult(reviewed: _reviewed, skipped: _skipped),
      );
      return;
    }
    setState(() => _index++);
  }

  /// The page below is there at once, with its own buttons where
  /// „Überspringen“ and „Geprüft“ were: a second quick tap would e.g. change
  /// the tab. So nothing takes a tap for a moment; nothing looks different.
  void _ignoreTapsBelow() {
    late final OverlayEntry entry;
    entry = OverlayEntry(
      builder: (_) => _TapPause(
        onDone: () {
          entry.remove();
          entry.dispose();
        },
      ),
    );
    Navigator.of(context).overlay?.insert(entry);
  }

  @override
  Widget build(BuildContext context) {
    final index = _index;
    final id = widget.entryIds[index];
    // A new key per entry: a fresh screen that loads the next entry.
    return EntryScreen(
      key: ValueKey(id),
      api: widget.api,
      entryId: id,
      series: (index + 1, widget.entryIds.length),
      onSkip: () => _next(index, reviewed: false),
      onReviewed: () => _next(index, reviewed: true),
      onChanged: widget.onChanged,
      onLateAnswer: widget.onLateAnswer,
      pdfViewer: widget.pdfViewer,
    );
  }
}

/// Takes every tap for [justAppeared], then calls [onDone].
class _TapPause extends StatefulWidget {
  const _TapPause({required this.onDone});

  final VoidCallback onDone;

  @override
  State<_TapPause> createState() => _TapPauseState();
}

class _TapPauseState extends State<_TapPause> {
  late final Timer _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer(justAppeared, widget.onDone);
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      const AbsorbPointer(child: SizedBox.expand());
}
