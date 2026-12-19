import 'dart:typed_data';
import 'dart:ui' as ui;

/// A quick look at an answer photo before it is uploaded: too dark or too blurry to read is caught
/// on the phone, where a retake costs seconds, not at marking time. Same rules as the website
/// (frontend/features/student/quizzes/lib/answer-photo-check.ts). Copied from edufill-app.
///
/// shortcut: thresholds picked by eye, not measured on real phone photos; tune them (here and on
/// the website) once a pilot has a set of readable and unreadable answer photos.
const _darkMean = 60;
const _blurVariance = 40;
const _sampleEdge = 512;

enum PhotoProblem {
  dark('This photo looks too dark to read.'),
  blurry('This photo looks blurry.');

  const PhotoProblem(this.message);
  final String message;
}

/// [gray] is one brightness value (0–255) per pixel, row by row.
PhotoProblem? photoProblem(List<int> gray, int width, int height) {
  if (width < 3 || height < 3) return null;

  var sum = 0;
  for (final g in gray) {
    sum += g;
  }
  if (sum / gray.length < _darkMean) return PhotoProblem.dark;

  // Sharp handwriting has strong edges: the variance of the Laplacian is low when it is blurred.
  var n = 0;
  var mean = 0.0;
  var m2 = 0.0;
  for (var y = 1; y < height - 1; y++) {
    for (var x = 1; x < width - 1; x++) {
      final i = y * width + x;
      final lap = gray[i - width] + gray[i + width] + gray[i - 1] + gray[i + 1] - 4 * gray[i];
      n++;
      final d = lap - mean;
      mean += d / n;
      m2 += d * (lap - mean);
    }
  }
  return m2 / n < _blurVariance ? PhotoProblem.blurry : null;
}

/// Null when the photo looks fine, or when it can't be decoded here (the upload goes ahead).
Future<PhotoProblem?> checkAnswerPhoto(Uint8List bytes) async {
  try {
    // The size is read from the header; only a small copy is decoded, never the 12 MP original.
    final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
    final descriptor = await ui.ImageDescriptor.encoded(buffer);
    final longest = descriptor.width > descriptor.height ? descriptor.width : descriptor.height;
    final scale = longest > _sampleEdge ? _sampleEdge / longest : 1.0;
    final codec = await descriptor.instantiateCodec(
      targetWidth: (descriptor.width * scale).round().clamp(1, _sampleEdge),
      targetHeight: (descriptor.height * scale).round().clamp(1, _sampleEdge),
    );
    // Disposed only after the frame is decoded: the codec still reads from them until then.
    final image = (await codec.getNextFrame()).image;
    codec.dispose();
    descriptor.dispose();
    buffer.dispose();
    final rgba = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    final width = image.width;
    final height = image.height;
    image.dispose();
    if (rgba == null) return null;

    final gray = List<int>.filled(width * height, 0);
    for (var i = 0; i < gray.length; i++) {
      final r = rgba.getUint8(i * 4), g = rgba.getUint8(i * 4 + 1), b = rgba.getUint8(i * 4 + 2);
      gray[i] = (0.299 * r + 0.587 * g + 0.114 * b).round();
    }
    return photoProblem(gray, width, height);
  } catch (_) {
    return null;
  }
}
