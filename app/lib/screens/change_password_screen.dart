import 'package:flutter/material.dart';

import '../api/api_exception.dart';
import '../l10n/error_texts.dart';
import '../l10n/l10n.dart';
import '../session/password_rules.dart';
import '../session/session_controller.dart';
import '../widgets/navigation.dart';
import '../widgets/password_field.dart';

/// „Eigenes Passwort festlegen“ after the first login with a start password
/// ([mandatory]), or „Passwort ändern“ from the settings.
///
/// The rules are checked in the app first ([checkNewPassword]); the backend
/// checks again. The passwords live only in the text fields.
class ChangePasswordScreen extends StatefulWidget {
  const ChangePasswordScreen({super.key, required this.mandatory});

  /// `true`: shown by the session instead of the app, with „Abmelden“ as the
  /// only way out. `false`: opened from the settings, closes on success.
  final bool mandatory;

  @override
  State<ChangePasswordScreen> createState() => _ChangePasswordScreenState();
}

class _ChangePasswordScreenState extends State<ChangePasswordScreen> {
  final _current = TextEditingController();
  final _next = TextEditingController();
  final _repeat = TextEditingController();
  var _busy = false;
  String? _error;

  @override
  void dispose() {
    _current.dispose();
    _next.dispose();
    _repeat.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy) return;
    final problem = checkNewPassword(
      current: _current.text,
      next: _next.text,
      repeat: _repeat.text,
    );
    if (problem != null) {
      setState(() => _error = newPasswordProblemText(context.l10n, problem));
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
    });
    // Taken before the await: afterwards this screen may be gone (mandatory
    // case) while the app-wide messenger stays. The same for the message
    // after a successful change (docs/API.md 3.14: all other tokens of the
    // account end).
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    final changed = context.l10n.passwordChanged;
    try {
      await SessionScope.of(context).changePassword(_current.text, _next.text);
      messenger.showSnackBar(SnackBar(content: Text(changed)));
      if (!widget.mandatory && mounted) navigator.pop();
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
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: FixedTitle(
          widget.mandatory
              ? l10n.passwordChooseTitle
              : l10n.passwordChangeTitle,
        ),
        automaticallyImplyLeading: !widget.mandatory,
      ),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: AutofillGroup(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (widget.mandatory) ...[
                      Text(
                        l10n.passwordMandatoryIntro,
                        style: theme.textTheme.bodyLarge,
                      ),
                      const SizedBox(height: 24),
                    ],
                    PasswordField(
                      controller: _current,
                      label: l10n.passwordCurrent,
                      enabled: !_busy,
                    ),
                    const SizedBox(height: 16),
                    PasswordField(
                      controller: _next,
                      label: l10n.passwordNew,
                      helper: l10n.passwordNewHelper(
                        minPasswordLength,
                        maxPasswordBytes,
                      ),
                      autofillHints: const [AutofillHints.newPassword],
                      enabled: !_busy,
                    ),
                    const SizedBox(height: 16),
                    PasswordField(
                      controller: _repeat,
                      label: l10n.passwordRepeat,
                      autofillHints: const [AutofillHints.newPassword],
                      textInputAction: TextInputAction.done,
                      onSubmitted: (_) => _submit(),
                      enabled: !_busy,
                    ),
                    if (_error case final error?) ...[
                      const SizedBox(height: 12),
                      Semantics(
                        liveRegion: true,
                        child: Text(
                          error,
                          style: TextStyle(color: colors.error),
                        ),
                      ),
                    ],
                    const SizedBox(height: 24),
                    FilledButton(
                      onPressed: _busy ? null : _submit,
                      style: FilledButton.styleFrom(
                        minimumSize: const Size.fromHeight(48),
                      ),
                      child: _busy
                          ? const SizedBox.square(
                              dimension: 20,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : Text(l10n.passwordSave),
                    ),
                    // Below the button, not in the app bar: there it would
                    // cut the long title on a phone.
                    if (widget.mandatory) ...[
                      const SizedBox(height: 8),
                      TextButton(
                        onPressed: _busy
                            ? null
                            : SessionScope.of(context).logout,
                        child: Text(l10n.commonLogOut),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
