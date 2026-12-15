import 'package:sqflite/sqflite.dart';

import '../domain/models/antecedent.dart';
import 'monitoring_database.dart';

class AntecedentRepository {
  Future<Database> get _db => MonitoringDatabase.instance.database;

  Future<List<Antecedent>> parPatient(int patientId) async {
    final Database db = await _db;
    final List<Map<String, Object?>> rows = await db.query(
      'antecedents',
      where: 'patient_id = ?',
      whereArgs: [patientId],
      orderBy: 'type, date DESC',
    );
    final List<Antecedent> res = [];
    for (final Map<String, Object?> r in rows) {
      res.add(Antecedent.fromMap(r));
    }
    return res;
  }

  /// Même code CIM-10 (ou même libellé) déjà présent pour ce patient.
  Future<bool> existe(Antecedent a) async {
    final Database db = await _db;
    final String? code = a.codeCim10;
    final List<Map<String, Object?>> rows = await db.query(
      'antecedents',
      columns: ['id'],
      where: '(LOWER(libelle) = LOWER(?) OR (code_cim10 IS NOT NULL AND code_cim10 = ?)) '
          'AND type = ? AND patient_id = ? AND id != ?',
      whereArgs: [a.libelle.trim(), code ?? '', a.type.name, a.patientId, a.id ?? -1],
      limit: 1,
    );
    return rows.isNotEmpty;
  }

  Future<int> inserer(Antecedent a) async {
    final Database db = await _db;
    return db.insert('antecedents', a.toMap());
  }

  Future<void> modifier(Antecedent a) async {
    final Database db = await _db;
    await db.update('antecedents', a.toMap(), where: 'id = ?', whereArgs: [a.id]);
  }

  Future<void> supprimer(int id) async {
    final Database db = await _db;
    await db.delete('antecedents', where: 'id = ?', whereArgs: [id]);
  }
}
