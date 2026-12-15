import 'package:flutter/material.dart';

import '../../../../models/utilisateur.dart';
import '../../../../shared_providers/session.dart';
import '../../../patient_monitoring/presentation/controllers/compteur_alertes.dart';
import '../../../patient_monitoring/presentation/screens/alertes_screen.dart';
import '../../../patient_monitoring/presentation/screens/patient_monitoring_screen.dart';
import '../../../patient_monitoring/presentation/screens/tableau_bord_screen.dart';
import '../../../staff_management/presentation/screens/staff_management_screen.dart';
import '../../data/demo_store.dart';
import '../widgets/app_background.dart';
import '../widgets/floating_nav_bar.dart';
import 'tabs/doctors_tab.dart';
import 'tabs/home_tab.dart';
import 'tabs/schedule_tab.dart';

/// Écran principal avec barre de navigation flottante, selon le rôle :
/// * Patient : Accueil, Médecins, Planning, Santé (son suivi vital réel).
/// * Personnel : Accueil (tableau de bord), Patients, Alertes,
///   + Personnel (module Services & Personnel) pour admin, médecin, infirmier.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final DemoStore _store = DemoStore.instance;
  final CompteurAlertes _compteur = CompteurAlertes.instance;

  @override
  void initState() {
    super.initState();
    _store.onglet = 0;
    _store.addListener(_rafraichir);
    _compteur.addListener(_rafraichir);
    _compteur.rafraichir();
  }

  void _rafraichir() {
    if (mounted) {
      setState(() {});
    }
  }

  @override
  void dispose() {
    _store.removeListener(_rafraichir);
    _compteur.removeListener(_rafraichir);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final Role? role = Session.utilisateur?.role;
    final bool personnel = role != null && role != Role.patient;
    final bool accesPersonnel = role?.accesPersonnel ?? false;

    final List<Widget> pages;
    final List<NavItem> items;
    if (personnel) {
      pages = [
        TableauBordScreen(onAllerA: (int i) => _store.allerA(i)),
        const _OngletEmbarque(child: PatientMonitoringScreen(embarque: true)),
        const _OngletEmbarque(child: AlertesScreen(embarque: true)),
        if (accesPersonnel) const _OngletEmbarque(child: StaffManagementScreen()),
      ];
      items = [
        const NavItem(Icons.space_dashboard_rounded, 'Accueil'),
        const NavItem(Icons.people_alt_rounded, 'Patients'),
        NavItem(Icons.notifications_rounded, 'Alertes', badge: _compteur.value),
        if (accesPersonnel) const NavItem(Icons.badge_rounded, 'Personnel'),
      ];
    } else {
      pages = [
        const HomeTab(),
        const DoctorsTab(),
        const ScheduleTab(),
        // Suivi vital réel du patient connecté (module 2).
        const _OngletEmbarque(child: PatientMonitoringScreen(embarque: true)),
      ];
      items = [
        const NavItem(Icons.home_rounded, 'Accueil'),
        const NavItem(Icons.medical_services_rounded, 'Médecins'),
        NavItem(
          Icons.calendar_month_rounded,
          'Planning',
          badge: _store.aVenir.length,
        ),
        const NavItem(Icons.monitor_heart_rounded, 'Santé'),
      ];
    }
    final int index = _store.onglet < pages.length ? _store.onglet : 0;

    return Scaffold(
      extendBody: true,
      body: AppBackground(
        child: IndexedStack(
          index: index,
          children: [
            for (int i = 0; i < pages.length; i++)
              TickerMode(enabled: i == index, child: pages[i]),
          ],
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
