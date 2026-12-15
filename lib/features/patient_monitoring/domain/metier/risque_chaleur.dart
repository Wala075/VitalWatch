import '../models/antecedent.dart';
import '../models/meteo.dart';
import '../models/seuil.dart';
import 'seuils_par_defaut.dart';

enum NiveauChaleur { aucun, vigilance, canicule, extreme }

extension NiveauChaleurInfos on NiveauChaleur {
  String get libelle {
    switch (this) {
      case NiveauChaleur.aucun:
        return 'Pas de chaleur';
      case NiveauChaleur.vigilance:
        return 'Forte chaleur';
      case NiveauChaleur.canicule:
        return 'Canicule';
      case NiveauChaleur.extreme:
        return 'Canicule extrême';
    }
  }
}

/// Risque du patient face à la chaleur (0 = faible, 1 = modéré, 2 = élevé).
class RisqueChaleur {
  const RisqueChaleur({
    required this.meteo,
    required this.niveauChaleur,
    required this.vulnerabilites,
    required this.points,
    required this.conseils,
  });

  final Meteo meteo;
  final NiveauChaleur niveauChaleur;

  /// Raisons pour lesquelles le patient est fragile à la chaleur.
  final List<String> vulnerabilites;

  /// Points ajoutés au score de risque (0, 1 ou 2).
  final int points;
  final List<String> conseils;

  bool get vulnerable => vulnerabilites.isNotEmpty;

  /// Seuil de fièvre abaissé pendant la canicule chez un patient fragile
  /// (hyperthermie plus précoce et plus dangereuse).
  bool get ajusteSeuils => points >= 2;

  static const double temperatureMaxCanicule = 37.8;

  Seuil ajuster(Seuil s) {
    if (!ajusteSeuils || s.tempMax <= temperatureMaxCanicule) {
      return s;
    }
    return Seuil(
      id: s.id,
      patientId: s.patientId,
      poulsMin: s.poulsMin,
      poulsMax: s.poulsMax,
      tempMin: s.tempMin,
      tempMax: temperatureMaxCanicule,
      spo2Min: s.spo2Min,
    );
  }
}

/// Métier « chaleur » (inspiré des plans canicule) : croise la météo
/// Open-Meteo (température RESSENTIE) avec la fragilité du patient.
///
/// | Ressentie max | Niveau      | Patient non fragile | Patient fragile |
/// |---------------|-------------|---------------------|-----------------|
/// | < 32 °C       | aucun       | 0                   | 0               |
/// | 32 – 38 °C    | vigilance   | 0                   | 1               |
/// | 38 – 42 °C    | canicule    | 1                   | 2               |
/// | ≥ 42 °C       | extrême     | 2                   | 2               |
///
/// Fragile : âge ≥ 65 ou < 5 ans, maladie cardiaque (I..), respiratoire
/// chronique (J44, J96), diabète (E10, E11), rein (N18), ou diurétique.
class EvaluationChaleur {
  EvaluationChaleur._();

  /// Mots-clés d'un traitement diurétique (libellé sans accents).
  static const List<String> diuretiques = [
    'diuretique',
    'furosemide',
    'lasilix',
    'hydrochlorothiazide',
    'indapamide',
    'spironolactone',
  ];

  static NiveauChaleur niveau(double ressentieMax) {
    if (ressentieMax >= 42) {
      return NiveauChaleur.extreme;
    }
    if (ressentieMax >= 38) {
      return NiveauChaleur.canicule;
    }
    if (ressentieMax >= 32) {
      return NiveauChaleur.vigilance;
    }
    return NiveauChaleur.aucun;
  }

  static List<String> vulnerabilites(int age, List<Antecedent> antecedents) {
    final List<String> res = [];
    if (age >= 65) {
      res.add('Âge ≥ 65 ans');
    } else if (age < 5) {
      res.add('Jeune enfant (< 5 ans)');
    }
    bool coeur = false;
    bool poumon = false;
    bool diabete = false;
    bool rein = false;
    bool diuretique = false;
    for (final Antecedent a in antecedents) {
      final String code = (a.codeCim10 ?? '').toUpperCase();
      if (a.type == TypeAntecedent.chronique) {
        coeur = coeur || code.startsWith('I');
        poumon = poumon || code.startsWith('J44') || code.startsWith('J96');
        diabete = diabete || code.startsWith('E10') || code.startsWith('E11');
        rein = rein || code.startsWith('N18');
      }
      if (a.type == TypeAntecedent.traitement) {
        final String t = SeuilsParDefaut.sansAccent(a.libelle);
        for (final String mot in diuretiques) {
          if (t.contains(mot)) {
            diuretique = true;
          }
        }
      }
    }
    if (coeur) {
      res.add('Maladie cardio-vasculaire');
    }
    if (poumon) {
      res.add('Insuffisance respiratoire chronique');
    }
    if (diabete) {
      res.add('Diabète (déshydratation plus rapide)');
    }
    if (rein) {
      res.add('Maladie rénale chronique');
    }
    if (diuretique) {
      res.add('Traitement diurétique');
    }
    return res;
  }

  static RisqueChaleur evaluer({
    required Meteo meteo,
    required int age,
    List<Antecedent> antecedents = const [],
  }) {
    final NiveauChaleur n = niveau(meteo.ressentieMaxPrevue);
    final List<String> v = vulnerabilites(age, antecedents);
    final bool fragile = v.isNotEmpty;

    int points;
    switch (n) {
      case NiveauChaleur.aucun:
        points = 0;
        break;
      case NiveauChaleur.vigilance:
        points = fragile ? 1 : 0;
        break;
      case NiveauChaleur.canicule:
        points = fragile ? 2 : 1;
        break;
      case NiveauChaleur.extreme:
        points = 2;
        break;
    }

    final List<String> conseils = [];
    if (n != NiveauChaleur.aucun) {
      conseils.add('Boire au moins 1,5 L d\'eau par jour, sans attendre la soif');
      conseils.add('Éviter de sortir entre 11 h et 17 h');
      conseils.add('Rester au frais, se rafraîchir le corps');
    }
    if (points >= 2) {
      conseils.add('Seuil de fièvre abaissé à '
          '${RisqueChaleur.temperatureMaxCanicule.toString().replaceAll('.', ',')} °C '
          'pendant la canicule');
    }
    if (n != NiveauChaleur.aucun && v.contains('Traitement diurétique')) {
      conseils.add('Diurétique : demander au médecin s\'il faut adapter la dose');
    }

    return RisqueChaleur(
      meteo: meteo,
      niveauChaleur: n,
      vulnerabilites: v,
      points: points,
      conseils: conseils,
    );
  }
}
