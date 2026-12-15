/// Lieu géocodé (ville du patient -> coordonnées GPS).
class Lieu {
  const Lieu({
    required this.nom,
    required this.latitude,
    required this.longitude,
    this.pays,
  });

  /// Sousse : lieu par défaut si l'adresse du patient est introuvable.
  static const Lieu parDefaut = Lieu(
    nom: 'Sousse',
    latitude: 35.8254,
    longitude: 10.6370,
    pays: 'Tunisie',
  );

  final String nom;
  final double latitude;
  final double longitude;
  final String? pays;
}

/// Prévision d'une journée.
class JourMeteo {
  const JourMeteo({
    required this.date,
    required this.temperatureMax,
    required this.ressentieMax,
  });

  final DateTime date;
  final double temperatureMax;

  /// Température ressentie (chaleur + humidité), en °C.
  final double ressentieMax;
}

/// Météo actuelle + prévisions sur 3 jours (API Open-Meteo).
class Meteo {
  const Meteo({
    required this.lieu,
    required this.temperature,
    required this.ressentie,
    required this.humidite,
    required this.jours,
    required this.miseAJour,
  });

  final Lieu lieu;
  final double temperature;
  final double ressentie;
  final double humidite;
  final List<JourMeteo> jours;
  final DateTime miseAJour;

  /// Plus forte température ressentie attendue (aujourd'hui et prévisions).
  double get ressentieMaxPrevue {
    double m = ressentie;
    for (final JourMeteo j in jours) {
      if (j.ressentieMax > m) {
        m = j.ressentieMax;
      }
    }
    return m;
  }
}
