import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/utils/formatters.dart';
import '../../../../core/widgets/empty_state.dart';
import '../../../../models/patient.dart';
import '../../../../shared_providers/session.dart';
import '../../data/alerte_repository.dart';
import '../../data/patient_suivi_repository.dart';
import '../../domain/acces_patients.dart';
import '../../domain/models/alerte.dart';
import '../../domain/monitoring_exception.dart';
import '../../domain/monitoring_manager.dart';
import '../../domain/monitoring_permissions.dart';
import '../controllers/compteur_alertes.dart';
import '../widgets/niveau_style.dart';
import 'dossier_patient_screen.dart';

enum _FiltreAlertes { ouvertes, urgences, toutes }

/// Toutes les alertes du périmètre (personnel) : à traiter en priorité.
class AlertesScreen extends StatefulWidget {
  const AlertesScreen({super.key, this.embarque = false});

  /// Affiché comme onglet de l'accueil (pas de bouton retour).
  final bool embarque;

  @override
  State<AlertesScreen> createState() => _AlertesScreenState();
}

class _AlertesScreenState extends State<AlertesScreen> {
  final AlerteRepository _repo = AlerteRepository();
  final MonitoringManager _manager = MonitoringManager();

  _FiltreAlertes _filtre = _FiltreAlertes.ouvertes;
  List<AlerteDetail> _alertes = [];
  bool _chargement = true;
  bool _actif = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final bool actif = TickerMode.of(context);
    if (actif && !_actif) {
      _charger();
    }
    _actif = actif;
  }

  Future<void> _charger() async {
    final PerimetrePatients p = await AccesPatients.perimetre(Session.utilisateur);
    final List<AlerteDetail> a = await _repo.lister(
      perimetre: p,
      ouvertesSeulement: _filtre != _FiltreAlertes.toutes,
    );
    final List<AlerteDetail> res = [];
    for (final AlerteDetail x in a) {
      if (_filtre != _FiltreAlertes.urgences || x.alerte.niveau == NiveauAlerte.urgence) {
        res.add(x);
      }
    }
    await CompteurAlertes.instance.rafraichir();
    if (mounted) {
      setState(() {
        _alertes = res;
        _chargement = false;
      });
    }
  }

  Future<void> _statut(Alerte a, StatutAlerte s) async {
    try {
      await _manager.changerStatutAlerte(a.id!, s);
    } on MonitoringException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
      }
    }
    _charger();
  }

  Future<void> _ouvrir(int patientId) async {
    final Patient? p = await PatientSuiviRepository().parId(patientId);
    if (p == null || !mounted) {
      return;
    }
    await Navigator.push<void>(
      context,
      MaterialPageRoute(builder: (_) => DossierPatientScreen(patient: p)),
    );
    _charger();
  }

  void _choisir(_FiltreAlertes f) {
    setState(() {
      _filtre = f;
      _chargement = true;
    });
    _charger();
  }

  @override
  Widget build(BuildContext context) {
    final bool traiter = Session.utilisateur?.role.traiterAlertes ?? false;

    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: !widget.embarque,
        title: const Text('Alertes'),
        actions: [
          IconButton(
            tooltip: 'Actualiser',
            icon: const Icon(Icons.refresh),
            onPressed: _charger,
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: Row(
              children: [
                ChoiceChip(
                  label: const Text('Ouvertes'),
                  selected: _filtre == _FiltreAlertes.ouvertes,
                  onSelected: (_) => _choisir(_FiltreAlertes.ouvertes),
                ),
                const SizedBox(width: 8),
                ChoiceChip(
                  label: const Text('Urgences'),
                  selected: _filtre == _FiltreAlertes.urgences,
                  onSelected: (_) => _choisir(_FiltreAlertes.urgences),
                ),
                const SizedBox(width: 8),
                ChoiceChip(
                  label: const Text('Historique'),
                  selected: _filtre == _FiltreAlertes.toutes,
                  onSelected: (_) => _choisir(_FiltreAlertes.toutes),
                ),
              ],
            ),
          ),
          Expanded(
            child: _chargement
                ? const Center(child: CircularProgressIndicator())
                : _alertes.isEmpty
                    ? EmptyState(
                        icon: Icons.verified_rounded,
                        message: _filtre == _FiltreAlertes.toutes
                            ? 'Aucune alerte'
                            : 'Aucune alerte à traiter',
                      )
                    : RefreshIndicator(
                        onRefresh: _charger,
                        child: ListView.separated(
                          padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
                          itemCount: _alertes.length,
                          separatorBuilder: (_, _) => const SizedBox(height: 10),
                          itemBuilder: (BuildContext context, int i) =>
                              _carte(_alertes[i], traiter),
                        ),
                      ),
          ),
        ],
      ),
    );
  }

  Widget _carte(AlerteDetail d, bool traiter) {
    final Alerte a = d.alerte;
    final Color c = NiveauStyle.couleur(a.niveau);
    final bool ouverte = a.estOuverte;

    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(20),
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: () => _ouvrir(a.patientId),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(
                      color: c.withValues(alpha: ouverte ? 0.14 : 0.05),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Icon(
                      NiveauStyle.iconeMotif(a.motif),
                      color: ouverte ? c : AppColors.textSecondary,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          d.patientNom ?? 'Patient',
                          style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
                        ),
                        Text(
                          d.description,
                          style: TextStyle(
                            color: ouverte ? c : AppColors.textSecondary,
                            fontWeight: FontWeight.w700,
                            decoration: ouverte ? null : TextDecoration.lineThrough,
                          ),
                        ),
                        Text(
                          '${Formatters.date(a.dateHeure)} à ${heure(a.dateHeure)} · '
                          '${a.statut.libelle}${a.majPar == null ? '' : ' par ${a.majPar}'}',
                          style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
                        ),
                      ],
                    ),
                  ),
                  NiveauBadge(niveau: a.niveau, compact: true),
                ],
              ),
              if (traiter && ouverte) ...[
                const SizedBox(height: 8),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    if (a.statut == StatutAlerte.nouvelle)
                      TextButton.icon(
                        onPressed: () => _statut(a, StatutAlerte.vue),
                        icon: const Icon(Icons.visibility_outlined, size: 18),
                        label: const Text('Prendre en compte'),
                      ),
                    FilledButton.tonalIcon(
                      onPressed: () => _statut(a, StatutAlerte.traitee),
                      icon: const Icon(Icons.done_all, size: 18),
                      label: const Text('Traitée'),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
