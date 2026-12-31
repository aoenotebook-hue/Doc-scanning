import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:scan_and_open/core/export_service.dart';
import 'package:scan_and_open/core/models.dart';
import 'package:scan_and_open/core/preview_cache.dart';

import 'test_images.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const paths = MethodChannel('plugins.flutter.io/path_provider');

  test('renders fresh crop previews and regenerates them after clearing',
      () async {
    final temp = Directory.systemTemp.createTempSync('preview-cache-test');
    addTearDown(() => temp.deleteSync(recursive: true));
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(paths, (_) async => temp.path);
    addTearDown(() => messenger.setMockMethodCallHandler(paths, null));

    final page = DocumentPage(
      id: 'page',
      originalPath: writeImage(temp, 'original.jpg', 140, 180),
    );
    final cache = PreviewCache.instance;
    final first = cache.preview(page, forCropping: true);
    expect(cache.preview(page, forCropping: true), same(first));
    final previewPath = await first;
    expect(File(previewPath).existsSync(), isTrue);
    await ExportService.clearTemporaryFiles();
    expect(File(previewPath).existsSync(), isFalse);
    final regenerated = await cache.preview(page, forCropping: true);
    expect(File(regenerated).existsSync(), isTrue);
    expect(File(page.originalPath).existsSync(), isTrue);
  });

  test('HEIF draft previews and exports use temporary JPEGs', () async {
    final temp = Directory.systemTemp.createTempSync('heif-draft-test');
    addTearDown(() => temp.deleteSync(recursive: true));
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);

    final source = File('${temp.path}/picked-image');
    // RunnerTests uses a real HEIC fixture. Here the header also checks file
    // identification when the import has no extension.
    final header = <int>[0, 0, 0, 12, ...'ftypheic'.codeUnits];
    source.writeAsBytesSync(header);
    final conversions = <String>[];
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const bridge = MethodChannel('app.scanandopen/platform');
    messenger.setMockMethodCallHandler(paths, (_) async => temp.path);
    messenger.setMockMethodCallHandler(bridge, (call) async {
      expect(call.method, 'convertHeifToJpeg');
      expect(call.arguments, source.path);
      final jpeg =
          writeImage(temp, 'converted-${conversions.length}.jpg', 140, 180);
      conversions.add(jpeg);
      return jpeg;
    });
    addTearDown(() {
      messenger.setMockMethodCallHandler(paths, null);
      messenger.setMockMethodCallHandler(bridge, null);
    });

    final page =
        DocumentPage(id: 'heif', originalPath: source.path, rotation: 90);
    final preview =
        await PreviewCache.instance.preview(page, forCropping: true);
    expect(File(preview).existsSync(), isTrue);
    final exported =
        await ExportService(outputDirectory: () async => temp).generate(
      [page],
      const ExportOptions(format: ExportFormat.png),
      'heif-export',
    );
    expect(File(exported.path).existsSync(), isTrue);
    expect(conversions, hasLength(2));
    expect(conversions.any((path) => File(path).existsSync()), isFalse);
    expect(source.readAsBytesSync(), header);
  });
}
