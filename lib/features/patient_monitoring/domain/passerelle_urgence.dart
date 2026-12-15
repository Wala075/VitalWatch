/// Passerelle du module 2 vers le module 3 (Ambulances & Interventions).
///
/// Partage des rôles, sans doublon :
/// * module 2 (Patients & Suivi vital) **détecte** : seuils, classement,
///   score de risque, alertes cliniques ;
/// * module 3 (Ambulances) **intervient** : SOS, appel à l'aide, dispatch
///   d'une ambulance.
///
/// Quand une alerte Urgence est créée, `MonitoringManager` la transmet ici.
/// Sur la branche du module 2 seule, rien n'est envoyé ([PasserelleAbsente]).
/// À la fusion, le module 3 fournit l'implémentation qui appelle son
/// `DispatchController.instance.creerDepuisAlerte(...)` :
///
/// ```dart
/// PasserelleUrgence.instance = PasserelleAmbulances(); // code du module 3
/// ```
abstract class PasserelleUrgence {
  static PasserelleUrgence instance = const PasserelleAbsente();

  /// Le module 3 est-il branché ?
  bool get disponible;

  /// Transmet une alerte Urgence au module 3, qui décide de l'intervention.
  /// [critique] : valeur critique absolue (ex. pouls > 160 bpm).
  /// Renvoie true si la demande a été transmise.
  Future<bool> transmettreUrgence({
    required int patientId,
    required int alerteId,
    required bool critique,
  });
}

/// Implémentation par défaut : module 3 non branché, rien n'est transmis.
class PasserelleAbsente implements PasserelleUrgence {
  const PasserelleAbsente();

  @override
  bool get disponible => false;

  @override
  Future<bool> transmettreUrgence({
    required int patientId,
    required int alerteId,
    required bool critique,
  }) async =>
      false;
}
