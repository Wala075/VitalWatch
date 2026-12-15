import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/widgets/error_banner.dart';
import '../../../../core/widgets/primary_button.dart';
import '../../../../models/patient.dart';
import '../../domain/metier/seuils_par_defaut.dart';
import '../../domain/models/seuil.dart';
import '../../domain/monitoring_exception.dart';
import '../../domain/monitoring_manager.dart';
import '../controllers/suivi_direct_controller.dart';

/// Réglage des seuils d'alerte avec proposition automatique
/// (âge + pathologies CIM-10).
class SeuilFormScreen extends StatefulWidget {
  const SeuilFormScreen({super.key, required this.patient, required this.initial});

  final Patient patient;
  final Seuil initial;

  @override
  State<SeuilFormScreen> createState() => _SeuilFormScreenState();
}

class _SeuilFormScreenState extends State<SeuilFormScreen> {
  final MonitoringManager _manager = MonitoringManager();

  late RangeValues _pouls;
  late RangeValues _temp;
  late double _spo2;
  List<String> _justifications = [];
  String? _erreur;
  bool _enregistrement = false;

  @override
  void initState() {
    super.initState();
    _appliquer(widget.initial);
  }

  void _appliquer(Seuil s) {
    _pouls = RangeValues(s.poulsMin.clamp(30.0, 220.0), s.poulsMax.clamp(30.0, 220.0));
    _temp = RangeValues(s.tempMin.clamp(34.0, 41.0), s.tempMax.clamp(34.0, 41.0));
    _spo2 = s.spo2Min.clamp(80.0, 99.0);
  }

  Seuil get _seuil => Seuil(
        patientId: widget.patient.id!,
        poulsMin: _pouls.start.roundToDouble(),
        poulsMax: _pouls.end.roundToDouble(),
        tempMin: (_temp.start * 10).round() / 10,
        tempMax: (_temp.end * 10).round() / 10,
        spo2Min: _spo2.roundToDouble(),
      );

  Future<void> _proposer() async {
    final SeuilPropose p = await _manager.proposerSeuils(widget.patient);
    setState(() {
      _appliquer(p.seuil);
      _justifications = p.justifications;
      _erreur = null;
    });
  }

  Future<void> _enregistrer() async {
    setState(() {
      _enregistrement = true;
      _erreur = null;
    });
    try {
      final Seuil s = _seuil;
      await _manager.enregistrerSeuil(s);
      final SuiviDirectController direct = SuiviDirectController.instance;
      if (direct.suit(widget.patient)) {
        direct.majSeuil(s);
      }
      if (mounted) {
        Navigator.pop(context, true);
      }
    } on MonitoringException catch (e) {
      setState(() => _erreur = e.message);
    } finally {
      if (mounted) {
        setState(() => _enregistrement = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final String? erreur = _erreur;
    return Scaffold(
      appBar: AppBar(title: const Text("Seuils d'alerte")),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (erreur != null) ...[
            ErrorBanner(message: erreur),
            const SizedBox(height: 12),
          ],
          Card(
            color: AppColors.mint,
            margin: EdgeInsets.zero,
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.auto_awesome, color: AppColors.primary),
                      const SizedBox(width: 8),
                      const Expanded(
                        child: Text(
                          'Seuils recommandés selon l\'âge et les pathologies',
                          style: TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ),
                      TextButton(onPressed: _proposer, child: const Text('Proposer')),
                    ],
                  ),
                  for (final String j in _justifications)
                    Padding(
                      padding: const EdgeInsets.only(left: 32, top: 4),
                      child: Text('• $j', style: const TextStyle(fontSize: 13)),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          _Bloc(
            icon: Icons.favorite_rounded,
            couleur: AppColors.danger,
            titre: 'Pouls',
            valeur: '${_pouls.start.round()} – ${_pouls.end.round()} bpm',
            child: RangeSlider(
              values: _pouls,
              min: 30,
              max: 220,
              divisions: 190,
              labels: RangeLabels('${_pouls.start.round()}', '${_pouls.end.round()}'),
              onChanged: (RangeValues v) => setState(() => _pouls = v),
            ),
          ),
          _Bloc(
            icon: Icons.thermostat_rounded,
            couleur: AppColors.warning,
            titre: 'Température',
            valeur: '${_temp.start.toStringAsFixed(1)} – ${_temp.end.toStringAsFixed(1)} °C',
            child: RangeSlider(
              values: _temp,
              min: 34,
              max: 41,
              divisions: 70,
              labels: RangeLabels(
                _temp.start.toStringAsFixed(1),
                _temp.end.toStringAsFixed(1),
              ),
              onChanged: (RangeValues v) => setState(() => _temp = v),
            ),
          ),
          _Bloc(
            icon: Icons.water_drop_rounded,
            couleur: AppColors.indigo,
            titre: 'SpO₂ minimale',
            valeur: '≥ ${_spo2.round()} %',
            child: Slider(
              value: _spo2,
              min: 80,
              max: 99,
              divisions: 19,
              label: '${_spo2.round()} %',
              onChanged: (double v) => setState(() => _spo2 = v),
            ),
          ),
          const SizedBox(height: 4),
          const Text(
            'Hors seuil : Attention. Au-delà de la marge critique '
            '(pouls −10/+20 bpm, température −1/+1,5 °C, SpO₂ −4 %) : Urgence.',
            style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
          ),
          const SizedBox(height: 20),
          PrimaryButton(
            label: 'Enregistrer',
            icon: Icons.check,
            loading: _enregistrement,
            onPressed: _enregistrer,
          ),
        ],
      ),
    );
  }
}

class _Bloc extends StatelessWidget {
  const _Bloc({
    required this.icon,
    required this.couleur,
    required this.titre,
    required this.valeur,
    required this.child,
  });

  final IconData icon;
  final Color couleur;
  final String titre;
  final String valeur;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 8, 6),
        child: Column(
          children: [
            Row(
              children: [
                Icon(icon, color: couleur),
                const SizedBox(width: 8),
                Text(titre, style: const TextStyle(fontWeight: FontWeight.w800)),
                const Spacer(),
                Text(valeur, style: TextStyle(fontWeight: FontWeight.w800, color: couleur)),
                const SizedBox(width: 8),
              ],
            ),
            child,
          ],
        ),
      ),
    );
  }
}
