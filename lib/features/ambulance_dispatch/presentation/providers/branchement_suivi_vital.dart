import 'dart:async';

import 'package:latlong2/latlong.dart';

import '../../../../models/patient.dart';
import '../../../../models/utilisateur.dart';
import '../../../../shared_providers/session.dart';
import '../../../patient_monitoring/data/capteurs/source_vitale.dart';
import '../../../patient_monitoring/domain/models/dispositif.dart';
import '../../../patient_monitoring/domain/models/mesure.dart';
import '../../../patient_monitoring/domain/models/type_mesure.dart';
import '../../../patient_monitoring/domain/passerelle_urgence.dart';
import '../../data/api/montre_ble_service.dart';
import '../../data/api/nominatim_api.dart';
import '../../data/patient_lookup.dart';
import '../../domain/dispatch_manager.dart';
import '../../domain/dispatch_models.dart';
import '../../domain/models/intervention.dart';
import '../../domain/surveillance_cardiaque.dart';
import 'dispatch_controller.dart';
import 'montre_controller.dart';

/// Branchements du module 3 (Ambulances) vers le module 2 (Patients &
/// Suivi vital), selon la règle « le module 2 détecte, le module 3
/// intervient » :
/// - la montre Mibro C2, connectée par le module 3, alimente le suivi en
///   direct du module 2 ([MontreModule3Source]) ;
/// - les alertes Urgence du module 2 déclenchent l'envoi d'une ambulance
///   ([PasserelleAmbulances]).
///
/// À appeler une fois au démarrage de l'application (main.dart).
void brancherSuiviVital() {
  SourcesVitales.fabriqueMontre = (Dispositif d) => MontreModule3Source(d);
  PasserelleUrgence.instance = PasserelleAmbulances();
}

/// La montre Mibro C2 du module 3 vue comme une source de données du
/// module 2.
///
/// Une seule connexion Bluetooth : la source réutilise [MontreController]
/// (déjà démarré dans l'espace patient) au lieu d'ouvrir la sienne. Chaque
/// nouvelle mesure de la montre (environ toutes les 5 min, synchro toutes
/// les 30 s) est transmise comme une lecture de pouls.
class MontreModule3Source implements SourceVitale {
  MontreModule3Source(this.dispositif, {MontreController? montre})
      : _montre = montre ?? MontreController.instance;

  /// Au démarrage, seules les mesures récentes sont reprises.
  static const Duration fraicheur = Duration(minutes: 30);

  final Dispositif dispositif;
  final MontreController _montre;

  final StreamController<LectureBrute> _lectures =
      StreamController<LectureBrute>.broadcast();
  final StreamController<int> _batterie = StreamController<int>.broadcast();
  final StreamController<EtatConnexion> _etat =
      StreamController<EtatConnexion>.broadcast();

  bool _ecoute = false;
  bool _demarreeIci = false;
  DateTime? _derniereEnvoyee;
  int? _derniereBatterie;
  EtatConnexion? _dernierEtat;

  @override
  String get identifiant => dispositif.identifiantBle;

  @override
  String get nom => 'Montre Mibro C2';

  @override
  Stream<LectureBrute> get lectures => _lectures.stream;

  @override
  Stream<int> get batterie => _batterie.stream;

  @override
  Stream<EtatConnexion> get etat => _etat.stream;

  @override
  Future<void> demarrer() async {
    final int? enCours = _montre.demarre ? _montre.patientId : null;
    if (enCours != null && enCours != dispositif.patientId) {
      throw StateError('La montre est déjà utilisée pour un autre patient');
    }
    _emettreEtat(EtatConnexion.recherche);
    _derniereEnvoyee = DateTime.now().subtract(fraicheur);
    _montre.addListener(_surChangement);
    _ecoute = true;
    if (enCours == null) {
      // Pas d'espace patient ouvert (démo sur le téléphone du personnel) :
      // la source démarre la montre elle-même et l'arrêtera.
      _demarreeIci = true;
      await _montre.demarrer(dispositif.patientId);
    }
    _surChangement();
  }

  @override
  Future<void> arreter() async {
    if (_ecoute) {
      _ecoute = false;
      _montre.removeListener(_surChangement);
    }
    if (_demarreeIci) {
      _demarreeIci = false;
      await _montre.arreter();
    }
    _emettreEtat(EtatConnexion.deconnecte);
  }

  void _surChangement() {
    if (!_ecoute) {
      return;
    }
    _emettreEtat(_etatActuel());

    final int? b = _montre.montre.batterie;
    if (b != null && b != _derniereBatterie) {
      _derniereBatterie = b;
      _batterie.add(b);
    }

    // Mesures triées par date : on transmet seulement les nouvelles
    // (les simulations du mode démo du module 3 restent dans le module 3).
    for (final MesureCardiaque m in _montre.mesures) {
      final DateTime? depuis = _derniereEnvoyee;
      if (m.simulee || (depuis != null && !m.date.isAfter(depuis))) {
        continue;
      }
      _lectures.add(LectureBrute(TypeMesure.pouls, m.bpm.toDouble(), m.date));
      _derniereEnvoyee = m.date;
    }
  }

  EtatConnexion _etatActuel() {
    if (!_montre.demarre) {
      return EtatConnexion.deconnecte;
    }
    final EtatMontre? e = _montre.etat;
    if (e == null) {
      return EtatConnexion.recherche;
    }
    switch (e) {
      case EtatMontre.connectee:
        return EtatConnexion.connecte;
      case EtatMontre.deconnectee:
        // Reconnexion tentée à la prochaine synchro (30 s).
        return EtatConnexion.connexion;
      case EtatMontre.indisponible:
      case EtatMontre.bluetoothEteint:
      case EtatMontre.introuvable:
      case EtatMontre.incompatible:
        return EtatConnexion.erreur;
    }
  }

  void _emettreEtat(EtatConnexion e) {
    if (e != _dernierEtat) {
      _dernierEtat = e;
      _etat.add(e);
    }
  }
}

/// Alertes Urgence du module 2 → intervention du module 3 (dispatch
/// automatique de l'ambulance la plus adaptée).
///
/// Position du patient : GPS du téléphone si c'est le patient connecté,
/// sinon son adresse (API Nominatim), sinon la position de démonstration.
/// Un patient qui a déjà une intervention ouverte n'en reçoit pas une
/// deuxième (anti-doublon du module 3).
class PasserelleAmbulances implements PasserelleUrgence {
  PasserelleAmbulances({NominatimApi? nominatim, PatientLookup? patients})
      : _nominatim = nominatim ?? NominatimApi(),
        _patients = patients ?? PatientLookup();

  final NominatimApi _nominatim;
  final PatientLookup _patients;

  @override
  bool get disponible => true;

  @override
  Future<bool> transmettreUrgence({
    required int patientId,
    required int alerteId,
    required bool critique,
  }) async {
    final DispatchController ctrl = DispatchController.instance;
    try {
      await ctrl.demarrer();
      final (LatLng position, String? adresse) = await _localiser(patientId);
      await ctrl.creerDepuisAlerte(
        alerteId: alerteId,
        patientId: patientId,
        position: position,
        adresse: adresse,
        gravite: critique ? Gravite.critique : Gravite.urgente,
      );
      return true;
    } on DispatchException {
      // Intervention déjà ouverte pour ce patient, lieu hors zone... :
      // l'alerte reste enregistrée dans le module 2.
      return false;
    }
  }

  Future<(LatLng, String?)> _localiser(int patientId) async {
    final Utilisateur? u = Session.utilisateur;
    if (u != null && u.role == Role.patient && u.refId == patientId) {
      try {
        final LatLng p = await DispatchController.instance.gps.positionActuelle();
        if (DispatchManager.dansZone(p)) {
          return (p, null);
        }
      } on DispatchException {
        // GPS indisponible : adresse du patient.
      }
    }
    final Patient? patient = await _patients.parId(patientId);
    final String adresse = patient?.adresse.trim() ?? '';
    if (adresse.isNotEmpty) {
      final List<AdresseTrouvee> res = await _nominatim.rechercher(adresse);
      if (res.isNotEmpty && DispatchManager.dansZone(res.first.position)) {
        return (res.first.position, res.first.libelle);
      }
    }
    return (DispatchManager.centreZone, null);
  }
}
