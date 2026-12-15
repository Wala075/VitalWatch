import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../domain/models/antecedent.dart';
import 'cim10_catalogue.dart';
import 'icd_config.dart';

/// Entrée de la classification CIM-10.
class Cim10Entree {
  const Cim10Entree({
    required this.code,
    required this.titre,
    this.source = 'local',
    this.enfants = const [],
  });

  final String code;
  final String titre;

  /// 'oms' (validé par l'API officielle) ou 'local' (catalogue embarqué).
  final String source;

  /// Codes des sous-catégories (ex : J45 -> J45.0, J45.1...).
  final List<String> enfants;

  bool get officiel => source == 'oms';
}

class IcdApiException implements Exception {
  const IcdApiException(this.message, {this.nonConfiguree = false});

  final String message;

  /// true : pas de clés ICD-API (catalogue local seulement), pas une panne.
  final bool nonConfiguree;

  @override
  String toString() => message;
}

/// Client de l'API ICD de l'OMS (CIM-10).
///
/// * Jeton OAuth2 « client credentials » mis en cache jusqu'à expiration.
/// * GET https://id.who.int/icd/release/10/{release}/{code}
///   (Accept-Language fr, repli en anglais si le titre n'est pas traduit).
/// * Sans identifiants ou hors ligne : catalogue CIM-10 embarqué.
class IcdApiService {
  IcdApiService({http.Client? client}) : _client = client ?? http.Client();

  static const String _urlJeton =
      'https://icdaccessmanagement.who.int/connect/token';
  static const String _base = 'https://id.who.int/icd/release/10';
  static final RegExp formatCode = RegExp(r'^[A-Z][0-9]{2}(\.[0-9A-Z]{1,2})?$');

  final http.Client _client;

  static String? _jeton;
  static DateTime? _expiration;
  static final Map<String, Cim10Entree?> _cache = {};

  static String normaliserCode(String code) => code.trim().toUpperCase();

  static bool codeValide(String code) => formatCode.hasMatch(normaliserCode(code));

  Future<String> _obtenirJeton() async {
    final String? j = _jeton;
    final DateTime? exp = _expiration;
    if (j != null && exp != null && DateTime.now().isBefore(exp)) {
      return j;
    }
    final http.Response r = await _client.post(
      Uri.parse(_urlJeton),
      body: {
        'client_id': IcdConfig.clientId,
        'client_secret': IcdConfig.clientSecret,
        'scope': 'icdapi_access',
        'grant_type': 'client_credentials',
      },
    ).timeout(const Duration(seconds: 12));
    if (r.statusCode != 200) {
      throw IcdApiException('Authentification ICD-API refusée (${r.statusCode})');
    }
    final Map<String, dynamic> json = jsonDecode(r.body) as Map<String, dynamic>;
    final String jeton = json['access_token'] as String;
    final int duree = (json['expires_in'] as num?)?.toInt() ?? 3600;
    _jeton = jeton;
    _expiration = DateTime.now().add(Duration(seconds: duree - 60));
    return jeton;
  }

  /// Vérifie un code auprès de l'OMS et renvoie son intitulé officiel.
  /// null : code inexistant dans la CIM-10.
  /// Lève [IcdApiException] si l'API est injoignable ou non configurée.
  Future<Cim10Entree?> chercherCode(String code) async {
    final String c = normaliserCode(code);
    if (!codeValide(c)) {
      throw const IcdApiException('Format attendu : lettre + 2 chiffres (ex : I10, E11.9)');
    }
    if (_cache.containsKey(c)) {
      return _cache[c];
    }
    await IcdConfig.charger();
    if (!IcdConfig.estConfigure) {
      throw const IcdApiException(
        'ICD-API non configurée (assets/config/icd_api.json)',
        nonConfiguree: true,
      );
    }

    try {
      final String jeton = await _obtenirJeton();
      Cim10Entree? res = await _get(c, jeton, 'fr');
      res ??= await _get(c, jeton, 'en');
      _cache[c] = res;
      return res;
    } on IcdApiException {
      rethrow;
    } catch (e) {
      throw IcdApiException('ICD-API injoignable : $e');
    }
  }

  Future<Cim10Entree?> _get(String code, String jeton, String langue) async {
    final http.Response r = await _client.get(
      Uri.parse('$_base/${IcdConfig.release}/$code'),
      headers: {
        'Authorization': 'Bearer $jeton',
        'Accept': 'application/json',
        'Accept-Language': langue,
        'API-Version': 'v2',
      },
    ).timeout(const Duration(seconds: 12));

    if (r.statusCode == 404) {
      return null;
    }
    if (r.statusCode == 401) {
      _jeton = null;
      throw const IcdApiException('Jeton ICD-API expiré, réessayez');
    }
    if (r.statusCode != 200) {
      return null;
    }
    final Map<String, dynamic> json =
        jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>;
    final Object? titre = json['title'];
    String libelle = '';
    if (titre is Map<String, dynamic>) {
      libelle = (titre['@value'] as String?) ?? '';
    }
    if (libelle.isEmpty) {
      return null;
    }
    final List<String> enfants = [];
    final Object? child = json['child'];
    if (child is List) {
      for (final Object? uri in child) {
        if (uri is String) {
          enfants.add(uri.split('/').last);
        }
      }
    }
    return Cim10Entree(
      code: (json['code'] as String?) ?? code,
      titre: libelle,
      source: 'oms',
      enfants: enfants,
    );
  }

  /// Les clés ICD-API sont-elles présentes ? Sinon : catalogue local seul.
  static Future<bool> configuree() async {
    await IcdConfig.charger();
    return IcdConfig.estConfigure;
  }

  /// Recherche pour l'autocomplétion : catalogue local (texte ou code, filtré
  /// par [type] si donné) + validation en ligne si la saisie est un code.
  Future<List<Cim10Entree>> rechercher(String saisie, {TypeAntecedent? type}) async {
    final String q = saisie.trim();
    if (q.isEmpty) {
      return [];
    }
    final List<Cim10Entree> res = Cim10Catalogue.rechercher(q, type: type);
    if (codeValide(q)) {
      try {
        final Cim10Entree? officiel = await chercherCode(q);
        if (officiel != null) {
          res.removeWhere((Cim10Entree e) => e.code == officiel.code);
          res.insert(0, officiel);
        }
      } on IcdApiException {
        // Hors ligne : on garde les résultats locaux.
      }
    }
    return res;
  }
}
