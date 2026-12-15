import 'package:sqflite/sqflite.dart';

import '../../../models/patient.dart';
import '../domain/acces_patients.dart';
import 'monitoring_database.dart';

/// Patient + infos de suivi pour la liste du module.
class PatientSuivi {
  const PatientSuivi({
    required this.patient,
    this.serviceNom,
    this.medecinNom,
    required this.alertesOuvertes,
    required this.urgencesOuvertes,
    this.derniereMesure,
  });

  final Patient patient;
  final String? serviceNom;
  final String? medecinNom;
  final int alertesOuvertes;
  final int urgencesOuvertes;
  final DateTime? derniereMesure;
}

/// Lecture seule de la table patients (gérée par le module 1),
/// toujours filtrée par le périmètre de l'utilisateur connecté.
class PatientSuiviRepository {
  Future<Database> get _db => MonitoringDatabase.instance.database;

  Future<List<PatientSuivi>> lister({
    required PerimetrePatients perimetre,
    String texte = '',
    bool seulementMiens = false,
  }) async {
    final Database db = await _db;
    final ({String sql, List<Object?> args}) clause =
        perimetre.clauseSql(seulementMiens: seulementMiens);
    final List<String> cond = [clause.sql];
    final List<Object?> args = [...clause.args];
    final String t = texte.trim();
    if (t.isNotEmpty) {
      cond.add('(p.nom LIKE ? OR p.prenom LIKE ? OR p.cin LIKE ?)');
      args.addAll(['%$t%', '%$t%', '%$t%']);
    }

    final List<Map<String, Object?>> rows = await db.rawQuery('''
      SELECT p.*, s.nom AS service_nom,
        m.prenom AS medecin_prenom, m.nom AS medecin_nom,
        (SELECT COUNT(*) FROM alertes a
          WHERE a.patient_id = p.id AND a.statut != 'traitee') AS nb_alertes,
        (SELECT COUNT(*) FROM alertes a
          WHERE a.patient_id = p.id AND a.statut != 'traitee'
          AND a.niveau = 'urgence') AS nb_urgences,
        (SELECT MAX(date_heure) FROM mesures x WHERE x.patient_id = p.id) AS derniere
      FROM patients p
      LEFT JOIN services s ON s.id = p.service_id
      LEFT JOIN medecins m ON m.id = p.medecin_id
      WHERE ${cond.join(' AND ')}
      ORDER BY nb_urgences DESC, nb_alertes DESC, p.nom COLLATE NOCASE
    ''', args);

    final List<PatientSuivi> res = [];
    for (final Map<String, Object?> r in rows) {
      final Object? mNom = r['medecin_nom'];
      final String? derniere = r['derniere'] as String?;
      res.add(PatientSuivi(
        patient: Patient.fromMap(r),
        serviceNom: r['service_nom'] as String?,
        medecinNom: mNom == null ? null : 'Dr ${r['medecin_prenom']} $mNom',
        alertesOuvertes: (r['nb_alertes'] as int?) ?? 0,
        urgencesOuvertes: (r['nb_urgences'] as int?) ?? 0,
        derniereMesure: derniere == null ? null : DateTime.parse(derniere),
      ));
    }
    return res;
  }

  Future<Patient?> parId(int id) async {
    final Database db = await _db;
    final List<Map<String, Object?>> rows =
        await db.query('patients', where: 'id = ?', whereArgs: [id], limit: 1);
    return rows.isEmpty ? null : Patient.fromMap(rows.first);
  }

  /// Service du médecin (pour son périmètre d'accès).
  Future<int?> serviceDuMedecin(int medecinId) async {
    final Database db = await _db;
    final List<Map<String, Object?>> rows = await db.query(
      'medecins',
      columns: ['service_id'],
      where: 'id = ?',
      whereArgs: [medecinId],
      limit: 1,
    );
    return rows.isEmpty ? null : rows.first['service_id'] as int?;
  }
}
