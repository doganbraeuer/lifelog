// Title and date of a row of the timeline: a date never breaks inside. If it
// does not fit next to the title (large text, narrow phone), it stands below
// it. At normal font size the date is on the line of the title, as before.
//
// With Android's font, like timeline_overflow_test: the square letters of
// flutter_test are about twice as wide.
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lifelog/api/api_client.dart';
import 'package:lifelog/api/mock_api_client.dart';
import 'package:lifelog/l10n/app_language.dart';
import 'package:lifelog/l10n/app_localizations.dart';
import 'package:lifelog/l10n/formats.dart';
import 'package:lifelog/model/entry.dart';
import 'package:lifelog/model/plain_date.dart';
import 'package:lifelog/module/module_catalog.dart';

import '../helpers.dart';
import 'frame_overflow_test.dart' show useSmallPhone;
import 'routine_overflow_test.dart' show loadRoboto;
import 'timeline_overflow_test.dart' show showTimeline;

final day = PlainDate(2026, 9, 28);

/// Narrower in English than [day]: "May 1, 2026".
final shortDay = PlainDate(2026, 5, 1);

/// In the evening of the same day, on a device in any time zone.
final imported = DateTime(2026, 9, 28, 22, 48).toUtc();

EntrySummary row(
  String id,
  String? type, {
  PlainDate? date,
  bool importDate = false,
  String? fileName,
}) => EntrySummary(
  id: id,
  module: 'health',
  type: type,
  documentDate: date,
  documentDateSource: importDate
      ? DocumentDateSource.importDay
      : DocumentDateSource.document,
  importedAt: imported,
  issuer: 'Labor Muster',
  fileName: fileName,
  status: type == null ? EntryStatus.failed : EntryStatus.ready,
  statusKnown: true,
);

/// Every type with a date, with the day of the import (then with its time)
/// and without a date; files that were not read show the import in italics.
final rows = [
  for (final type in [
    'doctor_letter',
    'lab_report',
    'prescription',
    'other',
  ]) ...[
    row('$type date', type, date: day),
    row('$type short', type, date: shortDay),
    row('$type time', type, date: day, importDate: true),
    row('$type none', type),
  ],
  row('short file', null, fileName: 'scan.pdf'),
  row('long file', null, fileName: 'befund_mit_langem_namen_2026.pdf'),
  row('long word', null, fileName: 'Laborbefundzusammenfassung.pdf'),
];

class RowsMock extends MockApiClient {
  RowsMock() : super(delay: Duration.zero, clock: () => mockNow) {
    useToken(signInForTest('admin'));
  }

  @override
  Future<List<EntrySummary>> listEntries({
    required String module,
    Sort sort = Sort.documentDate,
    SortOrder order = SortOrder.desc,
    ListStatus status = ListStatus.ready,
  }) async => rows;
}

/// The parts of the date text of [entry] that must not break: the date, the
/// time after it, or the words for no date.
List<String> partsOf(EntrySummary entry, AppLocalizations l, Locale locale) {
  final time = formatTime(entry.importedAt, locale);
  if (entry.type == null || entry.hasImportDate) {
    final text = formatDateAndTime(day, entry.importedAt, locale);
    // With the comma, which belongs to the date.
    return [text.substring(0, text.length - time.length - 1), time];
  }
  final date = entry.documentDate;
  return [date == null ? l.timelineNoDate : formatDate(date, locale)];
}

/// Title and date of a row as they are on screen.
class ShownRow {
  ShownRow(WidgetTester tester, EntrySummary entry)
    : line = tester.getRect(_lineOf(entry)),
      _texts = tester
          .renderObjectList<RenderParagraph>(
            find.descendant(
              of: _lineOf(entry),
              matching: find.byType(RichText),
            ),
          )
          .toList();

  static Finder _lineOf(EntrySummary entry) =>
      find.byKey(ValueKey('titleLine-${entry.id}'));

  /// The box of both, up to the edge of the screen.
  final Rect line;
  final List<RenderParagraph> _texts;

  RenderParagraph get _title => _texts.first;
  RenderParagraph get _date => _texts.last;

  Rect get title => _rect(_title);
  Rect get date => _rect(_date);

  bool get dateIsBelow => date.top >= title.bottom - 0.1;

  Rect _rect(RenderParagraph text) => MatrixUtils.transformRect(
    text.getTransformTo(null),
    Offset.zero & text.size,
  );

  /// On how many lines [part] of the date is.
  int linesOf(String part) => _lines(_date, part);

  /// On how many lines the title is.
  int get titleLines => _lines(_title, _title.text.toPlainText());

  static int _lines(RenderParagraph text, String part) {
    final start = text.text.toPlainText().indexOf(part);
    expect(start, isNonNegative, reason: part);
    final boxes = text.getBoxesForSelection(
      TextSelection(baseOffset: start, extentOffset: start + part.length),
    );
    return {for (final box in boxes) box.top.round()}.length;
  }
}

void main() {
  setUpAll(loadRoboto);

  Future<void> show(
    WidgetTester tester,
    AppLocalizations l, {
    required double width,
    required double scale,
  }) async {
    useSmallPhone(tester, scale, width: width);
    // Tall enough for every row.
    tester.view.physicalSize = Size(width * 3, 36000);
    await showTimeline(tester, l, mock: RowsMock());
    expect(tester.takeException(), isNull);
  }

  for (final locale in AppLocalizations.supportedLocales) {
    final l = appLocalizationsFor(locale);

    for (final (width, scale) in [
      (320.0, 1.3),
      (320.0, 2.0),
      (320.0, 3.0),
      (360.0, 1.0),
      (360.0, 1.3),
      (360.0, 1.5),
      (360.0, 2.0),
      (360.0, 3.0),
      (412.0, 1.0),
      (412.0, 1.3),
      (412.0, 2.0),
    ]) {
      testWidgets('$locale, ${width.toInt()} dp × $scale: no date breaks '
          'inside', (tester) async {
        await show(tester, l, width: width, scale: scale);
        for (final entry in rows) {
          final shown = ShownRow(tester, entry);
          for (final part in partsOf(entry, l, locale)) {
            expect(shown.linesOf(part), 1, reason: '${entry.id}: $part');
          }
          // Next to the title or below it, never over it or over the edge.
          if (!shown.dateIsBelow) {
            expect(
              shown.date.left,
              greaterThanOrEqualTo(shown.title.right + 12 - 0.1),
              reason: entry.id,
            );
            // The name of a type does not wrap to make room for the date.
            if (entry.type != null) {
              expect(shown.titleLines, 1, reason: entry.id);
            }
          }
          expect(
            shown.date.left,
            greaterThanOrEqualTo(shown.line.left + 8 - 0.1),
            reason: entry.id,
          );
          expect(
            shown.date.right,
            lessThanOrEqualTo(shown.line.right - 16 + 0.1),
            reason: entry.id,
          );
        }
      });
    }

    for (final width in [360.0, 412.0]) {
      testWidgets('$locale, ${width.toInt()} dp × 1.0: every date is flush '
          'right on the line of the title', (tester) async {
        await show(tester, l, width: width, scale: 1);
        for (final entry in rows) {
          final shown = ShownRow(tester, entry);
          expect(
            shown.date.right,
            moreOrLessEquals(shown.line.right - 16, epsilon: 0.1),
            reason: entry.id,
          );
          expect(
            shown.date.center.dy,
            moreOrLessEquals(shown.title.center.dy, epsilon: 0.1),
            reason: entry.id,
          );
        }
      });
    }

    testWidgets('$locale, 360 dp × 2.0: the date is below the title, both on '
        'the left', (tester) async {
      await show(tester, l, width: 360, scale: 2);
      final report = rows.firstWhere((e) => e.id == 'lab_report date');
      final shown = ShownRow(tester, report);
      expect(shown.dateIsBelow, isTrue);
      expect(shown.date.left, moreOrLessEquals(shown.title.left, epsilon: 0.1));
      expect(
        find.descendant(
          of: find.byKey(ValueKey('titleLine-${report.id}')),
          matching: find.text(
            ModuleCatalog.defaults().typeName(l, 'health', 'lab_report'),
          ),
        ),
        findsOneWidget,
      );
    });
  }
}
