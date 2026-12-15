import 'package:flutter/material.dart';

import '../../../../core/routing/app_routes.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../models/patient.dart';
import '../../../../models/utilisateur.dart';
import '../../../../shared_providers/session.dart';
import '../../../home/presentation/widgets/page_title.dart';
import '../../data/alerte_repository.dart';
import '../../data/capteurs/source_vitale.dart';
import '../../data/dispositif_repository.dart';
import '../../data/patient_suivi_repository.dart';
import '../../domain/acces_patients.dart';
import '../../domain/metier/score_risque.dart';
import '../../domain/models/alerte.dart';
import '../../domain/monitoring_manager.dart';
import '../controllers/compteur_alertes.dart';
import '../controllers/suivi_direct_controller.dart';
import '../widgets/niveau_style.dart';
import 'dossier_patient_screen.dart';

/// Accueil du personnel (admin, médecin, infirmier, ambulancier) :
/// chiffres clés, patients à surveiller et dernières alertes,
/// limités au périmètre de l'utilisateur connecté.
class TableauBordScreen extends StatefulWidget {
  const TableauBordScreen({super.key, required this.onAllerA});

  /// Ouvre un onglet de la barre de navigation (1 = Patients, 2 = Alertes).
  final ValueChanged<int> onAllerA;

  static const int ongletPatients = 1;
  static const int ongletAlertes = 2;

  @override
  State<TableauBordScreen> createState() => _TableauBordScreenState();
}

class _PatientScore {
  const _PatientScore(this.suivi, this.score);

  final PatientSuivi suivi;
  final ScoreRisque score;
}

class _TableauBordScreenState extends State<TableauBordScreen> {
  final PatientSuiviRepository _patients = PatientSuiviRepository();
  final AlerteRepository _alertes = AlerteRepository();
  final MonitoringManager _manager = MonitoringManager();

  bool _chargement = true;
  bool _actif = false;
  bool _vide = false;
  int _nbPatients = 0;
  int _nbAlertes = 0;
  int _nbUrgences = 0;
  int _nbBatteries = 0;
  List<_PatientScore> _aSurveiller = [];
  List<AlerteDetail> _dernieres = [];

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
    SuiviDirectController.instance.verifierSession();
    final PerimetrePatients p =
        await AccesPatients.perimetre(Session.utilisateur, repo: _patients);
    final List<PatientSuivi> patients = await _patients.lister(perimetre: p);
    final List<AlerteDetail> alertes =
        await _alertes.lister(ouvertesSeulement: true, perimetre: p);
    final int batteries = await DispositifRepository().compterBatteriesFaibles(p);

    int urgences = 0;
    for (final AlerteDetail a in alertes) {
      if (a.alerte.niveau == NiveauAlerte.urgence) {
        urgences++;
      }
    }

    // Score de risque des patients (les 30 premiers, déjà triés par gravité).
    final List<_PatientScore> scores = [];
    final int n = patients.length < 30 ? patients.length : 30;
    for (int i = 0; i < n; i++) {
      final ScoreRisque s = await _manager.scoreRisque(patients[i].patient);
      scores.add(_PatientScore(patients[i], s));
    }
    scores.sort((_PatientScore a, _PatientScore b) =>
        b.score.valeur.compareTo(a.score.valeur));

    await CompteurAlertes.instance.rafraichir();
    if (!mounted) {
      return;
    }
    setState(() {
      _vide = p.vide;
      _nbPatients = patients.length;
      _nbAlertes = alertes.length;
      _nbUrgences = urgences;
      _nbBatteries = batteries;
      _aSurveiller = scores.length > 5 ? scores.sublist(0, 5) : scores;
      _dernieres = alertes.length > 5 ? alertes.sublist(0, 5) : alertes;
      _chargement = false;
    });
  }

  Future<void> _ouvrirPatient(int patientId) async {
    final Patient? p = await _patients.parId(patientId);
    if (p == null || !mounted) {
      return;
    }
    await Navigator.push<void>(
      context,
      MaterialPageRoute(builder: (_) => DossierPatientScreen(patient: p)),
    );
    _charger();
  }

  String get _salutation {
    final int h = DateTime.now().hour;
    if (h < 12) {
      return 'Bonjour';
    }
    if (h < 18) {
      return 'Bon après-midi';
    }
    return 'Bonsoir';
  }

  void _ouvrirProfil() {
    final Utilisateur? u = Session.utilisateur;
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (BuildContext ctx) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  u?.nomComplet ?? '',
                  style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 4),
                Text(
                  u == null ? '' : '${u.role.libelle} · ${u.email}',
                  style: const TextStyle(color: AppColors.textSecondary),
                ),
                const SizedBox(height: 16),
                ListTile(
                  leading: const Icon(Icons.logout_rounded, color: AppColors.danger),
                  title: const Text(
                    'Déconnexion',
                    style: TextStyle(color: AppColors.danger, fontWeight: FontWeight.w700),
                  ),
                  onTap: () {
                    Navigator.pop(ctx);
                    SuiviDirectController.instance.arreter();
                    Session.fermer();
                    CompteurAlertes.instance.value = 0;
                    Navigator.pushNamedAndRemoveUntil(
                      context,
                      AppRoutes.login,
                      (_) => false,
                    );
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final Utilisateur? u = Session.utilisateur;
    final String nom = u == null || u.nomComplet.isEmpty ? 'Bienvenue' : u.nomComplet;

    return SafeArea(
      bottom: false,
      child: RefreshIndicator(
        onRefresh: _charger,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 120),
          children: [
            _entete(u, nom),
            const SizedBox(height: 20),
            if (_chargement)
              const Padding(
                padding: EdgeInsets.all(40),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (_vide)
              _carteInfo(
                Icons.link_off,
                "Votre compte n'est relié à aucune fiche médecin. "
                "Contactez l'administrateur.",
              )
            else ...[
              _chiffres(),
              _bandeauDirect(),
              const SizedBox(height: 24),
              SectionHeader(
                titre: 'Patients à surveiller',
                action: 'Voir tout',
                onAction: () => widget.onAllerA(TableauBordScreen.ongletPatients),
              ),
              const SizedBox(height: 12),
              if (_aSurveiller.isEmpty)
                _carteInfo(Icons.people_outline, 'Aucun patient dans votre périmètre'),
              for (final _PatientScore p in _aSurveiller) _lignePatient(p),
              const SizedBox(height: 24),
              SectionHeader(
                titre: 'Dernières alertes',
                action: 'Voir tout',
                onAction: () => widget.onAllerA(TableauBordScreen.ongletAlertes),
              ),
              const SizedBox(height: 12),
              if (_dernieres.isEmpty)
                _carteInfo(Icons.verified_rounded, 'Aucune alerte ouverte'),
              for (final AlerteDetail a in _dernieres) _ligneAlerte(a),
            ],
          ],
        ),
      ),
    );
  }

  // ---------------------------------------------------------------- en-tête
  Widget _entete(Utilisateur? u, String nom) {
    final String initiale = nom.isEmpty ? '?' : nom.substring(0, 1).toUpperCase();
    return Row(
      children: [
        GestureDetector(
          onTap: _ouvrirProfil,
          child: Container(
            width: 48,
            height: 48,
            alignment: Alignment.center,
            decoration: const BoxDecoration(
              shape: BoxShape.circle,
              gradient: LinearGradient(colors: [AppColors.primary, AppColors.secondary]),
            ),
            child: Text(
              initiale,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 20,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                _salutation,
                style: const TextStyle(fontSize: 13, color: AppColors.textSecondary),
              ),
              Text(
                u?.role == Role.medecin ? 'Dr $nom' : nom,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                  color: AppColors.textPrimary,
                ),
              ),
            ],
          ),
        ),
        if (u != null)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: AppColors.primary.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(20),
            ),
            child: Text(
              u.role.libelle,
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: AppColors.primary,
              ),
            ),
          ),
      ],
    );
  }

  // ----------------------------------------------------------- chiffres clés
  Widget _chiffres() {
    return GridView.count(
      crossAxisCount: 2,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      padding: EdgeInsets.zero,
      mainAxisSpacing: 12,
      crossAxisSpacing: 12,
      childAspectRatio: 1.45,
      children: [
        _Chiffre(
          icon: Icons.people_alt_rounded,
          couleur: AppColors.primary,
          valeur: _nbPatients,
          libelle: Session.utilisateur?.role == Role.medecin
              ? 'Mes patients'
              : 'Patients suivis',
          onTap: () => widget.onAllerA(TableauBordScreen.ongletPatients),
        ),
        _Chiffre(
          icon: Icons.notifications_active_rounded,
          couleur: AppColors.warning,
          valeur: _nbAlertes,
          libelle: 'Alertes ouvertes',
          onTap: () => widget.onAllerA(TableauBordScreen.ongletAlertes),
        ),
        _Chiffre(
          icon: Icons.emergency_rounded,
          couleur: AppColors.danger,
          valeur: _nbUrgences,
          libelle: 'Urgences',
          onTap: () => widget.onAllerA(TableauBordScreen.ongletAlertes),
        ),
        _Chiffre(
          icon: Icons.battery_alert_rounded,
          couleur: AppColors.purple,
          valeur: _nbBatteries,
          libelle: 'Montres à recharger',
          onTap: () => widget.onAllerA(TableauBordScreen.ongletPatients),
        ),
      ],
    );
  }

  Widget _bandeauDirect() {
    final SuiviDirectController c = SuiviDirectController.instance;
    return ListenableBuilder(
      listenable: c,
      builder: (BuildContext context, Widget? child) {
        final Patient? p = c.patient;
        if (!c.actif || p == null) {
          return const SizedBox.shrink();
        }
        return Padding(
          padding: const EdgeInsets.only(top: 12),
          child: Material(
            color: AppColors.ink,
            borderRadius: BorderRadius.circular(20),
            child: ListTile(
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
              onTap: () => _ouvrirPatient(p.id!),
              leading: const Icon(Icons.watch, color: AppColors.ecg),
              title: Text(
                'En direct · ${p.nomComplet}',
                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
              ),
              subtitle: Text(
                '${c.etat.libelle} · ${c.nbLectures} lectures',
                style: const TextStyle(color: Colors.white70),
              ),
              trailing: const Icon(Icons.chevron_right, color: Colors.white),
            ),
          ),
        );
      },
    );
  }

  // ------------------------------------------------------------------ listes
  Widget _lignePatient(_PatientScore ps) {
    final Patient p = ps.suivi.patient;
    final Color c = NiveauStyle.couleurRisque(ps.score.niveau);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        child: InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: () => _ouvrirPatient(p.id!),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(
              children: [
                CircleAvatar(
                  radius: 22,
                  backgroundColor: c.withValues(alpha: 0.12),
                  child: Text(
                    '${p.prenom.isEmpty ? '' : p.prenom[0]}${p.nom.isEmpty ? '' : p.nom[0]}'
                        .toUpperCase(),
                    style: TextStyle(color: c, fontWeight: FontWeight.w800),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        p.nomComplet,
                        style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${p.age} ans · ${ps.suivi.serviceNom ?? 'Sans service'}'
                        '${ps.suivi.alertesOuvertes > 0 ? ' · ${ps.suivi.alertesOuvertes} alerte(s)' : ''}',
                        style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
                      ),
                    ],
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: c.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Column(
                    children: [
                      Text(
                        '${ps.score.valeur}',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w900,
                          color: c,
                        ),
                      ),
                      Text('risque', style: TextStyle(fontSize: 10, color: c)),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _ligneAlerte(AlerteDetail a) {
    final Color c = NiveauStyle.couleur(a.alerte.niveau);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        child: InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: () => _ouvrirPatient(a.alerte.patientId),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(
              children: [
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    color: c.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Icon(NiveauStyle.iconeMotif(a.alerte.motif), color: c),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        a.patientNom ?? 'Patient',
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                      Text(
                        '${a.description} · ${ilYa(a.alerte.dateHeure)}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
                      ),
                    ],
                  ),
                ),
                NiveauBadge(niveau: a.alerte.niveau, compact: true),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _carteInfo(IconData icon, String texte) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        children: [
          Icon(icon, color: AppColors.textSecondary),
          const SizedBox(width: 12),
          Expanded(
            child: Text(texte, style: const TextStyle(color: AppColors.textSecondary)),
          ),
        ],
      ),
    );
  }
}

/// Tuile de chiffre clé (même style que les cartes de l'accueil).
class _Chiffre extends StatelessWidget {
  const _Chiffre({
    required this.icon,
    required this.couleur,
    required this.valeur,
    required this.libelle,
    required this.onTap,
  });

  final IconData icon;
  final Color couleur;
  final int valeur;
  final String libelle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(22),
      child: InkWell(
        borderRadius: BorderRadius.circular(22),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: couleur.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(icon, color: couleur, size: 20),
              ),
              const Spacer(),
              Text(
                '$valeur',
                style: const TextStyle(
                  fontSize: 24,
                  height: 1.1,
                  fontWeight: FontWeight.w900,
                  color: AppColors.textPrimary,
                ),
              ),
              Text(
                libelle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
