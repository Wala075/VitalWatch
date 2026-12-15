import 'dart:async';

import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/utils/formatters.dart';
import '../../../../core/widgets/app_text_field.dart';
import '../../../../core/widgets/error_banner.dart';
import '../../../../core/widgets/primary_button.dart';
import '../../data/icd/cim10_catalogue.dart';
import '../../data/icd/icd_api_service.dart';
import '../../domain/metier/risque_chaleur.dart';
import '../../domain/metier/seuils_par_defaut.dart';
import '../../domain/models/antecedent.dart';
import '../../domain/monitoring_exception.dart';
import '../../domain/monitoring_manager.dart';

/// État du code CIM-10 choisi.
enum _StatutCode { verifieOms, catalogueLocal, nonVerifie, inexistant, verification }

/// Ajout / modification d'un antécédent.
///
/// Le formulaire suit la catégorie choisie :
/// * Allergie, maladie chronique, chirurgie : code CIM-10 facultatif, cherché
///   dans les codes de la catégorie (catalogue local), puis vérifié auprès de
///   l'OMS (API ICD) quand les clés sont configurées ;
/// * Traitement : pas de CIM-10 (un médicament n'est pas un diagnostic) ; le
///   nom sert à adapter les seuils (bêtabloquant) et le risque chaleur
///   (diurétique). La prescription relève du module Ordonnances.
class AntecedentFormScreen extends StatefulWidget {
  const AntecedentFormScreen({
    super.key,
    required this.patientId,
    this.antecedent,
    this.typeInitial,
  });

  final int patientId;
  final Antecedent? antecedent;
  final TypeAntecedent? typeInitial;

  @override
  State<AntecedentFormScreen> createState() => _AntecedentFormScreenState();
}

class _AntecedentFormScreenState extends State<AntecedentFormScreen> {
  final GlobalKey<FormState> _form = GlobalKey<FormState>();
  final TextEditingController _libelle = TextEditingController();
  final TextEditingController _recherche = TextEditingController();
  final IcdApiService _icd = IcdApiService();
  final MonitoringManager _manager = MonitoringManager();

  TypeAntecedent _type = TypeAntecedent.chronique;
  DateTime? _date;

  /// Résultats affichés sous le champ de recherche.
  List<Cim10Entree> _resultats = [];

  /// true : aucun code de la catégorie, résultats des autres catégories.
  bool _horsCategorie = false;
  bool _rechercheEnCours = false;

  /// Code choisi et son état de vérification.
  Cim10Entree? _code;
  _StatutCode _statut = _StatutCode.catalogueLocal;
  String? _messageCode;

  /// null : pas encore su ; false : pas de clés ICD-API (catalogue local).
  bool? _configuree;

  /// Libellé rempli automatiquement depuis le code (remplacé si on change de code).
  String? _libelleAuto;

  bool _enregistrement = false;
  String? _erreur;
  Timer? _delai;

  bool get _modification => widget.antecedent != null;

  bool get _avecCim10 => _type != TypeAntecedent.traitement;

  @override
  void initState() {
    super.initState();
    final Antecedent? a = widget.antecedent;
    if (a != null) {
      _type = a.type;
      _libelle.text = a.libelle;
      _date = a.date;
      final String? c = a.codeCim10;
      if (c != null && c.isNotEmpty) {
        final String? titre = Cim10Catalogue.titre(c);
        _code = Cim10Entree(code: c, titre: titre ?? a.libelle);
        _statut = titre != null ? _StatutCode.catalogueLocal : _StatutCode.nonVerifie;
      }
    } else {
      _type = widget.typeInitial ?? TypeAntecedent.chronique;
    }
    _libelle.addListener(_surLibelle);
    if (_avecCim10) {
      _resultats = Cim10Catalogue.rechercher('', type: _type, limite: 8);
    }
    IcdApiService.configuree().then((bool ok) {
      if (!mounted) {
        return;
      }
      setState(() => _configuree = ok);
      final Cim10Entree? c = _code;
      if (ok && c != null) {
        _verifierEnLigne(c.code);
      }
    });
  }

  @override
  void dispose() {
    _delai?.cancel();
    _libelle.removeListener(_surLibelle);
    _libelle.dispose();
    _recherche.dispose();
    super.dispose();
  }

  /// Le libellé d'un traitement est analysé en direct (bêtabloquant…).
  void _surLibelle() {
    if (_type == TypeAntecedent.traitement && mounted) {
      setState(() {});
    }
  }

  // ---------------------------------------------------------------------
  // Catégorie
  // ---------------------------------------------------------------------

  void _changerType(TypeAntecedent t) {
    if (t == _type) {
      return;
    }
    setState(() {
      _type = t;
      if (!_avecCim10) {
        // Un traitement n'a pas de code CIM-10.
        _effacerCode();
      }
      _recherche.clear();
      _erreur = null;
    });
    _suggestions();
  }

  /// Codes fréquents de la catégorie (recherche vide).
  void _suggestions() {
    if (!_avecCim10) {
      setState(() => _resultats = []);
      return;
    }
    setState(() {
      _resultats = Cim10Catalogue.rechercher('', type: _type, limite: 8);
      _horsCategorie = false;
    });
  }

  // ---------------------------------------------------------------------
  // Recherche et choix du code CIM-10
  // ---------------------------------------------------------------------

  void _surRecherche(String v) {
    _delai?.cancel();
    if (v.trim().isEmpty) {
      _suggestions();
      return;
    }
    _delai = Timer(const Duration(milliseconds: 300), () async {
      setState(() => _rechercheEnCours = true);
      List<Cim10Entree> r = await _icd.rechercher(v, type: _type);
      bool hors = false;
      if (r.isEmpty) {
        // Rien dans la catégorie : on cherche dans tout le catalogue.
        r = await _icd.rechercher(v);
        hors = r.isNotEmpty;
      }
      if (mounted) {
        setState(() {
          _resultats = r;
          _horsCategorie = hors;
          _rechercheEnCours = false;
        });
      }
    });
  }

  /// Code tapé au bon format mais absent des résultats.
  String? get _codeLibre {
    final String q = IcdApiService.normaliserCode(_recherche.text);
    if (!IcdApiService.codeValide(q)) {
      return null;
    }
    for (final Cim10Entree e in _resultats) {
      if (e.code == q) {
        return null;
      }
    }
    return q;
  }

  void _choisir(Cim10Entree e) {
    FocusScope.of(context).unfocus();
    setState(() {
      _code = e;
      _messageCode = null;
      if (e.officiel) {
        _statut = _StatutCode.verifieOms;
      } else if (Cim10Catalogue.titre(e.code) != null) {
        _statut = _StatutCode.catalogueLocal;
      } else {
        _statut = _StatutCode.nonVerifie;
      }
      _remplirLibelle(e.titre);
      _recherche.clear();
      _resultats = [];
      _erreur = null;
    });
    if (!e.officiel) {
      _verifierEnLigne(e.code);
    }
  }

  void _effacerCode() {
    if (_libelleAuto != null && _libelle.text == _libelleAuto) {
      _libelle.clear();
    }
    _libelleAuto = null;
    _code = null;
    _messageCode = null;
  }

  /// Remplit le libellé avec l'intitulé du code, sauf si l'utilisateur
  /// l'a écrit lui-même.
  void _remplirLibelle(String titre) {
    if (titre.isEmpty) {
      return;
    }
    final String actuel = _libelle.text.trim();
    if (actuel.isEmpty || actuel == _libelleAuto) {
      _libelle.text = titre;
      _libelleAuto = titre;
    }
  }

  /// Vérification auprès de l'OMS (seulement si les clés sont configurées).
  Future<void> _verifierEnLigne(String code) async {
    if (_configuree != true) {
      return;
    }
    setState(() => _statut = _StatutCode.verification);
    try {
      final Cim10Entree? officiel = await _icd.chercherCode(code);
      if (!mounted || _code?.code != code) {
        return;
      }
      setState(() {
        if (officiel == null) {
          _statut = _StatutCode.inexistant;
        } else {
          _code = officiel;
          _statut = _StatutCode.verifieOms;
          _remplirLibelle(officiel.titre);
        }
      });
    } on IcdApiException catch (e) {
      if (!mounted || _code?.code != code) {
        return;
      }
      setState(() {
        _statut = Cim10Catalogue.titre(code) != null
            ? _StatutCode.catalogueLocal
            : _StatutCode.nonVerifie;
        _messageCode = e.nonConfiguree ? null : 'OMS injoignable : code non vérifié en ligne';
      });
    }
  }

  // ---------------------------------------------------------------------
  // Date et enregistrement
  // ---------------------------------------------------------------------

  Future<void> _choisirDate() async {
    final DateTime? d = await showDatePicker(
      context: context,
      initialDate: _date ?? DateTime.now(),
      firstDate: DateTime(1920),
      lastDate: DateTime.now(),
    );
    if (d != null) {
      setState(() => _date = d);
    }
  }

  Future<void> _enregistrer() async {
    if (!_form.currentState!.validate()) {
      return;
    }
    final Cim10Entree? c = _avecCim10 ? _code : null;
    if (c != null && _statut == _StatutCode.inexistant) {
      setState(() => _erreur = "Le code ${c.code} n'existe pas dans la CIM-10 : changez de code");
      return;
    }
    setState(() {
      _enregistrement = true;
      _erreur = null;
    });
    try {
      final String? info = await _manager.enregistrerAntecedent(Antecedent(
        id: widget.antecedent?.id,
        patientId: widget.patientId,
        type: _type,
        libelle: _libelle.text.trim(),
        codeCim10: c?.code,
        date: _date,
      ));
      if (!mounted) {
        return;
      }
      if (info != null) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(info)));
      }
      Navigator.pop(context, true);
    } on MonitoringException catch (e) {
      setState(() => _erreur = e.message);
    } finally {
      if (mounted) {
        setState(() => _enregistrement = false);
      }
    }
  }

  // ---------------------------------------------------------------------
  // Textes selon la catégorie
  // ---------------------------------------------------------------------

  static IconData _icone(TypeAntecedent t) {
    switch (t) {
      case TypeAntecedent.allergie:
        return Icons.no_food_outlined;
      case TypeAntecedent.chronique:
        return Icons.monitor_heart_outlined;
      case TypeAntecedent.chirurgie:
        return Icons.healing_outlined;
      case TypeAntecedent.traitement:
        return Icons.medication_outlined;
    }
  }

  static String _aide(TypeAntecedent t) {
    switch (t) {
      case TypeAntecedent.allergie:
        return 'Médicament, aliment ou produit qui provoque une réaction. '
            'Affiché en premier sur la fiche d\'urgence (QR).';
      case TypeAntecedent.chronique:
        return 'Maladie durable (diabète, BPCO, insuffisance cardiaque…). '
            'Adapte les seuils d\'alerte et compte dans le score de risque.';
      case TypeAntecedent.chirurgie:
        return 'Intervention passée ou matériel implanté (stent, prothèse, '
            'pacemaker). Information du dossier.';
      case TypeAntecedent.traitement:
        return 'Médicament pris au long cours. Un bêtabloquant ou un diurétique '
            'adapte les seuils et le risque chaleur. Les ordonnances sont gérées '
            'par le module Ordonnances.';
    }
  }

  static String _labelLibelle(TypeAntecedent t) {
    switch (t) {
      case TypeAntecedent.allergie:
        return 'Allergie à…';
      case TypeAntecedent.chronique:
        return 'Maladie';
      case TypeAntecedent.chirurgie:
        return 'Intervention';
      case TypeAntecedent.traitement:
        return 'Médicament et dose';
    }
  }

  static String _hintLibelle(TypeAntecedent t) {
    switch (t) {
      case TypeAntecedent.allergie:
        return 'ex : Allergie à la pénicilline';
      case TypeAntecedent.chronique:
        return 'ex : Diabète de type 2';
      case TypeAntecedent.chirurgie:
        return 'ex : Appendicectomie';
      case TypeAntecedent.traitement:
        return 'ex : Bisoprolol 5 mg';
    }
  }

  static String _labelDate(TypeAntecedent t) {
    switch (t) {
      case TypeAntecedent.allergie:
        return 'Date de découverte';
      case TypeAntecedent.chronique:
        return 'Date du diagnostic';
      case TypeAntecedent.chirurgie:
        return 'Date de l\'intervention';
      case TypeAntecedent.traitement:
        return 'Début du traitement';
    }
  }

  /// Effets d'un traitement sur le suivi, reconnus dans son libellé.
  List<String> _effetsTraitement() {
    final String t = SeuilsParDefaut.sansAccent(_libelle.text);
    final List<String> effets = [];
    for (final String mot in SeuilsParDefaut.betaBloquants) {
      if (t.contains(mot)) {
        effets.add('Bêtabloquant reconnu : pouls minimum proposé à 45 bpm');
        break;
      }
    }
    for (final String mot in EvaluationChaleur.diuretiques) {
      if (t.contains(mot)) {
        effets.add('Diurétique reconnu : patient plus fragile en cas de canicule');
        break;
      }
    }
    return effets;
  }

  // ---------------------------------------------------------------------
  // Interface
  // ---------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final String? erreur = _erreur;

    return Scaffold(
      appBar: AppBar(title: Text(_modification ? "Modifier l'antécédent" : 'Nouvel antécédent')),
      body: Form(
        key: _form,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (erreur != null) ...[
              ErrorBanner(message: erreur),
              const SizedBox(height: 12),
            ],

            // 1. Catégorie
            const _Titre('1. Catégorie'),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final TypeAntecedent t in TypeAntecedent.values)
                  ChoiceChip(
                    avatar: Icon(
                      _icone(t),
                      size: 18,
                      color: t == _type ? AppColors.primaryDark : AppColors.textSecondary,
                    ),
                    label: Text(t.libelle),
                    selected: t == _type,
                    showCheckmark: false,
                    selectedColor: AppColors.mint,
                    onSelected: (_) => _changerType(t),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            _Aide(texte: _aide(_type)),
            const SizedBox(height: 22),

            // 2. Code CIM-10 (sauf traitement)
            if (_avecCim10) ...[
              const _Titre('2. Code CIM-10 (facultatif)'),
              if (_code != null)
                _carteCode(_code!)
              else ...[
                TextField(
                  controller: _recherche,
                  onChanged: _surRecherche,
                  decoration: InputDecoration(
                    hintText: 'Mot-clé ou code (ex : diabète, E11.9)',
                    prefixIcon: const Icon(Icons.search),
                    suffixIcon: _rechercheEnCours
                        ? const Padding(
                            padding: EdgeInsets.all(14),
                            child: SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            ),
                          )
                        : null,
                    filled: true,
                    fillColor: Colors.white,
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
                  ),
                ),
                if (_configuree == false)
                  const Padding(
                    padding: EdgeInsets.only(top: 6, left: 4),
                    child: Text(
                      'Vérification OMS désactivée (clés ICD-API absentes) : '
                      'les codes viennent du catalogue local.',
                      style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
                    ),
                  ),
                const SizedBox(height: 10),
                _listeResultats(),
              ],
              const SizedBox(height: 22),
            ],

            // 3. Libellé
            _Titre(_avecCim10 ? '3. Libellé' : '2. Médicament'),
            AppTextField(
              controller: _libelle,
              label: _labelLibelle(_type),
              hint: _hintLibelle(_type),
              icon: _icone(_type),
              maxLines: 2,
              textCapitalization: TextCapitalization.sentences,
              validator: (String? s) =>
                  (s ?? '').trim().length < 2 ? 'Libellé obligatoire' : null,
            ),
            if (!_avecCim10) ..._effetsAffiches(),
            const SizedBox(height: 22),

            // 4. Date
            _Titre(_avecCim10 ? '4. Date (facultative)' : '3. Date (facultative)'),
            ListTile(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
                side: BorderSide(color: Colors.grey.shade300),
              ),
              tileColor: Colors.white,
              leading: const Icon(Icons.event),
              title: Text(_date == null ? _labelDate(_type) : Formatters.date(_date!)),
              subtitle: _date == null ? null : Text(_labelDate(_type)),
              trailing: _date == null
                  ? null
                  : IconButton(
                      tooltip: 'Effacer la date',
                      icon: const Icon(Icons.clear),
                      onPressed: () => setState(() => _date = null),
                    ),
              onTap: _choisirDate,
            ),
            const SizedBox(height: 28),
            PrimaryButton(
              label: 'Enregistrer',
              icon: Icons.check,
              loading: _enregistrement,
              onPressed: _enregistrer,
            ),
          ],
        ),
      ),
    );
  }

  /// Suggestions (codes fréquents de la catégorie) ou résultats de recherche.
  Widget _listeResultats() {
    final String q = _recherche.text.trim();
    final String? libre = _codeLibre;
    final String titre = q.isEmpty
        ? 'Codes fréquents · ${_type.libellePluriel}'
        : _horsCategorie
            ? 'Aucun code « ${_type.libelle} » : résultats des autres catégories'
            : 'Résultats';

    if (_resultats.isEmpty && libre == null) {
      return Padding(
        padding: const EdgeInsets.only(left: 4),
        child: Text(
          q.isEmpty ? '' : 'Aucun code trouvé. Le code reste facultatif.',
          style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 4, bottom: 4),
          child: Text(
            titre,
            style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
          ),
        ),
        Card(
          margin: EdgeInsets.zero,
          child: Column(
            children: [
              for (final Cim10Entree e in _resultats)
                ListTile(
                  dense: true,
                  leading: _BadgeCode(code: e.code),
                  title: Text(e.titre),
                  trailing: e.officiel
                      ? const Tooltip(
                          message: 'Vérifié OMS',
                          child: Icon(Icons.verified, color: AppColors.success, size: 18),
                        )
                      : null,
                  onTap: () => _choisir(e),
                ),
              if (libre != null)
                ListTile(
                  dense: true,
                  leading: _BadgeCode(code: libre),
                  title: Text('Utiliser le code $libre'),
                  subtitle: const Text('Absent du catalogue local'),
                  onTap: () => _choisir(Cim10Entree(code: libre, titre: '')),
                ),
            ],
          ),
        ),
      ],
    );
  }

  /// Code choisi + état de vérification.
  Widget _carteCode(Cim10Entree c) {
    IconData icone = Icons.sync;
    Color couleur = AppColors.primary;
    String etat = '';
    switch (_statut) {
      case _StatutCode.verifieOms:
        icone = Icons.verified;
        couleur = AppColors.success;
        etat = "Vérifié auprès de l'OMS";
        break;
      case _StatutCode.catalogueLocal:
        icone = Icons.menu_book_outlined;
        couleur = AppColors.textSecondary;
        etat = _configuree == false
            ? 'Catalogue local (vérification OMS non configurée)'
            : 'Catalogue local';
        break;
      case _StatutCode.nonVerifie:
        icone = Icons.help_outline;
        couleur = AppColors.warning;
        etat = 'Code non vérifié';
        break;
      case _StatutCode.inexistant:
        icone = Icons.error_outline;
        couleur = AppColors.danger;
        etat = "N'existe pas dans la CIM-10 (OMS)";
        break;
      case _StatutCode.verification:
        icone = Icons.sync;
        couleur = AppColors.primary;
        etat = "Vérification auprès de l'OMS…";
        break;
    }
    final String? message = _messageCode;
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 4, 10),
        child: Row(
          children: [
            _BadgeCode(code: c.code),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    c.titre.isEmpty ? 'Code saisi' : c.titre,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      Icon(icone, size: 16, color: couleur),
                      const SizedBox(width: 4),
                      Expanded(
                        child: Text(etat, style: TextStyle(fontSize: 12, color: couleur)),
                      ),
                    ],
                  ),
                  if (message != null)
                    Text(
                      message,
                      style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
                    ),
                ],
              ),
            ),
            IconButton(
              tooltip: 'Changer de code',
              icon: const Icon(Icons.close),
              onPressed: () {
                setState(_effacerCode);
                _suggestions();
              },
            ),
          ],
        ),
      ),
    );
  }

  /// Traitement : ce que le libellé change dans le suivi.
  List<Widget> _effetsAffiches() {
    final List<String> effets = _effetsTraitement();
    if (_libelle.text.trim().length < 3) {
      return const [];
    }
    if (effets.isEmpty) {
      return const [
        Padding(
          padding: EdgeInsets.only(top: 8, left: 4),
          child: Text(
            'Aucun effet sur les seuils (seuls les bêtabloquants et les '
            'diurétiques sont pris en compte).',
            style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
          ),
        ),
      ];
    }
    return [
      for (final String e in effets)
        Padding(
          padding: const EdgeInsets.only(top: 8, left: 4),
          child: Row(
            children: [
              const Icon(Icons.auto_awesome, size: 16, color: AppColors.primary),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  e,
                  style: const TextStyle(fontSize: 12, color: AppColors.primaryDark),
                ),
              ),
            ],
          ),
        ),
    ];
  }
}

class _Titre extends StatelessWidget {
  const _Titre(this.texte);

  final String texte;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text(texte, style: const TextStyle(fontWeight: FontWeight.w800)),
    );
  }
}

class _Aide extends StatelessWidget {
  const _Aide({required this.texte});

  final String texte;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: AppColors.mint,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.info_outline, size: 18, color: AppColors.primaryDark),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              texte,
              style: const TextStyle(fontSize: 12.5, color: AppColors.primaryDark),
            ),
          ),
        ],
      ),
    );
  }
}

class _BadgeCode extends StatelessWidget {
  const _BadgeCode({required this.code});

  final String code;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 62,
      padding: const EdgeInsets.symmetric(vertical: 4),
      decoration: BoxDecoration(
        color: AppColors.mint,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        code,
        textAlign: TextAlign.center,
        style: const TextStyle(fontWeight: FontWeight.bold, color: AppColors.primaryDark),
      ),
    );
  }
}
