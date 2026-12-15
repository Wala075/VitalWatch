import 'package:sqflite/sqflite.dart';

import '../domain/models/seuil.dart';
import 'monitoring_database.dart';

/// Un seul jeu de seuils par patient (patient_id UNIQUE).
class SeuilRepository {
  Future<Database> get _db => MonitoringDatabase.instance.database;

  Future<Seuil?> parPatient(int patientId) async {
    final Database db = await _db;
    final List<Map<String, Object?>> rows = await db.query(
      'seuils',
      where: 'patient_id = ?',
      whereArgs: [patientId],
      limit: 1,
    );
    return rows.isEmpty ? null : Seuil.fromMap(rows.first);
  }

  /// Ajout ou modification selon l'existence d'un seuil pour ce patient.
  Future<int> enregistrer(Seuil s) async {
    final Database db = await _db;
    final Seuil? existant = await parPatient(s.patientId);
    if (existant == null) {
      return db.insert('seuils', s.toMap());
    }
    await db.update(
      'seuils',
      s.toMap(),
      where: 'patient_id = ?',
      whereArgs: [s.patientId],
    );
    return existant.id ?? 0;
  }

  Future<void> supprimer(int patientId) async {
    final Database db = await _db;
    await db.delete('seuils', where: 'patient_id = ?', whereArgs: [patientId]);
  }
}
