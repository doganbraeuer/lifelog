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
Future<T?> openPage<T>(BuildContext context, Widget page) {
  final navigator = Navigator.of(context);
  final themes = InheritedTheme.capture(from: context, to: navigator.context);
  return navigator.push(
    MaterialPageRoute<T>(builder: (_) => themes.wrap(page)),
  );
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
  title: Text(title),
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
