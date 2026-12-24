import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../api/api_exception.dart';
import '../l10n/app_language.dart';
import '../l10n/error_texts.dart';
import '../l10n/l10n.dart';
import '../model/entry.dart';
import '../reminders/routine_sync.dart';
import '../session/session_controller.dart';
import '../settings/display_settings.dart';
import '../widgets/navigation.dart';
import '../widgets/status_icon.dart';
import 'change_password_screen.dart';
import 'consent_screen.dart';

/// Maximum length of the display name in Unicode characters (3.13).
const maxDisplayNameLength = 50;

/// „Einstellungen“: who is logged in, display name, password, privacy
/// notice, icon size, language and logout. Opened with the large icon on
/// the „Bereiche“ screen.
class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  Future<void> _editDisplayName(BuildContext context) async {
    final session = SessionScope.of(context);
    final changed = await showDialog<bool>(
      context: context,
      builder: (_) => _DisplayNameDialog(
        initial: session.user?.displayName ?? '',
        save: session.updateDisplayName,
      ),
    );
    if (changed == true && context.mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(context.l10n.settingsNameChanged)));
    }
  }

  Future<void> _logout(BuildContext context) async {
    final session = SessionScope.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(context.l10n.settingsLogoutTitle),
        content: Text(context.l10n.settingsLogoutMessage),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(context.l10n.commonCancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(context.l10n.commonLogOut),
          ),
        ],
      ),
    );
    // The session closes every page and shows the login.
    if (confirmed == true) await session.logout();
  }

  @override
  Widget build(BuildContext context) {
    final session = SessionScope.of(context);
    final user = session.user;
    final l10n = context.l10n;
    final textTheme = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: FixedTitle(l10n.settingsTitle)),
      body: ListView(
        children: [
          if (user != null)
            ListTile(
              leading: const Icon(Icons.account_circle_outlined, size: 40),
              title: Text(
                l10n.settingsLoggedInAs(user.displayName, user.username),
                style: textTheme.titleMedium,
              ),
            ),
          const Divider(),
          ListTile(
            leading: const Icon(Icons.badge_outlined),
            title: Text(l10n.settingsChangeName),
            onTap: () => _editDisplayName(context),
          ),
          ListTile(
            leading: const Icon(Icons.password),
            title: Text(l10n.passwordChangeTitle),
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute<void>(
                builder: (_) => const ChangePasswordScreen(mandatory: false),
              ),
            ),
          ),
          ListTile(
            leading: const Icon(Icons.privacy_tip_outlined),
            title: Text(l10n.consentPrivacyNotice),
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute<void>(
                builder: (_) => const ConsentScreen(readOnly: true),
              ),
            ),
          ),
          if (DisplaySettingsScope.maybeOf(context) case final display?) ...[
            const Divider(),
            _IconSizeSetting(display: display),
            const Divider(),
            _LanguageSetting(display: display),
          ],
          // Debug builds only: a reminder at once instead of waiting for
          // the approximate one (for trying it out and the demonstration).
          if (kDebugMode && RoutineSyncScope.maybeOf(context) != null)
            ListTile(
              leading: const Icon(Icons.notifications_active_outlined),
              title: Text(l10n.settingsShowNextReminder),
              subtitle: Text(l10n.settingsDebugOnly),
              onTap: () async {
                final messenger = ScaffoldMessenger.of(context);
                String? notice;
                try {
                  final shown = await RoutineSyncScope.maybeOf(context)!
                      .showNextNow();
                  if (!shown) notice = l10n.settingsNoReminderLeft;
                } on ApiException catch (e) {
                  notice = errorText(l10n, e);
                }
                if (notice != null) {
                  messenger.showSnackBar(SnackBar(content: Text(notice)));
                }
              },
            ),
          const Divider(),
          ListTile(
            leading: const Icon(Icons.logout),
            title: Text(l10n.commonLogOut),
            onTap: () => _logout(context),
          ),
        ],
      ),
    );
  }
}

/// „Symbolgröße“: Normal, Groß or Sehr groß for the status icons, with a
/// still preview of the four icons. Applies at once and stays on this
/// device, also after logout.
class _IconSizeSetting extends StatelessWidget {
  const _IconSizeSetting({required this.display});

  final DisplaySettings display;

  /// An entry in each of the four states, only for the preview.
  static final _samples = [
    _sample(EntryStatus.processing),
    _sample(EntryStatus.failed),
    _sample(EntryStatus.ready, needsReview: true),
    _sample(EntryStatus.ready),
  ];

  static EntrySummary _sample(EntryStatus status, {bool needsReview = false}) =>
      EntrySummary(
        id: 'preview-${status.name}-$needsReview',
        module: 'health',
        type: null,
        documentDate: null,
        importedAt: DateTime.utc(2026),
        issuer: null,
        status: status,
        statusKnown: true,
        needsReview: needsReview,
      );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ListTile(
          leading: const Icon(Icons.format_size),
          title: Text(context.l10n.settingsIconSizeTitle),
          subtitle: Text(context.l10n.settingsIconSizeSubtitle),
        ),
        Padding(
          key: const Key('iconSizePreview'),
          padding: const EdgeInsets.fromLTRB(72, 4, 16, 8),
          child: Wrap(
            spacing: 20,
            runSpacing: 12,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              for (final entry in _samples)
                Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // The text below says the same.
                    ExcludeSemantics(
                      child: EntryStatusIcon(entry: entry, still: true),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      EntryStatusKind.of(entry)!.label(context.l10n),
                      style: theme.textTheme.bodySmall,
                    ),
                  ],
                ),
            ],
          ),
        ),
        RadioGroup<IconSize>(
          groupValue: display.iconSize,
          onChanged: (size) {
            if (size != null) display.setIconSize(size);
          },
          child: Column(
            children: [
              for (final size in IconSize.values)
                RadioListTile<IconSize>(
                  key: ValueKey('iconSize-${size.name}'),
                  value: size,
                  title: Text(size.label(context.l10n)),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

/// „Sprache“: „Wie am Handy“ (the default) and every shipped language, each
/// named in itself; a language no native speaker has reviewed yet is marked
/// „(Entwurf)“. The list comes from the .arb files, so a new language
/// appears without a change here. Applies at once and stays on this device,
/// also after logout.
class _LanguageSetting extends StatelessWidget {
  const _LanguageSetting({required this.display});

  final DisplaySettings display;

  /// The value of „Wie am Handy“ in the radio group (`null` would mean
  /// „nothing chosen“).
  static const _system = 'system';

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final phone = resolveAppLocale(
      null,
      WidgetsBinding.instance.platformDispatcher.locales,
    );
    final languages = [
      for (final locale in AppLocalizations.supportedLocales)
        (
          tag: locale.toLanguageTag(),
          name: appLocalizationsFor(locale).languageNativeName,
        ),
    ]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ListTile(
          leading: const Icon(Icons.language),
          title: Text(l10n.settingsLanguageTitle),
          subtitle: Text(l10n.settingsLanguageSubtitle),
        ),
        RadioGroup<String>(
          // A stored language the app no longer ships counts as „Wie am
          // Handy“, as in resolveAppLocale.
          groupValue:
              shippedLocale(display.language)?.toLanguageTag() ?? _system,
          onChanged: (value) {
            if (value != null) {
              display.setLanguage(value == _system ? null : value);
            }
          },
          child: Column(
            children: [
              RadioListTile<String>(
                key: const ValueKey('language-system'),
                value: _system,
                title: Text(
                  l10n.settingsLanguageSystem(
                    appLocalizationsFor(phone).languageNativeName,
                  ),
                ),
              ),
              for (final language in languages)
                RadioListTile<String>(
                  key: ValueKey('language-${language.tag}'),
                  value: language.tag,
                  title: Text(
                    reviewedLanguages.contains(language.tag)
                        ? language.name
                        : l10n.settingsLanguageDraft(language.name),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Checks a display name as the backend does (3.13): after trimming 1 to 50
/// characters, no control characters. The text for an invalid one is
/// `errorFieldDisplayName`.
bool isValidDisplayName(String name) {
  final trimmed = name.trim();
  final length = trimmed.runes.length;
  return length >= 1 &&
      length <= maxDisplayNameLength &&
      !RegExp(r'\p{Cc}', unicode: true).hasMatch(trimmed);
}

class _DisplayNameDialog extends StatefulWidget {
  const _DisplayNameDialog({required this.initial, required this.save});

  final String initial;
  final Future<void> Function(String) save;

  @override
  State<_DisplayNameDialog> createState() => _DisplayNameDialogState();
}

class _DisplayNameDialogState extends State<_DisplayNameDialog> {
  late final _field = TextEditingController(text: widget.initial);
  var _busy = false;
  String? _error;

  @override
  void dispose() {
    _field.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!isValidDisplayName(_field.text)) {
      setState(() => _error = context.l10n.errorFieldDisplayName);
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.save(_field.text.trim());
      if (mounted) Navigator.pop(context, true);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = errorText(context.l10n, e);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return AlertDialog(
      title: Text(l10n.settingsChangeName),
      content: TextField(
        controller: _field,
        autofocus: true,
        enabled: !_busy,
        textCapitalization: TextCapitalization.words,
        textInputAction: TextInputAction.done,
        onSubmitted: (_) => _submit(),
        decoration: InputDecoration(
          labelText: l10n.settingsNameLabel,
          helperText: l10n.settingsNameHelper(maxDisplayNameLength),
          errorText: _error,
          errorMaxLines: 2,
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.pop(context, false),
          child: Text(l10n.commonCancel),
        ),
        FilledButton(
          onPressed: _busy ? null : _submit,
          child: Text(l10n.commonSave),
        ),
      ],
    );
  }
}
