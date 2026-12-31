import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'platform_bridge.dart';

/// Provides a temporary, upright JPEG for HEIF sources on iOS. Drafts continue
/// to reference the original capture, including drafts created by older builds.
Future<T> withProcessingImage<T>(
  String path,
  Future<T> Function(String path) process,
) async {
  if (defaultTargetPlatform != TargetPlatform.iOS || !await _isHeif(path)) {
    return process(path);
  }

  final String jpeg;
  try {
    jpeg = await PlatformBridge().convertHeifToJpeg(path);
  } on PlatformException catch (error) {
    if (error.code == 'IMAGE_STORAGE_FULL') {
      throw FileSystemException('Not enough space to convert the image', path,
          const OSError('No space left on device', 28));
    }
    throw const FormatException('The HEIF image could not be read.');
  }
  try {
    return await process(jpeg);
  } finally {
    try {
      await File(jpeg).delete();
    } on FileSystemException {
      // iOS can also reclaim this temporary file.
    }
  }
}

Future<bool> _isHeif(String path) async {
  final file = await File(path).open();
  try {
    final header = await file.read(12);
    if (header.length < 12 ||
        String.fromCharCodes(header.sublist(4, 8)) != 'ftyp') {
      return false;
    }
    return const {
      'heic',
      'heix',
      'hevc',
      'hevx',
      'heim',
      'heis',
      'hevm',
      'hevs',
      'mif1',
      'msf1'
    }.contains(String.fromCharCodes(header.sublist(8)));
  } finally {
    await file.close();
  }
}
