import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:lifelog/platform/file_chooser.dart';

void main() {
  group('pickedImageName', () {
    test('drops the „scaled_“ image_picker puts in front', () {
      expect(pickedImageName('scaled_IMG_1234.jpg'), 'IMG_1234.jpg');
      expect(
        pickedImageName('scaled_image_picker_5F2A.jpg'),
        'image_picker_5F2A.jpg',
      );
    });

    test('only the one in front, only once', () {
      expect(pickedImageName('befund_scaled_1.jpg'), 'befund_scaled_1.jpg');
      // A gallery photo that was called „scaled_…“ before keeps its name.
      expect(pickedImageName('scaled_scaled_x.jpg'), 'scaled_x.jpg');
    });

    test('other names stay as they are', () {
      expect(pickedImageName('IMG_1234.jpg'), 'IMG_1234.jpg');
      expect(pickedImageName('Scaled_IMG_1234.jpg'), 'Scaled_IMG_1234.jpg');
      // Nothing would be left: no empty name.
      expect(pickedImageName('scaled_'), 'scaled_');
    });
  });

  test('several images from the gallery: every name cleaned up, size and '
      'content read only on demand', () async {
    final files = pickedImages([
      image([1, 2, 3], 'scaled_IMG_1.jpg'),
      image([4, 5], 'scaled_IMG_2.jpg'),
      image([6], 'befund.png'),
    ]);

    expect(files.map((f) => f.name), ['IMG_1.jpg', 'IMG_2.jpg', 'befund.png']);
    expect(await files[0].length(), 3);
    expect(await files[1].readAsBytes(), [4, 5]);
  });
}

/// An image as image_picker returns it. On the desktop `XFile.name` comes
/// from the path, so the name is passed as the path; the bytes stay in
/// memory.
XFile image(List<int> bytes, String name) =>
    XFile.fromData(Uint8List.fromList(bytes), name: name, path: name);
