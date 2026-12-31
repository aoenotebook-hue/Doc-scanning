import 'package:flutter/services.dart';

class PlatformBridge {
  static const _channel = MethodChannel('app.scanandopen/platform');
  Future<List<String>> scanDocument() async => (await _channel.invokeListMethod<String>('scanDocument')) ?? const [];
  Future<String> convertHeifToJpeg(String path) async =>
      (await _channel.invokeMethod<String>('convertHeifToJpeg', path)) ??
      (throw const FormatException('The HEIF image could not be read.'));
  Future<bool?> saveAs(String path, String mime, String filename) => _channel.invokeMethod<bool>('saveAs', {'path': path, 'mime': mime, 'filename': filename});
  Future<List<String>> consumeSharedImages() async => (await _channel.invokeListMethod<String>('consumeSharedImages')) ?? const [];
  Future<DateTime?> getProvisioningExpiration() async {
    final seconds = await _channel.invokeMethod<double>('getProvisioningExpiration');
    return seconds == null
        ? null
        : DateTime.fromMillisecondsSinceEpoch((seconds * 1000).round());
  }

  Future<bool> getExpiryReminderEnabled() async =>
      await _channel.invokeMethod<bool>('getExpiryReminderEnabled') ?? false;

  Future<bool> setExpiryReminder(bool enabled, String title, String body) async =>
      await _channel.invokeMethod<bool>('setExpiryReminder', {
        'enabled': enabled, 'title': title, 'body': body,
      }) ?? false;

  Future<bool> checkExpiryReminder() async =>
      await _channel.invokeMethod<bool>('checkExpiryReminder') ?? false;

  void listenForRenewalReminder(void Function()? onTap) =>
      _channel.setMethodCallHandler(onTap == null ? null : (call) async {
        if (call.method == 'renewalReminderTapped') onTap();
      });
}
