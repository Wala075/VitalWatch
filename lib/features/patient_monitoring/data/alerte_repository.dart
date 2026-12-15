import 'package:sqflite/sqflite.dart';

import '../domain/acces_patients.dart';
import '../domain/models/alerte.dart';
import '../domain/models/type_mesure.dart';
import 'monitoring_database.dart';

class AlerteRepository {
  Future<Database> get _db => MonitoringDatabase.instance.database;

  /// Alertes enrichies (mesure + nom patient), plus récentes d'abord.
  Future<List<AlerteDetail>> lister({
    int? patientId,
    bool ouvertesSeulement = false,
    DateTime? depuis,
    int limite = 200,
    PerimetrePatients? perimetre,
  }) async {
    final Database db = await _db;
    final List<String> cond = [];
    final List<Object?> args = [];
    if (perimetre != null) {
      final ({String sql, List<Object?> args}) c = perimetre.clauseSql();
      cond.add(c.sql);
      args.addAll(c.args);
    }
    if (patientId != null) {
      cond.add('a.patient_id = ?');
      args.add(patientId);
    }
    if (ouvertesSeulement) {
      cond.add("a.statut != 'traitee'");
    }
    if (depuis != null) {
      cond.add('a.date_heure >= ?');
      args.add(depuis.toIso8601String());
    }
    final String where = cond.isEmpty ? '' : 'WHERE ${cond.join(' AND ')}';
    final List<Map<String, Object?>> rows = await db.rawQuery('''
      SELECT a.*, m.type AS mesure_type, m.valeur AS mesure_valeur,
        p.prenom AS patient_prenom, p.nom AS patient_nom
      FROM alertes a
      LEFT JOIN mesures m ON m.id = a.mesure_id
      JOIN patients p ON p.id = a.patient_id
      $where
      ORDER BY a.date_heure DESC
      LIMIT $limite
    ''', args);

    final List<AlerteDetail> res = [];
    for (final Map<String, Object?> r in rows) {
      final String? type = r['mesure_type'] as String?;
      final Object? nom = r['patient_nom'];
      res.add(AlerteDetail(
        alerte: Alerte.fromMap(r),
        type: type == null ? null : TypeMesureInfos.depuisNom(type),
        valeur: (r['mesure_valeur'] as num?)?.toDouble(),
        patientNom: nom == null ? null : '${r['patient_prenom']} $nom',
      ));
    }
    return res;
  }

  /// Dernière alerte ouverte de même motif / type de mesure (anti-doublon).
  Future<Alerte?> derniereOuverte(
    int patientId, {
    required MotifAlerte motif,
    TypeMesure? type,
  }) async {
    final Database db = await _db;
    final List<Object?> args = [patientId, motif.name];
    String filtreType = '';
    if (type != null) {
      filtreType = 'AND m.type = ?';
      args.add(type.name);
    }
    final List<Map<String, Object?>> rows = await db.rawQuery('''
      SELECT a.* FROM alertes a
      LEFT JOIN mesures m ON m.id = a.mesure_id
      WHERE a.patient_id = ? AND a.motif = ? AND a.statut != 'traitee' $filtreType
      ORDER BY a.date_heure DESC
      LIMIT 1
    ''', args);
    return rows.isEmpty ? null : Alerte.fromMap(rows.first);
  }

  Future<int> compterOuvertes({int? patientId}) async {
    final Database db = await _db;
    final List<Map<String, Object?>> rows = await db.rawQuery(
      "SELECT COUNT(*) AS n FROM alertes WHERE statut != 'traitee'"
      '${patientId == null ? '' : ' AND patient_id = ?'}',
      patientId == null ? [] : [patientId],
    );
    return (rows.first['n'] as int?) ?? 0;
  }

  /// Alertes ouvertes des patients du périmètre.
  Future<int> compterOuvertesPerimetre(PerimetrePatients perimetre) async {
    final Database db = await _db;
    final ({String sql, List<Object?> args}) c = perimetre.clauseSql();
    final List<Map<String, Object?>> rows = await db.rawQuery('''
      SELECT COUNT(*) AS n FROM alertes a
      JOIN patients p ON p.id = a.patient_id
      WHERE a.statut != 'traitee' AND ${c.sql}
    ''', c.args);
    return (rows.first['n'] as int?) ?? 0;
  }

  Future<int> inserer(Alerte a) async {
    final Database db = await _db;
    return db.insert('alertes', a.toMap());
  }

  /// Nouveau statut + traçabilité (qui, quand).
  Future<void> changerStatut(int id, StatutAlerte statut, {String? par}) async {
    final Database db = await _db;
    await db.update(
      'alertes',
      {
        'statut': statut.name,
        'maj_par': par,
        'date_maj': DateTime.now().toIso8601String(),
      },
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  /// Ex. : l'alerte batterie est close quand la batterie est rechargée.
  Future<void> cloreParMotif(int patientId, MotifAlerte motif) async {
    final Database db = await _db;
    await db.update(
      'alertes',
      {
        'statut': StatutAlerte.traitee.name,
        'maj_par': 'Automatique (recharge)',
        'date_maj': DateTime.now().toIso8601String(),
      },
      where: "patient_id = ? AND motif = ? AND statut != 'traitee'",
      whereArgs: [patientId, motif.name],
    );
  }

  Future<void> supprimer(int id) async {
    final Database db = await _db;
    await db.delete('alertes', where: 'id = ?', whereArgs: [id]);
  }
}
