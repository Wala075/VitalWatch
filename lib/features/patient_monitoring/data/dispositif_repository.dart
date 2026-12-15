import 'package:sqflite/sqflite.dart';

import '../domain/acces_patients.dart';
import '../domain/models/dispositif.dart';
import 'monitoring_database.dart';

class DispositifRepository {
  Future<Database> get _db => MonitoringDatabase.instance.database;

  Future<List<Dispositif>> parPatient(int patientId) async {
    final Database db = await _db;
    final List<Map<String, Object?>> rows = await db.query(
      'dispositifs',
      where: 'patient_id = ?',
      whereArgs: [patientId],
      orderBy: 'dernier_sync DESC',
    );
    final List<Dispositif> res = [];
    for (final Map<String, Object?> r in rows) {
      res.add(Dispositif.fromMap(r));
    }
    return res;
  }

  Future<Dispositif?> parIdentifiant(String identifiantBle) async {
    final Database db = await _db;
    final List<Map<String, Object?>> rows = await db.query(
      'dispositifs',
      where: 'identifiant_ble = ?',
      whereArgs: [identifiantBle],
      limit: 1,
    );
    return rows.isEmpty ? null : Dispositif.fromMap(rows.first);
  }

  /// Montres du périmètre dont la batterie est sous le seuil d'alerte.
  Future<int> compterBatteriesFaibles(PerimetrePatients perimetre) async {
    final Database db = await _db;
    final ({String sql, List<Object?> args}) c = perimetre.clauseSql();
    final List<Map<String, Object?>> rows = await db.rawQuery('''
      SELECT COUNT(*) AS n FROM dispositifs d
      JOIN patients p ON p.id = d.patient_id
      WHERE d.batterie IS NOT NULL AND d.batterie < ? AND ${c.sql}
    ''', [Dispositif.seuilBatterieFaible, ...c.args]);
    return (rows.first['n'] as int?) ?? 0;
  }

  Future<int> inserer(Dispositif d) async {
    final Database db = await _db;
    return db.insert('dispositifs', d.toMap());
  }

  Future<void> modifier(Dispositif d) async {
    final Database db = await _db;
    await db.update('dispositifs', d.toMap(), where: 'id = ?', whereArgs: [d.id]);
  }

  Future<void> majSynchro(int id, {int? batterie, required DateTime date}) async {
    final Database db = await _db;
    final Map<String, Object?> valeurs = {'dernier_sync': date.toIso8601String()};
    if (batterie != null) {
      valeurs['batterie'] = batterie;
    }
    await db.update('dispositifs', valeurs, where: 'id = ?', whereArgs: [id]);
  }

  Future<void> supprimer(int id) async {
    final Database db = await _db;
    await db.delete('dispositifs', where: 'id = ?', whereArgs: [id]);
  }
}
