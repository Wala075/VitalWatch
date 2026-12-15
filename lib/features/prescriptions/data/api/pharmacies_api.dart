import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;

/// Pharmacie de Tunisie (données OpenStreetMap).
typedef Pharmacie = ({
  String nom,
  String? adresse,
  String? telephone,
  String? horaires,
  double latitude,
  double longitude,
});

/// Position du patient.
typedef PositionPatient = ({double latitude, double longitude});

/// Pharmacies de toute la Tunisie (module patient), sans aucune clé.
///
/// 1. Liste enregistrée dans l'app (`assets/config/pharmacies_tunisie.json`) :
///    affichée tout de suite, même si les serveurs sont en panne.
/// 2. Overpass (OpenStreetMap) : mise à jour en ligne. Une seule requête pour
///    tout le pays, donc la position du patient n'est jamais envoyée ici.
/// 3. Nominatim (OpenStreetMap) : adresse du patient → position.
/// 4. Itinéraire : Google Maps s'ouvre par lien universel.
///
/// Données © contributeurs OpenStreetMap, licence ODbL.
class PharmaciesApi {
  PharmaciesApi({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;

  static const String _fichier = 'assets/config/pharmacies_tunisie.json';

  static const Duration _delai = Duration(seconds: 12);

  /// Overpass est plus lent que le géocodage.
  static const Duration _delaiPharmacies = Duration(seconds: 45);

  /// Serveurs Overpass publics, essayés dans l'ordre.
  static const List<String> _serveurs = [
    'https://overpass-api.de/api/interpreter',
    'https://overpass.private.coffee/api/interpreter',
  ];

  static const String _requete = '[out:json][timeout:40];'
      'area["ISO3166-1"="TN"][admin_level=2]->.t;'
      'nwr[amenity=pharmacy](area.t);'
      'out center;';

  /// En dessous, la réponse est considérée comme incomplète (serveur en panne).
  static const int _minimum = 100;

  /// Pas d'accent dans un en-tête HTTP : Dart refuse la requête
  /// (FormatException) et l'appel ne part jamais.
  static const Map<String, String> _entetes = {
    'User-Agent': 'VitalWatch/1.0 (projet etudiant)',
    'Accept': 'application/json',
  };

  /// Dernière liste reçue en ligne, gardée tant que l'app est ouverte.
  static List<Pharmacie>? _cache;

  // ─────────────────────────────────────────────────────────────────────
  // Pharmacies
  // ─────────────────────────────────────────────────────────────────────

  /// Liste enregistrée dans l'app. Vide si le fichier est absent.
  Future<List<Pharmacie>> enregistrees() async {
    final List<Pharmacie>? cache = _cache;
    if (cache != null) {
      return cache;
    }
    try {
      return _lire(await rootBundle.loadString(_fichier));
    } catch (e) {
      debugPrint('[PHARMACIES] Liste enregistrée illisible : $e');
      return const [];
    }
  }

  /// Liste à jour depuis Overpass, ou null si aucun serveur ne répond.
  Future<List<Pharmacie>?> enLigne() async {
    final List<Pharmacie>? cache = _cache;
    if (cache != null) {
      return cache;
    }
    for (final String serveur in _serveurs) {
      try {
        final Uri uri = Uri.parse(serveur).replace(queryParameters: {'data': _requete});
        final http.Response r =
            await _client.get(uri, headers: _entetes).timeout(_delaiPharmacies);
        if (r.statusCode != 200) {
          debugPrint('[PHARMACIES] $serveur : HTTP ${r.statusCode}');
          continue;
        }
        final List<Pharmacie> res = _lire(utf8.decode(r.bodyBytes));
        if (res.length < _minimum) {
          debugPrint('[PHARMACIES] $serveur : réponse incomplète (${res.length})');
          continue;
        }
        debugPrint('[PHARMACIES] $serveur : ${res.length} pharmacies reçues');
        _cache = res;
        return res;
      } catch (e) {
        debugPrint('[PHARMACIES] $serveur : $e');
      }
    }
    return null;
  }

  /// Lit une réponse au format Overpass (même format pour le fichier).
  static List<Pharmacie> _lire(String brut) {
    final Object? json = jsonDecode(brut);
    final Object? elements = json is Map<String, dynamic> ? json['elements'] : null;
    if (elements is! List) {
      return const [];
    }
    final List<Pharmacie> res = [];
    for (final Object? e in elements) {
      if (e is! Map<String, dynamic>) {
        continue;
      }
      // Un bâtiment (way) donne son centre, un point (node) sa position.
      final Object? centre = e['center'];
      final Map<String, dynamic> point = centre is Map<String, dynamic> ? centre : e;
      final Object? lat = point['lat'];
      final Object? lng = point['lon'];
      if (lat is! num || lng is! num) {
        continue;
      }
      final Object? etiquettes = e['tags'];
      final Map<String, dynamic> tags =
          etiquettes is Map<String, dynamic> ? etiquettes : const {};
      final String adresse = [
        _texte(tags, const ['addr:street:fr', 'addr:street']),
        _texte(tags, const ['addr:city:fr', 'addr:city']),
      ].whereType<String>().join(', ');
      res.add((
        nom: _texte(tags, const ['name:fr', 'name', 'name:en', 'name:ar']) ?? 'Pharmacie',
        adresse: adresse.isEmpty ? null : adresse,
        telephone: _texte(tags, const ['phone', 'contact:phone']),
        horaires: _texte(tags, const ['opening_hours']),
        latitude: lat.toDouble(),
        longitude: lng.toDouble(),
      ));
    }
    return res;
  }

  static String? _texte(Map<String, dynamic> tags, List<String> cles) {
    for (final String cle in cles) {
      final Object? valeur = tags[cle];
      if (valeur is String && valeur.trim().isNotEmpty) {
        return valeur.trim();
      }
    }
    return null;
  }

  // ─────────────────────────────────────────────────────────────────────
  // Position du patient
  // ─────────────────────────────────────────────────────────────────────

  /// Géocode l'adresse du patient en Tunisie (Nominatim, sans clé).
  /// null si introuvable.
  Future<PositionPatient?> positionDepuisAdresse(String adresse) async {
    final String q = adresse.trim();
    if (q.isEmpty) {
      return null;
    }
    try {
      final Uri uri = Uri.parse('https://nominatim.openstreetmap.org/search').replace(
        queryParameters: {'q': q, 'format': 'json', 'limit': '1', 'countrycodes': 'tn'},
      );
      final http.Response r = await _client.get(uri, headers: _entetes).timeout(_delai);
      if (r.statusCode != 200) {
        debugPrint('[PHARMACIES] Nominatim HTTP ${r.statusCode}');
        return null;
      }
      final Object? json = jsonDecode(r.body);
      if (json is! List || json.isEmpty) {
        return null;
      }
      final Object? premier = json.first;
      if (premier is! Map<String, dynamic>) {
        return null;
      }
      final double? lat = double.tryParse('${premier['lat']}');
      final double? lng = double.tryParse('${premier['lon']}');
      if (lat == null || lng == null) {
        return null;
      }
      return (latitude: lat, longitude: lng);
    } catch (e) {
      debugPrint('[PHARMACIES] Géocodage impossible pour « $q » : $e');
      return null;
    }
  }

  // ─────────────────────────────────────────────────────────────────────
  // Itinéraire et distance
  // ─────────────────────────────────────────────────────────────────────

  /// Lien Google Maps : itinéraire vers la pharmacie.
  static Uri itineraire(Pharmacie p) {
    return Uri.parse(
      'https://www.google.com/maps/dir/?api=1'
      '&destination=${p.latitude},${p.longitude}&travelmode=driving',
    );
  }

  /// Distance à vol d'oiseau en kilomètres (haversine).
  static double distanceKm(PositionPatient p, Pharmacie ph) {
    const double rTerre = 6371;
    final double dLat = _rad(ph.latitude - p.latitude);
    final double dLng = _rad(ph.longitude - p.longitude);
    final double lat1 = _rad(p.latitude);
    final double lat2 = _rad(ph.latitude);
    final double a = math.sin(dLat / 2) * math.sin(dLat / 2) +
        math.cos(lat1) * math.cos(lat2) * math.sin(dLng / 2) * math.sin(dLng / 2);
    return 2 * rTerre * math.asin(math.sqrt(a));
  }

  static double _rad(double degre) => degre * math.pi / 180;
}
