import 'package:flutter_test/flutter_test.dart';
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
}
