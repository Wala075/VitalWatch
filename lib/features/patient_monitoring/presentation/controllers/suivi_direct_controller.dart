import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../../../models/patient.dart';
import '../../../../shared_providers/session.dart';
import '../../data/capteurs/source_vitale.dart';
import '../../domain/metier/classificateur.dart';
import '../../domain/metier/filtre_signal.dart';
import '../../domain/metier/risque_chaleur.dart';
import '../../domain/metier/score_risque.dart';
import '../../domain/models/alerte.dart';
import '../../domain/models/dispositif.dart';
import '../../domain/models/mesure.dart';
import '../../domain/models/seuil.dart';
import '../../domain/models/type_mesure.dart';
import '../../domain/monitoring_manager.dart';

/// Session de suivi en temps réel (une à la fois, conservée pendant la
/// navigation) : réception BLE -> filtrage -> classement -> enregistrement.
class SuiviDirectController extends ChangeNotifier {
  SuiviDirectController._();

  static final SuiviDirectController instance = SuiviDirectController._();

  /// Une mesure par type est enregistrée en base toutes les [periodeEnregistrement]
  /// (le direct reste à 1 Hz à l'écran), sauf aggravation immédiate.
  static const Duration periodeEnregistrement = Duration(seconds: 15);
  static const int pointsDirect = 60;

  final MonitoringManager _manager = MonitoringManager();
  final FiltreSignal _filtre = FiltreSignal();

  Patient? patient;

  /// Compte qui a lancé le suivi (arrêté si un autre compte se connecte).
  int? utilisateurId;
  SourceVitale? source;
  Dispositif? dispositif;
  Seuil? seuil;

  /// Risque chaleur (Open-Meteo) pris en compte dans le score en direct.
  RisqueChaleur? chaleur;

  EtatConnexion etat = EtatConnexion.deconnecte;
  String? erreur;
  int? batterie;
  int nbLectures = 0;
  int nbRejets = 0;
  String? dernierRejet;
  ScoreRisque? score;
  Alerte? derniereAlerte;

  final Map<TypeMesure, double> valeurs = {};
  final Map<TypeMesure, NiveauAlerte> niveaux = {};
  final Map<TypeMesure, List<double>> direct = {};

  final Map<TypeMesure, DateTime> _dernierEnregistrement = {};
  final Map<TypeMesure, NiveauAlerte> _dernierNiveauEnregistre = {};
  final List<StreamSubscription<Object?>> _abonnements = [];
  Timer? _timerScore;
  int? _derniereBatterieTraitee;

  bool get actif => source != null;

  bool suit(Patient p) => patient?.id == p.id && actif;

  /// À appeler à l'ouverture des écrans du module : après une déconnexion
  /// puis connexion d'un autre compte, le suivi précédent est arrêté
  /// (un patient ne doit jamais voir le direct d'un autre patient).
  void verifierSession() {
    if (actif && Session.utilisateur?.id != utilisateurId) {
      unawaited(arreter());
    }
  }

  Future<void> demarrer({
    required Patient p,
    required SourceVitale s,
    required Seuil seuilPatient,
    RisqueChaleur? chaleurPatient,
    Dispositif? disp,
  }) async {
    await arreter();
    patient = p;
    utilisateurId = Session.utilisateur?.id;
    source = s;
    dispositif = disp;
    seuil = seuilPatient;
    chaleur = chaleurPatient;
    erreur = null;
    batterie = disp?.batterie;
    nbLectures = 0;
    nbRejets = 0;
    dernierRejet = null;
    derniereAlerte = null;
    valeurs.clear();
    niveaux.clear();
    direct.clear();
    _dernierEnregistrement.clear();
    _dernierNiveauEnregistre.clear();
    _derniereBatterieTraitee = null;
    _filtre.reinitialiser();

    _abonnements.add(s.etat.listen((EtatConnexion e) {
      etat = e;
      notifyListeners();
    }));
    _abonnements.add(s.lectures.listen(_surLecture));
    _abonnements.add(s.batterie.listen(_surBatterie));
    notifyListeners();

    _timerScore = Timer.periodic(const Duration(seconds: 10), (_) => _majScore());

    try {
      await s.demarrer();
    } catch (e) {
      erreur = e.toString().replaceFirst('Bad state: ', '');
      etat = EtatConnexion.erreur;
      await _liberer();
      notifyListeners();
      rethrow;
    }
  }

  void majSeuil(Seuil s) {
    seuil = s;
    final Map<TypeMesure, double> copie = Map.of(valeurs);
    copie.forEach((TypeMesure t, double v) {
      niveaux[t] = Classificateur.classer(t, v, s);
    });
    notifyListeners();
  }

  void _surLecture(LectureBrute l) {
    nbLectures++;
    final ResultatFiltre r = _filtre.ajouter(l.type, l.valeur);
    if (r.rejetee) {
      nbRejets++;
      dernierRejet = '${l.type.libelle} : ${r.raison}';
      notifyListeners();
      return;
    }
    final double v = r.valeurLissee!;
    final double arrondi = l.type.decimales == 1
        ? (v * 10).round() / 10
        : v.roundToDouble();
    valeurs[l.type] = arrondi;
    final List<double> serie = direct.putIfAbsent(l.type, () => []);
    serie.add(arrondi);
    while (serie.length > pointsDirect) {
      serie.removeAt(0);
    }

    final Seuil? s = seuil;
    if (s != null) {
      final NiveauAlerte n = Classificateur.classer(l.type, arrondi, s);
      niveaux[l.type] = n;
      _peutEnregistrer(l.type, n, l.dateHeure, arrondi);
    }
    notifyListeners();
  }

  void _peutEnregistrer(TypeMesure t, NiveauAlerte n, DateTime date, double v) {
    final DateTime? dernier = _dernierEnregistrement[t];
    final NiveauAlerte precedent = _dernierNiveauEnregistre[t] ?? NiveauAlerte.normal;
    final bool echeance =
        dernier == null || date.difference(dernier) >= periodeEnregistrement;
    final bool aggravation = n.gravite > precedent.gravite;
    if (!echeance && !aggravation) {
      return;
    }
    _dernierEnregistrement[t] = date;
    _dernierNiveauEnregistre[t] = n;
    unawaited(_enregistrer(t, v, date));
  }

  Future<void> _enregistrer(TypeMesure t, double v, DateTime date) async {
    final Patient? p = patient;
    final Seuil? s = seuil;
    if (p == null || s == null) {
      return;
    }
    try {
      final ResultatMesure r = await _manager.enregistrerMesure(
        p,
        Mesure(patientId: p.id!, type: t, valeur: v, dateHeure: date),
        s,
      );
      final int? dId = dispositif?.id;
      if (dId != null) {
        await _manager.marquerSynchro(dId);
      }
      if (r.alerte != null) {
        derniereAlerte = r.alerte;
        await _majScore();
      }
    } catch (e) {
      debugPrint('Enregistrement mesure : $e');
    }
  }

  void _surBatterie(int niveau) {
    batterie = niveau;
    notifyListeners();
    final Patient? p = patient;
    if (p == null || niveau == _derniereBatterieTraitee) {
      return;
    }
    _derniereBatterieTraitee = niveau;
    final Dispositif d = dispositif ??
        Dispositif(patientId: p.id!, identifiantBle: source?.identifiant ?? '');
    unawaited(_manager.majBatterie(p, d, niveau).catchError((Object e) {
      debugPrint('Batterie : $e');
    }));
  }

  Future<void> _majScore() async {
    final Patient? p = patient;
    if (p == null) {
      return;
    }
    try {
      score = await _manager.scoreRisque(
        p,
        direct: Map.of(valeurs),
        chaleur: chaleur,
      );
      notifyListeners();
    } catch (e) {
      debugPrint('Score : $e');
    }
  }

  Future<void> _liberer() async {
    _timerScore?.cancel();
    _timerScore = null;
    for (final StreamSubscription<Object?> a in _abonnements) {
      await a.cancel();
    }
    _abonnements.clear();
    final SourceVitale? s = source;
    source = null;
    if (s != null) {
      try {
        await s.arreter();
      } catch (_) {
        // Source déjà arrêtée.
      }
    }
  }

  Future<void> arreter() async {
    await _liberer();
    etat = EtatConnexion.deconnecte;
    notifyListeners();
  }
}
