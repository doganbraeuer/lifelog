import 'package:flutter/material.dart';

import '../l10n/l10n.dart';
import '../platform/reminders.dart';
import 'routine_actions.dart';

/// Why reminders or alarms do not come as they should, with one large
/// button that helps: in the routines list and in the routine's form.
class ReminderNotice extends StatelessWidget {
  const ReminderNotice({
    super.key,
    required this.icon,
    required this.text,
    required this.action,
    required this.onPressed,
  });

  /// What keeps an alarm from ringing, or `null` if it may ring.
  static ReminderNotice? forAlarm(
    AppLocalizations l,
    AlarmState? state, {
    Key? key,
    required VoidCallback? onAllow,
    required VoidCallback? onOpenSettings,
  }) => switch (state) {
    AlarmState.notAllowed => ReminderNotice(
      key: key,
      icon: Icons.alarm_off,
      text: l.alarmNotAllowed,
      action: l.alarmAllow,
      onPressed: onAllow,
    ),
    AlarmState.channelOff => ReminderNotice(
      key: key,
      icon: Icons.alarm_off,
      text: l.alarmChannelOff,
      action: l.alarmOpenSettings,
      onPressed: onOpenSettings,
    ),
    AlarmState.ready || null => null,
  };

  final IconData icon;
  final String text;
  final String action;

  /// `null`: the button is disabled.
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      margin: EdgeInsets.zero,
      color: theme.colorScheme.secondaryContainer,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon),
                const SizedBox(width: 12),
                Expanded(child: Text(text, style: theme.textTheme.bodyLarge)),
              ],
            ),
            const SizedBox(height: 12),
            // Not tonal: that is the color of the card.
            FilledButton(
              style: FilledButton.styleFrom(
                minimumSize: largeButtonSize,
                textStyle: theme.textTheme.titleMedium,
              ),
              onPressed: onPressed,
              child: Text(action),
            ),
          ],
        ),
      ),
    );
  }
}
