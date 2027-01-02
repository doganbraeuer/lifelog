import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../api/api_client.dart';
import '../api/api_exception.dart';
import '../l10n/error_texts.dart';
import '../l10n/formats.dart';
import '../l10n/l10n.dart';
import '../model/plain_date.dart';
import '../model/series.dart';
import '../widgets/error_view.dart';
import '../widgets/mock_banner.dart';
import '../widgets/navigation.dart';

/// Tab „Werte“ of a module: the values that occur in at least two checked
/// documents, and those of a kind with fields from the first one (docs/API.md
/// 3.32), one row per series. A tap opens the chart.
///
/// Only what is printed in the documents: no trend, no average, no
/// assessment (CLAUDE.md). The lab's own marks are shown as they are.
class SeriesScreen extends StatefulWidget {
  const SeriesScreen({
    super.key,
    required this.api,
    required this.moduleId,
    required this.openEntry,
    this.visible = true,
  });

  final ApiClient api;
  final String moduleId;
  final bool visible;

  /// Opens an entry on top of this page (a point of a chart).
  final Future<void> Function(String entryId) openEntry;

  @override
  State<SeriesScreen> createState() => SeriesScreenState();
}

typedef _SeriesResult = ({List<Series>? series, ApiException? error});

class SeriesScreenState extends State<SeriesScreen> {
  // The list and the detail on top of it share the same response.
  final _data = ValueNotifier<_SeriesResult>((series: null, error: null));
  List<Series>? get _series => _data.value.series;
  var _stale = false;
  var _loading = false;

  /// Only the last of several overlapping loads counts.
  var _requestNumber = 0;

  @override
  void initState() {
    super.initState();
    reload();
  }

  @override
  void dispose() {
    _data.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(SeriesScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_stale && widget.visible && !oldWidget.visible) reload();
  }

  /// Changes while the tab is hidden need just one load when it returns.
  void markStale() {
    _stale = true;
    if (widget.visible) reload();
  }

  /// Loads the series again. Public, so that the shell can refresh it after
  /// an upload or a correction.
  Future<void> reload() async {
    _stale = false;
    final number = ++_requestNumber;
    setState(() {
      _loading = true;
      _data.value = (series: _series, error: null);
    });
    try {
      final series = await widget.api.listSeries(module: widget.moduleId);
      if (!mounted || number != _requestNumber) return;
      setState(() {
        _data.value = (series: series, error: null);
        _loading = false;
      });
    } on ApiException catch (error) {
      if (!mounted || number != _requestNumber) return;
      setState(() {
        _data.value = (series: _series, error: error);
        _loading = false;
      });
    }
  }

  void _open(Series series) {
    openPage<void>(
      context,
      SeriesDetailScreen._(
        _data,
        series: series,
        onRetry: reload,
        openEntry: widget.openEntry,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: moduleAppBar(
        context,
        title: context.l10n.seriesTitle,
        actions: [MockBanner(visible: widget.api.isMock)],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(4),
          child: SizedBox(
            height: 4,
            child: _loading && _series != null
                ? const LinearProgressIndicator()
                : null,
          ),
        ),
      ),
      body: _body(),
    );
  }

  Widget _body() {
    final (:series, :error) = _data.value;
    if (series == null) {
      if (error != null) return ErrorView(error: error, onRetry: reload);
      return const Center(child: CircularProgressIndicator());
    }
    return _withReloadError(context, error, reload, _list(series));
  }

  Widget _list(List<Series> series) {
    if (series.isEmpty) {
      return RefreshIndicator(onRefresh: reload, child: const _EmptySeries());
    }
    final l10n = context.l10n;
    final locale = Localizations.localeOf(context);
    return RefreshIndicator(
      onRefresh: reload,
      child: ListView.separated(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.symmetric(vertical: 8),
        itemCount: series.length + 1,
        separatorBuilder: (_, _) => const Divider(height: 1),
        itemBuilder: (context, index) {
          if (index == series.length) {
            return Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
              child: Text(
                l10n.seriesNoAssessment,
                style: Theme.of(context).textTheme.bodySmall,
              ),
            );
          }
          final s = series[index];
          final latest = s.points.last;
          return ListTile(
            key: ValueKey(s.key),
            title: Text(_titleWithUnit(s)),
            subtitle: Text(
              '${l10n.seriesCount(s.points.length)} · '
              '${l10n.seriesLatest(_printed(latest), formatDate(latest.date, locale))}',
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => _open(s),
          );
        },
      ),
    );
  }
}

/// A failed reload leaves the last list or chart visible below the error.
Widget _withReloadError(
  BuildContext context,
  ApiException? error,
  VoidCallback onRetry,
  Widget child,
) => Column(
  children: [
    if (error != null)
      ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height / 3,
        ),
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Column(
            children: [
              Text(errorText(context.l10n, error), textAlign: TextAlign.center),
              TextButton(
                onPressed: onRetry,
                child: Text(context.l10n.commonTryAgain),
              ),
            ],
          ),
        ),
      ),
    Expanded(child: child),
  ],
);

/// „Hämoglobin (g/dl)“, or the name alone without a unit.
String _titleWithUnit(Series s) =>
    s.unit == null ? s.name : '${s.name} (${s.unit})';

/// The value as printed, with its unit as printed.
String _printed(SeriesPoint p) =>
    p.unit == null ? p.value : '${p.value} ${p.unit}';

class _EmptySeries extends StatelessWidget {
  const _EmptySeries();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = context.l10n;
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 96),
      children: [
        Icon(Icons.show_chart, size: 64, color: theme.colorScheme.primary),
        const SizedBox(height: 16),
        Text(
          l10n.seriesEmptyTitle,
          style: theme.textTheme.titleLarge,
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 8),
        Text(
          l10n.seriesEmptyText,
          style: theme.textTheme.bodyLarge,
          textAlign: TextAlign.center,
        ),
      ],
    );
  }
}

/// One series: the chart of the values with a number, then every value as
/// printed (newest first). A tap on a point or a row opens the entry.
class SeriesDetailScreen extends StatefulWidget {
  const SeriesDetailScreen._(
    this._data, {
    required this.series,
    required this.onRetry,
    required this.openEntry,
  });

  final Series series;
  final ValueListenable<_SeriesResult> _data;
  final VoidCallback onRetry;
  final Future<void> Function(String entryId) openEntry;

  @override
  State<SeriesDetailScreen> createState() => _SeriesDetailScreenState();
}

class _SeriesDetailScreenState extends State<SeriesDetailScreen> {
  late Series _series = widget.series;

  @override
  void initState() {
    super.initState();
    widget._data.addListener(_resolve);
  }

  @override
  void dispose() {
    widget._data.removeListener(_resolve);
    super.dispose();
  }

  void _resolve() {
    final list = widget._data.value.series;
    if (list == null) return;
    final current = list.where((s) => s.key == widget.series.key).firstOrNull;
    if (current != null) {
      setState(() => _series = current);
    } else if (ModalRoute.isCurrentOf(context) == true) {
      // Too few points left, or a different key after a correction.
      Navigator.of(context).pop();
    }
  }

  Future<void> _openEntry(String id) async {
    await widget.openEntry(id);
    // A background reload may have removed the series while the entry
    // was on top. Never pop the entry itself.
    if (mounted) _resolve();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(_titleWithUnit(_series))),
      body: _body(),
    );
  }

  Widget _body() {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final locale = Localizations.localeOf(context);
    final series = _series;
    final drawn = series.numeric;
    final flagged = drawn.any((p) => p.flag != null);
    return _withReloadError(
      context,
      widget._data.value.error,
      widget.onRetry,
      ListView(
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          if (drawn.length >= 2)
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 16, 20, 8),
              child: Semantics(
                label: l10n.seriesChartSemantics(series.name, drawn.length),
                excludeSemantics: true,
                child: SizedBox(
                  height: 240,
                  child: SeriesChart(series: series, onTapPoint: _openEntry),
                ),
              ),
            )
          else
            Padding(
              padding: const EdgeInsets.all(16),
              child: Text(l10n.seriesNoChart, style: theme.textTheme.bodyLarge),
            ),
          if (drawn.length >= 2 && series.hasBand)
            _Legend(
              swatch: Container(
                width: 16,
                height: 12,
                color: _bandColor(theme.colorScheme),
              ),
              text: l10n.seriesBandLegend,
            ),
          if (drawn.length >= 2 && series.hasPairs)
            _Legend(
              swatch: Icon(
                Icons.horizontal_rule,
                size: 16,
                color: theme.colorScheme.tertiary,
              ),
              text: l10n.seriesPairLegend,
            ),
          if (drawn.length >= 2 && flagged)
            _Legend(
              swatch: Icon(
                Icons.circle,
                size: 12,
                color: theme.colorScheme.error,
              ),
              text: l10n.seriesFlagLegend,
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
            child: Text(l10n.seriesValues, style: theme.textTheme.titleMedium),
          ),
          for (final p in series.points.reversed)
            ListTile(
              title: Row(
                children: [
                  Flexible(child: Text(_printed(p))),
                  if (p.flag case final flag?) ...[
                    const SizedBox(width: 8),
                    _FlagChip(flag: flag),
                  ],
                ],
              ),
              subtitle: Text(
                [
                  formatDate(p.date, locale),
                  ?p.issuer,
                  if (p.reference case final ref?) l10n.seriesReference(ref),
                  if (p.converted && p.number != null)
                    l10n.seriesConverted(
                      _withUnit(
                        formatLocalizedAmount(p.number!, locale),
                        series.unit,
                      ),
                    ),
                ].join(' · '),
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => _openEntry(p.entryId),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
            child: Text(
              l10n.seriesNoAssessment,
              style: theme.textTheme.bodySmall,
            ),
          ),
        ],
      ),
    );
  }
}

String _withUnit(String value, String? unit) =>
    unit == null ? value : '$value $unit';

Color _bandColor(ColorScheme colors) => colors.primary.withValues(alpha: 0.12);

class _Legend extends StatelessWidget {
  const _Legend({required this.swatch, required this.text});

  final Widget swatch;
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
    child: Row(
      children: [
        swatch,
        const SizedBox(width: 8),
        Expanded(
          child: Text(text, style: Theme.of(context).textTheme.bodySmall),
        ),
      ],
    ),
  );
}

/// The lab's mark as printed, e.g. „H“.
class _FlagChip extends StatelessWidget {
  const _FlagChip({required this.flag});

  final String flag;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Semantics(
      label: context.l10n.seriesFlag(flag),
      excludeSemantics: true,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
        decoration: BoxDecoration(
          color: colors.errorContainer,
          borderRadius: BorderRadius.circular(4),
        ),
        child: Text(
          flag,
          style: TextStyle(
            color: colors.onErrorContainer,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }
}

/// At most five intervals across the chart. Use a step of 1, 2 or 5
/// times a power of ten, no finer than the four decimals we can show.
({double interval, int digits}) _valueTicks(double range) {
  final target = range / 5;
  var unit = 1.0;
  var digits = 0;
  while (target < unit && digits < 4) {
    unit /= 10;
    digits++;
  }
  while (10 * unit < target) {
    unit *= 10;
  }
  final interval = [
    unit,
    2 * unit,
    5 * unit,
    10 * unit,
  ].firstWhere((step) => step >= target);
  if (digits > 0 && interval == 10 * unit) digits--;
  return (interval: interval, digits: digits);
}

/// The line chart of a series: the values with a number over their dates,
/// the band of the reference ranges if every drawn point has one, and the
/// points the lab marked in the error color. No trend line, no average.
class SeriesChart extends StatelessWidget {
  const SeriesChart({
    super.key,
    required this.series,
    required this.onTapPoint,
  });

  final Series series;
  final Future<void> Function(String entryId) onTapPoint;

  /// Days since 1970-01-01, the x value of a date.
  static double dayOf(PlainDate d) =>
      DateTime.utc(d.year, d.month, d.day).millisecondsSinceEpoch /
      Duration.millisecondsPerDay;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => _chart(context, constraints.maxWidth),
  );

  Widget _chart(BuildContext context, double width) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final locale = Localizations.localeOf(context);
    final drawn = series.numeric;
    final band = series.hasBand;

    final spots = [for (final p in drawn) FlSpot(dayOf(p.date), p.number!)];
    final firstDay = spots.first.x.round(), lastDay = spots.last.x.round();
    var minX = spots.first.x, maxX = spots.last.x;
    if (minX == maxX) {
      minX -= 1;
      maxX += 1;
    }
    // Blood pressure: the lower values as a second line, bar 1.
    final lowers = [
      for (final p in drawn)
        if (p.number2 != null) p,
    ];
    final firstEdge = lowers.isEmpty ? 1 : 2;
    final ys = [
      for (final p in drawn) ...[
        p.number!,
        ?p.number2,
        if (band) ...[p.low!, p.high!],
      ],
    ];
    var minY = ys.reduce((a, b) => a < b ? a : b);
    var maxY = ys.reduce((a, b) => a > b ? a : b);
    final pad = (maxY - minY) == 0
        ? (maxY.abs() * 0.1 + 1)
        : (maxY - minY) * 0.1;
    minY -= pad;
    maxY += pad;
    final (:interval, :digits) = _valueTicks(maxY - minY);
    String valueLabel(double value) => formatLocalizedAmount(
      double.parse(value.toStringAsFixed(digits)),
      locale,
    );

    LineChartBarData edge(double Function(SeriesPoint) y) => LineChartBarData(
      spots: [for (final p in drawn) FlSpot(dayOf(p.date), y(p))],
      color: Colors.transparent,
      barWidth: 0,
      dotData: const FlDotData(show: false),
    );

    final small = theme.textTheme.bodySmall;
    final scaler = MediaQuery.textScalerOf(context);
    final direction = Directionality.of(context);
    Size measure(String label) {
      final painter = TextPainter(
        text: TextSpan(text: label, style: small),
        textDirection: direction,
        textScaler: scaler,
        locale: locale,
      )..layout();
      final size = painter.size;
      painter.dispose();
      return size;
    }

    // Measure the labels between the padded edges, including any sign
    // and thousands separators. The grid is anchored at zero.
    var valueWidth = 0.0;
    final firstTick = (minY / interval).floor() + 1;
    final lastTick = (maxY / interval).ceil() - 1;
    for (var tick = firstTick; tick <= lastTick; tick++) {
      valueWidth = math.max(
        valueWidth,
        measure(valueLabel(tick * interval)).width,
      );
    }
    const gap = 6.0;
    final firstDate = formatDate(drawn.first.date, locale);
    final lastDate = formatDate(drawn.last.date, locale);
    final firstSize = measure(firstDate);
    final lastSize = measure(lastDate);
    final dateHeight = math
        .max(firstSize.height, lastSize.height)
        .ceilToDouble();
    final left = math.min(valueWidth.ceilToDouble() + gap, width / 2);
    // Both dates sit one gap inside the plot. Only move the last date
    // down if their labels would overlap on one line.
    final twoRows =
        firstDay != lastDay &&
        firstSize.width + lastSize.width + 2 * gap > width - left;
    return LineChart(
      LineChartData(
        minX: minX,
        maxX: maxX,
        minY: minY,
        maxY: maxY,
        lineBarsData: [
          LineChartBarData(
            spots: spots,
            color: colors.primary,
            barWidth: 2,
            dotData: FlDotData(
              getDotPainter: (spot, _, _, index) {
                final marked = drawn[index].flag != null;
                return FlDotCirclePainter(
                  radius: marked ? 6 : 4,
                  color: marked ? colors.error : colors.primary,
                  strokeWidth: 2,
                  strokeColor: colors.surface,
                );
              },
            ),
          ),
          if (lowers.isNotEmpty)
            LineChartBarData(
              spots: [
                for (final p in lowers) FlSpot(dayOf(p.date), p.number2!),
              ],
              color: colors.tertiary,
              barWidth: 2,
              dashArray: const [6, 4],
              dotData: FlDotData(
                getDotPainter: (spot, _, _, _) => FlDotCirclePainter(
                  radius: 4,
                  color: colors.tertiary,
                  strokeWidth: 2,
                  strokeColor: colors.surface,
                ),
              ),
            ),
          if (band) edge((p) => p.low!),
          if (band) edge((p) => p.high!),
        ],
        betweenBarsData: [
          if (band)
            BetweenBarsData(
              fromIndex: firstEdge,
              toIndex: firstEdge + 1,
              color: _bandColor(colors),
            ),
        ],
        gridData: FlGridData(
          drawVerticalLine: false,
          horizontalInterval: interval,
        ),
        borderData: FlBorderData(show: false),
        titlesData: FlTitlesData(
          topTitles: const AxisTitles(
            sideTitles: SideTitles(showTitles: false),
          ),
          rightTitles: const AxisTitles(
            sideTitles: SideTitles(showTitles: false),
          ),
          leftTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: left,
              interval: interval,
              // Not at the padded edges: there the label would be an odd
              // number (140,3) right on top of a round one.
              getTitlesWidget: (value, meta) =>
                  value == meta.min || value == meta.max
                  ? const SizedBox.shrink()
                  : Text(valueLabel(value), style: small),
            ),
          ),
          // Only the first and the last date of a value, kept inside the
          // chart: more would overlap, and a date between them would have
          // no value.
          bottomTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: (twoRows ? 2 : 1) * dateHeight + gap,
              interval: 1,
              getTitlesWidget: (value, meta) {
                final day = value.round();
                if (value != day || (day != firstDay && day != lastDay)) {
                  return const SizedBox.shrink();
                }
                // SideTitleWidget remembers the first width it measured.
                // Measure again if the text size or the language changes.
                final size = day == firstDay ? firstSize : lastSize;
                return SideTitleWidget(
                  key: ValueKey((day, size)),
                  meta: meta,
                  space: gap + (twoRows && day == lastDay ? dateHeight : 0),
                  fitInside: SideTitleFitInsideData.fromTitleMeta(
                    meta,
                    distanceFromEdge: gap,
                  ),
                  child: Text(
                    day == firstDay ? firstDate : lastDate,
                    style: small,
                  ),
                );
              },
            ),
          ),
        ),
        lineTouchData: LineTouchData(
          touchTooltipData: LineTouchTooltipData(
            fitInsideHorizontally: true,
            fitInsideVertically: true,
            getTooltipItems: (touched) => [
              for (final t in touched)
                t.barIndex != 0
                    ? null
                    : LineTooltipItem(
                        '${formatDate(drawn[t.spotIndex].date, locale)}\n'
                        '${_printed(drawn[t.spotIndex])}',
                        TextStyle(color: colors.onInverseSurface),
                      ),
            ],
          ),
          touchCallback: (event, response) {
            if (event is! FlTapUpEvent) return;
            final hit = response?.lineBarSpots
                ?.where((s) => s.barIndex < firstEdge)
                .firstOrNull;
            if (hit == null) return;
            final list = hit.barIndex == 0 ? drawn : lowers;
            onTapPoint(list[hit.spotIndex].entryId);
          },
        ),
      ),
    );
  }
}
