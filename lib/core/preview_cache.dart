import 'dart:io';
import 'dart:isolate';
import 'package:path_provider/path_provider.dart';
import 'image_pipeline.dart';
import 'models.dart';
import 'processing_image.dart';

/// Screen-sized renders of pages, generated off the UI thread and cached by edit state,
/// so previews match the export without decoding full-resolution originals on screen.
class PreviewCache {
  PreviewCache._();
  static final instance = PreviewCache._();
  final _inFlight = <String, Future<String>>{};

  Future<String> preview(DocumentPage page, {bool forCropping = false}) {
    final key = '${forCropping ? 'crop' : 'page'}|${page.editKey}';
    return _inFlight.putIfAbsent(key, () => _render(page, key, forCropping)
        .whenComplete(() { _inFlight.remove(key); }));
  }

  static Future<String> _render(DocumentPage page, String key, bool forCropping) async {
    final dir = '${(await getTemporaryDirectory()).path}/previews';
    final target = '$dir/${_hash(key)}.jpg';
    if (!await File(target).exists()) {
      await withProcessingImage(page.originalPath, (path) =>
          _writePreview(page.copyWith(originalPath: path), target, forCropping));
    }
    return target;
  }

  static Future<void> _writePreview(DocumentPage page, String target, bool forCropping) =>
      Isolate.run(() => ImagePipeline.writePreview(page, target, forCropping: forCropping));

  /// FNV-1a: stable across runs, unlike String.hashCode.
  static String _hash(String value) {
    var h = 0xcbf29ce484222325;
    for (final unit in value.codeUnits) { h ^= unit; h = (h * 0x100000001b3) & 0x7fffffffffffffff; }
    return h.toRadixString(16);
  }
}
