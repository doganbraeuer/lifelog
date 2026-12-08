import 'dart:io' as io;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../api/api_client.dart';
import '../api/api_exception.dart';
import '../l10n/error_texts.dart';
import '../l10n/formats.dart';
import '../l10n/l10n.dart';
import '../model/entry.dart';
import '../model/server_status.dart';
import '../platform/file_chooser.dart';
import '../platform/voice_recorder.dart';
import '../uploads/upload_queue.dart';
import '../widgets/motion.dart';
import '../widgets/file_name_text.dart';
import '../widgets/mock_banner.dart';
import '../widgets/navigation.dart';
import '../widgets/quantity_highlight.dart';
import '../widgets/scan_animation.dart';
import 'voice_note_view.dart';

/// Privacy notice, always at the top of the screen. Matches the consent
/// text (session/consent_text.dart): what goes where, without forbidding
/// real documents, which the consent allows.
const cloudNotice =
    'Dokumente und Sprachnotizen werden zur Auswertung an Google Gemini '
    'gesendet (bezahlte Version). Mehr dazu in der Einwilligung unter '
    'Einstellungen.';

/// From this many files the selection shows how long reading will take.
const longBatch = 50;

/// Take photos, choose images or PDFs and upload them, or enter the
/// document content as text.
///
/// Files: choose (several at once, the camera as often as wanted) → check
/// the selection list → „Hochladen (n)“ puts them into the [UploadQueue],
/// which sends them one after another in the background. The card on top
/// shows „3 von 12 gesendet“; the entries appear in the timeline and are
/// read on the server. The list prevents the wrong file from going to the
/// cloud by accident.
///
/// Text: type, paste or dictate (microphone in the field) → „Importieren“
/// or „Speichern“; the entry opens for review (EntryScreen.review).
class UploadScreen extends StatefulWidget {
  const UploadScreen({
    super.key,
    required this.api,
    required this.fileChooser,
    required this.voiceRecorder,
    required this.queue,
    required this.moduleId,
    required this.uploaded,
    required this.openEntry,
    required this.showTimeline,
  });

  final ApiClient api;
  final FileChooser fileChooser;

  /// Microphone for spoken notes.
  final VoiceRecorder voiceRecorder;

  /// Sends the chosen files.
  final UploadQueue queue;

  /// Module to upload into (field `module` of the upload).
  final String moduleId;

  /// Called with the new entry after a text import.
  final void Function(Entry entry) uploaded;

  /// Opens an existing entry (for a duplicate).
  final void Function(String entryId) openEntry;

  /// „Zur Zeitleiste“ after a batch is sent.
  final VoidCallback showTimeline;

  @override
  State<UploadScreen> createState() => _UploadScreenState();
}

/// A file in the selection list, with its size read once.
class _Selected {
  const _Selected(this.file, this.size);

  final PickedFile file;
  final int size;
}

class _UploadScreenState extends State<UploadScreen> {
  /// The chosen files, not yet in the queue.
  final _selection = <_Selected>[];

  /// A picker is open: every choice button is locked, so two pickers never
  /// run at once.
  var _picking = false;

  /// The gallery scales the chosen images down before it returns, which
  /// takes a while for many photos: „Bilder werden vorbereitet …“.
  var _preparingImages = false;

  ApiException? _error;

  /// A text import is running.
  var _uploading = false;

  /// `true` while the text field for the text import is open.
  var _textMode = false;
  final _text = QuantityHighlightController();

  /// `true` while recording or transcribing a spoken note. Only in the text
  /// screen; the recording replaces the field, its text is kept.
  var _voiceMode = false;

  /// `true` if the text in the field contains a spoken note: it is
  /// unchecked machine output, so the page asks to check it and marks
  /// numbers and units in the field. Kept in the controller, so that the
  /// marks and this flag can never disagree.
  bool get _textFromSpeech => _text.highlightQuantities;
  set _textFromSpeech(bool value) => _text.highlightQuantities = value;

  /// Field `speech` from `/status`; `null` while it is loading. A failed
  /// request counts as `unavailable`.
  SpeechStatus? _speech;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  /// For these errors of a text import a second attempt is worthwhile.
  static const _retryable = {
    ErrorCode.networkError,
    ErrorCode.internalError,
    ErrorCode.extractionFailed,
    ErrorCode.modelUnavailable,
    ErrorCode.unexpectedResponse,
  };

  @override
  void initState() {
    super.initState();
    _retrieveLostFile();
    _loadSpeechStatus();
    // So that „Importieren“ becomes enabled or disabled while typing.
    _text.addListener(() => setState(() {}));
  }

  /// Asks `/status` whether spoken notes work right now (docs/API.md 3.8).
  Future<void> _loadSpeechStatus() async {
    SpeechStatus speech;
    try {
      speech = (await widget.api.getStatus()).speech;
    } on ApiException {
      speech = SpeechStatus.unavailable;
    }
    if (mounted) setState(() => _speech = speech);
  }

  void _checkSpeechAgain() {
    setState(() => _speech = null);
    _loadSpeechStatus();
  }

  Future<void> _retrieveLostFile() async {
    try {
      final file = await widget.fileChooser.retrieveLostFile();
      if (file != null && mounted) await _addToSelection([file]);
    } on PlatformException {
      // Nothing to restore; no reason for a message.
    }
  }

  // -------------------------------------------------------------------------
  // Choosing files
  // -------------------------------------------------------------------------

  Future<void> _takePhoto() => _pick(() async {
    final photo = await widget.fileChooser.takePhoto();
    return [?photo];
  });

  Future<void> _pickImages() =>
      _pick(widget.fileChooser.pickImages, preparing: true);

  Future<void> _pickPdfs() => _pick(widget.fileChooser.pickPdfs);

  /// Runs one picker and adds what it returns to the selection. An empty
  /// list means cancelled. Afterwards (also after an error) everything is
  /// unlocked again.
  Future<void> _pick(
    Future<List<PickedFile>> Function() picker, {
    bool preparing = false,
  }) async {
    if (_picking) return;
    setState(() {
      _picking = true;
      _preparingImages = preparing;
      _error = null;
    });
    try {
      final files = await picker();
      if (mounted && files.isNotEmpty) await _addToSelection(files);
    } on PlatformException catch (e) {
      if (!mounted) return;
      final denied = e.code.contains('access_denied');
      setState(() {
        _error = ApiException(
          code: ErrorCode.pickFailed,
          message: denied
              ? 'Kein Zugriff auf Kamera oder Fotos. Bitte in den '
                    'Einstellungen des Geräts erlauben.'
              : 'Die Auswahl hat nicht geklappt. Bitte noch einmal versuchen.',
          details: {
            'cause': denied ? ErrorCause.accessDenied : ErrorCause.failed,
          },
        );
      });
    } finally {
      if (mounted) {
        setState(() {
          _picking = false;
          _preparingImages = false;
        });
      }
    }
  }

  /// Adds [files] to the selection. Files over 10 MB do not get into it;
  /// a message names them. The backend still checks and reports 413.
  Future<void> _addToSelection(List<PickedFile> files) async {
    final accepted = <_Selected>[];
    final tooLarge = <String>[];
    for (final file in files) {
      final size = await file.length();
      if (size > maxFileSize) {
        tooLarge.add(file.name);
      } else {
        accepted.add(_Selected(file, size));
      }
    }
    if (!mounted) return;
    setState(() {
      _selection.addAll(accepted);
      _textMode = false;
      _error = tooLarge.isEmpty
          ? null
          : ApiException(
              code: ErrorCode.fileTooLarge,
              message: tooLarge.length == 1
                  ? '${tooLarge.single} ist größer als 10 MB und wurde nicht '
                        'übernommen.'
                  : '${tooLarge.length} Dateien sind größer als 10 MB und '
                        'wurden nicht übernommen: ${tooLarge.join(', ')}.',
            );
    });
  }

  void _removeFromSelection(_Selected selected) =>
      setState(() => _selection.remove(selected));

  /// „Auswahl verwerfen“: empties the list. Nothing was copied or sent.
  void _discardSelection() => setState(() {
    _selection.clear();
    _error = null;
  });

  /// „Hochladen (n)“: the selection goes into the queue, which copies and
  /// sends the files one after another.
  void _upload() {
    final files = [for (final selected in _selection) selected.file];
    if (files.isEmpty) return;
    setState(() {
      _selection.clear();
      _error = null;
    });
    HapticFeedback.lightImpact(); // Make it noticeable
    widget.queue.add(files, module: widget.moduleId);
  }

  // -------------------------------------------------------------------------
  // Text import
  // -------------------------------------------------------------------------

  void _openText() => setState(() {
    _textMode = true;
    _textFromSpeech = false;
    _error = null;
  });

  void _cancelText() => setState(() {
    _textMode = false;
    _textFromSpeech = false;
    _text.clear();
    _error = null;
  });

  Future<void> _importText() async {
    final text = _text.text;
    if (text.trim().isEmpty) return;
    // Close the keyboard. Unfocus the field itself, not the scope: a scope
    // would remember the field and give the focus back later.
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _uploading = true;
      _error = null;
    });
    try {
      final entry = await widget.api.importText(text, module: widget.moduleId);
      if (!mounted) return;
      setState(() {
        _uploading = false;
        _textMode = false;
        _textFromSpeech = false;
        _text.clear();
      });
      // The entry opens for review („Speichern“ / „Verwerfen“).
      HapticFeedback.lightImpact(); // Make success noticeable
      widget.uploaded(entry);
    } on ApiException catch (error) {
      if (!mounted) return;
      // The text stays after every error, so that it can be changed
      // (e.g. shortened) or sent again.
      setState(() {
        _uploading = false;
        _error = error;
      });
    }
  }

  // -------------------------------------------------------------------------
  // Spoken note (docs/API.md 3.9)
  // -------------------------------------------------------------------------

  /// Asks for the microphone, then opens the recording view.
  Future<void> _openVoice() async {
    setState(() => _error = null);
    final allowed = await widget.voiceRecorder.requestPermission();
    if (!mounted) return;
    setState(() {
      if (allowed) {
        _voiceMode = true;
      } else {
        _error = const ApiException(
          code: ErrorCode.recordingFailed,
          message:
              'Kein Zugriff auf das Mikrofon. Bitte in den Einstellungen '
              'des Geräts erlauben.',
          details: {'cause': ErrorCause.microphoneDenied},
        );
      }
    });
  }

  /// The backend recognized text: put it into the field at the cursor (or
  /// at the end) for checking. It is only saved when the user confirms
  /// („Speichern“).
  void _showTranscript(String text) {
    _text.value = insertTranscript(_text.value, text);
    setState(() {
      _voiceMode = false;
      _textFromSpeech = true;
      _error = null;
    });
  }

  /// Back to the field with its text unchanged („Abbrechen“, an error).
  void _closeVoice() => setState(() => _voiceMode = false);

  void _showVoiceError(ApiException? error) => setState(() => _error = error);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: moduleAppBar(
        context,
        title: 'Hochladen',
        actions: [MockBanner(visible: widget.api.isMock)],
      ),
      body: Column(
        children: [
          Expanded(
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                const _Notice(),
                const SizedBox(height: 16),
                // The card of the queue: progress, pause or the result.
                ListenableBuilder(
                  listenable: widget.queue,
                  builder: (context, _) => widget.queue.hasBatch
                      ? Padding(
                          padding: const EdgeInsets.only(bottom: 16),
                          child: _QueueCard(
                            queue: widget.queue,
                            openEntry: widget.openEntry,
                            showTimeline: widget.showTimeline,
                          ),
                        )
                      : const SizedBox.shrink(),
                ),
                // The error card appears and disappears softly; the height
                // glides along instead of the content below jumping.
                AnimatedSize(
                  duration: motionDuration(context, Durations.medium2),
                  curve: Easing.emphasizedDecelerate,
                  alignment: Alignment.topCenter,
                  child: FadeThroughSwitcher(
                    child: switch (_error) {
                      final error? => Padding(
                        key: ObjectKey(error),
                        padding: const EdgeInsets.only(bottom: 16),
                        child: _ErrorCard(
                          error: error,
                          openEntry: widget.openEntry,
                        ),
                      ),
                      null => const SizedBox.shrink(key: ValueKey('ok')),
                    },
                  ),
                ),
                // Soft switch between choice, selection and text screen.
                FadeThroughSwitcher(
                  child: switch ((_selection.isNotEmpty, _textMode)) {
                    (true, _) => KeyedSubtree(
                      key: const ValueKey('selection'),
                      child: _selectionList(),
                    ),
                    (false, true) => KeyedSubtree(
                      key: const ValueKey('text'),
                      child: _textInput(),
                    ),
                    (false, false) => KeyedSubtree(
                      key: const ValueKey('choose'),
                      child: _chooserButtons(),
                    ),
                  },
                ),
              ],
            ),
          ),
          // Fixed bar below the list: it does not scroll and sits right above
          // the open keyboard (the shell shrinks the screen). That way the
          // buttons stay reachable even with long text. Hidden while
          // recording, so nothing is saved halfway.
          if (_textMode && _selection.isEmpty && !_uploading && !_voiceMode)
            _textActions(),
        ],
      ),
    );
  }

  Widget _textActions() {
    final error = _error;
    final retry = error != null && _retryable.contains(error.code);
    return Material(
      color: Theme.of(context).colorScheme.surfaceContainer,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          // Both buttons share the width; labels that are too long are
          // shortened instead of overflowing (narrow phones, large text).
          child: Row(
            children: [
              Expanded(
                child: TextButton(
                  onPressed: _cancelText,
                  child: const Text(
                    'Abbrechen',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                flex: 2,
                child: FilledButton.icon(
                  onPressed: _text.text.trim().isEmpty ? null : _importText,
                  icon: Icon(retry ? Icons.refresh : Icons.cloud_upload),
                  label: Text(
                    retry
                        ? 'Erneut versuchen'
                        : _textFromSpeech
                        ? 'Speichern'
                        : 'Importieren',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _chooserButtons() {
    // Locked while a picker is open.
    final locked = _picking;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FilledButton.icon(
          onPressed: locked ? null : _takePhoto,
          icon: const Icon(Icons.photo_camera_outlined),
          label: const Text('Foto aufnehmen'),
        ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          onPressed: locked ? null : _pickImages,
          icon: const Icon(Icons.photo_library_outlined),
          label: const Text('Bilder auswählen'),
        ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          onPressed: locked ? null : _pickPdfs,
          icon: const Icon(Icons.picture_as_pdf_outlined),
          label: const Text('PDFs auswählen'),
        ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          onPressed: locked ? null : _openText,
          icon: const Icon(Icons.notes),
          label: const Text('Text eingeben'),
        ),
        if (_preparingImages) ...[
          const SizedBox(height: 16),
          const _Preparing(),
        ],
        const SizedBox(height: 12),
        Text(
          // Only promise dictation when it works right now. The microphone
          // is in the text screen, not here.
          _speech == SpeechStatus.ok
              ? 'Erlaubt sind JPEG, PNG, HEIC, WebP und PDF bis 10 MB oder '
                    'Text bis 100 000 Zeichen. Unter „Text eingeben“ kannst '
                    'du den Text auch diktieren (bis 5 Minuten).'
              : 'Erlaubt sind JPEG, PNG, HEIC, WebP und PDF bis 10 MB '
                    'oder Text bis 100 000 Zeichen.',
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ],
    );
  }

  Widget _speechUnavailable() {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Row(
        children: [
          Expanded(
            child: Text(
              'Sprachnotizen sind gerade nicht verfügbar.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          TextButton(
            onPressed: _checkSpeechAgain,
            child: const Text('Erneut prüfen'),
          ),
        ],
      ),
    );
  }

  /// Text screen: the field with the microphone, or the recording in its
  /// place. The buttons are in the fixed bar ([_textActions]).
  Widget _textInput() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_textFromSpeech && !_voiceMode) ...[
          const _TranscriptNotice(),
          const SizedBox(height: 12),
        ],
        FadeThroughSwitcher(
          child: _voiceMode
              ? KeyedSubtree(
                  key: const ValueKey('voice'),
                  child: VoiceNoteView(
                    api: widget.api,
                    recorder: widget.voiceRecorder,
                    onTranscribed: _showTranscript,
                    onClosed: _closeVoice,
                    onError: _showVoiceError,
                  ),
                )
              : KeyedSubtree(key: const ValueKey('field'), child: _textField()),
        ),
        FadeThroughSwitcher(
          child: _uploading
              ? const Padding(
                  key: ValueKey('loading'),
                  padding: EdgeInsets.only(top: 16),
                  child: _Processing(),
                )
              : const SizedBox.shrink(key: ValueKey('ready')),
        ),
      ],
    );
  }

  /// The field „Dokumentinhalt“ with the microphone in its top right
  /// corner. A suffixIcon is centered vertically, which would put the
  /// button in the middle of the six lines; so the button lies over the
  /// field, and an empty suffixIcon keeps the text clear of it.
  Widget _textField() {
    // Switched off on the server: no microphone at all. Otherwise only
    // usable when /status says the speech recognition answers.
    final microphone = _speech != SpeechStatus.off;
    final canRecord = _speech == SpeechStatus.ok && !_uploading;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Stack(
          children: [
            TextField(
              controller: _text,
              enabled: !_uploading,
              // Grows with the text (no maxLines), so the page scrolls and
              // the whole of a long spoken note can be read and reached.
              // With a fixed maximum the field scrolled inside the page,
              // which on a phone could not be scrolled down (16.11.).
              minLines: 6,
              maxLines: null,
              maxLength: maxTextLength,
              buildCounter: _textCounter,
              keyboardType: TextInputType.multiline,
              decoration: InputDecoration(
                labelText: 'Dokumentinhalt',
                hintText: canRecord
                    ? 'Text des Dokuments eingeben, einfügen oder diktieren'
                    : 'Text des Dokuments eingeben oder einfügen',
                alignLabelWithHint: true,
                border: const OutlineInputBorder(),
                // Empty room for the microphone on top of it. Not a wider
                // contentPadding: that would also move the counter below.
                suffixIcon: microphone ? const SizedBox(width: 40) : null,
              ),
            ),
            if (microphone)
              PositionedDirectional(
                top: 4,
                end: 4,
                child: IconButton(
                  onPressed: canRecord ? _openVoice : null,
                  icon: const Icon(Icons.mic_none),
                  tooltip: 'Sprachnotiz aufnehmen',
                ),
              ),
          ],
        ),
        if (_speech == SpeechStatus.unavailable) _speechUnavailable(),
      ],
    );
  }

  /// The counter under „Dokumentinhalt“: only from 90 % of the limit on,
  /// with thousands separators („95.000 / 100.000“). Below that it said
  /// nothing useful and drew the eye away from the text.
  Widget? _textCounter(
    BuildContext context, {
    required int currentLength,
    required bool isFocused,
    required int? maxLength,
  }) {
    if (maxLength == null || currentLength < maxLength * 0.9) return null;
    final theme = Theme.of(context);
    // A custom counter gets no style from the field; this is the style of
    // the default one.
    return Text(
      '${formatLocalizedAmount(currentLength.toDouble(), context.appLocale)} / '
      '${formatLocalizedAmount(maxLength.toDouble(), context.appLocale)}',
      style: theme.textTheme.bodySmall?.copyWith(
        color: theme.colorScheme.onSurfaceVariant,
      ),
    );
  }

  /// The chosen files with a thumbnail, name, size and an X each; below
  /// „Weiteres Foto“, „Bilder hinzufügen“, „PDFs hinzufügen“, „Hochladen
  /// (n)“ and „Auswahl verwerfen“.
  Widget _selectionList() {
    final count = _selection.length;
    final locked = _picking;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Card(
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: [
              for (final selected in _selection)
                ListTile(
                  key: ObjectKey(selected),
                  leading: _Thumbnail(selected.file),
                  title: FileNameText(
                    selected.file.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: Text(
                    formatFileSize(selected.size, context.appLocale),
                  ),
                  trailing: IconButton(
                    onPressed: () => _removeFromSelection(selected),
                    icon: const Icon(Icons.close),
                    tooltip: 'Datei entfernen',
                  ),
                ),
            ],
          ),
        ),
        if (count >= longBatch) ...[
          const SizedBox(height: 8),
          _LongBatchNotice(count: count),
        ],
        const SizedBox(height: 16),
        // Each adds to the list; locked while a picker is open.
        Wrap(
          alignment: WrapAlignment.center,
          spacing: 8,
          runSpacing: 8,
          children: [
            OutlinedButton.icon(
              onPressed: locked ? null : _takePhoto,
              icon: const Icon(Icons.photo_camera_outlined),
              label: const Text('Weiteres Foto'),
            ),
            OutlinedButton.icon(
              onPressed: locked ? null : _pickImages,
              icon: const Icon(Icons.photo_library_outlined),
              label: const Text('Bilder hinzufügen'),
            ),
            OutlinedButton.icon(
              onPressed: locked ? null : _pickPdfs,
              icon: const Icon(Icons.picture_as_pdf_outlined),
              label: const Text('PDFs hinzufügen'),
            ),
          ],
        ),
        if (_preparingImages) ...[
          const SizedBox(height: 16),
          const _Preparing(),
        ],
        const SizedBox(height: 16),
        FilledButton.icon(
          onPressed: locked ? null : _upload,
          icon: const Icon(Icons.cloud_upload),
          label: Text('Hochladen ($count)'),
        ),
        const SizedBox(height: 4),
        // Nothing was sent yet, so no question first.
        TextButton(
          onPressed: locked ? null : _discardSelection,
          child: const Text('Auswahl verwerfen'),
        ),
      ],
    );
  }
}

/// Small preview of a chosen file: the image, scaled down while decoding
/// (a 3000 px photo would otherwise take its full size in memory), or a
/// PDF icon.
class _Thumbnail extends StatelessWidget {
  const _Thumbnail(this.file);

  final PickedFile file;

  static const size = 56.0;

  @override
  Widget build(BuildContext context) {
    final icon = SizedBox.square(
      dimension: size,
      child: Icon(
        file.name.toLowerCase().endsWith('.pdf')
            ? Icons.picture_as_pdf_outlined
            : Icons.image_outlined,
        color: Theme.of(context).colorScheme.onSurfaceVariant,
      ),
    );
    if (file.name.toLowerCase().endsWith('.pdf')) return icon;
    final path = file.path;
    final ImageProvider? source = path != null
        ? FileImage(io.File(path))
        : file is ChosenFile
        ? MemoryImage((file as ChosenFile).bytes)
        : null;
    if (source == null) return icon;
    final pixels = (size * MediaQuery.devicePixelRatioOf(context)).round();
    return ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: Image(
        image: ResizeImage(source, width: pixels, allowUpscaling: false),
        width: size,
        height: size,
        fit: BoxFit.cover,
        // Android may not be able to show HEIC; then the icon.
        errorBuilder: (_, _, _) => icon,
      ),
    );
  }
}

/// From [longBatch] files: how long reading will take, and that the app
/// has to stay open for sending. No lock, no limit.
class _LongBatchNotice extends StatelessWidget {
  const _LongBatchNotice({required this.count});

  final int count;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    // 20 to 60 seconds per document, one after another on the server.
    final from = (count * 20 / 60).round();
    final to = count;
    return Card(
      color: colors.tertiaryContainer,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          children: [
            Icon(Icons.schedule, color: colors.onTertiaryContainer),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                '$count Dateien: Das Lesen dauert etwa $from bis $to Minuten. '
                'Zum Senden muss die App offen bleiben, das Lesen läuft auf '
                'dem Server weiter.',
                style: TextStyle(color: colors.onTertiaryContainer),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// While the gallery scales the chosen images down.
class _Preparing extends StatelessWidget {
  const _Preparing();

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        SizedBox.square(
          dimension: 24,
          // With „Animationen entfernen“ a still hourglass instead.
          child: motionDisabled(context)
              ? Icon(Icons.hourglass_empty, color: colors.primary)
              : const CircularProgressIndicator(strokeWidth: 3),
        ),
        const SizedBox(width: 12),
        const Flexible(child: Text('Bilder werden vorbereitet …')),
      ],
    );
  }
}

/// The batch in the queue: „3 von 12 gesendet“ with a bar, a pause with
/// „Erneut versuchen“, or what came of it, with the lines for duplicates
/// and files that were not possible.
class _QueueCard extends StatelessWidget {
  const _QueueCard({
    required this.queue,
    required this.openEntry,
    required this.showTimeline,
  });

  final UploadQueue queue;
  final void Function(String entryId) openEntry;
  final VoidCallback showTimeline;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final pause = queue.pause;
    final total = queue.total;
    final finished = queue.finished;
    final notPossible = [
      for (final notice in queue.notices)
        if (notice.kind == QueueNoticeKind.notPossible) notice,
    ];
    final duplicates = [
      for (final notice in queue.notices)
        if (notice.kind == QueueNoticeKind.duplicate) notice,
    ];
    // „Erneut versuchen“ or „Zur Zeitleiste“ is the last line.
    final endsWithButton =
        duplicates.isEmpty &&
        notPossible.isEmpty &&
        (pause != null || (queue.isDone && queue.sent > 0));

    return Card(
      key: const Key('queueCard'),
      color: pause == null
          ? colors.surfaceContainerHigh
          : colors.errorContainer,
      child: Padding(
        // A text button brings its own space (48 px to tap); 16 more below
        // it would leave an empty strip.
        padding: EdgeInsets.fromLTRB(16, 16, 16, endsWithButton ? 4 : 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (!queue.isDone) ...[
              Text(
                '$finished von $total gesendet',
                style: theme.textTheme.titleMedium,
              ),
              const SizedBox(height: 8),
              LinearProgressIndicator(value: total == 0 ? 0 : finished / total),
            ] else ...[
              Text(_doneText(queue.sent), style: theme.textTheme.titleMedium),
              // Fallback A: an older backend read the files at once; nobody
              // would ask to check them otherwise.
              if (queue.legacy && total > 1) ...[
                const SizedBox(height: 8),
                const Text('Bitte prüfe die neuen Einträge in der Zeitleiste.'),
              ],
              if (queue.sent > 0)
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton(
                    onPressed: showTimeline,
                    child: const Text('Zur Zeitleiste'),
                  ),
                ),
            ],
            if (pause != null) ...[
              const SizedBox(height: 12),
              Text(
                pause.textIn(context.l10n),
                style: TextStyle(color: colors.onErrorContainer),
              ),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                  onPressed: queue.resume,
                  icon: const Icon(Icons.refresh),
                  label: const Text('Erneut versuchen'),
                ),
              ),
            ],
            if (duplicates.isNotEmpty) ...[
              const SizedBox(height: 12),
              Text(
                '${duplicates.length} schon vorhanden',
                style: theme.textTheme.titleSmall,
              ),
              for (final notice in duplicates) _noticeLine(context, notice),
            ],
            if (notPossible.isNotEmpty) ...[
              const SizedBox(height: 12),
              Text(
                '${notPossible.length} nicht möglich',
                style: theme.textTheme.titleSmall,
              ),
              for (final notice in notPossible) _noticeLine(context, notice),
            ],
          ],
        ),
      ),
    );
  }

  Widget _noticeLine(BuildContext context, QueueNotice notice) {
    final entryId = notice.entryId;
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(notice.textIn(context.l10n)),
          if (entryId != null)
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: () => openEntry(entryId),
                child: const Text('Vorhandenen Eintrag öffnen'),
              ),
            ),
        ],
      ),
    );
  }

  static String _doneText(int sent) => switch (sent) {
    0 => 'Keine neue Datei gesendet.',
    1 =>
      '1 Datei gesendet. Sie wird jetzt im Hintergrund gelesen. Den Stand '
          'siehst du in der Zeitleiste.',
    _ =>
      '$sent Dateien gesendet. Sie werden jetzt im Hintergrund gelesen. Den '
          'Stand siehst du in der Zeitleiste.',
  };
}

/// Shown while the backend processes (up to a minute): a calm scan
/// animation without made-up progress.
class _Processing extends StatelessWidget {
  const _Processing();

  @override
  Widget build(BuildContext context) => const Column(
    children: [
      ScanAnimation(),
      SizedBox(height: 12),
      Text(
        'Das Dokument wird ausgewertet.\n'
        'Das kann bis zu einer Minute dauern.',
        textAlign: TextAlign.center,
      ),
    ],
  );
}

class _Notice extends StatelessWidget {
  const _Notice();

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Card(
      color: colors.secondaryContainer,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          children: [
            Icon(Icons.info_outline, color: colors.onSecondaryContainer),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                cloudNotice,
                style: TextStyle(color: colors.onSecondaryContainer),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Above a text that comes from a spoken note: it is unchecked machine
/// output (docs/API.md 3.9), so ask to check it before saving. The card has
/// the color of the marks in the field ([QuantityHighlightController]).
class _TranscriptNotice extends StatelessWidget {
  const _TranscriptNotice();

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final style = TextStyle(color: colors.onTertiaryContainer);
    return Card(
      color: colors.tertiaryContainer,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          children: [
            Icon(Icons.mic_none, color: colors.onTertiaryContainer),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Erkannter Text aus deiner Sprachnotiz. Bitte prüfen und '
                    'bei Bedarf korrigieren, bevor du speicherst.',
                    style: style,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Zahlen und Einheiten sind markiert. Bitte besonders '
                    'genau prüfen.',
                    style: style.copyWith(fontWeight: FontWeight.w600),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ErrorCard extends StatelessWidget {
  const _ErrorCard({required this.error, required this.openEntry});

  final ApiException error;
  final void Function(String entryId) openEntry;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final existingId = error.code == ErrorCode.duplicate
        ? error.details['entryId']
        : null;
    return Card(
      color: colors.errorContainer,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.error_outline, color: colors.onErrorContainer),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    errorText(context.l10n, error),
                    style: TextStyle(color: colors.onErrorContainer),
                  ),
                ),
              ],
            ),
            if (existingId is String)
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: () => openEntry(existingId),
                  child: const Text('Vorhandenen Eintrag öffnen'),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
