import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:image_picker/image_picker.dart';

/// A file the user picked. The bytes are only read when they are needed
/// (when the upload queue copies the file), file by file, so the app never
/// holds a hundred photos in memory at once.
abstract interface class PickedFile {
  /// File name as shown and sent, e.g. `IMG_1234.jpg`.
  String get name;

  /// Path on the device, for a thumbnail without reading the whole file.
  /// `null` if there is none (camera photo in memory, tests).
  String? get path;

  /// Size in bytes.
  Future<int> length();

  Future<Uint8List> readAsBytes();
}

/// A file already in memory: a camera photo, a restored photo, tests.
class ChosenFile implements PickedFile {
  const ChosenFile({required this.bytes, required this.name});

  final Uint8List bytes;

  @override
  final String name;

  @override
  String? get path => null;

  @override
  Future<int> length() async => bytes.length;

  @override
  Future<Uint8List> readAsBytes() async => bytes;
}

/// The name of an image from image_picker without the `scaled_` it puts in
/// front when it shrinks the image (Android): `scaled_IMG_1234.jpg` →
/// `IMG_1234.jpg`. Only that one prefix, and never an empty name.
@visibleForTesting
String pickedImageName(String name) {
  const prefix = 'scaled_';
  if (!name.startsWith(prefix) || name.length == prefix.length) return name;
  return name.substring(prefix.length);
}

/// The images image_picker returned, with their names cleaned up
/// ([pickedImageName]).
@visibleForTesting
List<PickedFile> pickedImages(List<XFile> files) => [
  for (final file in files) _PickedImage(file),
];

class _PickedImage implements PickedFile {
  _PickedImage(this._file) : name = pickedImageName(_file.name);

  final XFile _file;

  @override
  final String name;

  @override
  String? get path => _file.path.isEmpty ? null : _file.path;

  @override
  Future<int> length() => _file.length();

  @override
  Future<Uint8List> readAsBytes() => _file.readAsBytes();
}

class _PickedPdf implements PickedFile {
  _PickedPdf(this._file);

  final PlatformFile _file;

  @override
  String get name => _file.name;

  @override
  String? get path => _file.path;

  @override
  Future<int> length() async =>
      _file.lengthSync() ?? (await _file.readAsBytes()).length;

  @override
  Future<Uint8List> readAsBytes() => _file.readAsBytes();
}

/// Camera, gallery and file picker behind one interface.
///
/// The plugins open windows of the operating system that cannot be used in
/// tests. Tests therefore pass their own implementation.
abstract interface class FileChooser {
  /// One photo with the camera; `null` if the user cancels.
  Future<ChosenFile?> takePhoto();

  /// Several images from the gallery; an empty list if the user cancels.
  /// Can take a while: the images are scaled down before it returns.
  Future<List<PickedFile>> pickImages();

  /// Several PDFs; an empty list if the user cancels.
  Future<List<PickedFile>> pickPdfs();

  /// Android can end the app while the camera app is open (low memory).
  /// The photo can be retrieved here after the restart.
  Future<ChosenFile?> retrieveLostFile();
}

/// Real selection with `image_picker` (camera, gallery) and `file_picker`
/// (PDF).
class PluginFileChooser implements FileChooser {
  PluginFileChooser();

  /// Longest side of a photo in pixels. 3000 px keep even small print
  /// readable and stay well below 10 MB as JPEG.
  static const maxSide = 3000.0;

  /// JPEG quality (0–100).
  static const jpegQuality = 85;

  final _imagePicker = ImagePicker();

  @override
  Future<ChosenFile?> takePhoto() async {
    final file = await _imagePicker.pickImage(
      source: ImageSource.camera,
      maxWidth: maxSide,
      maxHeight: maxSide,
      imageQuality: jpegQuality,
      // Without full metadata iOS needs no permission for the whole photo
      // library; the selection runs through the system dialog.
      requestFullMetadata: false,
    );
    if (file == null) return null;
    return ChosenFile(
      bytes: await file.readAsBytes(),
      name: pickedImageName(file.name),
    );
  }

  @override
  Future<List<PickedFile>> pickImages() async {
    // Same options as for one photo. No limit: a whole batch of reports.
    final files = await _imagePicker.pickMultiImage(
      maxWidth: maxSide,
      maxHeight: maxSide,
      imageQuality: jpegQuality,
      requestFullMetadata: false,
    );
    return pickedImages(files);
  }

  @override
  Future<List<PickedFile>> pickPdfs() async {
    final files = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['pdf'],
    );
    return [for (final file in files) _PickedPdf(file)];
  }

  @override
  Future<ChosenFile?> retrieveLostFile() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return null;
    final response = await _imagePicker.retrieveLostData();
    final file = response.file;
    if (response.isEmpty || file == null) return null;
    return ChosenFile(
      bytes: await file.readAsBytes(),
      name: pickedImageName(file.name),
    );
  }
}
