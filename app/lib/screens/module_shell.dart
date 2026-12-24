import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../api/api_client.dart';
import '../l10n/l10n.dart';
import '../model/entry.dart';
import '../module/module_definition.dart';
import '../platform/file_chooser.dart';
import '../platform/voice_recorder.dart';
import '../reminders/routine_sync.dart';
import '../uploads/upload_queue.dart';
import '../widgets/motion.dart';
import '../widgets/navigation.dart';
import 'entry_screen.dart';
import 'question_screen.dart';
import 'routines_screen.dart';
import 'series_screen.dart';
import 'upload_screen.dart';
import 'timeline_screen.dart';

/// The pages of a module, in the order of the navigation bar.
enum ModulePage { timeline, routines, upload, questions, series }

/// Shell of a module with the navigation bar at the bottom (timeline,
/// routines, upload, questions, values over time). All modules use this shell; the „Bereiche“
/// screen sets the color scheme when opening it.
///
/// The four pages sit in a `PageView` (swipe or navigation bar) and stay
/// alive, so that their state is kept. Routines are a view of their own
/// next to the timeline (docs/API.md 3.16).
class ModuleShell extends StatefulWidget {
  const ModuleShell({
    super.key,
    required this.module,
    required this.api,
    required this.fileChooser,
    required this.voiceRecorder,
    required this.queue,
    this.initialPage = ModulePage.timeline,
  });

  final ModuleDefinition module;
  final ApiClient api;
  final FileChooser fileChooser;
  final VoiceRecorder voiceRecorder;

  /// The upload queue of the session; „Hochladen“ fills it.
  final UploadQueue queue;

  /// The page it opens on: [ModulePage.routines] after a tap on a reminder.
  final ModulePage initialPage;

  @override
  State<ModuleShell> createState() => _ModuleShellState();
}

class _ModuleShellState extends State<ModuleShell> {
  /// Page that is selected in the navigation bar.
  late var _index = widget.initialPage.index;

  late final _pages = PageController(initialPage: widget.initialPage.index);

  RoutineSync? _sync;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final sync = RoutineSyncScope.maybeOf(context);
    if (sync != _sync) {
      _sync?.pendingTap.removeListener(_reminderTapped);
      _sync?.moduleClosed(widget.module.id);
      _sync = sync;
      sync?.pendingTap.addListener(_reminderTapped);
      sync?.moduleOpened(widget.module.id);
    }
  }

  /// A tap on a reminder of this module while it is open: closes what lies
  /// on top of it (e.g. an entry) and goes to the tab „Routinen“, which
  /// shows the occurrence. An open dialog, sheet or routine form stays, also
  /// a page that is saving, and the pages below it with it.
  void _reminderTapped() {
    final tap = _sync?.pendingTap.value;
    if (tap == null || tap.module != widget.module.id || !mounted) return;
    closePagesAbove(context);
    _showPage(ModulePage.routines.index, haptics: false);
  }

  /// Target while animating after a tap in the navigation bar. When jumping
  /// from page 0 to 2 the PageView also reports page 1 on the way; without
  /// this lock the bar would briefly show „Hochladen“.
  int? _animatingTo;

  /// Access to the timeline, to reload it and to open entries. Works even
  /// when another page is visible right now, because all pages stay alive
  /// (see [_KeepAlivePage]).
  final _timeline = GlobalKey<TimelineScreenState>();

  /// Access to „Werte“, to reload it after an upload or a correction.
  final _series = GlobalKey<SeriesScreenState>();

  /// Nothing loads any more once the module was closed.
  void _entriesChanged() {
    if (mounted && isPageOpen(context)) _series.currentState?.markStale();
  }

  @override
  void initState() {
    super.initState();
    widget.queue.onLegacySingleUpload = _legacySingleUpload;
  }

  @override
  void dispose() {
    _sync?.pendingTap.removeListener(_reminderTapped);
    _sync?.moduleClosed(widget.module.id);
    if (widget.queue.onLegacySingleUpload == _legacySingleUpload) {
      widget.queue.onLegacySingleUpload = null;
    }
    _pages.dispose();
    super.dispose();
  }

  /// Fallback A: an older backend read the only file of the batch at once
  /// and nobody would ask to check it, so it opens for review as before.
  /// Only in the module it was sent from.
  void _legacySingleUpload(String entryId, String module) {
    if (module != widget.module.id || !mounted) return;
    _timeline.currentState?.reload(toTop: true);
    _openEntry(entryId, review: true);
  }

  /// Tap in the navigation bar: switch the bar at once, the page animates
  /// after it. [haptics]: short tap feedback, only when the user switches
  /// themselves (not on the automatic switch after an upload).
  Future<void> _showPage(int index, {bool haptics = true}) async {
    if (index == _index && _animatingTo == null) return;
    _dropFocus();
    if (haptics && index != _index) HapticFeedback.selectionClick();
    setState(() => _index = index);
    if (motionDisabled(context)) {
      // Jump directly without animation (a duration of 0 is not allowed when
      // scrolling).
      _pages.jumpToPage(index);
      return;
    }
    _animatingTo = index;
    await _pages.animateToPage(
      index,
      duration: Durations.medium2,
      curve: Easing.emphasizedDecelerate,
    );
    if (_animatingTo == index) _animatingTo = null;
  }

  /// Page change by swiping (or at the end of an animation).
  void _pageChanged(int index) {
    if (_animatingTo != null && index != _animatingTo) return;
    if (index != _index) {
      _dropFocus();
      HapticFeedback.selectionClick();
      setState(() => _index = index);
    }
  }

  /// Takes the focus away from a text field on the page being left.
  ///
  /// All pages stay alive, so their text fields keep their focus when the
  /// page is hidden. When a route on top (e.g. an entry) is closed, Flutter
  /// gives the focus back to that field, and its keyboard would then cover
  /// the navigation bar of another page.
  void _dropFocus() => FocusManager.instance.primaryFocus?.unfocus();

  /// Switches to the timeline and opens the entry there. That way „Zurück“
  /// (back) leads from the entry into the (reloaded) timeline.
  void _openEntry(String entryId, {bool review = false}) {
    _dropFocus();
    _showPage(ModulePage.timeline.index, haptics: false);
    _timeline.currentState?.openEntry(entryId, review: review);
  }

  void _uploaded(Entry entry) {
    // The timeline starts at the top, so that the new entry is visible.
    _timeline.currentState?.reload(toTop: true);
    _entriesChanged();
    // Opens for review: „Speichern“ or „Verwerfen“ (wish of 16.11.).
    _openEntry(entry.id, review: true);
  }

  /// Opens an entry on top of the current page without switching to the
  /// timeline. That way „Zurück“ leads back e.g. to the answer to a question.
  /// Timeline and „Werte“ load again when the entry is closed, and once more
  /// after an answer that comes later.
  Future<void> _openEntryOnTop(String entryId) async {
    _dropFocus();
    var changed = false;
    void loadLists() {
      _timeline.currentState?.reload();
      if (changed) _entriesChanged();
      changed = false;
    }

    await openPage<void>(
      context,
      EntryScreen(
        api: widget.api,
        entryId: entryId,
        onChanged: () => changed = true,
        onLateAnswer: (message) {
          if (!mounted || !isPageOpen(context)) return;
          ScaffoldMessenger.of(context)
              .showSnackBar(SnackBar(content: Text(message)));
          loadLists();
        },
      ),
    );
    if (mounted) loadLists();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Scaffold(
      // Swiping left or right changes the page.
      body: PageView(
        controller: _pages,
        onPageChanged: _pageChanged,
        // In the order of ModulePage.
        children: [
          _KeepAlivePage(
            child: TimelineScreen(
              key: _timeline,
              api: widget.api,
              moduleId: widget.module.id,
              // Reloads after each file the queue sent.
              queue: widget.queue,
              onEntriesChanged: _entriesChanged,
              onUpload: () => _showPage(ModulePage.upload.index),
            ),
          ),
          _KeepAlivePage(
            child: RoutinesScreen(api: widget.api, moduleId: widget.module.id),
          ),
          _KeepAlivePage(
            child: UploadScreen(
              api: widget.api,
              fileChooser: widget.fileChooser,
              voiceRecorder: widget.voiceRecorder,
              queue: widget.queue,
              moduleId: widget.module.id,
              uploaded: _uploaded,
              openEntry: _openEntry,
              showTimeline: () {
                _timeline.currentState?.reload(toTop: true);
                _showPage(ModulePage.timeline.index);
              },
            ),
          ),
          _KeepAlivePage(
            child: QuestionScreen(
              api: widget.api,
              moduleId: widget.module.id,
              openEntry: _openEntryOnTop,
            ),
          ),
          _KeepAlivePage(
            child: SeriesScreen(
              key: _series,
              visible: _index == ModulePage.series.index,
              api: widget.api,
              moduleId: widget.module.id,
              openEntry: _openEntryOnTop,
            ),
          ),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: _showPage,
        destinations: [
          NavigationDestination(
            icon: const Icon(Icons.timeline_outlined),
            selectedIcon: const Icon(Icons.timeline),
            label: l10n.navTimeline,
          ),
          NavigationDestination(
            icon: const Icon(Icons.alarm_outlined),
            selectedIcon: const Icon(Icons.alarm),
            label: l10n.navRoutines,
          ),
          NavigationDestination(
            icon: const Icon(Icons.upload_file_outlined),
            selectedIcon: const Icon(Icons.upload_file),
            label: l10n.navUploadTab,
          ),
          NavigationDestination(
            icon: const Icon(Icons.question_answer_outlined),
            selectedIcon: const Icon(Icons.question_answer),
            label: l10n.navAsk,
          ),
          NavigationDestination(
            icon: const Icon(Icons.show_chart_outlined),
            selectedIcon: const Icon(Icons.show_chart),
            label: l10n.navSeries,
          ),
        ],
      ),
    );
  }
}

/// Keeps a page of the PageView alive, even when it is not visible.
///
/// Without it the PageView would dispose of invisible pages: sorting,
/// scroll position, chosen file, running upload and last answer would be
/// lost, and `_timeline.currentState` would be `null`.
class _KeepAlivePage extends StatefulWidget {
  const _KeepAlivePage({required this.child});

  final Widget child;

  @override
  State<_KeepAlivePage> createState() => _KeepAlivePageState();
}

class _KeepAlivePageState extends State<_KeepAlivePage>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context); // Required by the mixin: reports "keep alive".
    return widget.child;
  }
}
