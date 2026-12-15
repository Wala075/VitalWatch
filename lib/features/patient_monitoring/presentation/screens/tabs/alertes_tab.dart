import 'package:flutter/material.dart';

import '../../../../../core/theme/app_colors.dart';
import '../../../../../core/utils/formatters.dart';
import '../../../../../core/widgets/empty_state.dart';
import '../../../../../models/patient.dart';
import '../../../../../models/utilisateur.dart';
import '../../../data/alerte_repository.dart';
import '../../../domain/models/alerte.dart';
import '../../../domain/monitoring_exception.dart';
import '../../../domain/monitoring_manager.dart';
import '../../../domain/monitoring_permissions.dart';
import '../../widgets/niveau_style.dart';

/// Onglet « Alertes » : historique et prise en charge.
class AlertesTab extends StatefulWidget {
  const AlertesTab({super.key, required this.patient, required this.role});

  final Patient patient;
  final Role role;

  @override
  State<AlertesTab> createState() => _AlertesTabState();
}

class _AlertesTabState extends State<AlertesTab> with AutomaticKeepAliveClientMixin {
  final AlerteRepository _repo = AlerteRepository();
  final MonitoringManager _manager = MonitoringManager();

  List<AlerteDetail> _alertes = [];
  bool _ouvertes = true;
  bool _chargement = true;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _charger();
  }

  Future<void> _charger() async {
    final List<AlerteDetail> a = await _repo.lister(
      patientId: widget.patient.id,
      ouvertesSeulement: _ouvertes,
    );
    if (mounted) {
      setState(() {
        _alertes = a;
        _chargement = false;
      });
    }
  }

  Future<void> _statut(Alerte a, StatutAlerte s) async {
    try {
      await _manager.changerStatutAlerte(a.id!, s);
    } on MonitoringException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(e.message),
          backgroundColor: AppColors.danger,
        ));
      }
    }
    _charger();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final bool traiter = widget.role.traiterAlertes;

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: Row(
            children: [
              ChoiceChip(
                label: const Text('Ouvertes'),
                selected: _ouvertes,
                onSelected: (_) {
                  setState(() => _ouvertes = true);
                  _charger();
                },
              ),
              const SizedBox(width: 8),
              ChoiceChip(
                label: const Text('Historique complet'),
                selected: !_ouvertes,
                onSelected: (_) {
                  setState(() => _ouvertes = false);
                  _charger();
                },
              ),
            ],
          ),
        ),
        Expanded(
          child: _chargement
              ? const Center(child: CircularProgressIndicator())
              : _alertes.isEmpty
                  ? EmptyState(
                      icon: Icons.notifications_none,
                      message: _ouvertes ? 'Aucune alerte ouverte' : 'Aucune alerte',
                    )
                  : RefreshIndicator(
                      onRefresh: _charger,
                      child: ListView.separated(
                        padding: const EdgeInsets.fromLTRB(16, 8, 16, 110),
                        itemCount: _alertes.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 8),
                        itemBuilder: (BuildContext context, int i) =>
                            _carte(_alertes[i], traiter),
                      ),
                    ),
        ),
      ],
    );
  }

  Widget _carte(AlerteDetail d, bool traiter) {
    final Alerte a = d.alerte;
    final Color c = NiveauStyle.couleur(a.niveau);
    final bool ouverte = a.estOuverte;

    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                CircleAvatar(
                  backgroundColor: c.withValues(alpha: ouverte ? 0.15 : 0.06),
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
                        d.description,
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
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
    );
  }
}
