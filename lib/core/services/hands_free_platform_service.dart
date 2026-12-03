import 'dart:io';
import 'package:flutter/services.dart';

/// Platform channel for managing Android Foreground Service, screen wakeup, and native alarm reminders.
class HandsFreePlatformService {
  HandsFreePlatformService._();

  static const MethodChannel _channel = MethodChannel('com.memora.memora/hands_free');

  /// Starts the Android Foreground Service with a persistent notification
  /// and acquires a CPU WakeLock to keep audio capture alive with the screen off.
  static Future<void> startForegroundService() async {
    if (Platform.isAndroid) {
      try {
        await _channel.invokeMethod('startHandsFreeService');
      } catch (e) {
        print('[HandsFreePlatformService] Failed to start foreground service: $e');
      }
    }
  }

  /// Stops the Android Foreground Service and releases the CPU WakeLock.
  static Future<void> stopForegroundService() async {
    if (Platform.isAndroid) {
      try {
        await _channel.invokeMethod('stopHandsFreeService');
      } catch (e) {
        print('[HandsFreePlatformService] Failed to stop foreground service: $e');
      }
    }
  }

  /// Wakes up the screen, shows over the lock screen, and brings MEMORA to front.
  static Future<void> wakeUpScreen() async {
    if (Platform.isAndroid) {
      try {
        await _channel.invokeMethod('wakeUpScreen');
      } catch (e) {
        print('[HandsFreePlatformService] Failed to wake screen: $e');
      }
    }
  }

  /// Requests exemption from battery optimizations so Android does not freeze the app.
  static Future<void> requestIgnoreBatteryOptimizations() async {
    if (Platform.isAndroid) {
      try {
        await _channel.invokeMethod('requestIgnoreBatteryOptimizations');
      } catch (e) {
        print('[HandsFreePlatformService] Failed to request battery opt exemption: $e');
      }
    }
  }

  /// Schedules a native Android exact alarm or voice notification that fires at [triggerAt]
  /// even when the screen is locked and app is in background.
  /// Supports optional [recurrenceRule] ('daily', 'weekly', 'hourly').
  static Future<void> scheduleNativeReminder({
    required String id,
    required String title,
    required String summary,
    required DateTime triggerAt,
    String notifyMode = 'alarm',
    String recurrenceRule = '',
  }) async {
    if (Platform.isAndroid) {
      try {
        await _channel.invokeMethod('scheduleReminder', {
          'id': id,
          'title': title,
          'summary': summary,
          'triggerAtMillis': triggerAt.millisecondsSinceEpoch,
          'notifyMode': notifyMode,
          'recurrenceRule': recurrenceRule,
        });
        print('[HandsFreePlatformService] Scheduled native $notifyMode reminder (repeat=$recurrenceRule) for $triggerAt');
      } catch (e) {
        print('[HandsFreePlatformService] Failed to schedule native reminder: $e');
      }
    }
  }

  /// Cancels a previously scheduled native Android reminder.
  static Future<void> cancelNativeReminder(String id) async {
    if (Platform.isAndroid) {
      try {
        await _channel.invokeMethod('cancelReminder', {'id': id});
      } catch (e) {
        print('[HandsFreePlatformService] Failed to cancel native reminder: $e');
      }
    }
  }
}
