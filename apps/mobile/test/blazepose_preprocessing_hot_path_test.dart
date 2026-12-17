import 'dart:math';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gainpath_pose/gainpath_pose.dart';
import 'package:gainpath_mobile/infrastructure/pose/blazepose_geometry.dart';
import 'support/preprocessing_baseline.dart';
import 'support/preprocessing_fixture.dart';

String digest(Float32List tensor) =>
    sha256.convert(tensor.buffer.asUint8List()).toString();
void main() {
  test('direct channel sampling preserves mixed borders, strides and rotations',
      () {
    final random = Random(20261129);
    for (final format in PosePixelFormat.values) {
      for (final rotation in [0, 90, 180, 270]) {
        final image =
            preprocessingFixture(format, rotation, width: 37, height: 29);
        for (var i = 0; i < 8; i++) {
          final transform = TensorImageTransform(
              centerX: (random.nextDouble() * 2 - .5) * image.uprightWidth,
              centerY: (random.nextDouble() * 2 - .5) * image.uprightHeight,
              side: 1 + random.nextDouble() * 100,
              rotation: random.nextDouble() * 2 * pi - pi);
          final size = [1, 7, 17, 31][i % 4];
          for (final border in PoseImageBorder.values) {
            final expected = preprocessBaseline(image, transform, size,
                minimum: -1, maximum: 1, border: border);
            final actual = preprocessImage(image, transform, size,
                minimum: -1, maximum: 1, border: border);
            expect(digest(actual), digest(expected),
                reason: '$format/$rotation/$i/$border');
          }
        }
      }
    }
  });
}
