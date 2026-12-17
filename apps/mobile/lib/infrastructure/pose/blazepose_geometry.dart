import 'dart:typed_data';
import 'dart:math' as math;
import 'package:gainpath_pose/gainpath_pose.dart';

/// Maps a normalized tensor coordinate to upright, unmirrored source pixels.
/// Full-frame square includes letterbox padding; landmark input uses rotated ROI.
class TensorImageTransform {
  TensorImageTransform(
      {required this.centerX,
      required this.centerY,
      required this.side,
      this.rotation = 0}) {
    if (![centerX, centerY, side, rotation].every((v) => v.isFinite) ||
        side <= 0) {
      throw ArgumentError('Invalid tensor transform.');
    }
  }
  final double centerX, centerY, side, rotation;
  factory TensorImageTransform.fullFrame(int width, int height) =>
      TensorImageTransform(
          centerX: width / 2,
          centerY: height / 2,
          side: math.max(width, height).toDouble());
  (double, double) project(double x, double y) {
    final dx = (x - 0.5) * side, dy = (y - 0.5) * side;
    final c = math.cos(rotation), s = math.sin(rotation);
    return (centerX + c * dx - s * dy, centerY + s * dx + c * dy);
  }
}

/// Bilinear RGB sampling directly from strided camera planes, without a
/// platform image object. Rotation happens before letterbox/ROI sampling.
enum PoseImageBorder { zero, replicate }

Float32List preprocessImage(
    PoseCameraImage image, TensorImageTransform transform, int size,
    {required double minimum,
    required double maximum,
    PoseImageBorder border = PoseImageBorder.zero}) {
  if (size <= 0 ||
      !minimum.isFinite ||
      !maximum.isFinite ||
      maximum <= minimum) {
    throw ArgumentError('Invalid tensor size/range.');
  }
  final result = Float32List(size * size * 3);
  final scale = (maximum - minimum) / 255;
  final sampler = _PixelSampler(image, border);
  // Rotation and column products are constant across the tensor rows. Keep
  // the original projection's arithmetic order so Float32 inputs are identical.
  final cosine = math.cos(transform.rotation),
      sine = math.sin(transform.rotation);
  final cosineDx = Float64List(size), sineDx = Float64List(size);
  for (var x = 0; x < size; x++) {
    final dx = ((x + 0.5) / size - 0.5) * transform.side;
    cosineDx[x] = cosine * dx;
    sineDx[x] = sine * dx;
  }
  for (var y = 0; y < size; y++) {
    final dy = ((y + 0.5) / size - 0.5) * transform.side;
    final sineDy = sine * dy, cosineDy = cosine * dy;
    for (var x = 0; x < size; x++) {
      final sourceX = transform.centerX + cosineDx[x] - sineDy;
      final sourceY = transform.centerY + sineDx[x] + cosineDy;
      _bilinearInto(sampler, sourceX - 0.5, sourceY - 0.5, result,
          (y * size + x) * 3, scale, minimum);
    }
  }
  return result;
}

// Write channels directly: no temporary RGB records escape each sample.
void _bilinearInto(_PixelSampler image, double x, double y, Float32List result,
    int offset, double scale, double minimum) {
  final x0 = x.floor(), y0 = y.floor();
  final fx = x - x0, fy = y - y0;
  final inverseFx = 1 - fx, inverseFy = 1 - fy;
  image.readPixel(x0, y0);
  final ar = image.red, ag = image.green, ab = image.blue;
  image.readPixel(x0 + 1, y0);
  final br = image.red, bg = image.green, bb = image.blue;
  image.readPixel(x0, y0 + 1);
  final cr = image.red, cg = image.green, cb = image.blue;
  image.readPixel(x0 + 1, y0 + 1);
  // Preserve all original double operations, per-neighbor clipping and final
  // Float32 rounding. Reassociating YUV/interpolation would change model input.
  result[offset] = ((ar * inverseFx + br * fx) * inverseFy +
              (cr * inverseFx + image.red * fx) * fy) *
          scale +
      minimum;
  result[offset + 1] = ((ag * inverseFx + bg * fx) * inverseFy +
              (cg * inverseFx + image.green * fx) * fy) *
          scale +
      minimum;
  result[offset + 2] = ((ab * inverseFx + bb * fx) * inverseFy +
              (cb * inverseFx + image.blue * fx) * fy) *
          scale +
      minimum;
}

/// Per-call plane descriptors and three transient channel scalars.
/// No source pixels or buffers escape this preprocessing call.
class _PixelSampler {
  _PixelSampler(PoseCameraImage image, PoseImageBorder border)
      : width = image.uprightWidth,
        height = image.uprightHeight,
        rawWidth = image.width,
        rawHeight = image.height,
        rotation = image.rotationDegrees,
        format = image.format,
        replicate = border == PoseImageBorder.replicate,
        primary = image.planes[0],
        u = image.format == PosePixelFormat.yuv420 ? image.planes[1] : null,
        v = image.format == PosePixelFormat.yuv420 ? image.planes[2] : null;
  final int width, height, rawWidth, rawHeight, rotation;
  final PosePixelFormat format;
  final bool replicate;
  final PoseImagePlane primary;
  final PoseImagePlane? u, v;

  double red = 0, green = 0, blue = 0;

  void readPixel(int x, int y) {
    if (replicate) {
      x = x < 0 ? 0 : (x >= width ? width - 1 : x);
      y = y < 0 ? 0 : (y >= height ? height - 1 : y);
    } else if (x < 0 || y < 0 || x >= width || y >= height) {
      red = green = blue = 0;
      return;
    }
    var rawX = x, rawY = y;
    switch (rotation) {
      case 90:
        rawX = y;
        rawY = rawHeight - 1 - x;
      case 180:
        rawX = rawWidth - 1 - x;
        rawY = rawHeight - 1 - y;
      case 270:
        rawX = rawWidth - 1 - y;
        rawY = x;
    }
    final p = primary;
    final index = rawY * p.rowStride + rawX * p.pixelStride;
    if (format == PosePixelFormat.rgb888) {
      red = p.bytes[index].toDouble();
      green = p.bytes[index + 1].toDouble();
      blue = p.bytes[index + 2].toDouble();
      return;
    }
    if (format == PosePixelFormat.bgra8888) {
      red = p.bytes[index + 2].toDouble();
      green = p.bytes[index + 1].toDouble();
      blue = p.bytes[index].toDouble();
      return;
    }
    final u = this.u!, v = this.v!;
    final yy = p.bytes[index] - 16;
    final chromaX = rawX ~/ 2, chromaY = rawY ~/ 2;
    final uu = u.bytes[chromaY * u.rowStride + chromaX * u.pixelStride] - 128;
    final vv = v.bytes[chromaY * v.rowStride + chromaX * v.pixelStride] - 128;
    red = _clampChannel(1.164383 * yy + 1.596027 * vv);
    green = _clampChannel(1.164383 * yy - 0.391762 * uu - 0.812968 * vv);
    blue = _clampChannel(1.164383 * yy + 2.017232 * uu);
  }
}

// Byte-derived YUV values and fixed coefficients are always finite. Clamp
// before interpolation, preserving the original endpoints and arithmetic.
// Typed comparisons avoid num.clamp's generic compareTo path per channel.
double _clampChannel(double value) =>
    value <= 0.0 ? 0.0 : (value >= 255.0 ? 255.0 : value);

int cameraRotation(
    {required int sensorOrientation,
    required int deviceDegrees,
    required bool front}) {
  if (![sensorOrientation, deviceDegrees]
      .every((v) => {0, 90, 180, 270}.contains(v))) {
    throw ArgumentError('Camera orientation must be a right angle.');
  }
  return (sensorOrientation + (front ? deviceDegrees : -deviceDegrees) + 360) %
      360;
}

class PreviewProjection {
  PreviewProjection(
      {required this.imageWidth,
      required this.imageHeight,
      required this.viewportWidth,
      required this.viewportHeight,
      this.mirrored = false});
  final int imageWidth, imageHeight;
  final double viewportWidth, viewportHeight;
  final bool mirrored;
  (double, double) project(double x, double y) {
    final scale =
        math.max(viewportWidth / imageWidth, viewportHeight / imageHeight);
    return (
      (mirrored ? 1 - x : x) * imageWidth * scale +
          (viewportWidth - imageWidth * scale) / 2,
      y * imageHeight * scale + (viewportHeight - imageHeight * scale) / 2
    );
  }
}
