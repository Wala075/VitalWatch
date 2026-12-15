import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';
import '../../data/api/code_barres_api.dart';
import '../../data/medicament_repository.dart';
import '../../domain/formats_prescriptions.dart';
import '../../domain/models/medicament.dart';
import '../../domain/regles_stock.dart';
import '../widgets/elements_ui.dart';
import 'medicament_form_screen.dart';

/// Résultat du scan d'un code-barres médicament (pharmacien).
///
/// 1. Le code est cherché dans le catalogue local : la fiche du médicament
///    s'affiche avec son stock et ses prix (entrée de stock possible).
/// 2. Code inconnu : l'API publique de codes-barres (UPCitemdb) tente
///    d'identifier le produit ; la fiche de création est préremplie avec
///    le code et le nom trouvés.
class ResultatScanScreen extends StatefulWidget {
  const ResultatScanScreen({super.key, required this.code});

  final String code;

  @override
  State<ResultatScanScreen> createState() => _ResultatScanScreenState();
}

class _ResultatScanScreenState extends State<ResultatScanScreen> {
  final MedicamentRepository _repo = MedicamentRepository();
  final CodeBarresApi _api = CodeBarresApi();

  Medicament? _medicament;
  ProduitScanne? _produitExterne;
  bool _chargement = true;

  @override
  void initState() {
    super.initState();
    _chercher();
  }

  Future<void> _chercher() async {
    final Medicament? m = await _repo.parCodeBarres(widget.code);
    ProduitScanne? produit;
    if (m == null) {
      // Catalogue local ignorant ce code : interroger l'API de codes-barres.
      produit = await _api.rechercher(widget.code);
    }
    if (!mounted) {
      return;
    }
    setState(() {
      _medicament = m;
      _produitExterne = produit;
      _chargement = false;
    });
  }

  Future<void> _creer() async {
    await Navigator.push<bool>(
      context,
      MaterialPageRoute<bool>(
        builder: (_) => MedicamentFormScreen(
          codeBarresInitial: widget.code,
          nomInitial: _produitExterne?.titre,
        ),
      ),
    );
    if (mounted) {
      _chercher();
    }
  }

  Future<void> _modifier() async {
    final Medicament? m = _medicament;
    if (m == null) {
      return;
    }
    await Navigator.push<bool>(
      context,
      MaterialPageRoute<bool>(builder: (_) => MedicamentFormScreen(medicament: m)),
    );
    if (mounted) {
      _chercher();
    }
  }

  Future<void> _entreeStock() async {
    final Medicament? m = _medicament;
    if (m == null) {
      return;
    }
    final TextEditingController ctrl = TextEditingController(text: '10');
    final int? boites = await showDialog<int>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        title: Text('Entrée de stock · ${m.libelle}'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(labelText: 'Boîtes reçues'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Annuler')),
          FilledButton(onPressed: () => Navigator.pop(ctx, int.tryParse(ctrl.text)), child: const Text('Ajouter')),
        ],
      ),
    );
    if (boites == null || boites <= 0) {
      return;
    }
    await _repo.ajouterStock(m.id!, boites);
    if (!mounted) {
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('${m.libelle} : +${ReglesStock.boites(boites)}')),
    );
    _chercher();
  }

  @override
  Widget build(BuildContext context) {
    final Medicament? m = _medicament;

    return Scaffold(
      body: SafeArea(
        child: _chargement
            ? const Center(child: CircularProgressIndicator())
            : ListView(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 40),
                children: [
                  EnTetePage(
                    surtitre: 'Code ${widget.code}',
                    titre: m != null ? 'Trouvé dans le catalogue' : 'Code inconnu du catalogue',
                  ),
                  if (m != null) ...[
                    Card(
                      margin: EdgeInsets.zero,
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(m.libelle, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
                            const SizedBox(height: 6),
                            Text(
                              '${m.dci} · ${m.forme} · ${m.unitesParBoite} par boîte',
                              style: const TextStyle(color: AppColors.textSecondary),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'Stock actuel : ${ReglesStock.boites(m.stock)} '
                              '· ${FormatsPrescriptions.dt(m.prixPublic)} la boîte',
                              style: const TextStyle(color: AppColors.textSecondary),
                            ),
                            const SizedBox(height: 6),
                            StyleStock.badge(m.stock),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Row(
                      children: [
                        Expanded(
                          child: FilledButton.icon(
                            onPressed: _entreeStock,
                            icon: const Icon(Icons.add_box_outlined),
                            label: const Text('Entrée de stock'),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: _modifier,
                            icon: const Icon(Icons.edit_outlined),
                            label: const Text('Modifier la fiche'),
                          ),
                        ),
                      ],
                    ),
                  ] else ...[
                    Card(
                      margin: EdgeInsets.zero,
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Row(
                              children: [
                                Icon(Icons.search_off_rounded, color: AppColors.warning),
                                SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    'Ce code-barres n\'est pas dans le catalogue.',
                                    style: TextStyle(fontWeight: FontWeight.w700),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 10),
                            if (_produitExterne != null) ...[
                              Text(
                                'API codes-barres : produit identifié —',
                                style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                _produitExterne!.titre,
                                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                              ),
                              if (_produitExterne!.marque != null)
                                Text(
                                  'Marque : ${_produitExterne!.marque}',
                                  style: const TextStyle(color: AppColors.textSecondary),
                                ),
                            ] else
                              const Text(
                                'L\'API publique de codes-barres n\'a pas reconnu ce produit '
                                '(hors ligne ou code non référencé).',
                                style: TextStyle(color: AppColors.textSecondary),
                              ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    FilledButton.icon(
                      onPressed: _creer,
                      icon: const Icon(Icons.medication_outlined),
                      label: Text(_produitExterne != null
                          ? 'Créer « ${_produitExterne!.titre} »'
                          : 'Créer le médicament'),
                    ),
                  ],
                ],
              ),
      ),
    );
  }
}
