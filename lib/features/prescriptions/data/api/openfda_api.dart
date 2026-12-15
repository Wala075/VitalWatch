import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../../domain/substitution_generique.dart';

/// API openFDA (FDA américaine, gratuite, sans clé).
///
/// Métier 5, contrôle de validation : pour chaque médicament de l'ordonnance,
/// la notice FDA (drug/label) est interrogée ; si la section « drug
/// interactions » mentionne un autre médicament de l'ordonnance, un
/// avertissement est ajouté au contrôle de validation.
///
/// Les DCI françaises sont traduites par la même table que RxNorm
/// ([SubstitutionGenerique.dciAnglais]) : un médicament non traduit est
/// simplement ignoré. Toute erreur réseau est silencieuse : la validation
/// ne dépend jamais de l'état du réseau.
class OpenFdaApi {
  OpenFdaApi({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;

  static const Duration _delai = Duration(seconds: 8);

  /// Renvoie les avertissements d'interaction entre ces médicaments.
  /// Liste vide : aucune interaction signalée, ou appel impossible.
  Future<List<String>> interactions(List<({String libelle, String dci})> medicaments) async {
    if (medicaments.length < 2) {
      return const [];
    }

    // Traduction FR → nom US ; on ne garde que les médicaments traduisibles.
    final List<({String libelle, String anglais})> connus = [];
    for (final m in medicaments) {
      final String? anglais = SubstitutionGenerique.dciAnglais[m.dci.toLowerCase().trim()];
      if (anglais != null) {
        connus.add((libelle: m.libelle, anglais: anglais));
      }
    }
    if (connus.length < 2) {
      return const [];
    }

    final List<String> res = [];
    final Set<String> pairesVues = {};
    for (int i = 0; i < connus.length; i++) {
      final String texte = await _texteInteractions(connus[i].anglais);
      if (texte.isEmpty) {
        continue;
      }
      for (int j = 0; j < connus.length; j++) {
        if (i == j) {
          continue;
        }
        final String paire =
            i < j ? '${connus[i].anglais}|${connus[j].anglais}' : '${connus[j].anglais}|${connus[i].anglais}';
        if (pairesVues.contains(paire)) {
          continue;
        }
        if (texte.toLowerCase().contains(connus[j].anglais.toLowerCase())) {
          pairesVues.add(paire);
          res.add(
            '${connus[i].libelle} + ${connus[j].libelle} : interaction signalée '
            'dans la notice FDA — à surveiller.',
          );
        }
      }
    }
    return res;
  }

  /// Section « drug_interactions » de la notice FDA du médicament.
  Future<String> _texteInteractions(String nomAnglais) async {
    try {
      final Uri uri = Uri.parse('https://api.fda.gov/drug/label.json').replace(
        queryParameters: {
          'search': 'openfda.generic_name:"$nomAnglais" AND _exists_:drug_interactions',
          'limit': '1',
        },
      );
      final http.Response r = await _client.get(uri).timeout(_delai);
      if (r.statusCode != 200) {
        return '';
      }
      final Object? json = jsonDecode(r.body);
      if (json is! Map<String, dynamic>) {
        return '';
      }
      final Object? resultats = json['results'];
      if (resultats is! List || resultats.isEmpty) {
        return '';
      }
      final Object? premier = resultats.first;
      if (premier is! Map<String, dynamic>) {
        return '';
      }
      final Object? sections = premier['drug_interactions'];
      if (sections is! List) {
        return '';
      }
      return sections.join(' ');
    } catch (e) {
      debugPrint('[OPENFDA] Interactions indisponibles pour $nomAnglais : $e');
      return '';
    }
  }
}
