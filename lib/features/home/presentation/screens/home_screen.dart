import 'package:flutter/material.dart';

import '../../../../models/utilisateur.dart';
import '../../../../shared_providers/session.dart';
import '../../../appointments/presentation/screens/tabs/rdv_patient_tab.dart';
import '../../../appointments/presentation/widgets/appel_urgent_watcher.dart';
import '../../data/demo_store.dart';
import '../../../../core/widgets/app_background.dart';
import '../../../../core/widgets/floating_nav_bar.dart';
import '../../../ambulance_dispatch/presentation/screens/ambulance_dispatch_screen.dart';
import '../../../patient_monitoring/presentation/screens/patient_monitoring_screen.dart';
import 'tabs/doctors_tab.dart';
import 'tabs/home_tab.dart';
import 'tabs/schedule_tab.dart';

/// Espace PATIENT : Accueil, Médecins, Planning, Santé, SOS avec barre de
/// navigation flottante. (Le personnel a son propre espace : module 1, avec
/// la tuile « Suivi vital » vers le module 2.)
/// - Santé (module 2) : suivi vital réel du patient, alimenté par sa montre.
/// - Planning (module 4) : vrais rendez-vous du patient (présentiel / visio,
///   demande urgente), avec les notifications « nouveau rendez-vous ».
/// - SOS (module 3) : ambulance, alerte vocale « help » et montre cardiaque.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final DemoStore _store = DemoStore.instance;

  @override
  void initState() {
    super.initState();
    _store.onglet = 0;
    _store.addListener(_rafraichir);
  }

  void _rafraichir() {
    if (mounted) {
      setState(() {});
    }
  }

  @override
  void dispose() {
    _store.removeListener(_rafraichir);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final Utilisateur? u = Session.utilisateur;
    final bool patient = u != null && u.role == Role.patient;
    final List<Widget> pages = [
      const HomeTab(),
      const DoctorsTab(),
      // Module 4 : rendez-vous réels du patient connecté.
      if (patient) RdvPatientTab(utilisateur: u) else const ScheduleTab(),
      // Module 2 : suivi vital réel du patient connecté.
      const _OngletEmbarque(child: PatientMonitoringScreen(embarque: true)),
      // Module 3 : SOS (ambulance, alerte vocale, montre cardiaque).
      const AmbulanceDispatchScreen(),
    ];
    final List<NavItem> items = [
      const NavItem(Icons.home_rounded, 'Accueil'),
      const NavItem(Icons.medical_services_rounded, 'Médecins'),
      NavItem(
        Icons.calendar_month_rounded,
        'Planning',
        badge: patient ? 0 : _store.aVenir.length,
      ),
      const NavItem(Icons.monitor_heart_rounded, 'Santé'),
      const NavItem(Icons.emergency_rounded, 'SOS'),
    ];
    final int index = _store.onglet < pages.length ? _store.onglet : 0;

    return Scaffold(
      extendBody: true,
      // Module 4 : notification « nouveau rendez-vous » pris pour le patient.
      body: AppelUrgentWatcher(
        child: AppBackground(
          child: IndexedStack(
            index: index,
            children: [
              for (int i = 0; i < pages.length; i++)
                TickerMode(enabled: i == index, child: pages[i]),
            ],
          ),
        ),
      ),
      bottomNavigationBar: FloatingNavBar(
        items: items,
        index: index,
        onTap: (int i) => _store.allerA(i),
      ),
    );
  }
}

/// Écran complet (avec sa propre AppBar) affiché comme onglet : il s'arrête
/// au-dessus de la barre de navigation flottante pour que rien ne soit masqué
/// (boutons flottants, bas des listes).
class _OngletEmbarque extends StatelessWidget {
  const _OngletEmbarque({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final double bas = MediaQuery.paddingOf(context).bottom;
    return Padding(
      padding: EdgeInsets.only(bottom: bas),
      child: MediaQuery.removePadding(
        context: context,
        removeBottom: true,
        child: child,
      ),
    );
  }
}
