import '../../domain/models/dispositif.dart';
import '../../domain/models/mesure.dart';

enum EtatConnexion { deconnecte, recherche, connexion, connecte, erreur }

extension EtatConnexionInfos on EtatConnexion {
  String get libelle {
    switch (this) {
      case EtatConnexion.deconnecte:
        return 'Déconnecté';
      case EtatConnexion.recherche:
        return 'Recherche…';
      case EtatConnexion.connexion:
        return 'Connexion…';
      case EtatConnexion.connecte:
        return 'Connecté';
      case EtatConnexion.erreur:
        return 'Erreur';
    }
  }
}

/// Source de données vitales : montre (fournie par le module 3) ou simulateur.
abstract class SourceVitale {
  /// Identifiant du dispositif (adresse BLE ou « SIMULATEUR »).
  String get identifiant;

  String get nom;

  Stream<LectureBrute> get lectures;

  /// Niveau de batterie en %.
  Stream<int> get batterie;

  Stream<EtatConnexion> get etat;

  Future<void> demarrer();

  Future<void> arreter();
}

/// Sources de données disponibles pour le suivi en direct.
///
/// Le module 2 ne se connecte jamais lui-même à la montre : la connexion
/// Bluetooth à la Mibro C2 appartient au module 3 (Ambulances &
/// Interventions, `data/api/montre_ble_service.dart`). À la fusion des
/// modules, le module 3 enregistre ici une fabrique qui transforme ses
/// relevés en [SourceVitale] :
///
/// ```dart
/// SourcesVitales.fabriqueMontre = (Dispositif d) => MontreModule3Source(d);
/// ```
///
/// Tant qu'aucune fabrique n'est enregistrée, le suivi utilise le
/// simulateur intégré ou la saisie manuelle.
class SourcesVitales {
  SourcesVitales._();

  static SourceVitale Function(Dispositif d)? fabriqueMontre;

  static bool get montreDisponible => fabriqueMontre != null;
}
