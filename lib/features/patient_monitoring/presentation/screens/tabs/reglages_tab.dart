import 'package:flutter/material.dart';

import '../../../../../core/theme/app_colors.dart';
import '../../../../../core/utils/formatters.dart';
import '../../../../../core/widgets/app_text_field.dart';
import '../../../../../core/widgets/confirm_dialog.dart';
import '../../../../../models/patient.dart';
import '../../../../../models/utilisateur.dart';
import '../../../domain/models/dispositif.dart';
import '../../../domain/models/seuil.dart';
import '../../../domain/monitoring_exception.dart';
import '../../../domain/monitoring_manager.dart';
import '../../../domain/monitoring_permissions.dart';
import '../../widgets/niveau_style.dart';
import '../seuil_form_screen.dart';

/// Onglet « Réglages » : seuils d'alerte et montre associée au patient.
/// L'association est saisie ici ; la connexion Bluetooth est assurée par le
/// module 3 (Ambulances), pour ne pas dupliquer l'accès à la montre.
class ReglagesTab extends StatefulWidget {
  const ReglagesTab({super.key, required this.patient, required this.role});

  final Patient patient;
  final Role role;

  @override
  State<ReglagesTab> createState() => _ReglagesTabState();
}

class _ReglagesTabState extends State<ReglagesTab> with AutomaticKeepAliveClientMixin {
  final MonitoringManager _manager = MonitoringManager();

  Seuil? _enregistre;
  Seuil? _effectif;
  List<Dispositif> _dispositifs = [];
  bool _chargement = true;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _charger();
  }

  Future<void> _charger() async {
    final int id = widget.patient.id!;
    final Seuil? e = await _manager.seuilEnregistre(id);
    final Seuil eff = await _manager.seuilEffectif(widget.patient);
    final List<Dispositif> d = await _manager.dispositifs(id);
    if (mounted) {
      setState(() {
        _enregistre = e;
        _effectif = eff;
        _dispositifs = d;
        _chargement = false;
      });
    }
  }

  void _message(String m, {bool erreur = false}) {
    if (!mounted) {
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(m),
      backgroundColor: erreur ? AppColors.danger : null,
    ));
  }

  Future<void> _modifierSeuils() async {
    final Seuil? s = _effectif;
    if (s == null) {
      return;
    }
    final bool? ok = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => SeuilFormScreen(patient: widget.patient, initial: s),
      ),
    );
    if (ok == true) {
      _charger();
    }
  }

  Future<void> _reinitialiser() async {
    final bool ok = await showConfirmDialog(
      context,
      titre: 'Revenir aux seuils par défaut ?',
      message: 'Les seuils personnalisés seront supprimés ; les seuils proposés '
          "selon l'âge et les pathologies s'appliqueront.",
      confirmer: 'Réinitialiser',
    );
    if (!ok) {
      return;
    }
    try {
      await _manager.reinitialiserSeuil(widget.patient.id!);
    } on MonitoringException catch (e) {
      _message(e.message, erreur: true);
    }
    _charger();
  }

  Future<void> _associer(String identifiant) async {
    try {
      await _manager.associerDispositif(
        Dispositif(patientId: widget.patient.id!, identifiantBle: identifiant),
      );
      _message('Montre associée');
      _charger();
    } on MonitoringException catch (e) {
      _message(e.message, erreur: true);
    }
  }

  Future<void> _saisieManuelle() async {
    final TextEditingController c = TextEditingController();
    final GlobalKey<FormState> form = GlobalKey<FormState>();
    final String? id = await showDialog<String>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        title: const Text('Adresse Bluetooth de la montre'),
        content: Form(
          key: form,
          child: AppTextField(
            controller: c,
            label: 'Adresse MAC ou UUID',
            icon: Icons.bluetooth,
            hint: 'A4:CF:12:8B:3E:01',
            textCapitalization: TextCapitalization.characters,
            validator: (String? v) => MonitoringManager.identifiantBleValide(v ?? '')
                ? null
                : 'Format AA:BB:CC:DD:EE:FF',
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Annuler')),
          FilledButton(
            onPressed: () {
              if (form.currentState!.validate()) {
                Navigator.pop(ctx, c.text.trim());
              }
            },
            child: const Text('Associer'),
          ),
        ],
      ),
    );
    if (id != null) {
      await _associer(id);
    }
  }

  Future<void> _dissocier(Dispositif d) async {
    final bool ok = await showConfirmDialog(
      context,
      titre: 'Dissocier la montre ?',
      message: 'La montre ${d.identifiantBle} pourra être associée à un autre patient.',
      confirmer: 'Dissocier',
      danger: true,
    );
    if (!ok) {
      return;
    }
    try {
      await _manager.supprimerDispositif(d.id!);
    } on MonitoringException catch (e) {
      _message(e.message, erreur: true);
    }
    _charger();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    if (_chargement) {
      return const Center(child: CircularProgressIndicator());
    }
    final Seuil? s = _effectif;
    final bool perso = _enregistre != null;
    final bool gererSeuils = widget.role.gererSeuils;
    final bool gererCapteurs = widget.role.gererCapteurs;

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
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.tune, color: AppColors.primary),
                      const SizedBox(width: 8),
                      const Expanded(
                        child: Text(
                          "Seuils d'alerte",
                          style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                        ),
                      ),
                      Chip(
                        label: Text(perso ? 'Personnalisés' : 'Par défaut'),
                        visualDensity: VisualDensity.compact,
                      ),
                    ],
                  ),
                  if (s != null) ...[
                    _ligne(Icons.favorite_rounded, AppColors.danger, 'Pouls',
                        '${s.poulsMin.toInt()} – ${s.poulsMax.toInt()} bpm'),
                    _ligne(Icons.thermostat_rounded, AppColors.warning, 'Température',
                        '${s.tempMin} – ${s.tempMax} °C'),
                    _ligne(Icons.water_drop_rounded, AppColors.indigo, 'SpO₂',
                        '≥ ${s.spo2Min.toInt()} %'),
                  ],
                  if (gererSeuils) ...[
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        if (perso)
                          TextButton(onPressed: _reinitialiser, child: const Text('Par défaut')),
                        const Spacer(),
                        FilledButton.icon(
                          onPressed: _modifierSeuils,
                          icon: const Icon(Icons.edit, size: 18),
                          label: const Text('Modifier'),
                        ),
                      ],
                    ),
                  ] else
                    const Padding(
                      padding: EdgeInsets.only(top: 8),
                      child: Text(
                        'Seuils définis par le médecin',
                        style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 18),
          Row(
            children: [
              const Icon(Icons.sensors, color: AppColors.primary),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  'Montre connectée',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                ),
              ),
              if (gererCapteurs)
                IconButton(
                  tooltip: "Associer une montre (adresse de la montre)",
                  icon: const Icon(Icons.add_circle_outline, color: AppColors.primary),
                  onPressed: _saisieManuelle,
                ),
            ],
          ),
          if (_dispositifs.isEmpty)
            const Padding(
              padding: EdgeInsets.all(12),
              child: Text(
                'Aucune montre associée. Le simulateur reste disponible dans l\'onglet Direct.',
                style: TextStyle(color: AppColors.textSecondary),
              ),
            ),
          for (final Dispositif d in _dispositifs) _carteDispositif(d, gererCapteurs),
          const Padding(
            padding: EdgeInsets.fromLTRB(4, 10, 4, 0),
            child: Text(
              'La lecture Bluetooth de la montre est assurée par le module Ambulances '
              '(un seul accès à la montre dans l\'application).',
              style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
            ),
          ),
        ],
      ),
    );
  }

  Widget _ligne(IconData i, Color c, String t, String v) {
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Row(
        children: [
          Icon(i, color: c, size: 18),
          const SizedBox(width: 8),
          Text(t),
          const Spacer(),
          Text(v, style: const TextStyle(fontWeight: FontWeight.w800)),
        ],
      ),
    );
  }

  Widget _carteDispositif(Dispositif d, bool gerer) {
    final int? b = d.batterie;
    final DateTime? sync = d.dernierSync;
    return Card(
      margin: const EdgeInsets.only(top: 8),
      child: ListTile(
        leading: CircleAvatar(
          backgroundColor: (d.batterieFaible ? AppColors.danger : AppColors.primary)
              .withValues(alpha: 0.12),
          child: Icon(
            d.batterieFaible ? Icons.battery_alert_rounded : Icons.watch,
            color: d.batterieFaible ? AppColors.danger : AppColors.primary,
          ),
        ),
        title: Text(d.identifiantBle, style: const TextStyle(fontWeight: FontWeight.w700)),
        subtitle: Text(
          '${b == null ? 'Batterie inconnue' : 'Batterie $b %'}'
          '${d.batterieFaible ? ' (faible)' : ''} · '
          '${sync == null ? 'jamais synchronisé' : 'synchro ${ilYa(sync)} (${Formatters.date(sync)})'}',
        ),
        trailing: gerer
            ? IconButton(
                tooltip: 'Dissocier',
                icon: const Icon(Icons.link_off),
                onPressed: () => _dissocier(d),
              )
            : null,
      ),
    );
  }
}
