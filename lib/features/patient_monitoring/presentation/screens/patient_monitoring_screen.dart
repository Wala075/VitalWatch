import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/widgets/empty_state.dart';
import '../../../../core/widgets/placeholder_view.dart';
import '../../../../core/widgets/search_field.dart';
import '../../../../models/patient.dart';
import '../../../../models/utilisateur.dart';
import '../../../../shared_providers/session.dart';
import '../../data/capteurs/source_vitale.dart';
import '../../data/patient_suivi_repository.dart';
import '../../domain/acces_patients.dart';
import '../../domain/models/alerte.dart';
import '../controllers/compteur_alertes.dart';
import '../controllers/suivi_direct_controller.dart';
import '../widgets/niveau_style.dart';
import 'alertes_screen.dart';
import 'dossier_patient_screen.dart';
import 'tableau_bord_screen.dart';

/// MODULE 2 — Patients & Suivi vital (point d'entrée de la route).
/// * Patient : son propre dossier, rien d'autre.
/// * Personnel : liste des patients de SON périmètre (voir [AccesPatients]),
///   triée par gravité (alertes ouvertes en tête).
class PatientMonitoringScreen extends StatelessWidget {
  const PatientMonitoringScreen({super.key, this.embarque = false});

  /// Affiché comme onglet de l'accueil (pas de bouton retour, marge basse).
  final bool embarque;

  @override
  Widget build(BuildContext context) {
    final Utilisateur? u = Session.utilisateur;
    if (u == null) {
      return const PlaceholderView(
        title: 'Patients & Suivi vital',
        icon: Icons.lock_outline,
        message: 'Connectez-vous pour accéder au suivi',
      );
    }
    if (u.role == Role.patient) {
      return MonSuiviScreen(embarque: embarque);
    }
    return ListePatientsScreen(embarque: embarque);
  }
}

/// Liste des patients du périmètre de l'utilisateur connecté (personnel).
class ListePatientsScreen extends StatefulWidget {
  const ListePatientsScreen({super.key, this.embarque = false});

  final bool embarque;

  @override
  State<ListePatientsScreen> createState() => _ListePatientsScreenState();
}

class _ListePatientsScreenState extends State<ListePatientsScreen> {
  final PatientSuiviRepository _repo = PatientSuiviRepository();

  PerimetrePatients _perimetre = const PerimetrePatients.aucun();
  List<PatientSuivi> _patients = [];
  String _texte = '';
  bool _mesPatients = false;
  bool _chargement = true;
  bool _actif = false;
  int _requete = 0;

  @override
  void initState() {
    super.initState();
    SuiviDirectController.instance.verifierSession();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Recharge à chaque retour sur l'onglet (IndexedStack + TickerMode).
    final bool actif = TickerMode.of(context);
    if (actif && !_actif) {
      _charger();
    }
    _actif = actif;
  }

  Future<void> _charger() async {
    final int requete = ++_requete;
    final PerimetrePatients perimetre =
        await AccesPatients.perimetre(Session.utilisateur, repo: _repo);
    final List<PatientSuivi> res = await _repo.lister(
      perimetre: perimetre,
      texte: _texte,
      seulementMiens: _mesPatients,
    );
    if (!mounted || requete != _requete) {
      return;
    }
    setState(() {
      _perimetre = perimetre;
      _patients = res;
      _chargement = false;
    });
  }

  /// Alertes du périmètre (ex-onglet « Alertes » de l'accueil personnel).
  Future<void> _ouvrirAlertes() async {
    await Navigator.push<void>(
      context,
      MaterialPageRoute(builder: (_) => const AlertesScreen()),
    );
    CompteurAlertes.instance.rafraichir();
    if (mounted) {
      await _charger();
    }
  }

  /// Tableau de bord du module 2 (ex-onglet « Accueil » du personnel).
  Future<void> _ouvrirTableauBord() async {
    await Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (BuildContext ctx) => Scaffold(
          appBar: AppBar(title: const Text('Tableau de bord')),
          body: TableauBordScreen(
            onAllerA: (int onglet) {
              Navigator.pop(ctx);
              if (onglet == TableauBordScreen.ongletAlertes) {
                _ouvrirAlertes();
              }
            },
          ),
        ),
      ),
    );
    if (mounted) {
      await _charger();
    }
  }

  Future<void> _ouvrir(Patient p) async {
    if (!_perimetre.autorise(p)) {
      return;
    }
    await Navigator.push<void>(
      context,
      MaterialPageRoute(builder: (_) => DossierPatientScreen(patient: p)),
    );
    _charger();
    CompteurAlertes.instance.rafraichir();
  }

  @override
  Widget build(BuildContext context) {
    final Role? role = Session.utilisateur?.role;
    final bool medecin = role == Role.medecin;

    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: !widget.embarque,
        title: Text(medecin ? 'Mes patients' : 'Patients & Suivi vital'),
        actions: [
          // Espace personnel (tuile « Suivi vital ») : alertes et tableau de
          // bord du module 2 accessibles depuis la liste des patients.
          ValueListenableBuilder<int>(
            valueListenable: CompteurAlertes.instance,
            builder: (BuildContext context, int n, Widget? _) => IconButton(
              tooltip: 'Alertes',
              icon: Badge(
                isLabelVisible: n > 0,
                label: Text('$n'),
                child: const Icon(Icons.notifications_rounded),
              ),
              onPressed: _ouvrirAlertes,
            ),
          ),
          IconButton(
            tooltip: 'Tableau de bord',
            icon: const Icon(Icons.space_dashboard_rounded),
            onPressed: _ouvrirTableauBord,
          ),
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
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
            child: SearchField(
              hint: 'Nom, prénom, CIN...',
              onChanged: (String v) {
                _texte = v;
                _charger();
              },
            ),
          ),
          if (medecin)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                children: [
                  ChoiceChip(
                    label: const Text('Mon service'),
                    selected: !_mesPatients,
                    onSelected: (_) {
                      setState(() => _mesPatients = false);
                      _charger();
                    },
                  ),
                  const SizedBox(width: 8),
                  ChoiceChip(
                    label: const Text('Mes patients'),
                    selected: _mesPatients,
                    onSelected: (_) {
                      setState(() => _mesPatients = true);
                      _charger();
                    },
                  ),
                ],
              ),
            ),
          Expanded(
            child: _chargement
                ? const Center(child: CircularProgressIndicator())
                : _perimetre.vide
                    ? const EmptyState(
                        icon: Icons.link_off,
                        message: "Votre compte n'est relié à aucun dossier médecin.\n"
                            "Contactez l'administrateur.",
                      )
                    : RefreshIndicator(
                        onRefresh: _charger,
                        child: ListView(
                          padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
                          children: [
                            _SuiviDirectBandeau(onOuvrir: _ouvrir),
                            _TitreSection('Patients', compteur: _patients.length),
                            if (_patients.isEmpty)
                              const EmptyState(
                                icon: Icons.people_outline,
                                message: 'Aucun patient trouvé',
                              ),
                            for (final PatientSuivi p in _patients)
                              Padding(
                                padding: const EdgeInsets.only(bottom: 8),
                                child: _PatientCarte(
                                  suivi: p,
                                  onTap: () => _ouvrir(p.patient),
                                ),
                              ),
                          ],
                        ),
                      ),
          ),
        ],
      ),
    );
  }
}

/// Rôle patient : son dossier, chargé via utilisateurs.ref_id.
class MonSuiviScreen extends StatefulWidget {
  const MonSuiviScreen({super.key, this.embarque = false});

  final bool embarque;

  @override
  State<MonSuiviScreen> createState() => _MonSuiviScreenState();
}

class _MonSuiviScreenState extends State<MonSuiviScreen> {
  late final Future<Patient?> _patient = _charger();

  Future<Patient?> _charger() async {
    SuiviDirectController.instance.verifierSession();
    final Utilisateur? u = Session.utilisateur;
    final int? id = u?.refId;
    if (u == null || u.role != Role.patient || id == null) {
      return null;
    }
    return PatientSuiviRepository().parId(id);
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Patient?>(
      future: _patient,
      builder: (BuildContext context, AsyncSnapshot<Patient?> snap) {
        if (snap.connectionState != ConnectionState.done) {
          return const Scaffold(body: Center(child: CircularProgressIndicator()));
        }
        final Patient? p = snap.data;
        if (p == null) {
          return const PlaceholderView(
            title: 'Mon suivi',
            icon: Icons.person_off_outlined,
            message: "Compte non relié à un dossier patient.\nContactez l'administrateur.",
          );
        }
        return DossierPatientScreen(
          patient: p,
          monDossier: true,
          embarque: widget.embarque,
        );
      },
    );
  }
}

class _TitreSection extends StatelessWidget {
  const _TitreSection(this.titre, {this.compteur});

  final String titre;
  final int? compteur;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(2, 14, 2, 8),
      child: Row(
        children: [
          Text(
            titre,
            style: const TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w800,
              color: AppColors.textPrimary,
            ),
          ),
          if (compteur != null) ...[
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(
                color: AppColors.surfaceGrey,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text('$compteur', style: const TextStyle(fontSize: 12)),
            ),
          ],
        ],
      ),
    );
  }
}

/// Rappel du suivi en direct en cours (s'il y en a un).
class _SuiviDirectBandeau extends StatelessWidget {
  const _SuiviDirectBandeau({required this.onOuvrir});

  final void Function(Patient) onOuvrir;

  @override
  Widget build(BuildContext context) {
    final SuiviDirectController c = SuiviDirectController.instance;
    return ListenableBuilder(
      listenable: c,
      builder: (BuildContext context, Widget? child) {
        final Patient? p = c.patient;
        if (!c.actif || p == null) {
          return const SizedBox.shrink();
        }
        return Card(
          color: AppColors.ink,
          margin: const EdgeInsets.only(top: 6),
          child: ListTile(
            onTap: () => onOuvrir(p),
            leading: const Icon(Icons.sensors, color: AppColors.ecg),
            title: Text(
              'Suivi en direct · ${p.nomComplet}',
              style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
            ),
            subtitle: Text(
              '${c.etat.libelle} · ${c.nbLectures} lectures',
              style: const TextStyle(color: Colors.white70),
            ),
            trailing: const Icon(Icons.chevron_right, color: Colors.white),
          ),
        );
      },
    );
  }
}

class _PatientCarte extends StatelessWidget {
  const _PatientCarte({required this.suivi, required this.onTap});

  final PatientSuivi suivi;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final Patient p = suivi.patient;
    final NiveauAlerte etat = suivi.urgencesOuvertes > 0
        ? NiveauAlerte.urgence
        : suivi.alertesOuvertes > 0
            ? NiveauAlerte.attention
            : NiveauAlerte.normal;
    final Color c = NiveauStyle.couleur(etat);
    final DateTime? derniere = suivi.derniereMesure;

    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(width: 5, color: c),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Row(
                    children: [
                      CircleAvatar(
                        radius: 22,
                        backgroundColor: c.withValues(alpha: 0.12),
                        child: Icon(NiveauStyle.icone(etat), color: c),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              p.nomComplet,
                              style: const TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            Text(
                              '${p.age} ans · ${suivi.serviceNom ?? 'Sans service'}'
                              '${p.groupeSanguin == null ? '' : ' · ${p.groupeSanguin}'}',
                              style: const TextStyle(
                                fontSize: 13,
                                color: AppColors.textSecondary,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              derniere == null
                                  ? 'Aucune mesure'
                                  : 'Dernière mesure ${ilYa(derniere)}',
                              style: const TextStyle(
                                fontSize: 12,
                                color: AppColors.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (suivi.alertesOuvertes > 0)
                        Badge(
                          backgroundColor: c,
                          label: Text('${suivi.alertesOuvertes}'),
                          child: const Icon(Icons.notifications_outlined),
                        )
                      else
                        const Icon(Icons.chevron_right, color: AppColors.textSecondary),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
