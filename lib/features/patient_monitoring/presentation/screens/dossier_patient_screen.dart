import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/widgets/placeholder_view.dart';
import '../../../../models/patient.dart';
import '../../../../models/utilisateur.dart';
import '../../../../shared_providers/session.dart';
import '../../domain/acces_patients.dart';
import '../controllers/suivi_direct_controller.dart';
import 'fiche_urgence_screen.dart';
import 'tabs/alertes_tab.dart';
import 'tabs/antecedents_tab.dart';
import 'tabs/courbes_tab.dart';
import 'tabs/reglages_tab.dart';
import 'tabs/suivi_tab.dart';

/// Dossier médical & suivi vital d'un patient.
/// L'accès est revérifié ici (et pas seulement dans la liste) : un compte
/// ne peut jamais afficher un dossier hors de son périmètre.
class DossierPatientScreen extends StatefulWidget {
  const DossierPatientScreen({
    super.key,
    required this.patient,
    this.monDossier = false,
    this.embarque = false,
  });

  final Patient patient;

  /// Ouvert par le patient lui-même (titre « Mon suivi »).
  /// Le SOS et l'appel d'une ambulance relèvent du module 3 (Ambulances).
  final bool monDossier;

  /// Affiché comme onglet de l'accueil (pas de bouton retour).
  final bool embarque;

  @override
  State<DossierPatientScreen> createState() => _DossierPatientScreenState();
}

class _DossierPatientScreenState extends State<DossierPatientScreen> {
  late final Future<bool> _autorise = _verifierAcces();

  Future<bool> _verifierAcces() async {
    SuiviDirectController.instance.verifierSession();
    final PerimetrePatients p = await AccesPatients.perimetre(Session.utilisateur);
    return p.autorise(widget.patient);
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<bool>(
      future: _autorise,
      builder: (BuildContext context, AsyncSnapshot<bool> snap) {
        if (snap.connectionState != ConnectionState.done) {
          return const Scaffold(body: Center(child: CircularProgressIndicator()));
        }
        if (snap.data != true) {
          return const PlaceholderView(
            title: 'Accès refusé',
            icon: Icons.lock_outline,
            message: "Ce dossier ne fait pas partie de vos patients",
          );
        }
        return _dossier(context);
      },
    );
  }

  Widget _dossier(BuildContext context) {
    final Patient patient = widget.patient;
    final Role? role = Session.utilisateur?.role;
    if (role == null) {
      // Session fermée entre-temps : on refuse plutôt que de supposer un rôle.
      return const PlaceholderView(
        title: 'Session expirée',
        icon: Icons.lock_outline,
        message: 'Reconnectez-vous pour consulter ce dossier',
      );
    }

    return DefaultTabController(
      length: 5,
      child: Scaffold(
        appBar: AppBar(
          automaticallyImplyLeading: !widget.embarque,
          title: Text(widget.monDossier ? 'Mon suivi' : patient.nomComplet),
          actions: [
            IconButton(
              tooltip: "Fiche d'urgence (QR)",
              icon: const Icon(Icons.qr_code_2_rounded),
              onPressed: () => Navigator.push<void>(
                context,
                MaterialPageRoute(
                  builder: (_) => FicheUrgenceScreen(patient: patient),
                ),
              ),
            ),
          ],
          bottom: const TabBar(
            isScrollable: true,
            tabAlignment: TabAlignment.start,
            labelColor: AppColors.primary,
            unselectedLabelColor: AppColors.textSecondary,
            indicatorColor: AppColors.primary,
            tabs: [
              Tab(icon: Icon(Icons.monitor_heart_outlined), text: 'Direct'),
              Tab(icon: Icon(Icons.show_chart), text: 'Courbes'),
              Tab(icon: Icon(Icons.folder_shared_outlined), text: 'Dossier'),
              Tab(icon: Icon(Icons.notifications_active_outlined), text: 'Alertes'),
              Tab(icon: Icon(Icons.tune), text: 'Réglages'),
            ],
          ),
        ),
        body: TabBarView(
          children: [
            SuiviTab(patient: patient, role: role),
            CourbesTab(patient: patient, role: role),
            AntecedentsTab(patient: patient, role: role),
            AlertesTab(patient: patient, role: role),
            ReglagesTab(patient: patient, role: role),
          ],
        ),
      ),
    );
  }
}
