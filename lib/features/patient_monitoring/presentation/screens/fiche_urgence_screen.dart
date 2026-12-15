import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/utils/formatters.dart';
import '../../../../models/patient.dart';
import '../../../../models/utilisateur.dart';
import '../../../../shared_providers/session.dart';
import '../../data/antecedent_repository.dart';
import '../../domain/models/antecedent.dart';
import '../../domain/monitoring_permissions.dart';

/// Contenu de la fiche d'urgence, groupé par rubrique.
class FicheUrgence {
  FicheUrgence._();

  static String _ligne(Antecedent a) =>
      a.codeCim10 == null ? a.libelle : '${a.libelle} (${a.codeCim10})';

  /// Antécédents d'une catégorie, au format « libellé (code CIM-10) ».
  static List<String> rubrique(List<Antecedent> antecedents, TypeAntecedent type) {
    final List<String> res = [];
    for (final Antecedent a in antecedents) {
      if (a.type == type) {
        res.add(_ligne(a));
      }
    }
    return res;
  }

  /// Texte encodé dans le QR code : lisible hors ligne par l'appareil photo
  /// de n'importe quel téléphone (secours, urgences).
  ///
  /// Volontairement SANS numéro de téléphone ni date complète : dès qu'un QR
  /// en contient, les appareils photo proposent « Appeler » ou « Ajouter à
  /// l'agenda » et cachent le reste du texte. Le contact d'urgence est nommé
  /// ici ; son numéro est sur l'écran de la fiche, avec un bouton d'appel.
  static String texte(Patient p, List<Antecedent> antecedents, {DateTime? le}) {
    final List<String> allergies = rubrique(antecedents, TypeAntecedent.allergie);
    final List<String> pathologies = rubrique(antecedents, TypeAntecedent.chronique);
    final List<String> traitements = rubrique(antecedents, TypeAntecedent.traitement);
    final List<String> chirurgies = rubrique(antecedents, TypeAntecedent.chirurgie);

    final StringBuffer b = StringBuffer()
      ..writeln("FICHE D'URGENCE VITALWATCH")
      ..writeln('Patient : ${p.nomComplet}, ${p.age} ans (né(e) en ${p.dateNaissance.year})')
      ..writeln('Groupe sanguin : ${p.groupeSanguin ?? 'inconnu'}')
      ..writeln('ALLERGIES : ${allergies.isEmpty ? 'aucune connue' : allergies.join(' ; ')}');
    if (pathologies.isNotEmpty) {
      b.writeln('Maladies : ${pathologies.join(' ; ')}');
    }
    if (traitements.isNotEmpty) {
      b.writeln('Traitements : ${traitements.join(' ; ')}');
    }
    if (chirurgies.isNotEmpty) {
      b.writeln('Chirurgies / implants : ${chirurgies.join(' ; ')}');
    }
    final String? contact = p.contactUrgenceNom;
    if (contact != null && contact.trim().isNotEmpty) {
      b.writeln("Contact d'urgence : ${contact.trim()}");
    }
    b.write('Codes CIM-10 (OMS) · mise à jour : ${moisAnnee(le ?? DateTime.now())}');
    return b.toString();
  }

  /// « octobre 2026 » (en toutes lettres : pas détecté comme une date).
  static String moisAnnee(DateTime d) {
    const List<String> mois = [
      'janvier', 'février', 'mars', 'avril', 'mai', 'juin',
      'juillet', 'août', 'septembre', 'octobre', 'novembre', 'décembre',
    ];
    return '${mois[d.month - 1]} ${d.year}';
  }
}

/// Appel du contact d'urgence depuis la fiche (le SOS et l'envoi d'une
/// ambulance relèvent du module 3 : pas de doublon ici).
class ActionsUrgence {
  ActionsUrgence._();

  static Future<bool> appeler(String numero) =>
      launchUrl(Uri(scheme: 'tel', path: numero.replaceAll(' ', '')));
}

/// Fiche d'urgence du patient : QR code + les mêmes informations en clair.
///
/// * Patient : c'est SA fiche, à montrer aux secours ou à imprimer.
/// * Médecin, infirmier, admin : consultent la fiche de leurs patients et
///   peuvent l'envoyer ou l'imprimer pour le patient.
/// * Ambulancier : lecture seule pendant une intervention.
/// L'accès suit celui du dossier : l'écran n'est ouvert que depuis un dossier
/// autorisé pour le compte connecté.
class FicheUrgenceScreen extends StatefulWidget {
  const FicheUrgenceScreen({super.key, required this.patient});

  final Patient patient;

  @override
  State<FicheUrgenceScreen> createState() => _FicheUrgenceScreenState();
}

class _FicheUrgenceScreenState extends State<FicheUrgenceScreen> {
  List<Antecedent>? _antecedents;

  @override
  void initState() {
    super.initState();
    AntecedentRepository().parPatient(widget.patient.id!).then((List<Antecedent> a) {
      if (mounted) {
        setState(() => _antecedents = a);
      }
    });
  }

  Future<void> _partager(String texte) async {
    await SharePlus.instance.share(ShareParams(
      text: texte,
      subject: "Fiche d'urgence – ${widget.patient.nomComplet}",
    ));
  }

  @override
  Widget build(BuildContext context) {
    final Patient p = widget.patient;
    final Role? role = Session.utilisateur?.role;
    final bool estPatient = role == Role.patient;
    final bool peutPartager = role != null && role.exporter;
    final List<Antecedent>? ant = _antecedents;
    final String? texte = ant == null ? null : FicheUrgence.texte(p, ant);

    return Scaffold(
      backgroundColor: AppColors.danger,
      appBar: AppBar(
        backgroundColor: AppColors.danger,
        foregroundColor: Colors.white,
        title: Text(
          estPatient ? "Ma fiche d'urgence" : "Fiche d'urgence",
          style: const TextStyle(color: Colors.white),
        ),
        actions: [
          if (peutPartager && texte != null)
            IconButton(
              tooltip: 'Envoyer ou imprimer',
              icon: const Icon(Icons.share),
              onPressed: () => _partager(texte),
            ),
        ],
      ),
      body: ant == null || texte == null
          ? const Center(child: CircularProgressIndicator(color: Colors.white))
          : ListView(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
              children: [
                Container(
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(24),
                  ),
                  child: Column(
                    children: [
                      Text(
                        p.nomComplet,
                        style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w900),
                      ),
                      Text(
                        '${p.age} ans · ${Patient.sexes[p.sexe] ?? p.sexe}',
                        style: const TextStyle(color: AppColors.textSecondary),
                      ),
                      const SizedBox(height: 16),
                      QrImageView(
                        data: texte,
                        version: QrVersions.auto,
                        size: 230,
                      ),
                      const SizedBox(height: 10),
                      Text(
                        _consigne(role),
                        textAlign: TextAlign.center,
                        style: const TextStyle(fontSize: 12.5, color: AppColors.textSecondary),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                _Info(
                  icon: Icons.bloodtype,
                  titre: 'Groupe sanguin',
                  valeur: p.groupeSanguin ?? 'Inconnu',
                  grand: true,
                ),
                _Info(
                  icon: Icons.warning_amber_rounded,
                  titre: 'Allergies',
                  valeur: _liste(
                    FicheUrgence.rubrique(ant, TypeAntecedent.allergie),
                    vide: 'Aucune allergie connue',
                  ),
                  alerte: FicheUrgence.rubrique(ant, TypeAntecedent.allergie).isNotEmpty,
                ),
                _Info(
                  icon: Icons.monitor_heart_outlined,
                  titre: 'Maladies chroniques',
                  valeur: _liste(FicheUrgence.rubrique(ant, TypeAntecedent.chronique)),
                ),
                _Info(
                  icon: Icons.medication_outlined,
                  titre: 'Traitements',
                  valeur: _liste(FicheUrgence.rubrique(ant, TypeAntecedent.traitement)),
                ),
                _Info(
                  icon: Icons.healing_outlined,
                  titre: 'Chirurgies / implants',
                  valeur: _liste(FicheUrgence.rubrique(ant, TypeAntecedent.chirurgie)),
                ),
                _Info(
                  icon: Icons.contact_phone_outlined,
                  titre: "Contact d'urgence",
                  valeur: p.contactUrgenceTel == null
                      ? 'Non renseigné'
                      : '${p.contactUrgenceNom ?? ''}\n'
                          '${Formatters.telephone(p.contactUrgenceTel!)}',
                  action: p.contactUrgenceTel == null
                      ? null
                      : IconButton.filled(
                          tooltip: 'Appeler',
                          style: IconButton.styleFrom(backgroundColor: AppColors.success),
                          icon: const Icon(Icons.call),
                          onPressed: () => ActionsUrgence.appeler(p.contactUrgenceTel!),
                        ),
                ),
              ],
            ),
    );
  }

  /// Ce que la personne connectée doit faire de cette fiche.
  static String _consigne(Role? role) {
    if (role == null) {
      return '';
    }
    switch (role) {
      case Role.patient:
        return 'Montrez ce QR code aux secours : il se lit avec l\'appareil photo '
            'de n\'importe quel téléphone, sans internet ni application.';
      case Role.ambulancier:
      case Role.pharmacien:
        return 'Lecture seule : toutes les informations du QR sont aussi '
            'affichées ci-dessous.';
      case Role.admin:
      case Role.medecin:
      case Role.infirmier:
        return 'À vérifier avec le patient, puis à lui envoyer ou à imprimer '
            '(bouton en haut à droite).';
    }
  }

  static String _liste(List<String> l, {String vide = 'Aucun'}) =>
      l.isEmpty ? vide : l.join('\n');
}

class _Info extends StatelessWidget {
  const _Info({
    required this.icon,
    required this.titre,
    required this.valeur,
    this.grand = false,
    this.alerte = false,
    this.action,
  });

  final IconData icon;
  final String titre;
  final String valeur;
  final bool grand;

  /// Rubrique à risque (allergie connue) : bordure orange.
  final bool alerte;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final Widget? a = action;
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.95),
        borderRadius: BorderRadius.circular(18),
        border: alerte ? Border.all(color: AppColors.warning, width: 3) : null,
      ),
      child: Row(
        children: [
          Icon(icon, color: AppColors.danger, size: 28),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(titre,
                    style: const TextStyle(fontSize: 12, color: AppColors.textSecondary)),
                Text(
                  valeur,
                  style: TextStyle(
                    fontSize: grand ? 26 : 15,
                    fontWeight: FontWeight.w800,
                    color: AppColors.textPrimary,
                  ),
                ),
              ],
            ),
          ),
          if (a != null) a,
        ],
      ),
    );
  }
}
