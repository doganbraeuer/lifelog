import 'package:flutter/material.dart';

import '../l10n/l10n.dart';
import '../model/entry.dart';
import '../settings/display_settings.dart';
import 'motion.dart';

/// Red of „Fehlgeschlagen“. Red and orange keep a contrast of at least 3:1
/// to their white sign and to the surface around them.
const statusFailedColor = Color(0xFFC62828);

/// Orange of „Bitte prüfen“.
const statusReviewColor = Color(0xFFB45309);

/// Muted green of the small check of „In Ordnung“: nothing to do there, so
/// it is quieter than red and orange. As a graphic it needs a contrast of
/// at least 3:1 to the surface (WCAG 1.4.11); on every surface of every
/// module (surface up to surfaceContainerHighest) it has at least 3.75:1
/// (checked in status_icon_test).
const statusOkColor = Color(0xFF4A7C59);

/// Size of the check of „In Ordnung“ relative to the space: 16 dp of 24.
const okCheckRatio = 2 / 3;

/// What the status icon of an entry shows.
enum EntryStatusKind {
  /// Still being read on the server.
  processing,

  /// Reading failed; it can be tried again.
  failed,

  /// Read, but the user should check the recognized values.
  review,

  /// Read and checked (or nothing to check).
  ok;

  /// Text for screen readers, from the ARB files.
  String label(AppLocalizations l) => switch (this) {
    processing => l.statusEntryProcessing,
    failed => l.statusEntryFailed,
    review => l.statusEntryReview,
    ok => l.statusEntryOk,
  };

  /// `null` for an entry without a known status (older backend): no icon.
  static EntryStatusKind? of(EntrySummary entry) {
    if (!entry.statusKnown) return null;
    return switch (entry.status) {
      EntryStatus.processing => processing,
      EntryStatus.failed => failed,
      EntryStatus.ready => entry.needsOpenReview ? review : ok,
    };
  }
}

/// The status of an entry as an icon (24 dp in the timeline): a spinner
/// while it is read (a still hourglass with „Animationen entfernen“), a red
/// X or an orange ! in a filled circle: something to do. „In Ordnung“ is
/// only a small muted check (two thirds of the size), centered in the same
/// space. Each one has a text for screen readers. Empty for an entry
/// without a known status.
///
/// The size is the „Symbolgröße“ of the settings (24, 32 or 40 dp) unless
/// [size] is given.
class EntryStatusIcon extends StatelessWidget {
  const EntryStatusIcon({
    super.key,
    required this.entry,
    this.size,
    this.still = false,
  });

  final EntrySummary entry;
  final double? size;

  /// A still ring instead of the spinner (preview in the settings, which
  /// should not move).
  final bool still;

  @override
  Widget build(BuildContext context) {
    final size = this.size ?? DisplaySettingsScope.iconSizeOf(context).status;
    final kind = EntryStatusKind.of(entry);
    if (kind == null) return SizedBox.square(dimension: size);
    final primary = Theme.of(context).colorScheme.primary;
    final Widget icon = switch (kind) {
      EntryStatusKind.processing when still => Padding(
        padding: EdgeInsets.all(size / 12),
        child: CircularProgressIndicator(value: 0.7, strokeWidth: size / 10),
      ),
      EntryStatusKind.processing when motionDisabled(context) => Container(
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(color: primary, width: 2),
        ),
        child: Icon(Icons.hourglass_empty, size: size * 0.6, color: primary),
      ),
      EntryStatusKind.processing => Padding(
        padding: EdgeInsets.all(size / 12),
        child: CircularProgressIndicator(strokeWidth: size / 10),
      ),
      EntryStatusKind.failed => _Badge(statusFailedColor, Icons.close, size),
      EntryStatusKind.review => _Badge(
        statusReviewColor,
        Icons.priority_high,
        size,
      ),
      EntryStatusKind.ok => Center(
        child: Icon(
          Icons.check,
          size: size * okCheckRatio,
          color: statusOkColor,
        ),
      ),
    };
    return Semantics(
      label: kind.label(context.l10n),
      child: ExcludeSemantics(
        child: SizedBox.square(dimension: size, child: icon),
      ),
    );
  }
}

/// A filled circle with a white sign.
class _Badge extends StatelessWidget {
  const _Badge(this.color, this.icon, this.size);

  final Color color;
  final IconData icon;
  final double size;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(color: color, shape: BoxShape.circle),
      child: Icon(icon, size: size * 0.7, color: Colors.white),
    );
  }
}
