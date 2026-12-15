import 'dart:math' as math;

import '../models/antecedent.dart';
import '../models/seuil.dart';

/// Proposition de seuils + justification de chaque ajustement.
class SeuilPropose {
  const SeuilPropose(this.seuil, this.justifications);

  final Seuil seuil;
  final List<String> justifications;
}

/// Seuils par défaut selon l'âge, puis ajustés selon les pathologies
/// (codes CIM-10 des maladies chroniques) et les traitements.
///
/// Ordre d'application, pour que le résultat ne dépende pas de l'ordre
/// des antécédents dans le dossier :
/// 1. âge (7 tranches) ;
/// 2. règles qui ÉLARGISSENT la plage tolérée (insuffisance respiratoire,
///    FA, grossesse, bêtabloquant) ;
/// 3. règles qui RESTREIGNENT la plage (insuffisance cardiaque, cardiopathie
///    ischémique, immunodépression) : appliquées en dernier, la limite la
///    plus protectrice l'emporte en cas de conflit.
class SeuilsParDefaut {
  SeuilsParDefaut._();

  /// Mots-clés d'un traitement bêtabloquant (libellé saisi, sans accents).
  static const List<String> betaBloquants = [
    'betabloquant',
    'beta-bloquant',
    'bisoprolol',
    'atenolol',
    'propranolol',
    'metoprolol',
    'nebivolol',
    'carvedilol',
    'sotalol',
  ];

  static SeuilPropose proposer({
    required int patientId,
    required int age,
    List<Antecedent> antecedents = const [],
  }) {
    final List<String> raisons = [];

    // ---- 1. Âge : fréquence cardiaque de repos de référence ----
    double poulsMin;
    double poulsMax;
    if (age < 1) {
      poulsMin = 100;
      poulsMax = 160;
    } else if (age < 3) {
      poulsMin = 90;
      poulsMax = 150;
    } else if (age < 6) {
      poulsMin = 80;
      poulsMax = 140;
    } else if (age < 12) {
      poulsMin = 70;
      poulsMax = 120;
    } else if (age < 18) {
      poulsMin = 60;
      poulsMax = 100;
    } else if (age < 65) {
      poulsMin = 50;
      poulsMax = 100;
    } else {
      poulsMin = 50;
      poulsMax = 110;
    }
    raisons.add('Âge $age ans : pouls de référence '
        '${poulsMin.toInt()}–${poulsMax.toInt()} bpm');

    double tempMin = 36.0;
    double tempMax = 38.0;
    double spo2Min = 94;

    // ---- Lecture du dossier : maladies chroniques et traitements ----
    final List<String> codes = [];
    bool betaBloquant = false;
    for (final Antecedent a in antecedents) {
      if (a.type == TypeAntecedent.chronique) {
        final String? c = a.codeCim10;
        if (c != null && c.isNotEmpty) {
          codes.add(c.toUpperCase());
        }
      } else if (a.type == TypeAntecedent.traitement) {
        final String l = sansAccent(a.libelle);
        for (final String mot in betaBloquants) {
          if (l.contains(mot)) {
            betaBloquant = true;
          }
        }
      }
    }

    // ---- 2. Règles qui élargissent la plage tolérée ----
    bool maxElargi = false;
    if (_aCode(codes, ['J44', 'J96', 'E84', 'J47', 'J84'])) {
      spo2Min = math.min(spo2Min, 88.0);
      raisons.add('Insuffisance respiratoire chronique (BPCO…) : '
          'cible SpO₂ 88–92 %, seuil abaissé à 88 %');
    }
    if (_aCode(codes, ['I48'])) {
      maxElargi = maxElargi || poulsMax < 110;
      poulsMax = math.max(poulsMax, 110.0);
      raisons.add('Fibrillation auriculaire : contrôle de fréquence < 110 bpm');
    }
    if (_aCode(codes, ['O'])) {
      maxElargi = maxElargi || poulsMax < 110;
      poulsMax = math.max(poulsMax, 110.0);
      raisons.add('Grossesse : pouls physiologiquement plus élevé (max 110 bpm)');
    }
    if (betaBloquant) {
      poulsMin = math.min(poulsMin, 45.0);
      raisons.add('Traitement bêtabloquant : bradycardie tolérée jusqu\'à 45 bpm');
    }

    // ---- 3. Règles qui restreignent : la plus protectrice l'emporte ----
    final double maxAvantRestriction = poulsMax;
    if (_aCode(codes, ['I50'])) {
      poulsMax = math.min(poulsMax, 100.0);
      spo2Min = math.min(spo2Min, 92.0);
      raisons.add('Insuffisance cardiaque : pouls max 100 bpm, SpO₂ min 92 %');
    }
    if (_aCode(codes, ['I20', 'I21', 'I22', 'I23', 'I24', 'I25'])) {
      poulsMax = math.min(poulsMax, 90.0);
      raisons.add('Cardiopathie ischémique : pouls max abaissé à 90 bpm');
    }
    if (_aCode(codes, ['D70', 'D80', 'D81', 'D82', 'D83', 'D84', 'B20', 'Z94'])) {
      tempMax = math.min(tempMax, 37.8);
      raisons.add('Immunodépression : fièvre détectée dès 37,8 °C');
    }
    if (maxElargi && poulsMax < maxAvantRestriction) {
      raisons.add('Règles en conflit : la limite la plus protectrice '
          '(${poulsMax.toInt()} bpm) est retenue');
    }

    // ---- Informations sans changement de seuil ----
    if (_aCode(codes, ['I10', 'I11', 'I12', 'I13', 'I15'])) {
      raisons.add('Hypertension : surveillance standard du pouls');
    }
    if (_aCode(codes, ['E05'])) {
      raisons.add('Hyperthyroïdie : vigilance sur la tachycardie');
    }

    // ---- Cohérence : au moins 20 bpm entre min et max ----
    if (poulsMax - poulsMin < 20) {
      poulsMin = poulsMax - 20;
      raisons.add('Pouls min ramené à ${poulsMin.toInt()} bpm '
          '(écart minimal de 20 bpm avec le max)');
    }

    if (raisons.length == 1) {
      raisons.add('Aucune pathologie modifiant les seuils');
    }

    return SeuilPropose(
      Seuil(
        patientId: patientId,
        poulsMin: poulsMin,
        poulsMax: poulsMax,
        tempMin: tempMin,
        tempMax: tempMax,
        spo2Min: spo2Min,
      ),
      raisons,
    );
  }

  static bool _aCode(List<String> codes, List<String> prefixes) {
    for (final String c in codes) {
      for (final String p in prefixes) {
        if (c.startsWith(p)) {
          return true;
        }
      }
    }
    return false;
  }

  /// Minuscules sans accents (« Bêtabloquant » -> « betabloquant »).
  static String sansAccent(String s) {
    const String avec = 'àâäáãéèêëíìîïóòôöõúùûüçñ';
    const String sans = 'aaaaaeeeeiiiiooooouuuucn';
    final StringBuffer b = StringBuffer();
    for (final int r in s.toLowerCase().runes) {
      final String ch = String.fromCharCode(r);
      final int i = avec.indexOf(ch);
      b.write(i < 0 ? ch : sans[i]);
    }
    return b.toString();
  }
}
