/// Grandeurs vitales suivies par le module.
enum TypeMesure { pouls, temperature, spo2 }

extension TypeMesureInfos on TypeMesure {
  String get libelle {
    switch (this) {
      case TypeMesure.pouls:
        return 'Pouls';
      case TypeMesure.temperature:
        return 'Température';
      case TypeMesure.spo2:
        return 'SpO₂';
    }
  }

  /// Libellé sans caractère spécial (export CSV / PDF).
  String get libelleSimple {
    switch (this) {
      case TypeMesure.pouls:
        return 'Pouls';
      case TypeMesure.temperature:
        return 'Temperature';
      case TypeMesure.spo2:
        return 'SpO2';
    }
  }

  String get unite {
    switch (this) {
      case TypeMesure.pouls:
        return 'bpm';
      case TypeMesure.temperature:
        return '°C';
      case TypeMesure.spo2:
        return '%';
    }
  }

  /// Bornes physiologiquement possibles : en dehors, c'est une erreur capteur.
  double get borneMin {
    switch (this) {
      case TypeMesure.pouls:
        return 25;
      case TypeMesure.temperature:
        return 30;
      case TypeMesure.spo2:
        return 50;
    }
  }

  double get borneMax {
    switch (this) {
      case TypeMesure.pouls:
        return 250;
      case TypeMesure.temperature:
        return 43;
      case TypeMesure.spo2:
        return 100;
    }
  }

  /// Écart maximal toléré avec la médiane de la fenêtre glissante
  /// (au-delà : valeur aberrante, ex. doigt mal posé sur le capteur).
  double get ecartMax {
    switch (this) {
      case TypeMesure.pouls:
        return 30;
      case TypeMesure.temperature:
        return 1.5;
      case TypeMesure.spo2:
        return 6;
    }
  }

  int get decimales => this == TypeMesure.temperature ? 1 : 0;

  String formater(double v) => '${v.toStringAsFixed(decimales)} $unite';

  static TypeMesure depuisNom(String nom) {
    for (final TypeMesure t in TypeMesure.values) {
      if (t.name == nom) {
        return t;
      }
    }
    return TypeMesure.pouls;
  }
}
