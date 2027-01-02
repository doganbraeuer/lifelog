import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';

import '../api/api_client.dart';
import '../api/api_exception.dart';
import '../l10n/error_texts.dart';
import '../l10n/formats.dart';
import '../l10n/l10n.dart';
import '../model/entry.dart';
import '../model/timeline_groups.dart';
import '../module/module_catalog.dart';
import '../module/type_choices.dart';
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
///
/// „Alle Typen“ above the list shows one type only. The app filters what it
/// has loaded: the list is always complete, and so it still notices when an
/// entry it does not show is ready.
class TimelineScreen extends StatefulWidget {
  const TimelineScreen({
    super.key,
    required this.api,
    required this.moduleId,
    this.queue,
    this.onUpload,
    this.onEntriesChanged,
  });

  final ApiClient api;

  /// Only entries with this `module` are shown.
  final String moduleId;

  /// The upload queue: after each file it sent the list reloads, at most
  /// once a second.
  final UploadQueue? queue;

  /// Switches to the „Hochladen“ page (button in the empty state).
  final VoidCallback? onUpload;

  /// Values may have changed, even when the timeline is off screen.
  final VoidCallback? onEntriesChanged;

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

  /// The chosen type, a key of [typeChoices]; `null` shows all entries. Not
  /// stored.
  String? _filter;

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
  void didChangeDependencies() {
    super.didChangeDependencies();
    // The catalog may name other types now.
    _endFilterWithoutEntries();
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
      final processing = {
        for (final entry in _entries ?? const <EntrySummary>[])
          if (entry.isProcessing) entry.id,
      };
      setState(() {
        // The backend only returns entries of the module (?module=), sorted.
        _entries = entries;
        _loading = false;
        _error = null;
        _endFilterWithoutEntries();
        // Only now, with the new order, so the new list is built in it.
        if (_newListPending) {
          _newListPending = false;
          _listGeneration++;
        }
      });
      _pollStep = 0;
      _schedulePoll();
      if (processing.isNotEmpty &&
          entries.any(
            (e) => e.status == EntryStatus.ready && processing.contains(e.id),
          )) {
        widget.onEntriesChanged?.call();
      }
    } on ApiException catch (error) {
      if (!mounted || number != _requestNumber) return;
      if (silent && _entries != null) {
        // A visible reload this request overtook cannot clear its bar.
        if (_loading) setState(() => _loading = false);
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
  // Filter
  // -------------------------------------------------------------------------

  Map<String, int> _typeChoices() => typeChoices(
    ModuleCatalog.of(context),
    widget.moduleId,
    _entries ?? const [],
  );

  /// The entries the list shows.
  List<EntrySummary> _shown(List<EntrySummary> entries) {
    final filter = _filter;
    if (filter == null) return entries;
    final catalog = ModuleCatalog.of(context);
    return [
      for (final entry in entries)
        if (entry.type case final type?)
          if (typeChoice(catalog, widget.moduleId, type) == filter) entry,
    ];
  }

  /// Shows the entries of [type], `null`: all. The list starts at the top.
  void _setFilter(String? type) {
    if (type == _filter) return;
    setState(() {
      _filter = type;
      _listGeneration++;
      _endFilterWithoutEntries();
    });
  }

  /// Without an entry of the chosen type (the last one was deleted or
  /// corrected) the list shows all again, so it is never empty by the filter.
  void _endFilterWithoutEntries() {
    if (_filter == null || _typeChoices().containsKey(_filter)) return;
    _filter = null;
    _listGeneration++;
  }

  Future<void> _chooseType(Map<String, int> choices) async {
    final type = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      // Many types with large text are as high as the screen.
      useSafeArea: true,
      builder: (_) => _TypeSheet(moduleId: widget.moduleId, choices: choices),
    );
    if (type != null && mounted) _setFilter(type);
  }

  /// After an import: all entries from the top, so that the new one is
  /// visible.
  Future<void> reloadAfterImport() {
    _setFilter(null);
    return reload(toTop: true);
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
    final queue = widget.queue!;
    final sent = queue.sent;
    final more = sent > _lastSent;
    // The first file of a batch ends the filter; the others leave one alone
    // that was chosen meanwhile.
    if (more && _lastSent == 0) _setFilter(null);
    _lastSent = sent;
    if (queue.isDone && sent > 0) widget.onEntriesChanged?.call();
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
      EntryScreen(
        api: widget.api,
        entryId: entryId,
        review: review,
        onChanged: widget.onEntriesChanged,
        onLateAnswer: _lateAnswer,
      ),
    );
    // After a correction e.g. the date may have changed.
    if (mounted) reload();
  }

  /// The answer to a change on a page that is closed already: says it here
  /// and loads again, unless the module has been closed too.
  void _lateAnswer(String message) {
    if (!mounted || !isPageOpen(context)) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
    reload();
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
      ReviewSeriesScreen(
        api: widget.api,
        entryIds: ids,
        onChanged: widget.onEntriesChanged,
        onLateAnswer: _lateAnswer,
      ),
    );
    if (!mounted) return;
    if (result != null) {
      message.showSnackBar(
        SnackBar(content: Text(result.message(context.l10n))),
      );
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
    message.showSnackBar(
      SnackBar(
        content: Text(
          stopped == null
              ? l10n.timelineRetried(retried)
              : l10n.timelineRetriedStopped(retried, stopped),
        ),
      ),
    );
    reload();
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final descending = _order == SortOrder.desc;
    return Scaffold(
      appBar: moduleAppBar(
        context,
        title: l.navTimeline,
        actions: [
          MockBanner(visible: widget.api.isMock),
          PopupMenuButton<Sort>(
            icon: const Icon(Icons.sort),
            tooltip: l.timelineSortBy,
            onSelected: _chooseSort,
            itemBuilder: (_) => [
              CheckedPopupMenuItem(
                value: Sort.documentDate,
                checked: _sort == Sort.documentDate,
                child: Text(l.timelineSortDocumentDate),
              ),
              CheckedPopupMenuItem(
                value: Sort.importedAt,
                checked: _sort == Sort.importedAt,
                child: Text(l.timelineSortImportedAt),
              ),
            ],
          ),
          IconButton(
            icon: Icon(descending ? Icons.arrow_downward : Icons.arrow_upward),
            tooltip: descending
                ? l.timelineOrderDescTooltip
                : l.timelineOrderAscTooltip,
            onPressed: _toggleOrder,
          ),
        ],
        bottom: _sortLine(context),
      ),
      body: _content(),
    );
  }

  /// The line below the app bar: how the list is sorted, below it the
  /// progress bar. As high as its text ([_sortLineHeight]).
  PreferredSizeWidget _sortLine(BuildContext context) {
    final theme = Theme.of(context);
    // The names of the enums are the values of the select.
    final text = context.l10n.timelineSortLine(_sort.name, _order.name);
    // On the module color of the app bar, like its title.
    final style = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onPrimaryContainer,
    );
    return PreferredSize(
      preferredSize: Size.fromHeight(_sortLineHeight(context, text, style)),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.only(bottom: _sortLineGap),
            child: Text(text, style: style, textAlign: TextAlign.center),
          ),
          // Progress bar when a list is already there and is being
          // reloaded, or while „Alle erneut versuchen“ runs.
          SizedBox(
            height: _sortLineBar,
            child: (_loading && _entries != null) || _retrying
                ? const LinearProgressIndicator()
                : null,
          ),
        ],
      ),
    );
  }

  /// Soft switch between skeleton, list, empty state and error; above it the
  /// filter, which does not scroll away.
  Widget _content() => Column(
    children: [
      if (_filter case final filter? when _error == null) _filterLine(filter),
      Expanded(child: FadeThroughSwitcher(child: _state())),
    ],
  );

  /// „Infusion ✕“: the whole button removes the filter.
  Widget _filterLine(String type) {
    final l = context.l10n;
    final name = ModuleCatalog.of(context).typeName(l, widget.moduleId, type);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      child: Align(
        alignment: AlignmentDirectional.centerStart,
        child: FilledButton.icon(
          key: const Key('removeFilter'),
          onPressed: () => _setFilter(null),
          icon: const Icon(Icons.close),
          iconAlignment: IconAlignment.end,
          label: Text(name, semanticsLabel: l.timelineFilterRemove(name)),
        ),
      ),
    );
  }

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
          : _timelineAxis(_shown(entries)),
    );
  }

  /// Timeline axis: month headers, on the left a continuous line with one
  /// dot per entry. Above it the buttons for many entries at once and the
  /// one for the filter, while there is something to choose.
  Widget _timelineAxis(List<EntrySummary> entries) {
    final groups = groupTimeline(entries, _sort, context.appLocale);
    final toReview = entries.where((e) => e.needsOpenReview).length;
    final failed = entries.where((e) => e.isFailed).length;
    final choices = _typeChoices();
    final canFilter = _filter == null && choices.length >= 2;
    final lines = <Widget>[
      if (toReview > 0 || failed >= 2 || canFilter)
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
                  label: Text(context.l10n.timelineReviewAll(toReview)),
                ),
              if (failed >= 2)
                OutlinedButton.icon(
                  key: const Key('retryAll'),
                  onPressed: _retrying ? null : () => _retryAll(entries),
                  icon: const Icon(Icons.refresh),
                  label: Text(context.l10n.timelineRetryAll(failed)),
                ),
              if (canFilter)
                OutlinedButton.icon(
                  key: const Key('filter'),
                  onPressed: () => _chooseType(choices),
                  icon: const Icon(Icons.filter_list),
                  label: Text(context.l10n.timelineAllTypes),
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

/// The types to choose from, each with its number. Closes with the chosen
/// one, with „Alle Typen“ without one.
class _TypeSheet extends StatelessWidget {
  const _TypeSheet({required this.moduleId, required this.choices});

  final String moduleId;

  /// From [typeChoices].
  final Map<String, int> choices;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final catalog = ModuleCatalog.of(context);
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.only(bottom: 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Semantics(
                header: true,
                child: Text(
                  l.timelineFilterTitle,
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ),
            ),
            // The sheet only opens while all types are shown.
            ListTile(
              leading: const Icon(Icons.filter_list),
              title: Text(l.timelineAllTypes),
              trailing: const Icon(Icons.check),
              selected: true,
              onTap: () => Navigator.pop(context),
            ),
            for (final MapEntry(key: type, value: count) in choices.entries)
              ListTile(
                leading: Icon(catalog.typeIcon(moduleId, type)),
                title: Text(
                  l.timelineTypeCount(
                    catalog.typeName(l, moduleId, type),
                    count,
                  ),
                ),
                onTap: () => Navigator.pop(context, type),
              ),
          ],
        ),
      ),
    );
  }
}

/// Height of the line below the app bar at normal font size, as before.
const _sortLineMinHeight = 28.0;

/// Space between the text of that line and its progress bar.
const _sortLineGap = 6.0;

/// Height of the progress bar below it.
const _sortLineBar = 4.0;

/// Height of the line below the app bar with [text] in [style]: the text as
/// the [Text] lays it out, at the phone's font size and wrapped at the width
/// of the screen, plus the gap, the progress bar and 2 dp above the text.
/// At normal font size that is [_sortLineMinHeight], as before; with large
/// text or in a long language the line grows instead of overflowing.
double _sortLineHeight(BuildContext context, String text, TextStyle? style) {
  final painter = _textPainter(context, text, style);
  // The app bar keeps clear of a notch at the sides.
  painter.layout(
    maxWidth:
        MediaQuery.sizeOf(context).width -
        MediaQuery.paddingOf(context).horizontal,
  );
  final height = painter.height;
  painter.dispose();
  return max(_sortLineMinHeight, height + _sortLineGap + _sortLineBar + 2);
}

/// Measures [text] in [style] as a [Text] at this place lays it out: at the
/// phone's font size and with its bold text.
TextPainter _textPainter(BuildContext context, String text, TextStyle? style) {
  var effective = DefaultTextStyle.of(context).style.merge(style);
  if (MediaQuery.boldTextOf(context)) {
    effective = effective.merge(const TextStyle(fontWeight: FontWeight.bold));
  }
  return TextPainter(
    text: TextSpan(text: text, style: effective),
    textDirection: Directionality.of(context),
    textScaler: MediaQuery.textScalerOf(context),
    locale: Localizations.maybeLocaleOf(context),
  );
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
/// the title line at every text size (also when the date is below the
/// title, see [_TitleLine]). Below it the source (or the status) and the
/// status icon.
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
    final l = context.l10n;
    final subtitle = processing
        ? l.statusEntryProcessing
        : failed
        ? switch (entry.error) {
            final error? => entryErrorText(l, error),
            null => l.timelineFailedFallback,
          }
        : [
            entry.issuer ?? l.timelineIssuerUnknown,
            if (showImport)
              l.timelineImportedAt(
                formatDateTime(entry.importedAt, context.appLocale),
              ),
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

/// Title and date of a row next to each other, the date flush right. Each
/// gets at most half the width and wraps if it needs more (narrow phone,
/// large text).
///
/// A date never breaks inside, only between the date and the time after it.
/// If it needs more than its half, it takes what the title leaves; if that
/// is not enough either, it stands below the title. The name of a type does
/// not wrap to make room for the date, a file name does.
class _TitleLine extends StatelessWidget {
  const _TitleLine({required this.entry});

  final EntrySummary entry;

  /// Between title and date.
  static const _gap = 12.0;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final locale = context.appLocale;
    final titleStyle = theme.textTheme.bodyLarge;
    final dateStyle = theme.textTheme.titleMedium?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final italic = dateStyle?.copyWith(fontStyle: FontStyle.italic);
    final (text, style) = switch (entry.documentDate) {
      // A date set from the import day shows the time of the import too,
      // so it is clear that it is not from the document.
      final date? => (
        entry.hasImportDate
            ? formatDateAndTime(date, entry.importedAt, locale)
            : formatDate(date, locale),
        dateStyle,
      ),
      // Not read yet (or failed): when it was uploaded, in italics.
      null when entry.type == null => (
        formatDateTime(entry.importedAt, locale),
        italic,
      ),
      null => (context.l10n.timelineNoDate, italic),
    };

    final title = EntryTitleText(entry, style: titleStyle);
    final titleNeeds = _titleWidth(context, titleStyle);
    final dateWidth = _dateWidth(context, text, style);
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final half = (width - _gap) / 2;
        // A file name can be one long word and may break inside. So it never
        // needs more than its half.
        final titleWidth = entry.type == null
            ? min(titleNeeds, half)
            : titleNeeds;
        // What the date leaves of the line.
        final titleSpace = width - _gap - dateWidth;
        if (titleWidth > titleSpace) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              title,
              // On a line of its own a date is only too long with the
              // largest text on a narrow phone: then smaller, not broken.
              FittedBox(
                fit: BoxFit.scaleDown,
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: max(width, dateWidth)),
                  child: Text(text, style: style),
                ),
              ),
            ],
          );
        }
        final titleMax = half.clamp(titleWidth, titleSpace);
        // Centered, not on a common baseline: if the title wraps, the date
        // stays on the middle, where the dot is.
        return Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            ConstrainedBox(
              constraints: BoxConstraints(maxWidth: titleMax),
              child: title,
            ),
            const SizedBox(width: _gap),
            ConstrainedBox(
              constraints: BoxConstraints(maxWidth: width - _gap - titleMax),
              child: Text(text, style: style, textAlign: TextAlign.end),
            ),
          ],
        );
      },
    );
  }

  /// The least width of the title next to the date: the name of a type on
  /// one line, the longest part of a file name.
  double _titleWidth(BuildContext context, TextStyle? style) {
    final title = entryTitle(context.l10n, ModuleCatalog.of(context), entry);
    final painter = _textPainter(
      context,
      entry.type == null ? breakableFileName(title) : title,
      style,
    )..layout();
    final width = entry.type == null
        ? painter.minIntrinsicWidth
        : painter.maxIntrinsicWidth;
    painter.dispose();
    return width.ceilToDouble();
  }

  /// The least width at which the date [text] does not break inside: that of
  /// the date or of the time after it.
  double _dateWidth(BuildContext context, String text, TextStyle? style) {
    final time = ' ${formatTime(entry.importedAt, context.appLocale)}';
    final parts = text.endsWith(time)
        ? [text.substring(0, text.length - time.length), time.trim()]
        : [text];
    var width = 0.0;
    for (final part in parts) {
      final painter = _textPainter(context, part, style)..layout();
      width = max(width, painter.width.ceilToDouble());
      painter.dispose();
    }
    return width;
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
    final l = context.l10n;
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
          l.timelineEmptyTitle,
          textAlign: TextAlign.center,
          style: theme.textTheme.titleMedium,
        ),
        const SizedBox(height: 8),
        Text(
          l.timelineEmptyText,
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
              label: Text(l.timelineEmptyUpload),
            ),
          ),
        ],
      ],
    );
  }
}
