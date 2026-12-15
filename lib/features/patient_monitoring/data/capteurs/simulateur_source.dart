import 'dart:async';
import 'dart:math';

import '../../domain/models/mesure.dart';
import '../../domain/models/type_mesure.dart';
import 'source_vitale.dart';

/// Scénario joué par le simulateur (démo sans montre).
enum ScenarioSimulation { stable, tachycardie, bradycardie, desaturation }

extension ScenarioSimulationInfos on ScenarioSimulation {
  String get libelle {
    switch (this) {
      case ScenarioSimulation.stable:
        return 'Patient stable';
      case ScenarioSimulation.tachycardie:
        return 'Tachycardie';
      case ScenarioSimulation.bradycardie:
        return 'Bradycardie';
      case ScenarioSimulation.desaturation:
        return 'Désaturation';
    }
  }
}

/// Montre Mibro simulée : pouls chaque seconde, SpO₂ toutes les 10 s
/// (comme la montre), bruit réaliste, pics aberrants occasionnels (pour
/// démontrer le filtrage) et batterie qui se décharge.
class SimulateurSource implements SourceVitale {
  SimulateurSource({
    this.scenario = ScenarioSimulation.stable,
    this.batterieInitiale = 60,
    Random? random,
  }) : _r = random ?? Random();

  static const String identifiantSimulateur = 'SIMULATEUR';

  ScenarioSimulation scenario;
  final int batterieInitiale;
  final Random _r;

  final StreamController<LectureBrute> _lectures = StreamController.broadcast();
  final StreamController<int> _batterie = StreamController.broadcast();
  final StreamController<EtatConnexion> _etat = StreamController.broadcast();

  Timer? _timer;
  int _tick = 0;
  double _niveauBatterie = 60;

  @override
  String get identifiant => identifiantSimulateur;

  @override
  String get nom => 'Montre simulée';

  @override
  Stream<LectureBrute> get lectures => _lectures.stream;

  @override
  Stream<int> get batterie => _batterie.stream;

  @override
  Stream<EtatConnexion> get etat => _etat.stream;

  @override
  Future<void> demarrer() async {
    _etat.add(EtatConnexion.connexion);
    _niveauBatterie = batterieInitiale.toDouble();
    _tick = 0;
    await Future<void>.delayed(const Duration(milliseconds: 600));
    _etat.add(EtatConnexion.connecte);
    _batterie.add(_niveauBatterie.round());
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => _emettre());
  }

  void _emettre() {
    _tick++;
    final DateTime t = DateTime.now();
    // Progression du scénario sur ~60 s, puis plateau.
    final double p = _tick > 60 ? 1 : _tick / 60;

    double pouls = 74 + _bruit(4);
    double spo2 = 97 + _bruit(1);

    switch (scenario) {
      case ScenarioSimulation.stable:
        break;
      case ScenarioSimulation.tachycardie:
        pouls += 65 * p;
        break;
      case ScenarioSimulation.bradycardie:
        pouls -= 36 * p;
        break;
      case ScenarioSimulation.desaturation:
        spo2 -= 10 * p;
        pouls += 15 * p;
        break;
    }

    // 1 lecture sur 15 : pic aberrant (mouvement du poignet, montre desserrée).
    if (_r.nextInt(15) == 0) {
      pouls = _r.nextBool() ? pouls + 70 : 30;
    }

    _lectures.add(LectureBrute(TypeMesure.pouls, pouls.roundToDouble(), t));
    if (_tick % 10 == 1) {
      _lectures.add(LectureBrute(TypeMesure.spo2, min(100, spo2).roundToDouble(), t));
    }

    _niveauBatterie = max(0, _niveauBatterie - 0.25);
    if (_tick % 10 == 0) {
      _batterie.add(_niveauBatterie.round());
    }
  }

  double _bruit(double amplitude) => (_r.nextDouble() * 2 - 1) * amplitude;

  @override
  Future<void> arreter() async {
    _timer?.cancel();
    _timer = null;
    _etat.add(EtatConnexion.deconnecte);
  }
}
