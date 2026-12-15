import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../models/utilisateur.dart';
import '../../../../shared_providers/session.dart';
import '../../data/alerte_repository.dart';
import '../../data/mesure_repository.dart';
import '../../data/patient_suivi_repository.dart';
import '../../domain/acces_patients.dart';
import '../../domain/models/alerte.dart';
import '../../domain/models/mesure.dart';
import '../../domain/models/type_mesure.dart';
import 'niveau_style.dart';

/// Bloc de l'accueil, selon le rôle connecté (données réelles du module 2) :
/// * Patient : ses dernières constantes (pouls, SpO₂, température).
/// * Personnel : patients de son périmètre, alertes et urgences ouvertes.
class ResumeSanteAccueil extends StatefulWidget {
  const ResumeSanteAccueil({super.key, required this.onOuvrir});

  /// Ouvre l'onglet Santé (patient) ou Patients (personnel).
  final VoidCallback onOuvrir;

  /// Titre de section à afficher au-dessus du bloc.
  static String titre() => Session.utilisateur?.role == Role.patient
      ? "Votre santé aujourd'hui"
      : 'Suivi des patients';

  @override
  State<ResumeSanteAccueil> createState() => _ResumeSanteAccueilState();
}

class _ResumeSanteAccueilState extends State<ResumeSanteAccueil> {
  Map<TypeMesure, Mesure> _dernieres = {};
  int _patients = 0;
  int _alertes = 0;
  int _urgences = 0;
  bool _charge = false;

  bool get _patient => Session.utilisateur?.role == Role.patient;

  @override
  void initState() {
    super.initState();
    _charger();
  }

  Future<void> _charger() async {
    try {
      final PerimetrePatients p = await AccesPatients.perimetre(Session.utilisateur);
      if (_patient) {
        final int? id = p.patientId;
        final Map<TypeMesure, Mesure> d =
            id == null ? {} : await MesureRepository().dernieres(id);
        if (mounted) {
          setState(() {
            _dernieres = d;
            _charge = true;
          });
        }
        return;
      }
      final int nb = (await PatientSuiviRepository().lister(perimetre: p)).length;
      final List<AlerteDetail> a =
          await AlerteRepository().lister(ouvertesSeulement: true, perimetre: p);
      int urgences = 0;
      for (final AlerteDetail x in a) {
        if (x.alerte.niveau == NiveauAlerte.urgence) {
          urgences++;
        }
      }
      if (mounted) {
        setState(() {
          _patients = nb;
          _alertes = a.length;
          _urgences = urgences;
          _charge = true;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() => _charge = true);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final List<Widget> cartes = _patient ? _cartesPatient() : _cartesPersonnel();
    return SizedBox(
      height: 130,
      child: Row(
        children: [
          for (int i = 0; i < cartes.length; i++) ...[
            if (i > 0) const SizedBox(width: 10),
            Expanded(child: cartes[i]),
          ],
        ],
      ),
    );
  }

  List<Widget> _cartesPatient() {
    final List<Widget> res = [];
    for (final TypeMesure t in TypeMesure.values) {
      final Mesure? m = _dernieres[t];
      res.add(_Carte(
        icon: NiveauStyle.iconeType(t),
        couleur: NiveauStyle.couleurType(t),
        titre: t.libelle,
        valeur: !_charge
            ? '…'
            : m == null
                ? '--'
                : m.valeur.toStringAsFixed(t.decimales),
        unite: t.unite,
        detail: m == null ? 'Aucune mesure' : ilYa(m.dateHeure),
        onTap: widget.onOuvrir,
      ));
    }
    return res;
  }

  List<Widget> _cartesPersonnel() {
    return [
      _Carte(
        icon: Icons.people_alt_rounded,
        couleur: AppColors.primary,
        titre: 'Patients',
        valeur: _charge ? '$_patients' : '…',
        detail: Session.utilisateur?.role == Role.medecin ? 'Mon périmètre' : 'Suivis',
        onTap: widget.onOuvrir,
      ),
      _Carte(
        icon: Icons.warning_amber_rounded,
        couleur: AppColors.warning,
        titre: 'Alertes',
        valeur: _charge ? '$_alertes' : '…',
        detail: 'Ouvertes',
        onTap: widget.onOuvrir,
      ),
      _Carte(
        icon: Icons.emergency_rounded,
        couleur: AppColors.danger,
        titre: 'Urgences',
        valeur: _charge ? '$_urgences' : '…',
        detail: _urgences > 0 ? 'À traiter' : 'Aucune',
        onTap: widget.onOuvrir,
      ),
    ];
  }
}

class _Carte extends StatelessWidget {
  const _Carte({
    required this.icon,
    required this.couleur,
    required this.titre,
    required this.valeur,
    required this.detail,
    required this.onTap,
    this.unite,
  });

  final IconData icon;
  final Color couleur;
  final String titre;
  final String valeur;
  final String? unite;
  final String detail;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final String? u = unite;
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(20),
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(icon, size: 16, color: couleur),
                  const SizedBox(width: 4),
                  Flexible(
                    child: Text(
                      titre,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ),
                ],
              ),
              const Spacer(),
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Flexible(
                    child: Text(
                      valeur,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800),
                    ),
                  ),
                  if (u != null) ...[
                    const SizedBox(width: 3),
                    Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: Text(
                        u,
                        style: const TextStyle(fontSize: 11, color: AppColors.textSecondary),
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 4),
              Text(
                detail,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 11, color: AppColors.textSecondary),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
