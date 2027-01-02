import 'dart:isolate';
import 'dart:ui';

import 'package:flutter/material.dart';

import 'api/api_client.dart';
import 'api/api_client_factory.dart';
import 'l10n/app_language.dart';
import 'l10n/app_localizations.dart';
import 'module/kinds_loader.dart';
import 'module/module_catalog.dart';
import 'platform/device_time_zone.dart';
import 'platform/file_chooser.dart';
import 'platform/reminders.dart';
import 'platform/voice_recorder.dart';
import 'reminders/reminder_action.dart';
import 'reminders/routine_sync.dart';
import 'screens/change_password_screen.dart';
import 'screens/consent_screen.dart';
import 'screens/login_screen.dart';
import 'screens/modules_screen.dart';
import 'session/local_data.dart';
import 'session/session_controller.dart';
import 'session/session_store.dart';
import 'settings/display_settings.dart';
import 'uploads/queue_storage.dart';
import 'uploads/upload_queue.dart';
import 'widgets/error_view.dart';

Future<void> main() async {
  // The display settings (language, icon size) are read before the first
  // frame, so that the app never shows the wrong language for a moment.
  // Reading the file needs the binding (path_provider).
  WidgetsFlutterBinding.ensureInitialized();
  final displaySettings = DisplaySettings(FileDisplaySettingsStore());
  await displaySettings.load();
  // Every request carries the language the app shows right now.
  final api = createApiClient(
    language: () => currentAppLocale(displaySettings).toLanguageTag(),
  );
  runApp(
    LifelogApp(
      api: api,
      fileChooser: PluginFileChooser(),
      voiceRecorder: PluginVoiceRecorder(),
      catalog: ModuleCatalog.defaults(),
      kindsStore: FileKindsStore(),
      sessionStore: SecureSessionStore(),
      localData: PluginLocalData(),
      deviceTimeZone: PluginDeviceTimeZone(),
      reminders: PluginReminders(
        texts: () => appLocalizationsFor(currentAppLocale(displaySettings)),
        backgroundButtons: reminderButtonInBackground,
        // Sending in the background needs the real backend; the mock lives
        // only in this isolate's memory.
        answersInBackground: !api.isMock,
      ),
      queueStorage: FileQueueStorage(),
      displaySettings: displaySettings,
    ),
  );
}

class LifelogApp extends StatefulWidget {
  const LifelogApp({
    super.key,
    required this.api,
    required this.fileChooser,
    required this.voiceRecorder,
    required this.catalog,
    required this.kindsStore,
    required this.sessionStore,
    required this.localData,
    required this.deviceTimeZone,
    required this.reminders,
    required this.queueStorage,
    required this.displaySettings,
    this.clock,
  });

  /// Every backend call goes through this client (mock or HTTP).
  final ApiClient api;

  /// Camera, gallery and PDF picker. A fake in tests.
  final FileChooser fileChooser;

  /// Microphone for spoken notes. A fake in tests.
  final VoiceRecorder voiceRecorder;

  /// The modules with their types; the backend's kinds replace the types
  /// ([KindsLoader]). Tests may pass their own catalog.
  final ModuleCatalog catalog;

  /// Where the last answer of `GET /kinds` is kept. In memory in tests.
  final KindsStore kindsStore;

  /// Where the token is kept between starts. A fake in tests.
  final SessionStore sessionStore;

  /// Temporary files and image cache, deleted on logout. A fake in tests.
  final LocalData localData;

  /// The phone's IANA time zone, sent to the backend for routines. A fake
  /// in tests.
  final DeviceTimeZone deviceTimeZone;

  /// Local reminders of routines. A fake in tests.
  final Reminders reminders;

  /// Copies and list of the upload queue. In memory in tests.
  final QueueStorage queueStorage;

  /// „Symbolgröße“ and „Sprache“ of this device (they stay after logout),
  /// already loaded, so that the first frame uses them. The caller owns
  /// them; in tests they come from memory.
  final DisplaySettings displaySettings;

  /// "Now" for planning reminders; the phone's clock if `null`. Tests pass
  /// the mock's clock.
  final DateTime Function()? clock;

  @override
  State<LifelogApp> createState() => _LifelogAppState();
}

class _LifelogAppState extends State<LifelogApp> with WidgetsBindingObserver {
  late final _session = SessionController(
    api: widget.api,
    store: widget.sessionStore,
    localData: widget.localData,
  );

  late final _sync = RoutineSync(
    session: _session,
    deviceTimeZone: widget.deviceTimeZone,
    reminders: widget.reminders,
    texts: () => appLocalizationsFor(currentAppLocale(_display)),
    modules: widget.catalog.activeIds,
    clock: widget.clock,
  );

  /// The kinds of entries from the backend; they stay after logout.
  late final _kinds = KindsLoader(
    store: widget.kindsStore,
    api: _session.api,
    modules: widget.catalog.activeIds,
    language: () => currentAppLocale(_display).toLanguageTag(),
    clock: widget.clock,
  );

  /// The modules with the kinds of the backend.
  late var _catalog = widget.catalog;

  /// Display preferences of this device; they stay after logout.
  late final _display = widget.displaySettings;

  /// What the MaterialApp listens to; created once, not in every build.
  late final _sessionOrDisplay = Listenable.merge([_session, _display]);

  /// The files chosen for uploading, sent one after another while the
  /// session is ready.
  late final _queue = UploadQueue(
    storage: widget.queueStorage,
    api: _session.api,
  );

  /// Back in the foreground: the time zone may have changed (travel), the
  /// day may be a new one, and a reminder button may have logged something.
  late final _lifecycle = AppLifecycleListener(onResume: _refreshIfReady);

  var _wasReady = false;

  /// The language the app uses, to notice when it changes.
  late Locale _locale;

  @override
  void initState() {
    super.initState();
    _locale = currentAppLocale(_display);
    _display.addListener(_checkLanguage);
    _kinds.addListener(
      () => setState(() {
        _catalog = widget.catalog.withKinds(_kinds.answers);
      }),
    );
    _kinds.load();
    WidgetsBinding.instance.addObserver(this);
    _session.addListener(_sessionChanged);
    _lifecycle; // create it
    _initReminders();
    _session.start();
  }

  /// Taps on reminders go to the sync; the one that started the app too.
  /// A reminder button that logged in the background (another isolate)
  /// reports it through a named port, so that the screens reload.
  Future<void> _initReminders() async {
    try {
      IsolateNameServer.removePortNameMapping(reminderPortName);
      IsolateNameServer.registerPortWithName(
        _backgroundLogs.sendPort,
        reminderPortName,
      );
      _backgroundLogs.listen((_) => _sync.changed());
      String? reported;
      await widget.reminders.initialize(
        onTap: (tap) {
          reported = tap.key;
          _sync.handleTap(tap);
        },
      );
      // If Android had ended the app but kept it in its list of open apps,
      // the plugin reports the tap twice, always through onTap first.
      final tap = await widget.reminders.launchTap();
      if (tap != null && tap.key != reported && mounted) _sync.handleTap(tap);
    } on Exception {
      // Without reminders the app works as before.
    }
  }

  final _backgroundLogs = ReceivePort();

  @override
  void dispose() {
    IsolateNameServer.removePortNameMapping(reminderPortName);
    _backgroundLogs.close();
    _lifecycle.dispose();
    WidgetsBinding.instance.removeObserver(this);
    _display.removeListener(_checkLanguage);
    _session.removeListener(_sessionChanged);
    _kinds.dispose();
    _session.dispose();
    _sync.dispose();
    _queue.dispose();
    // _display belongs to the caller (main or the test).
    super.dispose();
  }

  /// At the start of every session (also after a login or the consent) the
  /// sync runs and the kinds are asked for. When a session ends (logout,
  /// 401, …) or the app starts without one, every reminder is removed: none
  /// of a previous user stays on the phone.
  ///
  /// The upload queue sends only while the session is ready. Signed out
  /// (logout, 401, expired, or a start without a session) deletes it with
  /// its copies; its `userId` guards the case that the app was ended in
  /// between. Other phases (offline, new password) only stop it.
  void _sessionChanged() {
    final phase = _session.phase;
    final ready = phase == SessionPhase.ready;
    if (ready && !_wasReady) {
      _sync.refresh();
      _kinds.ask();
      if (_session.user case final user?) _queue.start(user.id);
    }
    if (!ready && (_wasReady || phase == SessionPhase.signedOut)) {
      _sync.clear();
    }
    if (phase == SessionPhase.signedOut) {
      _queue.clear();
    } else if (!ready) {
      _queue.suspend();
    }
    _wasReady = ready;
  }

  void _refreshIfReady() {
    if (_session.phase != SessionPhase.ready) return;
    _sync.refresh();
    _kinds.askIfDue();
    // A pause (no connection, daily limit) gets another try.
    _queue.resume();
  }

  /// The phone's languages changed, which counts for „Wie am Handy“.
  @override
  void didChangeLocales(List<Locale>? locales) => _checkLanguage();

  /// The phone keeps the text of every planned reminder, so a new language
  /// needs a new plan, and the names of the kinds come in the new language.
  /// Other display settings (the icon size) change neither.
  void _checkLanguage() {
    final locale = currentAppLocale(_display);
    if (locale == _locale) return;
    _locale = locale;
    // Without a session nothing is planned; its start plans anyway.
    _sync.refresh();
    if (_session.phase == SessionPhase.ready) _kinds.ask();
  }

  /// The screen for the current state of the session.
  Widget _home() => switch (_session.phase) {
    SessionPhase.loading => const Scaffold(
      body: Center(child: CircularProgressIndicator()),
    ),
    SessionPhase.offline => Scaffold(
      appBar: AppBar(title: const Text('Lifelog')),
      body: ErrorView(error: _session.error!, onRetry: _session.retry),
    ),
    SessionPhase.signedOut => const LoginScreen(),
    SessionPhase.mustChangePassword => const ChangePasswordScreen(
      mandatory: true,
    ),
    SessionPhase.needsConsent => const ConsentScreen(),
    SessionPhase.ready => ModulesScreen(
      api: _session.api,
      fileChooser: widget.fileChooser,
      voiceRecorder: widget.voiceRecorder,
      queue: _queue,
    ),
  };

  @override
  Widget build(BuildContext context) {
    // Catalog, display settings, session and routine sync sit above the
    // MaterialApp, so that every page and every dialog finds them with
    // ModuleCatalog.of, DisplaySettingsScope.maybeOf, SessionScope.of and
    // RoutineSyncScope.maybeOf. The display settings stay when the
    // session ends.
    return ModuleCatalogScope(
      catalog: _catalog,
      child: DisplaySettingsScope(
        settings: _display,
        child: SessionScope(
          controller: _session,
          child: RoutineSyncScope(
            sync: _sync,
            // Rebuilt when the session or the display settings change (a
            // new language applies at once).
            child: ListenableBuilder(
              listenable: _sessionOrDisplay,
              builder: (context, _) => MaterialApp(
                // A new key after logout or an ended session: the navigator is
                // rebuilt, every open page closes and no data of the previous
                // session stays in memory. A new language keeps the key, so
                // open pages stay open.
                key: ValueKey(_session.generation),
                title: 'Lifelog',
                // Neutral base scheme for the „Bereiche“ screen. Every module
                // gets its own scheme from its color when it is opened.
                theme: ThemeData(colorSchemeSeed: Colors.blueGrey),
                // The app's texts (lib/l10n) and the built-in texts of the
                // Material widgets (date picker, „Zurück“) in every shipped
                // language.
                localizationsDelegates: AppLocalizations.localizationsDelegates,
                supportedLocales: AppLocalizations.supportedLocales,
                // The language chosen under „Sprache“; null: the phone's.
                locale: shippedLocale(_display.language),
                // Only the phone's languages here, never the chosen one:
                // without `locale` Flutter keeps this result until the
                // phone's languages change, so after „Wie am Handy“ a chosen
                // language read here would stay. With `locale` set, Flutter
                // passes [locale] and gets exactly it back.
                localeListResolutionCallback: (locales, _) =>
                    resolveAppLocale(null, locales ?? const []),
                home: _home(),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
