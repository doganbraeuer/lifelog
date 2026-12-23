import 'package:flutter/material.dart';

import '../api/api_client.dart';
import '../l10n/l10n.dart';
import '../module/module_definition.dart';
import '../module/module_catalog.dart';
import '../platform/file_chooser.dart';
import '../platform/voice_recorder.dart';
import '../reminders/routine_sync.dart';
import '../widgets/motion.dart';
import '../widgets/mock_banner.dart';
import '../widgets/navigation.dart';
import '../uploads/upload_queue.dart';
import 'module_shell.dart';
import 'settings_screen.dart';

/// Start screen: one tile per module from the module catalog.
///
/// Active modules open their shell (timeline, upload, questions) in their
/// own color scheme. Inactive ones show „Bald verfügbar“ (coming soon).
/// On the first build the tiles fade in one after another.
class ModulesScreen extends StatefulWidget {
  const ModulesScreen({
    super.key,
    required this.api,
    required this.fileChooser,
    required this.voiceRecorder,
    required this.queue,
  });

  final ApiClient api;
  final FileChooser fileChooser;
  final VoiceRecorder voiceRecorder;

  /// The upload queue of the session, for „Hochladen“.
  final UploadQueue queue;

  @override
  State<ModulesScreen> createState() => _ModulesScreenState();
}

class _ModulesScreenState extends State<ModulesScreen>
    with SingleTickerProviderStateMixin {
  /// One controller for fading in all tiles, staggered with an Interval.
  late final _fadeIn = AnimationController(
    vsync: this,
    duration: Durations.long4,
  );
  var _started = false;

  RoutineSync? _sync;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final sync = RoutineSyncScope.maybeOf(context);
    if (sync != _sync) {
      _sync?.pendingTap.removeListener(_reminderTapped);
      _sync = sync;
      sync?.pendingTap.addListener(_reminderTapped);
      // A tap that started the app waits already.
      WidgetsBinding.instance.addPostFrameCallback((_) => _reminderTapped());
    }
    // Only on the first build; when coming back the state is kept.
    if (_started) return;
    _started = true;
    if (motionDisabled(context)) {
      _fadeIn.value = 1;
    } else {
      _fadeIn.forward();
    }
  }

  @override
  void dispose() {
    _sync?.pendingTap.removeListener(_reminderTapped);
    _fadeIn.dispose();
    super.dispose();
  }

  /// A tap on a reminder: opens the module on the tab „Routinen“, which
  /// then shows the occurrence. If that module is open already, it handles
  /// the tap itself; other pages on top (e.g. the settings) are closed.
  void _reminderTapped() {
    final sync = _sync;
    final tap = sync?.pendingTap.value;
    if (sync == null || tap == null || !mounted) return;
    if (sync.isModuleOpen(tap.module)) return;
    final module = ModuleCatalog.of(context).byId(tap.module);
    if (module == null || !module.active) {
      sync.pendingTap.value = null;
      return;
    }
    final route = ModalRoute.of(context);
    if (route != null && !route.isCurrent) {
      Navigator.of(context).popUntil((r) => r == route);
    }
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => Theme(
          data: moduleTheme(module),
          child: ModuleShell(
            module: module,
            api: widget.api,
            fileChooser: widget.fileChooser,
            voiceRecorder: widget.voiceRecorder,
            queue: widget.queue,
            initialPage: ModulePage.routines,
          ),
        ),
      ),
    );
  }

  /// Active tile: opens the module in its own color scheme. Inactive tile:
  /// just the tile.
  Widget _tile(ModuleDefinition module) {
    if (!module.active) return _ModuleTile(module: module, onOpen: null);
    return _ModuleTile(
      module: module,
      onOpen: () => openPage<void>(
        context,
        Theme(
          data: moduleTheme(module),
          child: ModuleShell(
            module: module,
            api: widget.api,
            fileChooser: widget.fileChooser,
            voiceRecorder: widget.voiceRecorder,
            queue: widget.queue,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final modules = ModuleCatalog.of(context).modules;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Lifelog'),
        // Taller than usual, so that the large settings icon fits.
        toolbarHeight: largeButtonToolbarHeight,
        actions: [
          MockBanner(visible: widget.api.isMock),
          // Large and clearly visible on purpose (wish of Prof. Pree).
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: IconButton.filledTonal(
              key: const ValueKey('settings-button'),
              tooltip: context.l10n.settingsTitle,
              iconSize: largeButtonIconSize,
              icon: const Icon(Icons.settings_outlined),
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute<void>(builder: (_) => const SettingsScreen()),
              ),
            ),
          ),
        ],
      ),
      body: GridView.builder(
        padding: const EdgeInsets.all(16),
        gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
          // Two columns on a phone, more on wide devices. A height instead of
          // an aspect ratio: on narrow screens the tiles would otherwise be
          // too low for their content. Width and height grow with the system
          // font size, so that the texts fit at 1.5 and 2.0 too (at 2.0 one
          // column on a phone, so that „Gesundheit“ is not cut off).
          maxCrossAxisExtent: tileMaxWidth(MediaQuery.textScalerOf(context)),
          mainAxisSpacing: 12,
          crossAxisSpacing: 12,
          mainAxisExtent: tileHeight(MediaQuery.textScalerOf(context)),
        ),
        itemCount: modules.length,
        itemBuilder: (context, i) {
          // Staggered: every tile starts a little later than the previous one.
          final start = (i * 0.12).clamp(0.0, 0.5);
          final animation = CurvedAnimation(
            parent: _fadeIn,
            curve: Interval(
              start,
              start + 0.5,
              curve: Easing.emphasizedDecelerate,
            ),
          );
          return FadeTransition(
            key: ValueKey('fade-in-${modules[i].id}'),
            opacity: animation,
            child: SlideTransition(
              position: Tween(
                begin: const Offset(0, 0.08),
                end: Offset.zero,
              ).animate(animation),
              child: _tile(modules[i]),
            ),
          );
        },
      ),
    );
  }
}

/// Height of a tile on the „Bereiche“ screen: 120 dp that do not grow
/// (padding, icon, gaps) and about 80 dp of text (name, two lines of
/// description, „Bald verfügbar“) that grow with the font size. 200 dp at
/// the normal size.
double tileHeight(TextScaler scaler) => 120 + 80 * (scaler.scale(14) / 14);

/// Widest a tile may get before another column starts: 240 dp at the normal
/// font size, wider with larger text.
double tileMaxWidth(TextScaler scaler) => 240 * (scaler.scale(14) / 14);

class _ModuleTile extends StatefulWidget {
  const _ModuleTile({required this.module, required this.onOpen});

  final ModuleDefinition module;

  /// `null` for inactive modules: the tile does not react.
  final VoidCallback? onOpen;

  @override
  State<_ModuleTile> createState() => _ModuleTileState();
}

class _ModuleTileState extends State<_ModuleTile> {
  /// While the finger rests on the tile: slightly scaled down.
  var _pressed = false;

  @override
  Widget build(BuildContext context) {
    final module = widget.module;
    final name = module.label(context.l10n);
    // Every tile in the colors of its own module.
    final colors = moduleTheme(module).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final active = module.active;
    final foreground = active
        ? colors.onPrimaryContainer
        : colors.onSurfaceVariant.withValues(alpha: 0.6);

    return Semantics(
      button: true,
      enabled: active,
      label: active ? name : context.l10n.modulesComingSoonLabel(name),
      // The InkWell below is excluded together with its tap action.
      onTap: widget.onOpen,
      excludeSemantics: true,
      child: AnimatedScale(
        key: ValueKey('press-${module.id}'),
        scale: _pressed ? 0.97 : 1,
        duration: motionDuration(context, Durations.short2),
        curve: Easing.standard,
        child: Card(
          clipBehavior: Clip.antiAlias,
          color: active ? null : colors.surfaceContainerHigh,
          child: Ink(
            // Active: more module color as a light gradient.
            decoration: active
                ? BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [
                        colors.primaryContainer,
                        colors.secondaryContainer,
                      ],
                    ),
                  )
                : null,
            child: InkWell(
              onTap: widget.onOpen,
              onHighlightChanged: active
                  ? (pressed) => setState(() => _pressed = pressed)
                  : null,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 48,
                      height: 48,
                      decoration: BoxDecoration(
                        color: active
                            ? colors.primary
                            : colors.surfaceContainerHighest,
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        module.icon,
                        size: 28,
                        color: active ? colors.onPrimary : foreground,
                      ),
                    ),
                    const Spacer(),
                    Text(
                      name,
                      style: textTheme.titleMedium?.copyWith(
                        color: foreground,
                        fontWeight: active ? FontWeight.w600 : null,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      module.description(context.l10n),
                      style: textTheme.bodySmall?.copyWith(color: foreground),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    if (!active) ...[
                      const SizedBox(height: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: colors.surfaceContainerHighest,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          context.l10n.modulesComingSoon,
                          // One line, so that the tile does not overflow even with
                          // large text or on narrow devices.
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: textTheme.labelSmall?.copyWith(
                            color: colors.onSurfaceVariant,
                          ),
                        ),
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
