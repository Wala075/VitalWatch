import 'package:sqflite/sqflite.dart';

import '../domain/models/mesure.dart';
import '../domain/models/type_mesure.dart';
import 'monitoring_database.dart';

class MesureRepository {
  Future<Database> get _db => MonitoringDatabase.instance.database;

  Future<List<Mesure>> parPeriode(
    int patientId, {
    TypeMesure? type,
    required DateTime debut,
    DateTime? fin,
  }) async {
    final Database db = await _db;
    final List<String> cond = ['patient_id = ?', 'date_heure >= ?'];
    final List<Object?> args = [patientId, debut.toIso8601String()];
    if (fin != null) {
      cond.add('date_heure <= ?');
      args.add(fin.toIso8601String());
    }
    if (type != null) {
      cond.add('type = ?');
      args.add(type.name);
    }
    final List<Map<String, Object?>> rows = await db.query(
      'mesures',
      where: cond.join(' AND '),
      whereArgs: args,
      orderBy: 'date_heure',
    );
    final List<Mesure> res = [];
    for (final Map<String, Object?> r in rows) {
      res.add(Mesure.fromMap(r));
    }
    return res;
  }

  /// Dernière valeur connue de chaque type.
  Future<Map<TypeMesure, Mesure>> dernieres(int patientId) async {
    final Database db = await _db;
    final Map<TypeMesure, Mesure> res = {};
    for (final TypeMesure t in TypeMesure.values) {
      final List<Map<String, Object?>> rows = await db.query(
        'mesures',
        where: 'patient_id = ? AND type = ?',
        whereArgs: [patientId, t.name],
        orderBy: 'date_heure DESC',
        limit: 1,
      );
      if (rows.isNotEmpty) {
        res[t] = Mesure.fromMap(rows.first);
      }
    }
    return res;
  }

  Future<Mesure?> parId(int id) async {
    final Database db = await _db;
    final List<Map<String, Object?>> rows =
        await db.query('mesures', where: 'id = ?', whereArgs: [id], limit: 1);
    return rows.isEmpty ? null : Mesure.fromMap(rows.first);
  }

  Future<int> inserer(Mesure m) async {
    final Database db = await _db;
    return db.insert('mesures', m.toMap());
  }

  /// Correction manuelle d'une valeur (saisie erronée).
  Future<void> modifier(Mesure m) async {
    final Database db = await _db;
    await db.update('mesures', m.toMap(), where: 'id = ?', whereArgs: [m.id]);
  }

  Future<void> supprimer(int id) async {
    final Database db = await _db;
    await db.delete('mesures', where: 'id = ?', whereArgs: [id]);
  }

  /// Purge des mesures plus anciennes que [avant] (rétention).
  Future<int> purger(int patientId, DateTime avant) async {
    final Database db = await _db;
    return db.delete(
      'mesures',
      where: 'patient_id = ? AND date_heure < ?',
      whereArgs: [patientId, avant.toIso8601String()],
    );
  }
}
