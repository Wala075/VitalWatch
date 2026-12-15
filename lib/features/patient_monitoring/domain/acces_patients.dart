import '../../../models/patient.dart';
import '../../../models/utilisateur.dart';
import '../data/patient_suivi_repository.dart';

/// Périmètre des patients qu'un utilisateur connecté a le droit de voir.
///
/// * Admin, infirmier, ambulancier : tous les patients.
/// * Médecin : ses patients (medecin_id) + les patients de son service.
/// * Patient : uniquement son propre dossier (utilisateurs.ref_id).
/// * Compte mal relié (ref_id absent) : aucun patient.
class PerimetrePatients {
  const PerimetrePatients._({
    this.tous = false,
    this.medecinId,
    this.serviceId,
    this.patientId,
  });

  const PerimetrePatients.tous() : this._(tous: true);

  const PerimetrePatients.aucun() : this._();

  const PerimetrePatients.medecin(int medecinId, int? serviceId)
      : this._(medecinId: medecinId, serviceId: serviceId);

  const PerimetrePatients.patient(int patientId) : this._(patientId: patientId);

  final bool tous;
  final int? medecinId;
  final int? serviceId;
  final int? patientId;

  bool get vide => !tous && medecinId == null && patientId == null;

  bool autorise(Patient p) {
    if (tous) {
      return true;
    }
    final int? pid = patientId;
    if (pid != null) {
      return p.id == pid;
    }
    final int? mid = medecinId;
    if (mid != null) {
      if (p.medecinId == mid) {
        return true;
      }
      final int? sid = serviceId;
      return sid != null && p.serviceId == sid;
    }
    return false;
  }

  /// Condition SQL équivalente sur la table patients (alias [alias]).
  /// [seulementMiens] : pour un médecin, ignore les patients du service.
  ({String sql, List<Object?> args}) clauseSql({
    String alias = 'p',
    bool seulementMiens = false,
  }) {
    if (tous) {
      return (sql: '1 = 1', args: const []);
    }
    final int? pid = patientId;
    if (pid != null) {
      return (sql: '$alias.id = ?', args: [pid]);
    }
    final int? mid = medecinId;
    if (mid != null) {
      final int? sid = serviceId;
      if (seulementMiens || sid == null) {
        return (sql: '$alias.medecin_id = ?', args: [mid]);
      }
      return (
        sql: '($alias.medecin_id = ? OR $alias.service_id = ?)',
        args: [mid, sid],
      );
    }
    return (sql: '1 = 0', args: const []);
  }
}

class AccesPatients {
  AccesPatients._();

  static Future<PerimetrePatients> perimetre(
    Utilisateur? u, {
    PatientSuiviRepository? repo,
  }) async {
    if (u == null || !u.actif) {
      return const PerimetrePatients.aucun();
    }
    switch (u.role) {
      case Role.admin:
      case Role.infirmier:
      case Role.ambulancier:
        return const PerimetrePatients.tous();
      case Role.medecin:
        final int? mid = u.refId;
        if (mid == null) {
          return const PerimetrePatients.aucun();
        }
        final int? sid =
            await (repo ?? PatientSuiviRepository()).serviceDuMedecin(mid);
        return PerimetrePatients.medecin(mid, sid);
      // Le pharmacien (module 5) n'a pas de périmètre dans le suivi vital.
      case Role.pharmacien:
        return const PerimetrePatients.aucun();
      case Role.patient:
        final int? pid = u.refId;
        return pid == null
            ? const PerimetrePatients.aucun()
            : PerimetrePatients.patient(pid);
    }
  }
}
