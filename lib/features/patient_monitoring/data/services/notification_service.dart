import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import '../../domain/models/alerte.dart';

/// Notifications locales du suivi vital (initialisées au premier usage).
class NotificationService {
  NotificationService._();

  static final NotificationService instance = NotificationService._();

  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();
  Future<bool>? _init;
  int _compteur = 0;

  Future<bool> _initialiser() async {
    if (kIsWeb) {
      return false;
    }
    try {
      const InitializationSettings reglages = InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
        iOS: DarwinInitializationSettings(),
      );
      await _plugin.initialize(reglages);
      final AndroidFlutterLocalNotificationsPlugin? android =
          _plugin.resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin>();
      await android?.requestNotificationsPermission();
      return true;
    } catch (e) {
      debugPrint('Notifications indisponibles : $e');
      return false;
    }
  }

  Future<void> notifier({
    required String titre,
    required String message,
    required NiveauAlerte niveau,
  }) async {
    final bool ok = await (_init ??= _initialiser());
    if (!ok) {
      return;
    }
    final bool urgence = niveau == NiveauAlerte.urgence;
    final NotificationDetails details = NotificationDetails(
      android: AndroidNotificationDetails(
        urgence ? 'vitalwatch_urgence' : 'vitalwatch_attention',
        urgence ? 'Alertes urgentes' : 'Alertes de surveillance',
        channelDescription: 'Alertes du suivi des constantes vitales',
        importance: urgence ? Importance.max : Importance.high,
        priority: urgence ? Priority.max : Priority.high,
        category: AndroidNotificationCategory.alarm,
        ticker: titre,
      ),
      iOS: const DarwinNotificationDetails(
        presentAlert: true,
        presentSound: true,
      ),
    );
    try {
      await _plugin.show(_compteur++, titre, message, details);
    } catch (e) {
      debugPrint('Échec de la notification : $e');
    }
  }
}
