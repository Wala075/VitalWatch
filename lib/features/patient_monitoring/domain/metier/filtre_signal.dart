import '../models/type_mesure.dart';

/// Résultat du filtrage d'une lecture brute.
class ResultatFiltre {
  const ResultatFiltre.acceptee(double this.valeurLissee)
      : rejetee = false,
        raison = null;

  const ResultatFiltre.rejetee(String this.raison)
      : rejetee = true,
        valeurLissee = null;

  final bool rejetee;

  /// Moyenne glissante après ajout de la lecture (si acceptée).
  final double? valeurLissee;
  final String? raison;
}

/// Filtrage du signal capteur, un état par grandeur :
/// 1. rejet hors bornes physiologiques (erreur capteur) ;
/// 2. rejet des pics : écart à la médiane de la fenêtre > [TypeMesure.ecartMax] ;
/// 3. lissage par moyenne glissante sur [taille] valeurs.
/// Si [rejetsAvantReset] rejets se suivent, le niveau a réellement changé :
/// la fenêtre est réinitialisée pour suivre la nouvelle valeur.
class FiltreSignal {
  FiltreSignal({this.taille = 5, this.rejetsAvantReset = 3});

  final int taille;
  final int rejetsAvantReset;

  final Map<TypeMesure, List<double>> _fenetres = {};
  final Map<TypeMesure, int> _rejetsConsecutifs = {};
  final Map<TypeMesure, List<double>> _rejetees = {};

  ResultatFiltre ajouter(TypeMesure type, double valeur) {
    if (valeur.isNaN || valeur < type.borneMin || valeur > type.borneMax) {
      return ResultatFiltre.rejetee(
        'Hors bornes physiologiques (${type.formater(valeur)})',
      );
    }

    final List<double> fenetre = _fenetres.putIfAbsent(type, () => []);
    final List<double> rejetees = _rejetees.putIfAbsent(type, () => []);

    if (fenetre.length >= 3) {
      final double m = mediane(fenetre);
      if ((valeur - m).abs() > type.ecartMax) {
        final int n = (_rejetsConsecutifs[type] ?? 0) + 1;
        rejetees.add(valeur);
        if (n < rejetsAvantReset) {
          _rejetsConsecutifs[type] = n;
          return ResultatFiltre.rejetee(
            'Valeur aberrante (écart de ${(valeur - m).abs().toStringAsFixed(1)} '
            'avec la médiane ${m.toStringAsFixed(1)})',
          );
        }
        // Changement de niveau confirmé : on repart des dernières valeurs.
        fenetre
          ..clear()
          ..addAll(rejetees);
        rejetees.clear();
        _rejetsConsecutifs[type] = 0;
        return ResultatFiltre.acceptee(moyenne(fenetre));
      }
    }

    _rejetsConsecutifs[type] = 0;
    rejetees.clear();
    fenetre.add(valeur);
    while (fenetre.length > taille) {
      fenetre.removeAt(0);
    }
    return ResultatFiltre.acceptee(moyenne(fenetre));
  }

  void reinitialiser() {
    _fenetres.clear();
    _rejetsConsecutifs.clear();
    _rejetees.clear();
  }

  static double moyenne(List<double> v) {
    double s = 0;
    for (final double x in v) {
      s += x;
    }
    return v.isEmpty ? 0 : s / v.length;
  }

  static double mediane(List<double> v) {
    final List<double> t = List<double>.from(v)..sort();
    final int n = t.length;
    if (n == 0) {
      return 0;
    }
    if (n % 2 == 1) {
      return t[n ~/ 2];
    }
    return (t[n ~/ 2 - 1] + t[n ~/ 2]) / 2;
  }
}
