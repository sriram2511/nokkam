import 'package:flutter/services.dart';

import '../../domain/models/usage_history.dart';
import '../../domain/repositories/repositories.dart';
import '../platform/usage_channel.dart';

/// Talks to the native alert scheduler. Every call is a single on-demand
/// request. Nothing here starts a timer.
class AndroidUsageMonitorRepository implements UsageMonitorRepository {
  @override
  Future<void> sync(UsageMonitorConfig config) async {
    if (!isAndroidPlatform) return;
    try {
      await usageChannel.invokeMethod<void>('syncConfig', config.toMap());
    } on MissingPluginException {
      // Not running inside the Android app (for example, a widget test).
    }
  }

  @override
  Future<UsageMonitorStatus> status() async {
    if (!isAndroidPlatform) return const UsageMonitorStatus();
    try {
      final map = await usageChannel.invokeMapMethod<String, Object?>(
        'monitorStatus',
      );
      final at = (map?['lastCheckAt'] as num?)?.toInt();
      return UsageMonitorStatus(
        status: (map?['status'] as String?) ?? 'off',
        lastCheckAt: at == null
            ? null
            : DateTime.fromMillisecondsSinceEpoch(at),
      );
    } on MissingPluginException {
      return const UsageMonitorStatus();
    }
  }

  @override
  Future<NotificationAccess> notificationAccess() async {
    if (!isAndroidPlatform) return NotificationAccess.blocked;
    try {
      return NotificationAccess.fromName(
        await usageChannel.invokeMethod<String>('notificationAccess'),
      );
    } on MissingPluginException {
      return NotificationAccess.blocked;
    }
  }

  @override
  Future<NotificationAccess> requestNotificationPermission() async {
    if (!isAndroidPlatform) return NotificationAccess.blocked;
    try {
      return NotificationAccess.fromName(
        await usageChannel.invokeMethod<String>(
          'requestNotificationPermission',
        ),
      );
    } on MissingPluginException {
      return NotificationAccess.blocked;
    }
  }

  @override
  Future<void> openNotificationSettings() async {
    if (!isAndroidPlatform) return;
    await usageChannel.invokeMethod<void>('openNotificationSettings');
  }

  @override
  Future<bool> hasUsageAccess() async {
    if (!isAndroidPlatform) return false;
    try {
      return await usageChannel.invokeMethod<bool>('hasPermission') ?? false;
    } on MissingPluginException {
      return false;
    }
  }
}
