import '../../../models/utilisateur.dart';

/// Droits du module 2 selon le rôle (défini ici pour ne pas modifier
/// le fichier commun utilisateur.dart).
///
/// | Action                     | Admin | Médecin | Infirmier | Ambulancier | Patient |
/// |----------------------------|:-----:|:-------:|:---------:|:-----------:|:-------:|
/// | Voir des dossiers          |  tous | les siens + son service | tous | tous (lecture) | le sien |
/// | Antécédents (CRUD)         |   ✔   |    ✔    |     ✔     |      –      |    –    |
/// | Seuils (modifier)          |   ✔   |    ✔    |     –     |      –      |    –    |
/// | Suivi en direct (montre)   |   ✔   |    ✔    |     ✔     |      –      |    ✔    |
/// | Saisir une mesure          |   ✔   |    ✔    |     ✔     |      –      |    ✔    |
/// | Supprimer une mesure       |   ✔   |    ✔    |     ✔     |      –      |    –    |
/// | Traiter les alertes        |   ✔   |    ✔    |     ✔     |      –      |    –    |
/// | Export CSV / PDF           |   ✔   |    ✔    |     ✔     |      –      |    ✔    |
///
/// Le SOS et l'appel d'une ambulance appartiennent au module 3 (Ambulances).
extension MonitoringPermissions on Role {
  /// Personnel : accède à la liste des patients (selon son périmètre).
  bool get estPersonnel => this != Role.patient;

  /// Ajoute / modifie / supprime les antécédents.
  bool get gererDossier =>
      this == Role.admin || this == Role.medecin || this == Role.infirmier;

  /// Modifie les seuils d'alerte (décision médicale).
  bool get gererSeuils => this == Role.admin || this == Role.medecin;

  /// Associe une montre au patient, lance le suivi en direct.
  bool get gererCapteurs =>
      this == Role.admin ||
      this == Role.medecin ||
      this == Role.infirmier ||
      this == Role.patient;

  /// Saisie manuelle d'une mesure (le patient peut saisir les siennes).
  bool get saisirMesures =>
      this == Role.admin ||
      this == Role.medecin ||
      this == Role.infirmier ||
      this == Role.patient;

  /// Suppression d'une mesure erronée (personnel soignant uniquement).
  bool get supprimerMesures =>
      this == Role.admin || this == Role.medecin || this == Role.infirmier;

  /// Prend en charge / clôture les alertes.
  bool get traiterAlertes =>
      this == Role.admin || this == Role.medecin || this == Role.infirmier;

  bool get exporter => this != Role.ambulancier;
}
