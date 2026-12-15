import 'package:flutter/material.dart';

import '../../../../../core/theme/app_colors.dart';
import '../../../../../models/patient.dart';
import '../../../../../models/utilisateur.dart';
import '../../../data/capteurs/simulateur_source.dart';
import '../../../data/capteurs/source_vitale.dart';
import '../../../data/mesure_repository.dart';
import '../../../domain/metier/classificateur.dart';
import '../../../domain/metier/risque_chaleur.dart';
import '../../../domain/metier/score_risque.dart';
import '../../../domain/models/alerte.dart';
import '../../../domain/models/dispositif.dart';
import '../../../domain/models/mesure.dart';
import '../../../domain/models/seuil.dart';
import '../../../domain/models/type_mesure.dart';
import '../../../domain/monitoring_manager.dart';
import '../../../domain/monitoring_permissions.dart';
import '../../controllers/suivi_direct_controller.dart';
import '../../widgets/carte_meteo.dart';
import '../../widgets/carte_vitale.dart';
import '../../widgets/niveau_style.dart';
import '../../widgets/score_risque_jauge.dart';

/// Onglet « Direct » : score de risque, risque chaleur, constantes en temps réel.
/// Source : simulateur intégré, ou montre Mibro fournie par le module 3
/// (voir [SourcesVitales]) ; la température se saisit dans l'onglet Courbes.
class SuiviTab extends StatefulWidget {
  const SuiviTab({super.key, required this.patient, required this.role});

  final Patient patient;
  final Role role;

  @override
  State<SuiviTab> createState() => _SuiviTabState();
}

class _SuiviTabState extends State<SuiviTab> with AutomaticKeepAliveClientMixin {
  final MonitoringManager _manager = MonitoringManager();
  final SuiviDirectController _direct = SuiviDirectController.instance;

  Map<TypeMesure, Mesure> _dernieres = {};
  List<Dispositif> _dispositifs = [];
  Seuil? _seuil;
  ScoreRisque? _score;
  RisqueChaleur? _chaleur;
  bool _chargementMeteo = true;
  bool _chargement = true;
  bool _connexionEnCours = false;
  ScenarioSimulation _scenario = ScenarioSimulation.stable;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _charger();
  }

  Future<void> _charger() async {
    final int id = widget.patient.id!;
    final Map<TypeMesure, Mesure> d = await MesureRepository().dernieres(id);
    final List<Dispositif> disp = await _manager.dispositifs(id);
    final Seuil s = await _manager.seuilEffectif(widget.patient);
    final ScoreRisque score = await _manager.scoreRisque(widget.patient);
    if (!mounted) {
      return;
    }
    setState(() {
      _dernieres = d;
      _dispositifs = disp;
      _seuil = s;
      _score = score;
      _chargement = false;
    });
    _chargerMeteo();
  }

  /// API Open-Meteo : météo de la ville du patient -> risque chaleur,
  /// pris en compte dans le score (chargé après le reste : réseau).
  Future<void> _chargerMeteo() async {
    final RisqueChaleur? c = await _manager.risqueChaleur(widget.patient);
    final ScoreRisque score = await _manager.scoreRisque(widget.patient, chaleur: c);
    if (!mounted) {
      return;
    }
    setState(() {
      _chaleur = c;
      _score = score;
      _chargementMeteo = false;
    });
    if (_enDirect) {
      _direct.chaleur = c;
    }
  }

  bool get _enDirect => _direct.suit(widget.patient);

  Future<void> _connecter(SourceVitale source, {Dispositif? disp}) async {
    final Seuil? s = _seuil;
    if (s == null) {
      return;
    }
    if (_direct.actif && !_enDirect) {
      final bool? ok = await showDialog<bool>(
        context: context,
        builder: (BuildContext ctx) => AlertDialog(
          title: const Text('Suivi déjà en cours'),
          content: Text(
            'Le suivi de ${_direct.patient?.nomComplet} sera arrêté. Continuer ?',
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Annuler')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Continuer')),
          ],
        ),
      );
      if (ok != true) {
        return;
      }
    }
    setState(() => _connexionEnCours = true);
    try {
      // Canicule + patient fragile : seuil de fièvre abaissé pendant le direct.
      final RisqueChaleur? c = _chaleur;
      await _direct.demarrer(
        p: widget.patient,
        s: source,
        seuilPatient: c == null ? s : c.ajuster(s),
        chaleurPatient: c,
        disp: disp,
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(e.toString().replaceFirst('Bad state: ', '')),
          backgroundColor: AppColors.danger,
        ));
      }
    } finally {
      if (mounted) {
        setState(() => _connexionEnCours = false);
      }
    }
  }

  Future<void> _choisirSource() async {
    final Object? choix = await showModalBottomSheet<Object>(
      context: context,
      showDragHandle: true,
      builder: (BuildContext ctx) {
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Padding(
                padding: EdgeInsets.fromLTRB(20, 0, 20, 8),
                child: Text(
                  'Démarrer le suivi',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                ),
              ),
              if (!SourcesVitales.montreDisponible)
                const ListTile(
                  leading: Icon(Icons.watch_outlined),
                  title: Text('Montre Mibro : connexion gérée par le module Ambulances'),
                  subtitle: Text(
                    'Branchée ici après la fusion des modules. '
                    'En attendant : simulateur ou saisie manuelle (onglet Courbes).',
                  ),
                )
              else if (_dispositifs.isEmpty)
                const ListTile(
                  leading: Icon(Icons.info_outline),
                  title: Text('Aucune montre associée'),
                  subtitle: Text("Associez la montre Mibro dans l'onglet Réglages"),
                ),
              if (SourcesVitales.montreDisponible)
                for (final Dispositif d in _dispositifs)
                  ListTile(
                    leading: const Icon(Icons.watch, color: AppColors.primary),
                    title: Text('Montre ${d.identifiantBle}'),
                    subtitle: Text(d.batterie == null ? 'Batterie inconnue' : 'Batterie ${d.batterie} %'),
                    onTap: () => Navigator.pop(ctx, d),
                  ),
              const Divider(),
              for (final ScenarioSimulation sc in ScenarioSimulation.values)
                ListTile(
                  leading: const Icon(Icons.science_outlined, color: AppColors.purple),
                  title: Text('Simulateur · ${sc.libelle}'),
                  subtitle: sc == ScenarioSimulation.stable
                      ? const Text('Démo sans montre (pics aberrants inclus)')
                      : null,
                  onTap: () => Navigator.pop(ctx, sc),
                ),
            ],
          ),
        );
      },
    );
    final SourceVitale Function(Dispositif d)? fabrique = SourcesVitales.fabriqueMontre;
    if (choix is Dispositif && fabrique != null) {
      await _connecter(fabrique(choix), disp: choix);
    } else if (choix is ScenarioSimulation) {
      _scenario = choix;
      await _connecter(SimulateurSource(scenario: _scenario, batterieInitiale: 30));
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    if (_chargement) {
      return const Center(child: CircularProgressIndicator());
    }
    return ListenableBuilder(
      listenable: _direct,
      builder: (BuildContext context, Widget? child) {
        final bool direct = _enDirect;
        final ScoreRisque? score = direct ? (_direct.score ?? _score) : _score;
        final Seuil? seuil = direct ? (_direct.seuil ?? _seuil) : _seuil;

        return RefreshIndicator(
          onRefresh: _charger,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 110),
            children: [
              if (score != null) _CarteScore(score: score),
              const SizedBox(height: 12),
              CarteMeteo(risque: _chaleur, chargement: _chargementMeteo),
              const SizedBox(height: 12),
              _PanneauConnexion(
                direct: direct,
                controller: _direct,
                enCours: _connexionEnCours,
                peutConnecter: widget.role.gererCapteurs,
                onDemarrer: _choisirSource,
                onArreter: () async {
                  await _direct.arreter();
                  _charger();
                },
              ),
              const SizedBox(height: 12),
              GridView.count(
                crossAxisCount: 2,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                mainAxisSpacing: 12,
                crossAxisSpacing: 12,
                childAspectRatio: 0.9,
                children: [
                  for (final TypeMesure t in TypeMesure.values)
                    _carte(t, direct, seuil),
                  _CarteBatterie(
                    niveau: direct ? _direct.batterie : _derniereBatterie(),
                  ),
                ],
              ),
              if (seuil != null) ...[
                const SizedBox(height: 12),
                Text(
                  'Seuils : pouls ${seuil.poulsMin.toInt()}–${seuil.poulsMax.toInt()} bpm · '
                  'temp. ${seuil.tempMin}–${seuil.tempMax} °C · SpO₂ ≥ ${seuil.spo2Min.toInt()} %',
                  style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
                ),
              ],
            ],
          ),
        );
      },
    );
  }

  int? _derniereBatterie() {
    for (final Dispositif d in _dispositifs) {
      if (d.batterie != null) {
        return d.batterie;
      }
    }
    return null;
  }

  Widget _carte(TypeMesure t, bool direct, Seuil? seuil) {
    final double? live = direct ? _direct.valeurs[t] : null;
    if (live != null) {
      return CarteVitale(
        type: t,
        valeur: live,
        niveau: _direct.niveaux[t],
        serie: _direct.direct[t] ?? const [],
        sousTitre: '${_direct.source?.nom ?? 'Capteur'} · en direct',
      );
    }
    // Pas (encore) de valeur en direct : dernière mesure enregistrée
    // (la montre ne mesure pas la température : saisie manuelle).
    final Mesure? m = _dernieres[t];
    return CarteVitale(
      type: t,
      valeur: m?.valeur,
      niveau: m == null || seuil == null
          ? null
          : Classificateur.classer(t, m.valeur, seuil),
      sousTitre: m == null
          ? (t == TypeMesure.temperature ? 'Saisie manuelle' : 'Aucune mesure')
          : ilYa(m.dateHeure),
    );
  }
}

class _CarteScore extends StatelessWidget {
  const _CarteScore({required this.score});

  final ScoreRisque score;

  @override
  Widget build(BuildContext context) {
    final Color c = NiveauStyle.couleurRisque(score.niveau);
    return Card(
      margin: EdgeInsets.zero,
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: () => afficherDetailScore(context, score),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              ScoreRisqueJauge(score: score, taille: 140),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Score de risque',
                      style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
                    ),
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        Icon(
                          score.niveau == NiveauRisque.faible
                              ? Icons.verified_rounded
                              : Icons.warning_amber_rounded,
                          size: 16,
                          color: c,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          score.niveau.libelle,
                          style: TextStyle(color: c, fontWeight: FontWeight.w700),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    const Text(
                      'Touchez pour voir le détail du calcul',
                      style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PanneauConnexion extends StatelessWidget {
  const _PanneauConnexion({
    required this.direct,
    required this.controller,
    required this.enCours,
    required this.peutConnecter,
    required this.onDemarrer,
    required this.onArreter,
  });

  final bool direct;
  final SuiviDirectController controller;
  final bool enCours;
  final bool peutConnecter;
  final VoidCallback onDemarrer;
  final VoidCallback onArreter;

  @override
  Widget build(BuildContext context) {
    final EtatConnexion etat = direct ? controller.etat : EtatConnexion.deconnecte;
    final bool connecte = etat == EtatConnexion.connecte;
    final Alerte? alerte = direct ? controller.derniereAlerte : null;
    final String? rejet = direct ? controller.dernierRejet : null;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.ink,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                connecte ? Icons.sensors : Icons.sensors_off,
                color: connecte ? AppColors.ecg : Colors.white54,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      direct ? (controller.source?.nom ?? 'Capteur') : 'Suivi en direct',
                      style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
                    ),
                    Text(
                      direct
                          ? '${etat.libelle} · ${controller.nbLectures} lectures · '
                              '${controller.nbRejets} rejetées'
                          : 'Aucun capteur connecté',
                      style: const TextStyle(color: Colors.white70, fontSize: 12),
                    ),
                  ],
                ),
              ),
              if (enCours)
                const SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                )
              else if (direct)
                FilledButton.tonal(onPressed: onArreter, child: const Text('Arrêter'))
              else if (peutConnecter)
                FilledButton(
                  style: FilledButton.styleFrom(backgroundColor: AppColors.ecg),
                  onPressed: onDemarrer,
                  child: const Text('Démarrer', style: TextStyle(color: AppColors.ink)),
                ),
            ],
          ),
          if (rejet != null) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                const Icon(Icons.filter_alt_outlined, color: Colors.white54, size: 16),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    'Filtré : $rejet',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Colors.white54, fontSize: 11),
                  ),
                ),
              ],
            ),
          ],
          if (alerte != null) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: NiveauStyle.couleur(alerte.niveau).withValues(alpha: 0.2),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                children: [
                  Icon(NiveauStyle.icone(alerte.niveau),
                      color: NiveauStyle.couleur(alerte.niveau)),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Alerte ${alerte.niveau.libelle.toLowerCase()} à ${heure(alerte.dateHeure)} '
                      '– notification envoyée',
                      style: const TextStyle(color: Colors.white, fontSize: 12),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _CarteBatterie extends StatelessWidget {
  const _CarteBatterie({this.niveau});

  final int? niveau;

  @override
  Widget build(BuildContext context) {
    final int? n = niveau;
    final bool faible = n != null && n < Dispositif.seuilBatterieFaible;
    final Color c = n == null
        ? AppColors.textSecondary
        : faible
            ? AppColors.danger
            : n < 50
                ? AppColors.warning
                : AppColors.success;
    final IconData icone = n == null
        ? Icons.battery_unknown
        : faible
            ? Icons.battery_alert_rounded
            : n < 50
                ? Icons.battery_3_bar_rounded
                : Icons.battery_full_rounded;

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: faible ? AppColors.danger : Colors.transparent, width: 2),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icone, color: c, size: 20),
              const SizedBox(width: 6),
              const Text(
                'Batterie',
                style: TextStyle(fontWeight: FontWeight.w700, color: AppColors.textSecondary),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            n == null ? '--' : '$n %',
            style: const TextStyle(fontSize: 32, height: 1, fontWeight: FontWeight.w900),
          ),
          const Spacer(),
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: LinearProgressIndicator(
              value: n == null ? 0 : n / 100,
              minHeight: 8,
              color: c,
              backgroundColor: AppColors.surfaceGrey,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            faible ? 'Batterie faible : recharger' : 'Capteur',
            style: TextStyle(
              fontSize: 11,
              color: faible ? AppColors.danger : AppColors.textSecondary,
              fontWeight: faible ? FontWeight.bold : FontWeight.normal,
            ),
          ),
        ],
      ),
    );
  }
}
