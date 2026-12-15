import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

/// Résultat d'une recherche produit par code-barres.
typedef ProduitScanne = ({String titre, String? marque});

/// API publique de codes-barres (UPCitemdb, endpoint d'essai sans clé).
///
/// Le pharmacien scanne la boîte d'un médicament : le catalogue local est
/// interrogé en priorité (MedicamentRepository.parCodeBarres) ; s'il ne
/// connaît pas le code, cet API tente d'identifier le produit pour préremplir
/// la fiche du nouveau médicament.
///
/// Endpoint d'essai : quota limité mais suffisant pour une démonstration,
/// aucune clé n'est nécessaire. Toute erreur réseau est silencieuse : le scan
/// continue de fonctionner en local.
class CodeBarresApi {
  CodeBarresApi({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;

  static const Duration _delai = Duration(seconds: 10);

  /// Recherche un produit à partir de son code-barres (EAN-13, EAN-8, UPC…).
  /// Le paramètre `upc` de l'API accepte aussi les codes EAN, GTIN et ISBN.
  /// Renvoie null si le code est inconnu ou si l'appel échoue.
  Future<ProduitScanne?> rechercher(String code) async {
    final String c = code.trim();
    if (c.isEmpty) {
      return null;
    }
    try {
      final Uri uri = Uri.parse('https://api.upcitemdb.com/prod/trial/lookup')
          .replace(queryParameters: {'upc': c});
      final http.Response r = await _client.get(uri).timeout(_delai);
      if (r.statusCode != 200) {
        debugPrint('[CODE-BARRES] HTTP ${r.statusCode} pour $c');
        return null;
      }
      final Object? json = jsonDecode(r.body);
      if (json is! Map<String, dynamic>) {
        return null;
      }
      final String codeApi = (json['code'] ?? '') as String;
      if (codeApi != 'OK') {
        return null;
      }
      final Object? items = json['items'];
      if (items is! List || items.isEmpty) {
        return null;
      }
      final Object? premier = items.first;
      if (premier is! Map<String, dynamic>) {
        return null;
      }
      final String? titre = (premier['title'] ?? premier['description']) as String?;
      if (titre == null || titre.trim().isEmpty) {
        return null;
      }
      final String? marque = premier['brand'] as String?;
      debugPrint('[CODE-BARRES] Trouvé : $titre (${marque ?? '?'})');
      return (titre: titre.trim(), marque: marque);
    } catch (e) {
      debugPrint('[CODE-BARRES] Recherche échouée pour $c : $e');
      return null;
    }
  }
}
