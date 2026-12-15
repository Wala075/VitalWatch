import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../domain/models/meteo.dart';

class MeteoException implements Exception {
  const MeteoException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Client de l'API Open-Meteo (gratuite, sans clé) :
/// 1. géocodage de la ville du patient (champ « adresse ») ;
/// 2. météo actuelle + température ressentie max sur 3 jours.
/// Réponses mises en cache 30 minutes.
class OpenMeteoService {
  OpenMeteoService({http.Client? client}) : _client = client ?? http.Client();

  static const String _urlGeocodage =
      'https://geocoding-api.open-meteo.com/v1/search';
  static const String _urlPrevision = 'https://api.open-meteo.com/v1/forecast';
  static const Duration dureeCache = Duration(minutes: 30);

  final http.Client _client;

  static final Map<String, Lieu> _lieux = {};
  static final Map<String, Meteo> _meteos = {};

  /// Ville -> coordonnées. Adresse vide ou introuvable : Sousse.
  Future<Lieu> geocoder(String adresse) async {
    final String ville = adresse.split(',').first.trim();
    if (ville.isEmpty) {
      return Lieu.parDefaut;
    }
    final String cle = ville.toLowerCase();
    final Lieu? enCache = _lieux[cle];
    if (enCache != null) {
      return enCache;
    }
    final Uri uri = Uri.parse(_urlGeocodage).replace(queryParameters: {
      'name': ville,
      'count': '1',
      'language': 'fr',
      'format': 'json',
    });
    final http.Response r =
        await _client.get(uri).timeout(const Duration(seconds: 10));
    if (r.statusCode != 200) {
      throw MeteoException('Géocodage indisponible (${r.statusCode})');
    }
    final Lieu lieu = lireLieu(jsonDecode(utf8.decode(r.bodyBytes))) ?? Lieu.parDefaut;
    _lieux[cle] = lieu;
    return lieu;
  }

  /// Météo du lieu (cache 30 min).
  Future<Meteo> meteo(Lieu lieu) async {
    final String cle = '${lieu.latitude.toStringAsFixed(2)},'
        '${lieu.longitude.toStringAsFixed(2)}';
    final Meteo? enCache = _meteos[cle];
    if (enCache != null &&
        DateTime.now().difference(enCache.miseAJour) < dureeCache) {
      return enCache;
    }
    final Uri uri = Uri.parse(_urlPrevision).replace(queryParameters: {
      'latitude': lieu.latitude.toString(),
      'longitude': lieu.longitude.toString(),
      'current': 'temperature_2m,apparent_temperature,relative_humidity_2m',
      'daily': 'temperature_2m_max,apparent_temperature_max',
      'timezone': 'auto',
      'forecast_days': '3',
    });
    final http.Response r =
        await _client.get(uri).timeout(const Duration(seconds: 10));
    if (r.statusCode != 200) {
      throw MeteoException('Météo indisponible (${r.statusCode})');
    }
    final Meteo m = lireMeteo(jsonDecode(utf8.decode(r.bodyBytes)), lieu);
    _meteos[cle] = m;
    return m;
  }

  /// Météo de la ville du patient.
  Future<Meteo> meteoPourAdresse(String adresse) async {
    try {
      return await meteo(await geocoder(adresse));
    } on MeteoException {
      rethrow;
    } catch (e) {
      throw MeteoException('Météo injoignable : $e');
    }
  }

  // ------------------------------------------------------------------
  // Lecture du JSON (statique : testée sans réseau)
  // ------------------------------------------------------------------

  /// {"results": [{"name", "latitude", "longitude", "country"}]}
  static Lieu? lireLieu(Object? json) {
    if (json is! Map<String, dynamic>) {
      return null;
    }
    final Object? results = json['results'];
    if (results is! List || results.isEmpty) {
      return null;
    }
    final Object? r = results.first;
    if (r is! Map<String, dynamic>) {
      return null;
    }
    final Object? lat = r['latitude'];
    final Object? lon = r['longitude'];
    if (lat is! num || lon is! num) {
      return null;
    }
    return Lieu(
      nom: (r['name'] as String?) ?? '',
      latitude: lat.toDouble(),
      longitude: lon.toDouble(),
      pays: r['country'] as String?,
    );
  }

  /// {"current": {...}, "daily": {"time": [], "temperature_2m_max": [], ...}}
  static Meteo lireMeteo(Object? json, Lieu lieu) {
    if (json is! Map<String, dynamic>) {
      throw const MeteoException('Réponse météo invalide');
    }
    final Object? current = json['current'];
    final Object? daily = json['daily'];
    if (current is! Map<String, dynamic> || daily is! Map<String, dynamic>) {
      throw const MeteoException('Réponse météo incomplète');
    }
    final List<JourMeteo> jours = [];
    final Object? dates = daily['time'];
    final Object? max = daily['temperature_2m_max'];
    final Object? ressentie = daily['apparent_temperature_max'];
    if (dates is List && max is List && ressentie is List) {
      for (int i = 0; i < dates.length && i < max.length && i < ressentie.length; i++) {
        final Object? d = dates[i];
        final Object? t = max[i];
        final Object? a = ressentie[i];
        if (d is String && t is num && a is num) {
          jours.add(JourMeteo(
            date: DateTime.parse(d),
            temperatureMax: t.toDouble(),
            ressentieMax: a.toDouble(),
          ));
        }
      }
    }
    return Meteo(
      lieu: lieu,
      temperature: _nombre(current['temperature_2m']),
      ressentie: _nombre(current['apparent_temperature']),
      humidite: _nombre(current['relative_humidity_2m']),
      jours: jours,
      miseAJour: DateTime.now(),
    );
  }

  static double _nombre(Object? v) => v is num ? v.toDouble() : 0;
}
