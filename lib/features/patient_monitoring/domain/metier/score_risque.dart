import '../models/alerte.dart';
import '../models/antecedent.dart';
import '../models/type_mesure.dart';

enum NiveauRisque { faible, modere, eleve }

extension NiveauRisqueInfos on NiveauRisque {
  String get libelle {
    switch (this) {
      case NiveauRisque.faible:
        return 'Risque faible';
      case NiveauRisque.modere:
        return 'Risque modéré';
      case NiveauRisque.eleve:
        return 'Risque élevé';
    }
  }
}

/// Détail d'un critère du score (affiché à l'utilisateur).
class CritereScore {
  const CritereScore(this.libelle, this.points);

  final String libelle;
  final int points;
}

class ScoreRisque {
  const ScoreRisque({
    required this.valeur,
    required this.niveau,
    required this.criteres,
  });

  /// 0 à 100.
  final int valeur;
  final NiveauRisque niveau;
  final List<CritereScore> criteres;
}

/// Score de risque ADAPTÉ du NEWS2 (Royal College of Physicians) :
/// points par paramètre vital + facteurs de terrain.
///
/// Le NEWS2 complet compte 7 paramètres (fréquence respiratoire, SpO₂,
/// oxygène, pression systolique, pouls, conscience, température). Le module
/// en mesure 3 (pouls, SpO₂, température) avec les mêmes barèmes, et ajoute
/// le terrain, les alertes récentes et la chaleur.
///
/// * Paramètres vitaux : 0 à 3 points chacun (pouls, SpO2, température).
/// * Terrain : âge ≥ 65 (+1), maladies chroniques (+1 chacune, max 3).
/// * Historique : alertes ouvertes des dernières 24 h (urgence +2,
///   attention +1, max 3).
/// * Environnement : canicule chez un patient fragile (0 à 2, Open-Meteo).
///
/// Niveau : élevé si un paramètre vaut 3, si les vitaux totalisent ≥ 5
/// ou si une urgence est ouverte ; modéré si total ≥ 3 ; faible sinon.
class CalculScoreRisque {
  CalculScoreRisque._();

  /// Maximum atteignable : vitaux 9 (3 × 3) + terrain 4 (âge 1 + chroniques 3)
  /// + alertes 3 + chaleur 2 = 18 points -> 100.
  static const int maxVitaux = 9;
  static const int maxTerrain = 4;
  static const int maxAlertes = 3;
  static const int maxChaleur = 2;
  static const int totalMax = maxVitaux + maxTerrain + maxAlertes + maxChaleur;

  static int pointsPouls(double v) {
    if (v <= 40) {
      return 3;
    }
    if (v <= 50) {
      return 1;
    }
    if (v <= 90) {
      return 0;
    }
    if (v <= 110) {
      return 1;
    }
    if (v <= 130) {
      return 2;
    }
    return 3;
  }

  /// Échelle 2 du NEWS2 pour les insuffisants respiratoires (cible 88–92 %).
  static int pointsSpo2(double v, {bool echelle2 = false}) {
    if (echelle2) {
      if (v <= 83) {
        return 3;
      }
      if (v <= 85) {
        return 2;
      }
      if (v <= 87) {
        return 1;
      }
      return 0;
    }
    if (v <= 91) {
      return 3;
    }
    if (v <= 93) {
      return 2;
    }
    if (v <= 95) {
      return 1;
    }
    return 0;
  }

  static int pointsTemperature(double v) {
    if (v <= 35.0) {
      return 3;
    }
    if (v <= 36.0) {
      return 1;
    }
    if (v <= 38.0) {
      return 0;
    }
    if (v <= 39.0) {
      return 1;
    }
    return 2;
  }

  static ScoreRisque calculer({
    required Map<TypeMesure, double> dernieres,
    required int age,
    List<Antecedent> antecedents = const [],
    List<Alerte> alertesRecentes = const [],
    int pointsChaleur = 0,
    String libelleChaleur = 'Chaleur',
  }) {
    final List<CritereScore> criteres = [];
    int vitaux = 0;
    bool unParametreA3 = false;

    bool echelle2 = false;
    int nbChroniques = 0;
    for (final Antecedent a in antecedents) {
      if (a.type == TypeAntecedent.chronique) {
        nbChroniques++;
        final String c = (a.codeCim10 ?? '').toUpperCase();
        if (c.startsWith('J44') || c.startsWith('J96')) {
          echelle2 = true;
        }
      }
    }

    final double? pouls = dernieres[TypeMesure.pouls];
    if (pouls != null) {
      final int p = pointsPouls(pouls);
      vitaux += p;
      unParametreA3 = unParametreA3 || p == 3;
      criteres.add(CritereScore('Pouls ${TypeMesure.pouls.formater(pouls)}', p));
    }
    final double? spo2 = dernieres[TypeMesure.spo2];
    if (spo2 != null) {
      final int p = pointsSpo2(spo2, echelle2: echelle2);
      vitaux += p;
      unParametreA3 = unParametreA3 || p == 3;
      criteres.add(CritereScore(
        'SpO₂ ${TypeMesure.spo2.formater(spo2)}${echelle2 ? ' (échelle BPCO)' : ''}',
        p,
      ));
    }
    final double? temp = dernieres[TypeMesure.temperature];
    if (temp != null) {
      final int p = pointsTemperature(temp);
      vitaux += p;
      unParametreA3 = unParametreA3 || p == 3;
      criteres.add(CritereScore(
        'Température ${TypeMesure.temperature.formater(temp)}',
        p,
      ));
    }

    int terrain = 0;
    if (age >= 65) {
      terrain++;
      criteres.add(CritereScore('Âge $age ans (≥ 65)', 1));
    }
    final int ptsChroniques = nbChroniques > 3 ? 3 : nbChroniques;
    if (ptsChroniques > 0) {
      terrain += ptsChroniques;
      criteres.add(CritereScore('$nbChroniques maladie(s) chronique(s)', ptsChroniques));
    }

    int historique = 0;
    bool urgenceOuverte = false;
    for (final Alerte a in alertesRecentes) {
      if (!a.estOuverte || a.motif == MotifAlerte.batterie) {
        continue;
      }
      if (a.niveau == NiveauAlerte.urgence) {
        historique += 2;
        urgenceOuverte = true;
      } else if (a.niveau == NiveauAlerte.attention) {
        historique += 1;
      }
    }
    if (historique > maxAlertes) {
      historique = maxAlertes;
    }
    if (historique > 0) {
      criteres.add(CritereScore('Alertes ouvertes (24 h)', historique));
    }

    // Environnement : canicule (API Open-Meteo), 0 à 2 points.
    final int chaleur = pointsChaleur.clamp(0, maxChaleur);
    if (chaleur > 0) {
      criteres.add(CritereScore(libelleChaleur, chaleur));
    }

    final int total = vitaux + terrain + historique + chaleur;
    final NiveauRisque niveau;
    if (unParametreA3 || vitaux >= 5 || urgenceOuverte) {
      niveau = NiveauRisque.eleve;
    } else if (total >= 3) {
      niveau = NiveauRisque.modere;
    } else {
      niveau = NiveauRisque.faible;
    }

    int valeur = (total * 100 / totalMax).round();
    // Le chiffre reste cohérent avec la couleur affichée.
    if (niveau == NiveauRisque.eleve && valeur < 60) {
      valeur = 60;
    } else if (niveau == NiveauRisque.modere && valeur < 30) {
      valeur = 30;
    }
    if (valeur > 100) {
      valeur = 100;
    }

    return ScoreRisque(valeur: valeur, niveau: niveau, criteres: criteres);
  }
}
