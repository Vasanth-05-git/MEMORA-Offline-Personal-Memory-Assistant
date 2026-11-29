import 'package:permission_handler/permission_handler.dart';

/// Handles runtime permission requests for MEMORA.
///
/// Centralizes permission logic so that all screens
/// can request permissions through a single service.
class PermissionService {
  PermissionService._();

  /// Check if microphone permission is currently granted.
  static Future<bool> hasMicrophonePermission() async {
    final status = await Permission.microphone.status;
    return status.isGranted;
  }

  /// Request microphone permission.
  ///
  /// Returns `true` if permission was granted, `false` otherwise.
  /// If permission is permanently denied, opens app settings.
  static Future<bool> requestMicrophonePermission() async {
    final status = await Permission.microphone.status;

    if (status.isGranted) {
      return true;
    }

    if (status.isPermanentlyDenied) {
      // User previously denied with "Don't ask again"
      // Open system settings so user can manually enable
      await openAppSettings();
      // Re-check after returning from settings
      return await Permission.microphone.status.isGranted;
    }

    // First-time request or previously denied (but not permanently)
    final result = await Permission.microphone.request();
    return result.isGranted;
  }

  /// Request all permissions required for background hands-free listening:
  /// Microphone permission and notification permission (required for Android 13+ foreground services).
  static Future<bool> requestHandsFreePermissions() async {
    final micGranted = await requestMicrophonePermission();
    if (!micGranted) return false;

    try {
      if (await Permission.notification.isDenied) {
        await Permission.notification.request();
      }
    } catch (_) {
      // Notification permission request is optional on older Android
    }

    return true;
  }
}
