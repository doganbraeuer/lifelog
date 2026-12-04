import 'dart:async';

import 'package:flutter/material.dart';

import '../api/api_client.dart';
import '../api/api_exception.dart';
import '../l10n/error_texts.dart';
import '../l10n/formats.dart';
import '../l10n/l10n.dart';
import '../model/entry.dart';
import '../model/timeline_groups.dart';
import '../module/module_catalog.dart';
import '../uploads/upload_queue.dart';
import '../widgets/motion.dart';
import '../widgets/error_view.dart';
import '../widgets/file_name_text.dart';
import '../widgets/mock_banner.dart';
import '../widgets/navigation.dart';
import '../widgets/skeleton.dart';
import '../widgets/status_icon.dart';
import 'entry_screen.dart';
import 'review_series_screen.dart';

/// Pauses between two silent reloads while an entry is being read: 5 s,
/// longer after each failed reload, at most 30 s.
const pollPauses = [
  Duration(seconds: 5),
  Duration(seconds: 10),
  Duration(seconds: 20),
  Duration(seconds: 30),
];

/// All entries of a module as a timeline axis with month sections.
/// Sort and order can be chosen; the backend sorts, the app shows the list
/// in the order it receives and only groups it.
///
/// Entries still being read or failed are in the group „Noch nicht fertig“
/// at the top; each row shows its status as an icon. While something is
/// being read, the list reloads quietly every 5 s, but only while the app
/// is in the foreground.
class TimelineScreen extends StatefulWidget {
  const TimelineScreen({
    super.key,
    required this.api,
    required this.moduleId,
    this.queue,
    this.onUpload,
  });

  final ApiClient api;

  /// Only entries with this `module` are shown.
  final String moduleId;

  /// The upload queue: after each file it sent the list reloads, at most
  /// once a second.
  final UploadQueue? queue;

  /// Switches to the „Hochladen“ page (button in the empty state).
  final VoidCallback? onUpload;

  @override
  State<TimelineScreen> createState() => TimelineScreenState();
}

class TimelineScreenState extends State<TimelineScreen> {
  var _sort = Sort.documentDate;
  var _order = SortOrder.desc;

  List<EntrySummary>? _entries;
  ApiException? _error;
  var _loading = false;

  /// „Alle erneut versuchen“ is running.
  var _retrying = false;

  /// Counts the requests. If someone changes the sort quickly, responses may
  /// arrive in the wrong order; then only the last one counts.
  var _requestNumber = 0;

  /// Part of the list's key. A new value builds a new list that starts at
  /// the top, instead of re-ordering the rows of the old one.
  var _listGeneration = 0;

  /// Set by [reload] with `toTop`; the next loaded list is a new one.
  var _newListPending = false;

  late final AppLifecycleListener _lifecycle;

  /// The app is in the foreground; only then the list is polled.
  var _foreground = true;

  Timer? _pollTimer;

  /// Index into [pollPauses]; grows with each failed silent reload.
  var _pollStep = 0;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onResume: () {
        _foreground = true;
        reload(silent: true);
      },
      onInactive: _toBackground,
      onPause: _toBackground,
    );
    _lastSent = widget.queue?.sent ?? 0;
    widget.queue?.addListener(_queueChanged);
    reload();
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _pollTimer?.cancel();
    _queueTimer?.cancel();
    widget.queue?.removeListener(_queueChanged);
    super.dispose();
  }

  void _toBackground() {
    _foreground = false;
    _pollTimer?.cancel();
    _pollTimer = null;
  }

  /// Reloads the list. Public, so that e.g. the upload can refresh the
  /// timeline after a new entry.
  ///
  /// With [toTop] the loaded list starts at the top (after re-sorting and
  /// after a new entry, so that it is visible). Otherwise the scroll
  /// position stays, e.g. after a correction.
  ///
  /// [silent] (polling, the queue): no progress bar, and an error keeps the
  /// old list instead of showing the error screen; the next poll then
  /// waits longer.
  Future<void> reload({bool toTop = false, bool silent = false}) async {
    if (toTop) _newListPending = true;
    final number = ++_requestNumber;
    _pollTimer?.cancel();
    _pollTimer = null;
    if (!silent || _entries == null) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final entries = await widget.api.listEntries(
        module: widget.moduleId,
        sort: _sort,
        order: _order,
        status: ListStatus.all,
      );
      if (!mounted || number != _requestNumber) return;
      setState(() {
        // The backend only returns entries of the module (?module=), sorted.
        _entries = entries;
        _loading = false;
        _error = null;
        // Only now, with the new order, so the new list is built in it.
        if (_newListPending) {
          _newListPending = false;
          _listGeneration++;
        }
      });
      _pollStep = 0;
      _schedulePoll();
    } on ApiException catch (error) {
      if (!mounted || number != _requestNumber) return;
      if (silent && _entries != null) {
        // The old list stays; try again later, a little later each time.
        if (_pollStep < pollPauses.length - 1) _pollStep++;
        _schedulePoll();
        return;
      }
      setState(() {
        _error = error;
        _loading = false;
      });
    }
  }

  /// Polls again after a pause while an entry is being read and the app is
  /// in the foreground.
  void _schedulePoll() {
    _pollTimer?.cancel();
    _pollTimer = null;
    final entries = _entries;
    if (!_foreground || entries == null) return;
    if (!entries.any((e) => e.isProcessing)) return;
    _pollTimer = Timer(pollPauses[_pollStep], () {
      _pollTimer = null;
      reload(silent: true);
    });
  }

  // -------------------------------------------------------------------------
  // Upload queue
  // -------------------------------------------------------------------------

  var _lastSent = 0;
  DateTime? _lastQueueReload;
  Timer? _queueTimer;

  /// After each file the queue sent, the list reloads, at most once a
  /// second (a batch of 100 must not mean 100 requests at once).
  void _queueChanged() {
    final sent = widget.queue!.sent;
    final more = sent > _lastSent;
    _lastSent = sent;
    if (!more || _queueTimer != null) return;
    const gap = Duration(seconds: 1);
    final last = _lastQueueReload;
    final wait = last == null
        ? Duration.zero
        : gap - DateTime.now().difference(last);
    if (wait <= Duration.zero) {
      _reloadForQueue();
    } else {
      _queueTimer = Timer(wait, _reloadForQueue);
    }
  }

  void _reloadForQueue() {
    _queueTimer = null;
    _lastQueueReload = DateTime.now();
    if (mounted) reload(silent: true);
  }

  // -------------------------------------------------------------------------
  // Actions
  // -------------------------------------------------------------------------

  void _chooseSort(Sort sort) {
    if (sort == _sort) return;
    _sort = sort;
    reload(toTop: true);
  }

  void _toggleOrder() {
    _order = _order == SortOrder.desc ? SortOrder.asc : SortOrder.desc;
    reload(toTop: true);
  }

  /// Opens an entry. Public, so that the upload can show the entry right
  /// after uploading (or for a duplicate). [review]: right after an upload,
  /// with „Speichern“ / „Verwerfen“ (EntryScreen.review).
  Future<void> openEntry(String entryId, {bool review = false}) async {
    await openPage<void>(
      context,
      EntryScreen(api: widget.api, entryId: entryId, review: review),
    );
    // After a correction e.g. the date may have changed.
    if (mounted) reload();
  }

  /// „Alle prüfen (n)“: the entries that ask for a review, one after
  /// another in one page.
  Future<void> _reviewAll(List<EntrySummary> entries) async {
    final ids = [
      for (final e in entries)
        if (e.needsOpenReview) e.id,
    ];
    if (ids.isEmpty) return;
    final message = ScaffoldMessenger.of(context);
    final result = await openPage<ReviewSeriesResult>(
      context,
      ReviewSeriesScreen(api: widget.api, entryIds: ids),
    );
    if (!mounted) return;
    if (result != null) {
      message.showSnackBar(SnackBar(content: Text(result.message)));
    }
    reload();
  }

  /// „Alle erneut versuchen (n)“: sends the failed entries again, one after
  /// another. The daily limit stops it with its message; an entry that is
  /// no longer failed is skipped.
  Future<void> _retryAll(List<EntrySummary> entries) async {
    final ids = [
      for (final e in entries)
        if (e.isFailed) e.id,
    ];
    final message = ScaffoldMessenger.of(context);
    final l10n = context.l10n;
    setState(() => _retrying = true);
    var retried = 0;
    String? stopped;
    for (final id in ids) {
      try {
        await widget.api.retryEntry(id);
        retried++;
      } on ApiException catch (error) {
        if (error.code == ErrorCode.entryNotFailed) continue;
        stopped = errorText(l10n, error);
        break;
      }
    }
    if (!mounted) return;
    setState(() => _retrying = false);
    final done = retried == 1
        ? '1 Eintrag wird erneut verarbeitet.'
        : '$retried Einträge werden erneut verarbeitet.';
    message.showSnackBar(
      SnackBar(content: Text(stopped == null ? done : '$done $stopped')),
    );
    reload();
  }

  @override
  Widget build(BuildContext context) {
    final descending = _order == SortOrder.desc;
    return Scaffold(
      appBar: moduleAppBar(
        context,
        title: 'Zeitleiste',
        actions: [
          MockBanner(visible: widget.api.isMock),
          PopupMenuButton<Sort>(
            icon: const Icon(Icons.sort),
            tooltip: 'Sortieren nach',
            onSelected: _chooseSort,
            itemBuilder: (_) => [
              CheckedPopupMenuItem(
                value: Sort.documentDate,
                checked: _sort == Sort.documentDate,
                child: const Text('Nach Dokumentdatum'),
              ),
              CheckedPopupMenuItem(
                value: Sort.importedAt,
                checked: _sort == Sort.importedAt,
                child: const Text('Nach Importdatum'),
              ),
            ],
          ),
          IconButton(
            icon: Icon(descending ? Icons.arrow_downward : Icons.arrow_upward),
            tooltip: descending
                ? 'Neueste zuerst (tippen: älteste zuerst)'
                : 'Älteste zuerst (tippen: neueste zuerst)',
            onPressed: _toggleOrder,
          ),
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(28),
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Text(
                  '${_sort == Sort.documentDate ? 'Dokumentdatum' : 'Importdatum'}'
                  ' · ${descending ? 'neueste zuerst' : 'älteste zuerst'}',
                  // On the module color of the app bar, like its title.
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.onPrimaryContainer,
                  ),
                ),
              ),
              // Progress bar when a list is already there and is being
              // reloaded, or while „Alle erneut versuchen“ runs.
              SizedBox(
                height: 4,
                child: (_loading && _entries != null) || _retrying
                    ? const LinearProgressIndicator()
                    : null,
              ),
            ],
          ),
        ),
      ),
      body: _content(),
    );
  }

  /// Soft switch between skeleton, list, empty state and error.
  Widget _content() => FadeThroughSwitcher(child: _state());

  Widget _state() {
    final error = _error;
    if (error != null) {
      return ErrorView(
        key: const ValueKey('error'),
        error: error,
        onRetry: reload,
      );
    }
    final entries = _entries;
    if (entries == null) {
      // First load: skeleton in the form of the timeline axis.
      return const TimelineSkeleton(key: ValueKey('loading'));
    }
    return RefreshIndicator(
      key: ValueKey(entries.isEmpty ? 'empty' : 'list-$_listGeneration'),
      onRefresh: reload,
      child: entries.isEmpty
          ? _EmptyTimeline(moduleId: widget.moduleId, onUpload: widget.onUpload)
          : _timelineAxis(entries),
    );
  }

  /// Timeline axis: month headers, on the left a continuous line with one
  /// dot per entry. Above it the buttons for many entries at once.
  Widget _timelineAxis(List<EntrySummary> entries) {
    final groups = groupTimeline(entries, _sort, context.appLocale);
    final toReview = entries.where((e) => e.needsOpenReview).length;
    final failed = entries.where((e) => e.isFailed).length;
    final lines = <Widget>[
      if (toReview > 0 || failed >= 2)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (toReview > 0)
                FilledButton.tonalIcon(
                  key: const Key('reviewAll'),
                  onPressed: _retrying ? null : () => _reviewAll(entries),
                  icon: const Icon(Icons.fact_check_outlined),
                  label: Text('Alle prüfen ($toReview)'),
                ),
              if (failed >= 2)
                OutlinedButton.icon(
                  key: const Key('retryAll'),
                  onPressed: _retrying ? null : () => _retryAll(entries),
                  icon: const Icon(Icons.refresh),
                  label: Text('Alle erneut versuchen ($failed)'),
                ),
            ],
          ),
        ),
    ];
    for (var g = 0; g < groups.length; g++) {
      final group = groups[g];
      lines.add(
        _MonthHeader(
          key: ValueKey('month-${group.title}'),
          title: group.title,
          lineAbove: g > 0,
        ),
      );
      for (var i = 0; i < group.entries.length; i++) {
        final entry = group.entries[i];
        final last = g == groups.length - 1 && i == group.entries.length - 1;
        lines.add(
          // Key per entry: after deleting or re-sorting every row stays tied
          // to its entry.
          _EntryRow(
            key: ValueKey('entry-${entry.id}'),
            entry: entry,
            showImport: _sort == Sort.importedAt,
            lineBelow: !last,
            // Reloads after going back (correction or deletion).
            onTap: () => openEntry(entry.id),
          ),
        );
      }
    }
    return ListView(
      padding: const EdgeInsets.only(bottom: 24),
      children: lines,
    );
  }
}

/// Width of the left column with line and dots.
const _axisWidth = 64.0;

/// Height of the title line of a row at least; the dot (36 dp) fits.
const _titleLineMinHeight = 40.0;

/// Opacity of a row whose entry is still being read (except its icon).
const processingOpacity = 0.55;

/// Paints the vertical line of the timeline axis in the left column.
class _AxisPainter extends CustomPainter {
  _AxisPainter({required this.color, required this.top, required this.bottom});

  final Color color;

  /// Paint the line from the top to the middle or from the middle to the bottom.
  final bool top;
  final bool bottom;

  @override
  void paint(Canvas canvas, Size size) {
    final x = size.width / 2;
    final y = size.height / 2;
    final paint = Paint()
      ..color = color
      ..strokeWidth = 2;
    if (top) canvas.drawLine(Offset(x, 0), Offset(x, y), paint);
    if (bottom) canvas.drawLine(Offset(x, y), Offset(x, size.height), paint);
  }

  @override
  bool shouldRepaint(_AxisPainter old) =>
      old.color != color || old.top != top || old.bottom != bottom;
}

/// A strip of the timeline: on the left the axis column (line from the top
/// and/or to the bottom, optionally a [dot] in its middle), on the right
/// [child], which sets the height.
class _AxisStrip extends StatelessWidget {
  const _AxisStrip({
    required this.top,
    required this.bottom,
    this.dot,
    required this.child,
  });

  final bool top;
  final bool bottom;
  final Widget? dot;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        Positioned(
          left: 0,
          top: 0,
          bottom: 0,
          width: _axisWidth,
          child: ExcludeSemantics(
            child: CustomPaint(
              painter: _AxisPainter(
                color: Theme.of(context).colorScheme.outlineVariant,
                top: top,
                bottom: bottom,
              ),
              child: dot == null ? null : Center(child: dot),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.only(left: _axisWidth),
          child: child,
        ),
      ],
    );
  }
}

class _MonthHeader extends StatelessWidget {
  const _MonthHeader({super.key, required this.title, required this.lineAbove});

  final String title;
  final bool lineAbove;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Stack(
      children: [
        Positioned(
          left: 0,
          top: 0,
          bottom: 0,
          width: _axisWidth,
          child: ExcludeSemantics(
            child: CustomPaint(
              painter: _AxisPainter(
                color: theme.colorScheme.outlineVariant,
                top: lineAbove,
                bottom: true,
              ),
              child: Center(
                // Small node where the month starts.
                child: Container(
                  width: 10,
                  height: 10,
                  decoration: BoxDecoration(
                    color: theme.colorScheme.primary,
                    shape: BoxShape.circle,
                  ),
                ),
              ),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(_axisWidth, 20, 16, 8),
          child: Semantics(
            header: true,
            child: Text(
              title,
              style: theme.textTheme.titleSmall?.copyWith(
                color: theme.colorScheme.primary,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// A row of the timeline. Its own layout instead of a `ListTile`: the
/// first line holds the dot on the axis and title and date beside it, both
/// centered in the same box, so the middle of the dot is on the middle of
/// the title line at every text size. Below it the source (or the status)
/// and the status icon.
class _EntryRow extends StatelessWidget {
  const _EntryRow({
    super.key,
    required this.entry,
    required this.showImport,
    required this.lineBelow,
    required this.onTap,
  });

  final EntrySummary entry;

  /// When sorting by import date it is shown too, so that the order makes
  /// sense.
  final bool showImport;
  final bool lineBelow;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final textTheme = theme.textTheme;
    final catalog = ModuleCatalog.of(context);
    final processing = entry.isProcessing;
    final failed = entry.isFailed;
    // Soft tones from the type color; it only marks the type.
    final dotColors = ColorScheme.fromSeed(
      seedColor: catalog.typeColor(entry.module, entry.type),
      brightness: theme.brightness,
    );
    Widget dimmed(Widget child) =>
        processing ? Opacity(opacity: processingOpacity, child: child) : child;

    final dot = dimmed(
      Container(
        key: ValueKey('dot-${entry.id}'),
        width: 36,
        height: 36,
        decoration: BoxDecoration(
          color: dotColors.primaryContainer,
          shape: BoxShape.circle,
          // A ring in the background color separates the dot from the line.
          border: Border.all(color: colors.surface, width: 3),
        ),
        child: Icon(
          catalog.typeIcon(entry.module, entry.type),
          size: 18,
          color: dotColors.onPrimaryContainer,
        ),
      ),
    );

    final subtitleStyle = textTheme.bodyMedium?.copyWith(
      color: failed ? colors.error : colors.onSurfaceVariant,
    );
    final subtitle = processing
        ? context.l10n.statusEntryProcessing
        : failed
        ? switch (entry.error) {
            final error? => entryErrorText(context.l10n, error),
            null => 'Das Lesen hat nicht geklappt.',
          }
        : [
            entry.issuer ?? 'Quelle unbekannt',
            if (showImport)
              'Importiert: ${formatDateTime(entry.importedAt, context.appLocale)}',
          ].join('\n');

    return MergeSemantics(
      child: Semantics(
        button: true,
        child: InkWell(
          onTap: onTap,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Space above, with the line running through.
              const _AxisStrip(
                top: true,
                bottom: true,
                child: SizedBox(height: 8),
              ),
              _AxisStrip(
                top: true,
                bottom: lineBelow,
                dot: dot,
                child: Container(
                  key: ValueKey('titleLine-${entry.id}'),
                  constraints: const BoxConstraints(
                    minHeight: _titleLineMinHeight,
                  ),
                  alignment: AlignmentDirectional.centerStart,
                  padding: const EdgeInsetsDirectional.only(start: 8, end: 16),
                  child: dimmed(_TitleLine(entry: entry)),
                ),
              ),
              _AxisStrip(
                top: lineBelow,
                bottom: lineBelow,
                child: Padding(
                  padding: const EdgeInsetsDirectional.fromSTEB(8, 0, 16, 12),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: dimmed(
                          Text(
                            subtitle,
                            style: subtitleStyle,
                            maxLines: showImport && !processing && !failed
                                ? 3
                                : 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      // As large as the „Symbolgröße“ in the settings.
                      KeyedSubtree(
                        key: ValueKey('status-${entry.id}'),
                        child: EntryStatusIcon(entry: entry),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Title and date of a row. Each gets at most half the width and wraps if
/// it needs more (narrow phone, large text); the date stays flush right.
class _TitleLine extends StatelessWidget {
  const _TitleLine({required this.entry});

  final EntrySummary entry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final locale = context.appLocale;
    final date = entry.documentDate;
    final dateStyle = theme.textTheme.titleMedium?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final italic = dateStyle?.copyWith(fontStyle: FontStyle.italic);
    final Widget dateText;
    if (entry.type == null && date == null) {
      // Not read yet (or failed): when it was uploaded, in italics.
      dateText = Text(
        formatDateTime(entry.importedAt, locale),
        style: italic,
        textAlign: TextAlign.end,
      );
    } else if (date != null) {
      // A date set from the import day shows the time of the import too,
      // so it is clear that it is not from the document.
      dateText = Text(
        entry.hasImportDate
            ? '${formatDate(date, locale)}, '
                  '${formatTime(entry.importedAt, locale)}'
            : formatDate(date, locale),
        style: dateStyle,
        textAlign: TextAlign.end,
      );
    } else {
      dateText = Text('ohne Datum', style: italic, textAlign: TextAlign.end);
    }
    // Centered, not on a common baseline: if the title wraps, the date
    // stays on the middle, where the dot is.
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Flexible(
          child: EntryTitleText(entry, style: theme.textTheme.bodyLarge),
        ),
        const SizedBox(width: 12),
        Flexible(child: dateText),
      ],
    );
  }
}

/// Empty state: large icon, hint and button to upload.
class _EmptyTimeline extends StatelessWidget {
  const _EmptyTimeline({required this.moduleId, required this.onUpload});

  final String moduleId;
  final VoidCallback? onUpload;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final icon =
        ModuleCatalog.of(context).byId(moduleId)?.icon ?? Icons.inbox_outlined;
    // ListView instead of Column, so that pull-to-refresh works here too.
    return ListView(
      padding: const EdgeInsets.fromLTRB(32, 64, 32, 32),
      children: [
        ExcludeSemantics(
          child: Center(
            child: Container(
              width: 112,
              height: 112,
              decoration: BoxDecoration(
                color: theme.colorScheme.primaryContainer,
                shape: BoxShape.circle,
              ),
              child: Icon(
                icon,
                size: 56,
                color: theme.colorScheme.onPrimaryContainer,
              ),
            ),
          ),
        ),
        const SizedBox(height: 24),
        Text(
          'Noch keine Dokumente.',
          textAlign: TextAlign.center,
          style: theme.textTheme.titleMedium,
        ),
        const SizedBox(height: 8),
        Text(
          'Lade ein Foto, ein PDF oder einen Text hoch. '
          'Es erscheint dann hier in der Zeitleiste.',
          textAlign: TextAlign.center,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        if (onUpload != null) ...[
          const SizedBox(height: 24),
          Center(
            child: FilledButton.icon(
              onPressed: onUpload,
              icon: const Icon(Icons.upload_file),
              label: const Text('Dokument hochladen'),
            ),
          ),
        ],
      ],
    );
  }
}
