import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../../core/theme/app_colors.dart';
import '../../../../../core/utils/formatters.dart';
import '../../../../../core/widgets/app_dropdown_field.dart';
import '../../../../../core/widgets/app_text_field.dart';
import '../../../../../core/widgets/confirm_dialog.dart';
import '../../../../../models/patient.dart';
import '../../../../../models/utilisateur.dart';
import '../../../data/alerte_repository.dart';
import '../../../data/antecedent_repository.dart';
import '../../../data/mesure_repository.dart';
import '../../../data/services/export_service.dart';
import '../../../domain/metier/agregation.dart';
import '../../../domain/metier/classificateur.dart';
import '../../../domain/models/alerte.dart';
import '../../../domain/models/antecedent.dart';
import '../../../domain/models/mesure.dart';
import '../../../domain/models/seuil.dart';
import '../../../domain/models/type_mesure.dart';
import '../../../domain/monitoring_exception.dart';
import '../../../domain/monitoring_manager.dart';
import '../../../domain/monitoring_permissions.dart';
import '../../widgets/courbe_vitale.dart';
import '../../widgets/niveau_style.dart';

/// Onglet « Courbes » : jour / semaine / mois, statistiques, export,
/// saisie manuelle et historique des mesures.
class CourbesTab extends StatefulWidget {
  const CourbesTab({super.key, required this.patient, required this.role});

  final Patient patient;
  final Role role;

  @override
  State<CourbesTab> createState() => _CourbesTabState();
}

class _CourbesTabState extends State<CourbesTab> with AutomaticKeepAliveClientMixin {
  final MesureRepository _repo = MesureRepository();
  final MonitoringManager _manager = MonitoringManager();

  PeriodeCourbe _periode = PeriodeCourbe.jour;
  List<Mesure> _mesures = [];
  Seuil? _seuil;
  late DateTime _debut;
  late DateTime _fin;
  bool _chargement = true;
  bool _export = false;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _charger();
  }

  Future<void> _charger() async {
    final DateTime fin = DateTime.now();
    final DateTime debut = fin.subtract(_periode.duree);
    final List<Mesure> m =
        await _repo.parPeriode(widget.patient.id!, debut: debut, fin: fin);
    final Seuil s = await _manager.seuilEffectif(widget.patient);
    if (!mounted) {
      return;
    }
    setState(() {
      _mesures = m;
      _seuil = s;
      _debut = debut;
      _fin = fin;
      _chargement = false;
    });
  }

  List<Mesure> _du(TypeMesure t) {
    final List<Mesure> r = [];
    for (final Mesure m in _mesures) {
      if (m.type == t) {
        r.add(m);
      }
    }
    return r;
  }

  Future<void> _exporter(bool pdf) async {
    setState(() => _export = true);
    try {
      final ExportService ex = ExportService();
      final File f;
      if (pdf) {
        final List<Antecedent> ant =
            await AntecedentRepository().parPatient(widget.patient.id!);
        final List<AlerteDetail> alertes = await AlerteRepository().lister(
          patientId: widget.patient.id,
          depuis: _debut,
        );
        f = await ex.exporterPdf(
          patient: widget.patient,
          mesures: _mesures,
          antecedents: ant,
          alertes: alertes,
          debut: _debut,
          fin: _fin,
          seuil: _seuil,
        );
      } else {
        f = await ex.exporterCsv(patient: widget.patient, mesures: _mesures, seuil: _seuil);
      }
      await ex.partager(f, sujet: 'Suivi vital ${widget.patient.nomComplet}');
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Export impossible : $e')),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _export = false);
      }
    }
  }

  Future<void> _saisieManuelle() async {
    final Seuil? s = _seuil;
    if (s == null) {
      return;
    }
    final Mesure? m = await showModalBottomSheet<Mesure>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _SaisieMesureSheet(patientId: widget.patient.id!),
    );
    if (m == null) {
      return;
    }
    try {
      final ResultatMesure r = await _manager.enregistrerMesure(widget.patient, m, s);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text('Mesure enregistrée · ${r.niveau.libelle}'
              '${r.alerte != null ? ' · alerte créée' : ''}'),
        ));
      }
      _charger();
    } on MonitoringException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
      }
    }
  }

  Future<void> _supprimer(Mesure m) async {
    final bool ok = await showConfirmDialog(
      context,
      titre: 'Supprimer la mesure ?',
      message: '${m.type.libelle} ${m.valeurFormatee} du ${Formatters.date(m.dateHeure)} '
          'à ${heure(m.dateHeure)} (mesure erronée).',
      confirmer: 'Supprimer',
      danger: true,
    );
    if (!ok) {
      return;
    }
    try {
      await _manager.supprimerMesure(m.id!);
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
    final List<Mesure> recentes = _mesures.reversed.take(30).toList();
    final bool saisir = widget.role.saisirMesures;
    final bool supprimer = widget.role.supprimerMesures;

    return RefreshIndicator(
      onRefresh: _charger,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 110),
        children: [
          SegmentedButton<PeriodeCourbe>(
            segments: [
              for (final PeriodeCourbe p in PeriodeCourbe.values)
                ButtonSegment<PeriodeCourbe>(value: p, label: Text(p.libelle)),
            ],
            selected: {_periode},
            onSelectionChanged: (Set<PeriodeCourbe> s) {
              setState(() {
                _periode = s.first;
                _chargement = true;
              });
              _charger();
            },
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              if (widget.role.exporter) ...[
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _export ? null : () => _exporter(false),
                    icon: const Icon(Icons.table_chart_outlined),
                    label: const Text('CSV'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _export ? null : () => _exporter(true),
                    icon: const Icon(Icons.picture_as_pdf_outlined),
                    label: const Text('PDF'),
                  ),
                ),
                const SizedBox(width: 8),
              ],
              if (saisir)
                Expanded(
                  child: FilledButton.icon(
                    onPressed: _saisieManuelle,
                    icon: const Icon(Icons.add),
                    label: const Text('Mesure'),
                  ),
                ),
            ],
          ),
          if (_export) const LinearProgressIndicator(),
          const SizedBox(height: 8),
          for (final TypeMesure t in TypeMesure.values) _carteType(t),
          const SizedBox(height: 8),
          const Text(
            'Dernières mesures',
            style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 6),
          if (recentes.isEmpty)
            const Padding(
              padding: EdgeInsets.all(16),
              child: Text('Aucune mesure', style: TextStyle(color: AppColors.textSecondary)),
            ),
          for (final Mesure m in recentes) _ligneMesure(m, supprimer),
        ],
      ),
    );
  }

  Widget _carteType(TypeMesure t) {
    final List<Mesure> m = _du(t);
    final StatsMesures? st = Agregation.stats(m);
    final List<PointCourbe> points = Agregation.regrouper(
      m,
      debut: _debut,
      fin: _fin,
      pas: _periode.pas,
    );
    return Card(
      margin: const EdgeInsets.only(top: 10),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 14, 16, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(NiveauStyle.iconeType(t), color: NiveauStyle.couleurType(t)),
                const SizedBox(width: 8),
                Text(t.libelle, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
                const Spacer(),
                if (st != null)
                  Text(
                    'moy. ${st.moyenne.toStringAsFixed(1)} ${t.unite}',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
              ],
            ),
            if (st != null)
              Padding(
                padding: const EdgeInsets.only(left: 32, top: 2, bottom: 8),
                child: Text(
                  'min ${t.formater(st.min)} · max ${t.formater(st.max)} · ${st.nb} mesures',
                  style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
                ),
              ),
            CourbeVitale(
              type: t,
              points: points,
              periode: _periode,
              debut: _debut,
              seuil: _seuil,
            ),
          ],
        ),
      ),
    );
  }

  Widget _ligneMesure(Mesure m, bool supprimer) {
    final Seuil? s = _seuil;
    return ListTile(
      contentPadding: EdgeInsets.zero,
      dense: true,
      leading: Icon(NiveauStyle.iconeType(m.type), color: NiveauStyle.couleurType(m.type)),
      title: Text('${m.type.libelle} · ${m.valeurFormatee}'),
      subtitle: Text('${Formatters.date(m.dateHeure)} à ${heure(m.dateHeure)}'),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (s != null)
            NiveauBadge(niveau: Classificateur.classer(m.type, m.valeur, s), compact: true),
          if (supprimer)
            IconButton(
              tooltip: 'Supprimer',
              icon: const Icon(Icons.delete_outline, size: 20),
              onPressed: () => _supprimer(m),
            ),
        ],
      ),
    );
  }
}

/// Saisie manuelle d'une mesure (prise au thermomètre, oxymètre...).
class _SaisieMesureSheet extends StatefulWidget {
  const _SaisieMesureSheet({required this.patientId});

  final int patientId;

  @override
  State<_SaisieMesureSheet> createState() => _SaisieMesureSheetState();
}

class _SaisieMesureSheetState extends State<_SaisieMesureSheet> {
  final GlobalKey<FormState> _form = GlobalKey<FormState>();
  final TextEditingController _valeur = TextEditingController();
  TypeMesure _type = TypeMesure.pouls;

  @override
  void dispose() {
    _valeur.dispose();
    super.dispose();
  }

  String? _valider(String? v) {
    final double? x = double.tryParse((v ?? '').replaceAll(',', '.'));
    if (x == null) {
      return 'Valeur numérique attendue';
    }
    if (x < _type.borneMin || x > _type.borneMax) {
      return 'Entre ${_type.borneMin.toInt()} et ${_type.borneMax.toInt()} ${_type.unite}';
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 0, 20, 20 + MediaQuery.of(context).viewInsets.bottom),
      child: Form(
        key: _form,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Saisie manuelle',
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 16),
            AppDropdownField<TypeMesure>(
              label: 'Mesure',
              icon: Icons.monitor_heart_outlined,
              value: _type,
              items: [
                for (final TypeMesure t in TypeMesure.values)
                  DropdownMenuItem<TypeMesure>(value: t, child: Text('${t.libelle} (${t.unite})')),
              ],
              onChanged: (TypeMesure? t) => setState(() => _type = t ?? _type),
            ),
            const SizedBox(height: 14),
            AppTextField(
              controller: _valeur,
              label: 'Valeur (${_type.unite})',
              icon: Icons.edit_outlined,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
              validator: _valider,
            ),
            const SizedBox(height: 20),
            FilledButton(
              onPressed: () {
                if (!_form.currentState!.validate()) {
                  return;
                }
                Navigator.pop(
                  context,
                  Mesure(
                    patientId: widget.patientId,
                    type: _type,
                    valeur: double.parse(_valeur.text.replaceAll(',', '.')),
                    dateHeure: DateTime.now(),
                  ),
                );
              },
              child: const Text('Enregistrer'),
            ),
          ],
        ),
      ),
    );
  }
}
