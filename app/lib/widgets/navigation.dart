import 'package:flutter/material.dart';

import '../l10n/l10n.dart';
import '../module/module_definition.dart';

/// Color scheme of a module, derived from its base color.
ThemeData moduleTheme(ModuleDefinition module) =>
    ThemeData(colorSchemeSeed: module.color);

/// Opens [page] with `Navigator.push` and passes the color scheme of the
/// caller along.
///
/// Why this is needed: new pages hang on the app's top-level navigator,
/// outside the module shell, and would otherwise get the app's base scheme.
/// Dialogs and the date picker get this right on their own.
///
/// [holdsInput]: something typed on the page would be lost if it closed by
/// itself, so [closePagesAbove] leaves it open. A page that is saving stays
/// open too, see [setPageSaving].
Future<T?> openPage<T>(
  BuildContext context,
  Widget page, {
  bool holdsInput = false,
}) {
  final navigator = Navigator.of(context);
  final themes = InheritedTheme.capture(from: context, to: navigator.context);
  return navigator.push(
    _ModulePageRoute<T>(
      builder: (_) => themes.wrap(page),
      holdsInput: holdsInput,
    ),
  );
}

class _ModulePageRoute<T> extends MaterialPageRoute<T> {
  _ModulePageRoute({required super.builder, required this.holdsInput});

  final bool holdsInput;

  /// See [setPageSaving].
  var saving = false;
}

/// Says whether the page of [context] is waiting for the answer to something
/// it saves. Meanwhile [closePagesAbove] leaves it open: the page shows the
/// answer and tells the others what has changed.
void setPageSaving(BuildContext context, bool saving) {
  final page = ModalRoute.of(context);
  if (page is _ModulePageRoute) page.saving = saving;
}

/// Closes the pages on top of the page of [context], from the top down to
/// the first one that has to stay: a dialog or a sheet, a page that holds
/// input (something typed could be lost) or one that is saving. What lies
/// below it stays open too; a page on top of it closes, also one on top of a
/// dialog or a sheet. Whoever waits for a closed page gets `null`.
///
/// Does nothing if the page of [context] is closing itself: it is no longer
/// one of the navigator's pages, so `popUntil` would not find it and would
/// close all of them, also the first one of the app.
void closePagesAbove(BuildContext context) {
  final page = ModalRoute.of(context);
  if (page == null || !page.isActive) return;
  Navigator.of(context).popUntil(
    (route) =>
        route == page ||
        route is! PageRoute ||
        (route is _ModulePageRoute && (route.holdsInput || route.saving)),
  );
}

/// Closes the page of [context], with [result], when an answer has arrived.
///
/// Not simply `Navigator.pop`, which closes whatever is on top: after
/// „Zurück“ this page can already be closing (then there is nothing left to
/// do), and after a tap on a reminder the occurrence can lie on top of it
/// (then it stays).
void closePage<T>(BuildContext context, [T? result]) {
  final page = ModalRoute.of(context);
  if (page == null || !page.isActive) return;
  final navigator = Navigator.of(context);
  if (page.isCurrent) {
    navigator.pop(result);
  } else {
    navigator.removeRoute(page, result);
  }
}

/// Whether the page (sheet, dialog) of [context] is still open. `false` from
/// the moment it closes: it is there until its animation is over, but the
/// user has left it. [context] must still be mounted.
bool isPageOpen(BuildContext context) => ModalRoute.isActiveOf(context) ?? true;

/// The title of an app bar with a fixed text: smaller instead of cut off
/// with „…“ if it does not fit next to the buttons. A title with a name in it
/// (entry, series, routine) can be too long for that and is a plain [Text].
class FixedTitle extends StatelessWidget {
  const FixedTitle(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) =>
      FittedBox(fit: BoxFit.scaleDown, child: Text(text));
}

/// Icon size of the large buttons in the app bars: „Einstellungen“ on the
/// „Bereiche“ screen and „Übersicht“ in a module (normal icons: 24). Large
/// and clearly visible on purpose (wish of Prof. Pree).
const largeButtonIconSize = 36.0;

/// Height of those buttons: the icon plus 8 on each side, as with
/// `IconButton.filledTonal`.
const largeButtonHeight = largeButtonIconSize + 16;

/// Height of an app bar with such a button (normal: 56), so that it fits
/// with some room.
const largeButtonToolbarHeight = 72.0;

/// App bar of a module's pages: „Übersicht“ on the left, then [title], in
/// the light module color (primaryContainer) with its text color, which
/// keeps a contrast of at least 4.5:1.
AppBar moduleAppBar(
  BuildContext context, {
  required String title,
  List<Widget>? actions,
  PreferredSizeWidget? bottom,
}) => AppBar(
  backgroundColor: Theme.of(context).colorScheme.primaryContainer,
  foregroundColor: Theme.of(context).colorScheme.onPrimaryContainer,
  leading: const ModulesButton(),
  leadingWidth: ModulesButton.leadingWidth,
  // Less than the usual 16, so that the title still fits next to the button
  // and the actions (on the emulator with the mock badge too).
  titleSpacing: 6,
  toolbarHeight: largeButtonToolbarHeight,
  title: FixedTitle(title),
  actions: actions,
  bottom: bottom,
);

/// Button on the left in a module's app bar: an arrow with the text
/// „Übersicht“, back to the „Bereiche“ screen. As large as the settings
/// button there. Swiping is not used for going back: it changes the tabs.
class ModulesButton extends StatelessWidget {
  const ModulesButton({super.key});

  /// Width for `AppBar.leadingWidth`: the button plus its margin.
  static const leadingWidth = 138.0;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 6),
      child: Align(
        alignment: Alignment.centerLeft,
        // Large text: smaller instead of cut off.
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: FilledButton.tonalIcon(
            style: FilledButton.styleFrom(
              minimumSize: const Size(0, largeButtonHeight),
              padding: const EdgeInsets.fromLTRB(6, 8, 12, 8),
              textStyle: Theme.of(context).textTheme.titleMedium,
            ),
            icon: const Icon(Icons.arrow_back, size: largeButtonIconSize),
            label: Text(context.l10n.navHome),
            onPressed: () => Navigator.of(context).maybePop(),
          ),
        ),
      ),
    );
  }
}
