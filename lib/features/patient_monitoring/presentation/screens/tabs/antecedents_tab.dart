import 'package:flutter/material.dart';

import '../../../../../core/theme/app_colors.dart';
import '../../../../../core/utils/formatters.dart';
import '../../../../../core/widgets/confirm_dialog.dart';
import '../../../../../models/patient.dart';
import '../../../../../models/utilisateur.dart';
import '../../../domain/models/antecedent.dart';
import '../../../domain/monitoring_exception.dart';
import '../../../domain/monitoring_manager.dart';
import '../../../domain/monitoring_permissions.dart';
import '../antecedent_form_screen.dart';
import '../fiche_urgence_screen.dart';

/// Onglet « Dossier » : informations clés + antécédents par catégorie.
class AntecedentsTab extends StatefulWidget {
  const AntecedentsTab({super.key, required this.patient, required this.role});

  final Patient patient;
  final Role role;

  @override
  State<AntecedentsTab> createState() => _AntecedentsTabState();
}

class _AntecedentsTabState extends State<AntecedentsTab> with AutomaticKeepAliveClientMixin {
  final MonitoringManager _manager = MonitoringManager();
  List<Antecedent> _antecedents = [];
  bool _chargement = true;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _charger();
  }

  Future<void> _charger() async {
    final List<Antecedent> a = await _manager.antecedents(widget.patient.id!);
    if (mounted) {
      setState(() {
        _antecedents = a;
        _chargement = false;
      });
    }
  }

  Future<void> _ouvrir({Antecedent? antecedent, TypeAntecedent? type}) async {
    final bool? ok = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => AntecedentFormScreen(
          patientId: widget.patient.id!,
          antecedent: antecedent,
          typeInitial: type,
        ),
      ),
    );
    if (ok == true) {
      _charger();
    }
  }

  Future<void> _supprimer(Antecedent a) async {
    final bool ok = await showConfirmDialog(
      context,
      titre: 'Supprimer ?',
      message: '« ${a.libelle} » sera retiré du dossier.',
      confirmer: 'Supprimer',
      danger: true,
    );
    if (!ok) {
      return;
    }
    try {
      await _manager.supprimerAntecedent(a.id!);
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
    if (_chargement) {
      return const Center(child: CircularProgressIndicator());
    }
    final Patient p = widget.patient;
    final bool gerer = widget.role.gererDossier;

    return RefreshIndicator(
      onRefresh: _charger,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 110),
        children: [
          Card(
            margin: EdgeInsets.zero,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                children: [
                  Row(
                    children: [
                      _Info('Âge', '${p.age} ans'),
                      _Info('Sexe', Patient.sexes[p.sexe] ?? p.sexe),
                      _Info('Groupe', p.groupeSanguin ?? '?', rouge: true),
                    ],
                  ),
                  const Divider(height: 24),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.contact_emergency_outlined, color: AppColors.danger),
                    title: Text(p.contactUrgenceNom ?? "Pas de contact d'urgence"),
                    subtitle: p.contactUrgenceTel == null
                        ? null
                        : Text(Formatters.telephone(p.contactUrgenceTel!)),
                    trailing: FilledButton.tonalIcon(
                      onPressed: () => Navigator.push<void>(
                        context,
                        MaterialPageRoute(builder: (_) => FicheUrgenceScreen(patient: p)),
                      ),
                      icon: const Icon(Icons.qr_code_2),
                      label: const Text('Fiche'),
                    ),
                  ),
                ],
              ),
            ),
          ),
          for (final TypeAntecedent t in TypeAntecedent.values) _section(t, gerer),
        ],
      ),
    );
  }

  Widget _section(TypeAntecedent t, bool gerer) {
    final List<Antecedent> liste = [];
    for (final Antecedent a in _antecedents) {
      if (a.type == t) {
        liste.add(a);
      }
    }
    return Padding(
      padding: const EdgeInsets.only(top: 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(_icone(t), color: _couleur(t), size: 20),
              const SizedBox(width: 8),
              Text(
                '${t.libellePluriel} (${liste.length})',
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
              ),
              const Spacer(),
              if (gerer)
                IconButton(
                  tooltip: 'Ajouter',
                  icon: const Icon(Icons.add_circle_outline),
                  color: AppColors.primary,
                  onPressed: () => _ouvrir(type: t),
                ),
            ],
          ),
          if (liste.isEmpty)
            const Padding(
              padding: EdgeInsets.only(left: 28, bottom: 4),
              child: Text('Aucun', style: TextStyle(color: AppColors.textSecondary)),
            ),
          for (final Antecedent a in liste)
            Card(
              margin: const EdgeInsets.only(top: 6),
              child: ListTile(
                onTap: gerer ? () => _ouvrir(antecedent: a) : null,
                title: Text(a.libelle, style: const TextStyle(fontWeight: FontWeight.w600)),
                subtitle: Text([
                  if (a.codeCim10 != null) 'CIM-10 ${a.codeCim10}',
                  if (a.date != null) Formatters.date(a.date!),
                ].join(' · ')),
                trailing: gerer
                    ? IconButton(
                        icon: const Icon(Icons.delete_outline),
                        onPressed: () => _supprimer(a),
                      )
                    : null,
              ),
            ),
        ],
      ),
    );
  }

  static IconData _icone(TypeAntecedent t) {
    switch (t) {
      case TypeAntecedent.allergie:
        return Icons.no_food_outlined;
      case TypeAntecedent.chronique:
        return Icons.healing_outlined;
      case TypeAntecedent.chirurgie:
        return Icons.content_cut;
      case TypeAntecedent.traitement:
        return Icons.medication_outlined;
    }
  }

  static Color _couleur(TypeAntecedent t) {
    switch (t) {
      case TypeAntecedent.allergie:
        return AppColors.danger;
      case TypeAntecedent.chronique:
        return AppColors.warning;
      case TypeAntecedent.chirurgie:
        return AppColors.purple;
      case TypeAntecedent.traitement:
        return AppColors.primary;
    }
  }
}

class _Info extends StatelessWidget {
  const _Info(this.titre, this.valeur, {this.rouge = false});

  final String titre;
  final String valeur;
  final bool rouge;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Column(
        children: [
          Text(titre, style: const TextStyle(fontSize: 12, color: AppColors.textSecondary)),
          const SizedBox(height: 2),
          Text(
            valeur,
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w800,
              color: rouge ? AppColors.danger : AppColors.textPrimary,
            ),
          ),
        ],
      ),
    );
  }
}
