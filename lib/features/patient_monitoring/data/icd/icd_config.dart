import 'dart:convert';

import 'package:flutter/services.dart';

/// Identifiants WHO ICD-API (https://icd.who.int/icdapi > Register),
/// lus depuis assets/config/icd_api.json (ignoré par Git).
/// Modèle : assets/config/icd_api.example.json
class IcdConfig {
  IcdConfig._();

  static const String _fichier = 'assets/config/icd_api.json';

  static String clientId = const String.fromEnvironment('ICD_CLIENT_ID');
  static String clientSecret = const String.fromEnvironment('ICD_CLIENT_SECRET');

  /// Version publiée de la CIM-10 interrogée.
  static String release = '2019';

  static bool _charge = false;

  static bool get estConfigure => clientId.isNotEmpty && clientSecret.isNotEmpty;

  static Future<void> charger() async {
    if (_charge) {
      return;
    }
    _charge = true;
    try {
      final String brut = await rootBundle.loadString(_fichier);
      final Object? json = jsonDecode(brut);
      if (json is Map<String, dynamic>) {
        clientId = _lire(json, 'ICD_CLIENT_ID', clientId);
        clientSecret = _lire(json, 'ICD_CLIENT_SECRET', clientSecret);
        release = _lire(json, 'ICD10_RELEASE', release);
      }
    } catch (_) {
      // Fichier absent : seul le catalogue local CIM-10 est utilisé.
    }
  }

  static String _lire(Map<String, dynamic> json, String cle, String defaut) {
    final Object? v = json[cle];
    if (v is String && v.trim().isNotEmpty) {
      return v.trim();
    }
    return defaut;
  }
}
