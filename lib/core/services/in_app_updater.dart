import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;

/// Handles streaming in-app APK downloads and launching the Android package installer.
class InAppUpdater {
  /// Creates an [InAppUpdater].
  InAppUpdater({http.Client? client}) : _client = client;

  static const MethodChannel _channel = MethodChannel('com.opencampus/installer');

  final http.Client? _client;

  /// Returns whether Android allows this app to launch APK installs.
  Future<bool> canInstallPackages() async {
    if (kIsWeb || !Platform.isAndroid) return false;
    try {
      final allowed = await _channel.invokeMethod<bool>('canInstallPackages');
      return allowed == true;
    } catch (_) {
      return false;
    }
  }

  /// Opens Android's "Install unknown apps" settings screen for this app.
  Future<void> openInstallPermissionSettings() async {
    if (kIsWeb || !Platform.isAndroid) return;
    await _channel.invokeMethod<void>('openInstallPermissionSettings');
  }

  /// Launches the Android system package installer for [filePath].
  Future<void> installApk(String filePath) async {
    if (kIsWeb || !Platform.isAndroid) {
      throw UnsupportedError('In-app APK install is only supported on Android.');
    }
    await _channel.invokeMethod<void>(
      'installApk',
      <String, dynamic>{'filePath': filePath},
    );
  }

  /// Streams [url] to a temporary APK file and reports `(receivedBytes, totalBytes)`.
  Future<File> downloadApk({
    required String url,
    required void Function(int receivedBytes, int totalBytes) onProgress,
  }) async {
    final uri = Uri.tryParse(url.trim());
    if (uri == null || uri.scheme != 'https') {
      throw ArgumentError('Invalid APK download URL (must be https).');
    }

    final ownsClient = _client == null;
    final client = _client ?? http.Client();
    IOSink? sink;
    try {
      final request = http.Request('GET', uri);
      final response = await client.send(request);
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw HttpException(
          'Download failed (HTTP ${response.statusCode}).',
          uri: uri,
        );
      }

      final totalBytes = response.contentLength ?? -1;
      final outFile = File(
        '${Directory.systemTemp.path}/opencampus-update-${DateTime.now().millisecondsSinceEpoch}.apk',
      );
      sink = outFile.openWrite();

      var received = 0;
      await for (final chunk in response.stream) {
        sink.add(chunk);
        received += chunk.length;
        onProgress(received, totalBytes);
      }
      await sink.flush();
      await sink.close();
      sink = null;
      return outFile;
    } catch (_) {
      await sink?.close();
      rethrow;
    } finally {
      if (ownsClient) client.close();
    }
  }
}
