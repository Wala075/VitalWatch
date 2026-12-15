import '../models/alerte.dart';
import '../models/seuil.dart';
import '../models/type_mesure.dart';

/// Classement d'une mesure par rapport aux seuils du patient.
///
/// * Normal : dans [min ; max].
/// * Attention : hors seuils.
/// * Urgence : hors seuils au-delà de la marge critique, ou valeur
///   absolument critique quel que soit le patient.
class Classificateur {
  Classificateur._();

  /// Marge au-delà du seuil qui fait passer en Urgence.
  static double margeBasse(TypeMesure t) {
    switch (t) {
      case TypeMesure.pouls:
        return 10; // ex. min 50 -> urgence sous 40
      case TypeMesure.temperature:
        return 1.0; // ex. min 36 -> urgence sous 35
      case TypeMesure.spo2:
        return 4; // ex. min 94 -> urgence sous 90
    }
  }

  static double margeHaute(TypeMesure t) {
    switch (t) {
      case TypeMesure.pouls:
        return 20; // ex. max 100 -> urgence au-dessus de 120
      case TypeMesure.temperature:
        return 1.5; // ex. max 38 -> urgence au-dessus de 39,5
      case TypeMesure.spo2:
        return 0;
    }
  }

  /// Valeurs critiques absolues (urgence pour tout patient).
  static bool estCritique(TypeMesure t, double v) {
    switch (t) {
      case TypeMesure.pouls:
        return v < 35 || v > 160;
      case TypeMesure.temperature:
        return v < 34 || v >= 40.5;
      case TypeMesure.spo2:
        return v < 85;
    }
  }

  static NiveauAlerte classer(TypeMesure t, double v, Seuil s) {
    if (estCritique(t, v)) {
      return NiveauAlerte.urgence;
    }
    final double? min = s.min(t);
    final double? max = s.max(t);

    if (min != null && v < min) {
      return v < min - margeBasse(t)
          ? NiveauAlerte.urgence
          : NiveauAlerte.attention;
    }
    if (max != null && v > max) {
      return v > max + margeHaute(t)
          ? NiveauAlerte.urgence
          : NiveauAlerte.attention;
    }
    return NiveauAlerte.normal;
  }

  /// Phrase explicative affichée dans la notification.
  static String expliquer(TypeMesure t, double v, Seuil s) {
    final double? min = s.min(t);
    final double? max = s.max(t);
    if (min != null && v < min) {
      return '${t.libelle} ${t.formater(v)} sous le seuil (${t.formater(min)})';
    }
    if (max != null && v > max) {
      return '${t.libelle} ${t.formater(v)} au-dessus du seuil (${t.formater(max)})';
    }
    return '${t.libelle} ${t.formater(v)}';
  }
}
