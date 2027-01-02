import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../api/api_client.dart';
import '../api/api_exception.dart';
import '../l10n/error_texts.dart';
import '../l10n/formats.dart';
import '../l10n/l10n.dart';
import '../model/plain_date.dart';
import '../model/entry.dart';
import '../model/entry_patch.dart';
import '../model/fact_groups.dart';
import '../model/verification.dart';
import '../module/module_catalog.dart';
import '../platform/pdf_viewer.dart';
import '../widgets/equal_buttons.dart';
import '../widgets/error_view.dart';
import '../widgets/file_name_text.dart';
import '../widgets/mock_banner.dart';
import '../widgets/navigation.dart';
import '../widgets/status_icon.dart';
import 'correction_dialogs.dart';
import 'original_file_screen.dart';
import 'original_location_screen.dart';
import 'verification_view.dart';

/// In a review series, what has just appeared takes no taps for this long: a
/// second quick tap was meant for what was there before.
const justAppeared = Duration(milliseconds: 500);

/// Shows an entry and allows correcting wrongly recognized values.
///
/// Every correction is its own PATCH. Afterwards the screen always shows
/// the backend's response; the app does not recompute anything itself.
///
/// With [review] (right after an upload or a text import, wish of
/// 16.11.) a fixed bar at the bottom asks „Speichern“ or „Verwerfen“:
/// „Verwerfen“ deletes the entry at once, „Speichern“ keeps it and goes
/// back to the timeline. The backend has already stored the entry when
/// this screen opens, so leaving with „Zurück“ keeps it, like „Speichern“.
/// Categories to tick will join this bar later (phase B).
///
/// The view follows the status of the entry (background uploads):
/// - `processing`: only the file name, „Wird verarbeitet“ and the original;
///   it asks again every 5 s while the app is in the foreground and
///   switches as soon as the status changes.
/// - `failed`: the reason with „Erneut versuchen“ and „Löschen“.
/// - `ready`: the values with their pencils. If they ask for a review, a
///   bar at the bottom offers „Geprüft“.
///
/// In a series ([series], „Alle prüfen“) the bar has „Überspringen“ and
/// „Geprüft“ instead, and the title says which entry of how many it is. The
/// bar is also there while the entry is loading or cannot be loaded, so
/// that one entry never holds up the others. Its buttons react only once the
/// entry could be seen ([_EntryScreenState._holdSeriesBar]).
class EntryScreen extends StatefulWidget {
  const EntryScreen({
    super.key,
    required this.api,
    required this.entryId,
    this.review = false,
    this.series,
    this.onSkip,
    this.onReviewed,
    this.onChanged,
    this.onLateAnswer,
    this.pdfViewer = const PdfxViewer(),
  });

  final ApiClient api;
  final String entryId;

  /// `true` right after an upload: shows „Speichern“ / „Verwerfen“.
  final bool review;

  /// Position in a review series: (number, count), e.g. (2, 5).
  final (int, int)? series;

  /// In a series: „Überspringen“.
  final VoidCallback? onSkip;

  /// In a series: called after „Geprüft“ succeeded.
  final VoidCallback? onReviewed;

  /// A correction, review or deletion succeeded, also during „Alle prüfen“
  /// and after the page was closed.
  final VoidCallback? onChanged;

  /// The answer to a change came after the user had left the page
  /// („Zurück“), with the message this page would have shown. Whoever opened
  /// the page shows it and loads its list again. [onChanged] comes first.
  final ValueChanged<String>? onLateAnswer;

  /// Shows and renders PDFs; replaced by a fake viewer in tests.
  final PdfViewer pdfViewer;

  @override
  State<EntryScreen> createState() => _EntryScreenState();
}

class _EntryScreenState extends State<EntryScreen> {
  Entry? _entry;
  ApiException? _error;

  /// A change of the entry is on its way. A tap on a reminder leaves the
  /// page open until its answer is here.
  bool get _saving => _savingNow;
  var _savingNow = false;
  set _saving(bool saving) {
    _savingNow = saving;
    setPageSaving(context, saving);
  }

  /// Original file (only loaded for images). Created once, so that the
  /// image is not loaded again on every correction.
  Future<FileContent>? _image;

  late final AppLifecycleListener _lifecycle;

  /// The app is in the foreground; only then a processing entry is polled.
  var _foreground = true;

  Timer? _pollTimer;

  /// In a series: whether the buttons of the bar react to a tap.
  var _seriesBarReacts = false;
  Timer? _seriesBarTimer;

  /// Without anything on screen, „Überspringen“ works after this time.
  static const _longLoading = Duration(seconds: 1);

  /// In a series, ignores taps on the bar for [time]: the bar stays in its
  /// place while the entries change above it, so a second quick tap would
  /// skip or mark an entry nobody has seen. The buttons look the same.
  void _holdSeriesBar(Duration time) {
    if (widget.series == null) return;
    _seriesBarTimer?.cancel();
    _seriesBarReacts = false;
    _seriesBarTimer = Timer(time, () => _seriesBarReacts = true);
  }

  /// „Überspringen“ or „Geprüft“ is done: the next entry follows, and this
  /// one takes no more taps.
  void _leaveSeriesEntry(VoidCallback next) {
    _seriesBarTimer?.cancel();
    _seriesBarReacts = false;
    next();
  }

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onResume: () {
        _foreground = true;
        if (_entry?.isProcessing ?? false) _poll();
      },
      onInactive: _toBackground,
      onPause: _toBackground,
    );
    _load();
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _pollTimer?.cancel();
    _seriesBarTimer?.cancel();
    super.dispose();
  }

  void _toBackground() {
    _foreground = false;
    _pollTimer?.cancel();
    _pollTimer = null;
  }

  Future<void> _load() async {
    if (_entry == null) _holdSeriesBar(_longLoading);
    setState(() => _error = null);
    try {
      final entry = await widget.api.getEntry(widget.entryId);
      if (!mounted) return;
      _show(entry);
    } on ApiException catch (error) {
      if (!mounted) return;
      _holdSeriesBar(justAppeared);
      setState(() => _error = error);
    }
  }

  /// Shows [entry] and polls again if it is still being read.
  void _show(Entry entry) {
    // New on screen, or its values are (read meanwhile).
    if (_entry?.status != entry.status) _holdSeriesBar(justAppeared);
    setState(() {
      _entry = entry;
      if (entry.file.isImage) _image ??= widget.api.getFile(entry.id);
    });
    _pollTimer?.cancel();
    _pollTimer = null;
    if (entry.isProcessing && _foreground) {
      _pollTimer = Timer(const Duration(seconds: 5), _poll);
    }
  }

  /// Asks quietly whether a processing entry is done; an error keeps the
  /// view and tries again later.
  Future<void> _poll() async {
    _pollTimer = null;
    try {
      final entry = await widget.api.getEntry(widget.entryId);
      if (mounted) _show(entry);
    } on ApiException {
      if (mounted && _foreground) {
        _pollTimer = Timer(const Duration(seconds: 5), _poll);
      }
    }
  }

  /// Whether the user is still on this page. After „Zurück“ it is there
  /// until its animation is over, but nothing happens on it any more.
  bool get _open => mounted && isPageOpen(context);

  /// Says how a change went: here, or on the page below if this one was
  /// closed before the answer. Comes before [closePage]; the message stays
  /// on screen.
  void _tell(String message) {
    if (_open) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));
    } else {
      widget.onLateAnswer?.call(message);
    }
  }

  /// The end of a page that closes itself after a change.
  void _tellAndClose(String message) {
    _tell(message);
    if (!_open) return;
    HapticFeedback.lightImpact();
    closePage(context);
  }

  /// After a 409 `ENTRY_NOT_READY` the entry has changed its status
  /// meanwhile (a race): loads it again.
  void _loadIfNotReady(ApiException error) {
    if (error.code == ErrorCode.entryNotReady && _open) _load();
  }

  // -------------------------------------------------------------------------
  // Correcting
  // -------------------------------------------------------------------------

  Future<void> _save(EntryPatch patch) async {
    if (patch.isEmpty) return;
    setState(() => _saving = true);
    final l10n = context.l10n;
    try {
      final entry = await widget.api.correct(widget.entryId, patch);
      widget.onChanged?.call();
      if (_open) {
        setState(() => _entry = entry);
        HapticFeedback.lightImpact(); // Make success noticeable
      }
      _tell(l10n.entryMessageCorrected);
    } on ApiException catch (error) {
      // The old state stays on screen; the backend changed nothing.
      _tell(errorText(l10n, error));
      _loadIfNotReady(error);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _correctType(Entry entry) async {
    // Only a read entry can be corrected, and it always has a type.
    final current = entry.type;
    if (current == null) return;
    final type = await showTypeDialog(
      context,
      // Allowed are the types of the module the entry belongs to.
      moduleId: entry.module,
      current: current,
      correction: entry.correctionFor('type'),
    );
    if (type != null && type != entry.type) {
      await _save(EntryPatch(type: type));
    }
  }

  Future<void> _correctDate(Entry entry) async {
    final date = await showDocumentDateDialog(
      context,
      current: entry.documentDate,
      correction: entry.correctionFor('documentDate'),
    );
    // The day of the import is no recognized date: choosing the same day
    // confirms it and is a correction (docs/API.md 3.5).
    if (date != null &&
        (date.value != entry.documentDate || entry.hasImportDate)) {
      await _save(EntryPatch(documentDate: date));
    }
  }

  Future<void> _correctIssuer(Entry entry) async {
    final issuer = await showIssuerDialog(
      context,
      current: entry.issuer,
      correction: entry.correctionFor('issuer'),
    );
    if (issuer != null && issuer.value != entry.issuer) {
      await _save(EntryPatch(issuer: issuer));
    }
  }

  /// [name]: what the entry calls the value, the name of its field if it has
  /// one.
  Future<void> _correctFact(Entry entry, Fact fact, String name) async {
    final patch = await showFactDialog(
      context,
      fact: Fact(id: fact.id, name: name, value: fact.value, unit: fact.unit),
      valueCorrection: entry.correctionFor('facts.${fact.id}.value'),
      unitCorrection: entry.correctionFor('facts.${fact.id}.unit'),
    );
    if (patch != null) {
      await _save(EntryPatch(facts: [patch]));
    }
  }

  void _openOriginal(Entry entry, FileContent? preloaded) {
    openPage<void>(
      context,
      OriginalFileScreen(
        api: widget.api,
        entryId: entry.id,
        fileName: entry.file.fileName,
        preloaded: preloaded,
        pdfViewer: widget.pdfViewer,
      ),
    );
  }

  /// Opens the original at the locations of a value. [value] is the text
  /// the row shows.
  void _showInOriginal(
    Entry entry,
    String label,
    String value,
    FieldCheck check,
  ) {
    openPage<void>(
      context,
      OriginalLocationScreen(
        api: widget.api,
        entry: entry,
        label: label,
        value: value,
        locations: check.locations,
        preloaded: _image,
        pdfViewer: widget.pdfViewer,
      ),
    );
  }

  /// Callback for a row: only if the value has at least one location.
  VoidCallback? _jump(Entry entry, String label, String value, String field) {
    final check = entry.verification.checkFor(field);
    if (check == null || check.locations.isEmpty) return null;
    return () => _showInOriginal(entry, label, value, check);
  }

  // -------------------------------------------------------------------------
  // Deleting
  // -------------------------------------------------------------------------

  /// Asks for confirmation, then deletes the entry, original file and chunks.
  /// On success the view closes; the timeline reloads afterwards.
  Future<void> _delete() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialog) {
        final colors = Theme.of(dialog).colorScheme;
        final l = dialog.l10n;
        return AlertDialog(
          title: Text(l.entryDeleteTitle),
          content: Text(l.entryDeleteText),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog, false),
              child: Text(l.commonCancel),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: colors.error,
                foregroundColor: colors.onError,
              ),
              onPressed: () => Navigator.pop(dialog, true),
              child: Text(l.commonDelete),
            ),
          ],
        );
      },
    );
    if (confirmed != true || !mounted) return;
    await _deleteAndClose(context.l10n.entryMessageDeleted);
  }

  /// Deletes the entry, says [done] and closes the page.
  Future<void> _deleteAndClose(String done) async {
    final l10n = context.l10n;
    setState(() => _saving = true);
    try {
      await widget.api.deleteEntry(widget.entryId);
      widget.onChanged?.call();
      _tellAndClose(done);
    } on ApiException catch (error) {
      // Nothing deleted (or the entry is still visible): the view stays,
      // with its buttons.
      _tell(errorText(l10n, error));
      if (mounted) setState(() => _saving = false);
    }
  }

  // -------------------------------------------------------------------------
  // Review after an upload
  // -------------------------------------------------------------------------

  /// „Speichern“: the entry is already stored; close and confirm. If it
  /// asks for a review, saving marks it as checked too (Dylan, 03.12.): the
  /// user has just seen the values. If that fails, it is saved anyway and a
  /// message says so.
  Future<void> _keep() async {
    final l10n = context.l10n;
    String? reviewFailed;
    if (_entry?.needsOpenReview ?? false) {
      setState(() => _saving = true);
      try {
        await widget.api.reviewEntry(widget.entryId);
        widget.onChanged?.call();
      } on ApiException catch (error) {
        reviewFailed = errorText(l10n, error);
      }
    }
    _tellAndClose(
      reviewFailed == null
          ? l10n.entryMessageSaved
          : l10n.entryMessageSavedNotReviewed(reviewFailed),
    );
  }

  /// „Verwerfen“: deletes the entry with its original file and chunks,
  /// without asking again (the button says what it does, and the entry
  /// was created a moment ago).
  Future<void> _discard() =>
      _deleteAndClose(context.l10n.entryMessageDiscarded);

  // -------------------------------------------------------------------------
  // Failed and review
  // -------------------------------------------------------------------------

  /// „Erneut versuchen“ on a failed entry: back to processing.
  Future<void> _retry() async {
    final l10n = context.l10n;
    setState(() => _saving = true);
    try {
      final entry = await widget.api.retryEntry(widget.entryId);
      if (_open) _show(entry);
      _tell(l10n.entryMessageRetrying);
    } on ApiException catch (error) {
      // E.g. the daily limit; or it is no longer failed: show it as it is.
      _tell(errorText(l10n, error));
      if (error.code == ErrorCode.entryNotFailed && _open) _load();
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  /// „Geprüft“: the user has checked the recognized values. In a series
  /// the next entry follows.
  Future<void> _markReviewed() async {
    if (_saving) return; // a second tap before the button is off
    final l10n = context.l10n;
    setState(() => _saving = true);
    try {
      final entry = await widget.api.reviewEntry(widget.entryId);
      widget.onChanged?.call();
      if (_open) {
        final onReviewed = widget.onReviewed;
        if (onReviewed != null) {
          _leaveSeriesEntry(onReviewed);
          return;
        }
        _show(entry);
        HapticFeedback.lightImpact();
      }
      _tell(l10n.entryMessageReviewed);
    } on ApiException catch (error) {
      _tell(errorText(l10n, error));
      _loadIfNotReady(error);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  // -------------------------------------------------------------------------
  // Display
  // -------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final entry = _entry;
    final l = context.l10n;
    // Not read yet: the file name, which wraps after „_“, „-“ and „.“.
    Widget title({int? maxLines, TextOverflow? overflow}) => entry == null
        ? Text(l.entryLoadingTitle)
        : EntryTitleText(entry, maxLines: maxLines, overflow: overflow);
    final series = widget.series;
    return Scaffold(
      appBar: AppBar(
        title: series == null
            ? title()
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  title(maxLines: 1, overflow: TextOverflow.ellipsis),
                  Text(
                    l.entrySeriesPosition(series.$1, series.$2),
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
        actions: [
          // Read: its status as in the timeline (orange ! or the check), as
          // large as set („Symbolgröße“). Processing and failed have it in
          // their card.
          if (entry != null &&
              entry.statusKnown &&
              !entry.isProcessing &&
              !entry.isFailed)
            Padding(
              key: const Key('entryStatus'),
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Center(child: EntryStatusIcon(entry: entry)),
            ),
          MockBanner(visible: widget.api.isMock),
          // In the review, „Verwerfen“ below does the deleting; in a series
          // deleting would end it.
          if (!widget.review && series == null)
            IconButton(
              icon: const Icon(Icons.delete_outline),
              tooltip: l.entryDelete,
              onPressed: entry == null || _saving ? null : _delete,
            ),
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(4),
          child: SizedBox(
            height: 4,
            child: _saving ? const LinearProgressIndicator() : null,
          ),
        ),
      ),
      body: _content(context),
      bottomNavigationBar: switch (entry) {
        _ when series != null => _seriesBar(context),
        null => null,
        _ when widget.review => _reviewBar(context),
        final e when e.needsOpenReview => _checkedBar(context),
        _ => null,
      },
    );
  }

  /// A fixed bar at the bottom with [child].
  Widget _bottomBar(BuildContext context, Widget child) {
    return Material(
      color: Theme.of(context).colorScheme.surfaceContainer,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          child: child,
        ),
      ),
    );
  }

  /// A read entry that asks for a review: „Geprüft“.
  Widget _checkedBar(BuildContext context) => _bottomBar(
    context,
    SizedBox(
      width: double.infinity,
      child: FilledButton.icon(
        key: const Key('markReviewed'),
        onPressed: _saving ? null : _markReviewed,
        icon: const Icon(Icons.check),
        label: Text(context.l10n.entryMarkReviewed),
      ),
    ),
  );

  /// „Alle prüfen“: „Überspringen“ and „Geprüft“, same width; below each
  /// other if one of them is too long for its half.
  Widget _seriesBar(BuildContext context) => _bottomBar(
    context,
    EqualButtons(
      children: [
        OutlinedButton.icon(
          key: const Key('seriesSkip'),
          onPressed: _saving
              ? null
              : () {
                  final onSkip = widget.onSkip;
                  if (_seriesBarReacts && onSkip != null) {
                    _leaveSeriesEntry(onSkip);
                  }
                },
          icon: const Icon(Icons.skip_next),
          label: Text(context.l10n.entrySkip),
        ),
        FilledButton.icon(
          key: const Key('markReviewed'),
          // Only a read entry on screen can be marked; otherwise skip it.
          onPressed:
              _saving ||
                  _error != null ||
                  (_entry?.isProcessing ?? true) ||
                  (_entry?.isFailed ?? true)
              ? null
              : () {
                  if (_seriesBarReacts) _markReviewed();
                },
          icon: const Icon(Icons.check),
          label: Text(context.l10n.entryMarkReviewed),
        ),
      ],
    ),
  );

  /// Fixed bar of the review: „Verwerfen“ and „Speichern“, like the bar of
  /// „Alle prüfen“.
  Widget _reviewBar(BuildContext context) => _bottomBar(
    context,
    EqualButtons(
      children: [
        OutlinedButton.icon(
          key: const Key('reviewDiscard'),
          onPressed: _saving ? null : _discard,
          icon: const Icon(Icons.delete_outline),
          label: Text(context.l10n.entryDiscard),
        ),
        FilledButton.icon(
          key: const Key('reviewSave'),
          onPressed: _saving ? null : _keep,
          icon: const Icon(Icons.check),
          label: Text(context.l10n.commonSave),
        ),
      ],
    ),
  );

  Widget _content(BuildContext context) {
    final error = _error;
    if (error != null) return ErrorView(error: error, onRetry: _load);
    final entry = _entry;
    if (entry == null) {
      return const Center(child: CircularProgressIndicator());
    }
    final original = _OriginalFileCard(
      file: entry.file,
      image: _image,
      onOpen: (preloaded) => _openOriginal(entry, preloaded),
    );
    if (entry.isProcessing) {
      return ListView(
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          _ProcessingCard(entry: entry),
          original,
        ],
      );
    }
    if (entry.isFailed) {
      return ListView(
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          _FailedCard(
            entry: entry,
            message: switch (entry.error) {
              final error? => entryErrorText(context.l10n, error),
              null => context.l10n.entryFailedFallback,
            },
            onRetry: _saving ? null : _retry,
            onDelete: _saving ? null : _delete,
          ),
          original,
        ],
      );
    }

    // While saving, the pencil buttons are disabled.
    VoidCallback? edit(Future<void> Function() action) =>
        _saving ? null : action;

    // Type names come from the module the entry belongs to.
    final catalog = ModuleCatalog.of(context);
    final l = context.l10n;
    String typeName(String type) => catalog.typeName(l, entry.module, type);
    final reviewed = entry.reviewedAt != null;
    final facts = groupFacts(
      entry.facts,
      catalog.fields(entry.module, entry.type),
      documentDate: entry.documentDate,
    );

    // Dates in the app's language.
    final locale = context.appLocale;
    final documentDate = switch (entry.documentDate) {
      final date? => formatDate(date, locale),
      null => null,
    };

    /// A value with its name [label]; [above] is the date that stands above
    /// it or applies to all values.
    Widget factRow(Fact fact, String label, PlainDate? above) => _FieldRow(
      label: label,
      // "" if no value was read: not the unit alone.
      value: fact.value.isEmpty
          ? l.entryNotDetected
          : [fact.value, ?fact.unit].join(' '),
      ownDate: switch (fact.date) {
        final date? when date != above => l.entryOwnDate(
          formatDate(date, locale),
        ),
        _ => null,
      },
      correction: [
        ?_correctionHint(
          l,
          entry.correctionFor('facts.${fact.id}.value'),
          field: _HintField.value,
        ),
        ?_correctionHint(
          l,
          entry.correctionFor('facts.${fact.id}.unit'),
          field: _HintField.unit,
        ),
      ].join('\n').nullIfEmpty,
      check: entry.verification.checkFor('facts.${fact.id}'),
      checkedWithDate: fact.date != null,
      reviewed: reviewed,
      readDifferently: entry.isReadDifferently('facts.${fact.id}'),
      edit: edit(() => _correctFact(entry, fact, label)),
      correctTooltip: l.correctionFact(label),
      showInOriginal: _jump(
        entry,
        label,
        [fact.value, ?fact.unit].join(' '),
        'facts.${fact.id}',
      ),
    );

    return ListView(
      padding: const EdgeInsets.only(bottom: 24),
      children: [
        if (widget.review) const _ReviewNotice(),
        original,
        VerificationSummary(entry: entry),
        _Section(l.entrySectionDocument),
        _FieldRow(
          label: l.entryFieldType,
          value: entryTitle(l, catalog, entry),
          correction: _correctionHint(
            l,
            entry.correctionFor('type'),
            display: typeName,
          ),
          edit: edit(() => _correctType(entry)),
          correctTooltip: l.correctionType,
        ),
        _FieldRow(
          label: l.entryFieldDocumentDate,
          // A text without a date got the day of its import: say so, with
          // the time, instead of „nicht erkannt“ (docs/API.md 3.1). The
          // backend does not check this date, so it is never red.
          value: entry.hasImportDate
              ? l.entryImportDateValue(formatDate(entry.documentDate!, locale))
              : documentDate ?? l.entryNotDetected,
          note: entry.hasImportDate
              ? l.entryImportDateNote(formatTime(entry.importedAt, locale))
              : null,
          correction: _correctionHint(
            l,
            entry.correctionFor('documentDate'),
            display: (iso) => switch (PlainDate.tryParse(iso)) {
              final date? => formatDate(date, locale),
              null => iso,
            },
          ),
          check: entry.verification.checkFor('documentDate'),
          reviewed: reviewed,
          readDifferently: entry.isReadDifferently('documentDate'),
          edit: edit(() => _correctDate(entry)),
          correctTooltip: l.correctionDocumentDate,
          showInOriginal: _jump(
            entry,
            l.entryFieldDocumentDate,
            documentDate ?? '',
            'documentDate',
          ),
        ),
        _FieldRow(
          label: l.entryFieldIssuer,
          value: entry.issuer ?? l.entryNotDetected,
          correction: _correctionHint(l, entry.correctionFor('issuer')),
          check: entry.verification.checkFor('issuer'),
          reviewed: reviewed,
          readDifferently: entry.isReadDifferently('issuer'),
          edit: edit(() => _correctIssuer(entry)),
          correctTooltip: l.correctionIssuer,
          showInOriginal: _jump(
            entry,
            l.entryFieldIssuer,
            entry.issuer ?? '',
            'issuer',
          ),
        ),
        _FieldRow(
          label: l.entryFieldImportedAt,
          value: formatDateTime(entry.importedAt, locale),
          correctable: false,
        ),
        _Section(l.entrySectionFacts),
        if (entry.facts.isEmpty) ListTile(title: Text(l.entryNoFacts)),
        for (final row in facts.rows) ...[
          if (row.titled)
            _GroupTitle(switch (row.date) {
              final date? => formatDate(date, locale),
              null => l.entryRowTitle(row.number!),
            }),
          for (final (field, fact) in row.values)
            factRow(fact, field.name, row.date ?? entry.documentDate),
        ],
        if (facts.rows.isNotEmpty && facts.others.isNotEmpty)
          _GroupTitle(l.entryMoreFacts),
        if (facts.othersDate case final date?)
          _QuietLine(l.entryOwnDateAll(formatDate(date, locale))),
        for (final fact in facts.others)
          factRow(fact, fact.name, facts.othersDate ?? entry.documentDate),
        if (facts.emptyFields.isNotEmpty)
          _QuietLine(
            l.entryEmptyFields(
              facts.emptyFields.map((field) => field.name).join(', '),
            ),
          ),
        _Section(l.entrySectionFullText),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: SelectableText(entry.fullText),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: Text(
            l.entryFullTextNote,
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ),
      ],
    );
  }

  /// Note for a corrected field with what was recognized at first, e.g.
  /// „korrigiert, erkannt: 6,3“, for the value or unit of a fact ([field])
  /// „Wert korrigiert, erkannt: 6,3“, or „Von dir ergänzt“. [display] converts the recognized raw
  /// value for display.
  String? _correctionHint(
    AppLocalizations l,
    Correction? correction, {
    String Function(String)? display,
    _HintField field = _HintField.other,
  }) {
    if (correction == null) return null;
    final recognized = correction.recognized;
    // A model that read no value sent ""; null is a value a person added.
    if (field == _HintField.value && recognized == null) return l.entryAdded;
    if (recognized == null || recognized.isEmpty) {
      return l.entryCorrectedNothing(field.name);
    }
    return l.entryCorrected(
      field.name,
      display == null ? recognized : display(recognized),
    );
  }
}

/// Which part of an entry a correction note is about; the names are the
/// values of the select in `entryCorrected` and `entryCorrectedNothing`.
enum _HintField {
  /// The value of a fact.
  value,

  /// The unit of a fact.
  unit,

  /// Type, document date or issuer.
  other,
}

extension on String {
  String? get nullIfEmpty => isEmpty ? null : this;
}

/// At the top of the review: what to do now.
class _ReviewNotice extends StatelessWidget {
  const _ReviewNotice();

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Card(
      margin: const EdgeInsets.fromLTRB(16, 16, 16, 0),
      color: colors.secondaryContainer,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          children: [
            Icon(
              Icons.rate_review_outlined,
              color: colors.onSecondaryContainer,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                context.l10n.entryReviewNotice,
                style: TextStyle(color: colors.onSecondaryContainer),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// An entry that is still being read: no values yet.
class _ProcessingCard extends StatelessWidget {
  const _ProcessingCard({required this.entry});

  final EntrySummary entry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Card(
      key: const Key('processingCard'),
      margin: const EdgeInsets.fromLTRB(16, 16, 16, 0),
      color: colors.secondaryContainer,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                // The spinner of the timeline, as large as set („Symbolgröße“);
                // with „Animationen entfernen“ a still hourglass. The text
                // next to it says the same.
                ExcludeSemantics(child: EntryStatusIcon(entry: entry)),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    context.l10n.statusEntryProcessing,
                    style: theme.textTheme.titleMedium?.copyWith(
                      color: colors.onSecondaryContainer,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              context.l10n.entryProcessingText,
              style: TextStyle(color: colors.onSecondaryContainer),
            ),
          ],
        ),
      ),
    );
  }
}

/// Reading failed: the reason, „Erneut versuchen“ and „Löschen“.
class _FailedCard extends StatelessWidget {
  const _FailedCard({
    required this.entry,
    required this.message,
    required this.onRetry,
    required this.onDelete,
  });

  final EntrySummary entry;
  final String message;
  final VoidCallback? onRetry;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Card(
      key: const Key('failedCard'),
      margin: const EdgeInsets.fromLTRB(16, 16, 16, 0),
      color: colors.errorContainer,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // The red X of the timeline, as large as set.
                EntryStatusIcon(entry: entry),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    message,
                    style: TextStyle(color: colors.onErrorContainer),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Wrap(
              alignment: WrapAlignment.end,
              spacing: 8,
              runSpacing: 8,
              children: [
                OutlinedButton.icon(
                  onPressed: onDelete,
                  icon: const Icon(Icons.delete_outline),
                  label: Text(context.l10n.commonDelete),
                ),
                FilledButton.icon(
                  onPressed: onRetry,
                  icon: const Icon(Icons.refresh),
                  label: Text(context.l10n.commonTryAgain),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Header of a section.
class _Section extends StatelessWidget {
  const _Section(this.title);

  final String title;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 4),
      child: Text(
        title,
        style: Theme.of(context).textTheme.titleSmall
            ?.copyWith(color: Theme.of(context).colorScheme.primary),
      ),
    );
  }
}

/// Heading of values that belong together within a section, e.g. the date of
/// a row of a card.
class _GroupTitle extends StatelessWidget {
  const _GroupTitle(this.title);

  final String title;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
    child: Semantics(
      header: true,
      child: Text(title, style: Theme.of(context).textTheme.titleMedium),
    ),
  );
}

/// A grey line about several values, without a button.
class _QuietLine extends StatelessWidget {
  const _QuietLine(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      child: Text(
        text,
        style: theme.textTheme.bodyMedium?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}

/// A row with label, value, correction hint if any, verification mark if
/// any, and pencil button.
///
/// Marks of the verification (since 16.11., wish of Prof. Pree):
/// - found: no mark; the summary at the top says how many were found;
/// - not found: a red line „Bitte prüfen: nicht im Original gefunden“
///   (careful wording: not found ≠ wrong); once the user has checked the
///   entry ([reviewed]) a neutral grey „Nicht im Original gefunden“;
/// - not found, but read the same by two models: a neutral grey line „Von
///   zwei KI-Modellen gleich gelesen“ (since 2026-12-13);
/// - corrected: the result is added to the correction hint instead; but not
///   found and not [reviewed], the row has the red line below the hint;
/// - not read the same by two models while the entry waits for a review
///   ([readDifferently]): a red line „Bitte prüfen: von zwei KI-Modellen
///   nicht gleich gelesen“, also below another line (since 2026-12-22).
///
/// A value with a location in the original can be tapped (the whole row
/// except the pencil) and carries a small grey icon as a hint.
class _FieldRow extends StatelessWidget {
  const _FieldRow({
    required this.label,
    required this.value,
    this.correction,
    this.check,
    this.edit,
    this.correctable = true,
    this.correctTooltip,
    this.showInOriginal,
    this.note,
    this.ownDate,
    this.checkedWithDate = false,
    this.reviewed = false,
    this.readDifferently = false,
  });

  final String label;
  final String value;

  /// Note like „korrigiert, erkannt: 6,3“, otherwise `null`.
  final String? correction;

  /// Neutral explanation under the value (grey, no warning), e.g. for a
  /// date set from the import day; `null` for none.
  final String? note;

  /// The value's own date, e.g. „Datum: 12.01.2026“; `null` if it has none
  /// or the date stands above it.
  final String? ownDate;

  /// Check of this field; `null` if it was not checked.
  final FieldCheck? check;

  /// The check searched the value together with its own date, so the date may
  /// be what was not found. The lines about it say so.
  final bool checkedWithDate;

  /// `null` disables the pencil button (e.g. while saving).
  final VoidCallback? edit;

  /// `false`: no pencil button at all (e.g. for the import date).
  final bool correctable;

  /// Tooltip of the pencil button, e.g. „Typ korrigieren“: a sentence of its
  /// own per field, as English cannot put the label in („Change Issued by“).
  final String? correctTooltip;

  /// Opens the original at the value; `null` if it has no location.
  final VoidCallback? showInOriginal;

  /// The user has checked the entry: nothing asks for a check any more.
  final bool reviewed;

  /// The backend names this field as one to check, because the second reading
  /// model did not read it the same.
  final bool readDifferently;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final l = context.l10n;
    final found = check?.isFoundInOriginal ?? false;
    final notFound = check?.status.isNotFound ?? false;
    // A corrected field shows its result in the correction note, not twice.
    // Not found, it asks for a check in the red line like every other value,
    // until the user has checked the entry.
    final correction = switch (this.correction) {
      null => null,
      final hint when found => l.entryCorrectedFound(hint),
      final hint when notFound && reviewed && !checkedWithDate =>
        l.entryCorrectedNotFound(hint),
      final hint => hint,
    };
    final tile = ListTile(
      onTap: showInOriginal,
      title: Text(
        label,
        style: theme.textTheme.labelMedium?.copyWith(
          color: colors.onSurfaceVariant,
        ),
      ),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Flexible(
                child: Text(
                  value,
                  style: theme.textTheme.bodyLarge,
                  // As wide as the longest line, so the mark stays next to a
                  // wrapped value instead of moving to the far right.
                  textWidthBasis: TextWidthBasis.longestLine,
                ),
              ),
              if (showInOriginal != null)
                Padding(
                  padding: const EdgeInsets.only(left: 6),
                  child: ExcludeSemantics(
                    child: Icon(
                      Icons.find_in_page_outlined,
                      size: 16,
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ),
            ],
          ),
          if (ownDate case final ownDate?)
            _Hint(
              icon: Icons.event_outlined,
              text: ownDate,
              color: colors.onSurfaceVariant,
            ),
          if (correction != null)
            _Hint(
              icon: Icons.edit_note,
              text: correction,
              color: colors.tertiary,
            ),
          if (notFound && (correction == null || !reviewed || checkedWithDate))
            _Hint(
              icon: reviewed ? Icons.info_outline : Icons.error_outline,
              text: notFoundLabel(
                l,
                reviewed: reviewed,
                withDate: checkedWithDate,
              ),
              color: reviewed ? colors.onSurfaceVariant : colors.error,
            )
          else if (correction == null && (check?.isModelConfirmed ?? false))
            _Hint(
              icon: Icons.info_outline,
              text: l.verificationModelLabel,
              color: colors.onSurfaceVariant,
            )
          else if (correction == null && note != null)
            _Hint(
              icon: Icons.info_outline,
              text: note!,
              color: colors.onSurfaceVariant,
            ),
          if (readDifferently)
            _Hint(
              icon: Icons.error_outline,
              text: l.verificationReadDifferentlyLabel,
              color: colors.error,
            ),
        ],
      ),
      trailing: correctable
          ? IconButton(
              icon: const Icon(Icons.edit_outlined),
              tooltip: correctTooltip,
              onPressed: edit,
            )
          : null,
    );
    if (showInOriginal == null) return tile;
    // The hint tells screen-reader users what a double tap does.
    return Semantics(hint: l.verificationShowInOriginal, child: tile);
  }
}

/// A small line with an icon under a value.
class _Hint extends StatelessWidget {
  const _Hint({required this.icon, required this.text, required this.color});

  final IconData icon;
  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 16, color: color),
          const SizedBox(width: 4),
          Expanded(
            child: Text(
              text,
              style: Theme.of(context).textTheme.bodySmall
                  ?.copyWith(color: color),
            ),
          ),
        ],
      ),
    );
  }
}

/// Original file: images as a preview, for PDFs name and size. Below it the
/// button to open it; a tap on the preview image opens it as well. Screen
/// readers get only the button: the image would be a second element that
/// does the same.
class _OriginalFileCard extends StatelessWidget {
  const _OriginalFileCard({
    required this.file,
    required this.image,
    required this.onOpen,
  });

  final File file;
  final Future<FileContent>? image;

  /// Opens the file; `preloaded` is the image already loaded, if any.
  final void Function(FileContent? preloaded) onOpen;

  @override
  Widget build(BuildContext context) {
    final image = this.image;
    final l = context.l10n;
    final (icon, kind) = file.isPdf
        ? (Icons.picture_as_pdf_outlined, l.entryFileKindPdf)
        : file.isText
        ? (Icons.article_outlined, l.entryFileKindText)
        : (Icons.image_outlined, l.entryFileKindImage);
    return Card(
      margin: const EdgeInsets.all(16),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          if (image != null)
            FutureBuilder<FileContent>(
              future: image,
              builder: (context, snapshot) {
                if (snapshot.hasError) {
                  return _ImageFallback(child: Text(l.entryFileLoadFailed));
                }
                final content = snapshot.data;
                if (content == null) {
                  return const _ImageFallback(
                    child: CircularProgressIndicator(),
                  );
                }
                return ExcludeSemantics(
                  child: InkWell(
                    onTap: () => onOpen(content),
                    child: Image.memory(
                      content.bytes,
                      // Full width: the whole area can be tapped, even
                      // before the image is decoded.
                      width: double.infinity,
                      height: 220,
                      fit: BoxFit.contain,
                      errorBuilder: (_, _, _) => const _ImageFallback(
                        child: Icon(Icons.broken_image_outlined, size: 48),
                      ),
                    ),
                  ),
                );
              },
            ),
          ListTile(
            leading: Icon(icon),
            title: FileNameText(file.fileName),
            subtitle: Text(
              l.entryFileLine(
                formatFileSize(file.size, context.appLocale),
                kind,
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: SizedBox(
              width: double.infinity,
              child: FilledButton.tonalIcon(
                onPressed: () => onOpen(null),
                icon: const Icon(Icons.open_in_full),
                label: Text(l.entryOpenOriginal),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ImageFallback extends StatelessWidget {
  const _ImageFallback({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) =>
      SizedBox(height: 220, child: Center(child: child));
}
