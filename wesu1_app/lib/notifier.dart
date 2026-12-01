import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

/// Phone notifications raised by this app (connection and motion alerts).
class Notifier {
  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();
  bool _ready = false;
  String? lastError;

  Future<void> init() async {
    try {
      const settings = InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
        iOS: DarwinInitializationSettings(),
      );
      await _plugin.initialize(settings);
      _ready = true;
      lastError = null;
    } catch (e) {
      lastError = 'Notifier init failed: $e';
      debugPrint(lastError);
    }
  }

  Future<void> _show(int id, String channelId, String channelName,
      String title, String body,
      {bool alarm = false}) async {
    if (!_ready) return;
    try {
      await _plugin.show(
        id,
        title,
        body,
        NotificationDetails(
          android: AndroidNotificationDetails(
            channelId,
            channelName,
            importance: alarm ? Importance.max : Importance.high,
            priority: alarm ? Priority.max : Priority.high,
            category: alarm ? AndroidNotificationCategory.alarm : null,
            ticker: alarm ? title : null,
          ),
          iOS: const DarwinNotificationDetails(
            presentAlert: true,
            presentSound: true,
            interruptionLevel: InterruptionLevel.timeSensitive,
          ),
        ),
      );
      lastError = null;
    } catch (e) {
      lastError = 'Notification failed: $e';
      debugPrint(lastError);
    }
  }

  Future<void> connection(String title, String body) =>
      _show(1, 'watch_connection', 'Watch connection', title, body);

  Future<void> motion(String title, String body) =>
      _show(2, 'watch_motion', 'Motion alerts', title, body);

  /// Watch fall / cancel notify. Own channel id so Android does not reuse
  /// a channel created earlier at a lower importance.
  Future<void> fall(String title, String body) =>
      _show(4, 'watch_fall', 'Fall alerts', title, body, alarm: true);

  Future<void> test() => _show(3, 'watch_connection', 'Watch connection',
      'Test notification', 'Notifications from the WESU1 app are working.');
}
