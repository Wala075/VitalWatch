import '../models/mesure.dart';

enum PeriodeCourbe { jour, semaine, mois }

extension PeriodeCourbeInfos on PeriodeCourbe {
  String get libelle {
    switch (this) {
      case PeriodeCourbe.jour:
        return 'Jour';
      case PeriodeCourbe.semaine:
        return 'Semaine';
      case PeriodeCourbe.mois:
        return 'Mois';
    }
  }

  Duration get duree {
    switch (this) {
      case PeriodeCourbe.jour:
        return const Duration(hours: 24);
      case PeriodeCourbe.semaine:
        return const Duration(days: 7);
      case PeriodeCourbe.mois:
        return const Duration(days: 30);
    }
  }

  /// Taille d'un regroupement : 30 min / 4 h / 1 jour.
  Duration get pas {
    switch (this) {
      case PeriodeCourbe.jour:
        return const Duration(minutes: 30);
      case PeriodeCourbe.semaine:
        return const Duration(hours: 4);
      case PeriodeCourbe.mois:
        return const Duration(days: 1);
    }
  }
}

/// Point de courbe : moyenne, min et max d'un regroupement.
class PointCourbe {
  const PointCourbe({
    required this.date,
    required this.moyenne,
    required this.min,
    required this.max,
    required this.nb,
  });

  final DateTime date;
  final double moyenne;
  final double min;
  final double max;
  final int nb;
}

class StatsMesures {
  const StatsMesures({
    required this.min,
    required this.max,
    required this.moyenne,
    required this.nb,
  });

  final double min;
  final double max;
  final double moyenne;
  final int nb;
}

class Agregation {
  Agregation._();

  /// Regroupe les mesures (d'un même type) par tranche de [pas]
  /// entre [debut] et [fin]. Les tranches vides sont ignorées.
  static List<PointCourbe> regrouper(
    List<Mesure> mesures, {
    required DateTime debut,
    required DateTime fin,
    required Duration pas,
  }) {
    final int pasMs = pas.inMilliseconds;
    final Map<int, List<double>> tranches = {};
    for (final Mesure m in mesures) {
      if (m.dateHeure.isBefore(debut) || m.dateHeure.isAfter(fin)) {
        continue;
      }
      final int i = m.dateHeure.difference(debut).inMilliseconds ~/ pasMs;
      tranches.putIfAbsent(i, () => []).add(m.valeur);
    }

    final List<int> indices = tranches.keys.toList()..sort();
    final List<PointCourbe> points = [];
    for (final int i in indices) {
      final List<double> v = tranches[i]!;
      double s = 0;
      double mn = v.first;
      double mx = v.first;
      for (final double x in v) {
        s += x;
        if (x < mn) {
          mn = x;
        }
        if (x > mx) {
          mx = x;
        }
      }
      points.add(PointCourbe(
        // Milieu de la tranche.
        date: debut.add(Duration(milliseconds: i * pasMs + pasMs ~/ 2)),
        moyenne: s / v.length,
        min: mn,
        max: mx,
        nb: v.length,
      ));
    }
    return points;
  }

  static StatsMesures? stats(List<Mesure> mesures) {
    if (mesures.isEmpty) {
      return null;
    }
    double s = 0;
    double mn = mesures.first.valeur;
    double mx = mesures.first.valeur;
    for (final Mesure m in mesures) {
      s += m.valeur;
      if (m.valeur < mn) {
        mn = m.valeur;
      }
      if (m.valeur > mx) {
        mx = m.valeur;
      }
    }
    return StatsMesures(min: mn, max: mx, moyenne: s / mesures.length, nb: mesures.length);
  }
}
