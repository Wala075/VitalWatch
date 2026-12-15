import 'dart:math';

import 'package:sqflite/sqflite.dart';

import '../../../core/services/app_database.dart';

/// Tables du module 2, créées à la première utilisation
/// (CREATE TABLE IF NOT EXISTS) : pas besoin de modifier app_database.dart
/// ni de migration commune. Les clés étrangères suppriment en cascade
/// le dossier quand un patient est supprimé par le module 1.
class MonitoringDatabase {
  MonitoringDatabase._();

  static final MonitoringDatabase instance = MonitoringDatabase._();

  Future<Database>? _pret;

  Future<Database> get database => _pret ??= _preparer();

  Future<Database> _preparer() async {
    final Database db = await AppDatabase.instance.database;
    final bool nouvelle = !(await _tableExiste(db, 'mesures'));

    await db.execute('''
      CREATE TABLE IF NOT EXISTS antecedents (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        patient_id INTEGER NOT NULL REFERENCES patients(id) ON DELETE CASCADE,
        type TEXT NOT NULL,
        libelle TEXT NOT NULL,
        code_cim10 TEXT,
        date TEXT
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS dispositifs (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        patient_id INTEGER NOT NULL REFERENCES patients(id) ON DELETE CASCADE,
        identifiant_ble TEXT NOT NULL UNIQUE,
        batterie INTEGER,
        dernier_sync TEXT
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS seuils (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        patient_id INTEGER NOT NULL UNIQUE REFERENCES patients(id) ON DELETE CASCADE,
        pouls_min REAL NOT NULL,
        pouls_max REAL NOT NULL,
        temp_min REAL NOT NULL,
        temp_max REAL NOT NULL,
        spo2_min REAL NOT NULL
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS mesures (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        patient_id INTEGER NOT NULL REFERENCES patients(id) ON DELETE CASCADE,
        type TEXT NOT NULL,
        valeur REAL NOT NULL,
        date_heure TEXT NOT NULL
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS alertes (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        patient_id INTEGER NOT NULL REFERENCES patients(id) ON DELETE CASCADE,
        mesure_id INTEGER REFERENCES mesures(id) ON DELETE SET NULL,
        niveau TEXT NOT NULL,
        statut TEXT NOT NULL DEFAULT 'nouvelle',
        date_heure TEXT NOT NULL,
        motif TEXT NOT NULL DEFAULT 'seuil',
        maj_par TEXT,
        date_maj TEXT
      )
    ''');
    // Migration des bases déjà créées : traçabilité des alertes.
    await _ajouterColonne(db, 'alertes', 'maj_par', 'TEXT');
    await _ajouterColonne(db, 'alertes', 'date_maj', 'TEXT');

    await db.execute('CREATE INDEX IF NOT EXISTS idx_mesures_patient_date '
        'ON mesures(patient_id, type, date_heure)');
    await db.execute('CREATE INDEX IF NOT EXISTS idx_alertes_patient '
        'ON alertes(patient_id, statut)');

    if (nouvelle) {
      await _donneesDemo(db);
    }
    await _purger(db);
    return db;
  }

  /// Durée de conservation des mesures brutes (au-delà, elles sont
  /// supprimées au démarrage ; les alertes gardent leur trace, mesure_id
  /// passant à NULL).
  static const Duration retentionMesures = Duration(days: 365);

  Future<void> _purger(Database db) async {
    final DateTime limite = DateTime.now().subtract(retentionMesures);
    await db.delete(
      'mesures',
      where: 'date_heure < ?',
      whereArgs: [limite.toIso8601String()],
    );
  }

  /// Patient auquel appartient une ligne d'une table du module
  /// ([table] est toujours un nom fixe du code, jamais une saisie).
  /// Sert au contrôle de périmètre de `MonitoringManager`.
  Future<int?> patientDe(String table, int id) async {
    final Database db = await database;
    final List<Map<String, Object?>> rows = await db.query(
      table,
      columns: ['patient_id'],
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    return rows.isEmpty ? null : rows.first['patient_id'] as int?;
  }

  Future<void> _ajouterColonne(
    Database db,
    String table,
    String colonne,
    String type,
  ) async {
    final List<Map<String, Object?>> colonnes =
        await db.rawQuery('PRAGMA table_info($table)');
    for (final Map<String, Object?> c in colonnes) {
      if (c['name'] == colonne) {
        return;
      }
    }
    await db.execute('ALTER TABLE $table ADD COLUMN $colonne $type');
  }

  Future<bool> _tableExiste(Database db, String nom) async {
    final List<Map<String, Object?>> r = await db.rawQuery(
      "SELECT name FROM sqlite_master WHERE type = 'table' AND name = ?",
      [nom],
    );
    return r.isNotEmpty;
  }

  /// Dossiers et 30 jours d'historique pour les patients de démonstration.
  Future<void> _donneesDemo(Database db) async {
    final List<Map<String, Object?>> patients =
        await db.query('patients', columns: ['id'], where: 'id IN (1, 2, 3)');
    final Set<int> ids = {};
    for (final Map<String, Object?> p in patients) {
      ids.add(p['id'] as int);
    }
    if (ids.isEmpty) {
      return;
    }

    final Batch b = db.batch();

    if (ids.contains(1)) {
      b.insert('antecedents', {'patient_id': 1, 'type': 'allergie', 'libelle': 'Allergie à la pénicilline', 'code_cim10': 'Z88.0', 'date': '2008-03-01'});
      b.insert('antecedents', {'patient_id': 1, 'type': 'chronique', 'libelle': 'Asthme', 'code_cim10': 'J45.9', 'date': '2012-09-15'});
      b.insert('antecedents', {'patient_id': 1, 'type': 'chirurgie', 'libelle': 'Appendicectomie', 'code_cim10': 'K35.8', 'date': '2015-06-10'});
      b.insert('seuils', {'patient_id': 1, 'pouls_min': 50, 'pouls_max': 100, 'temp_min': 36.0, 'temp_max': 38.0, 'spo2_min': 94});
      b.insert('dispositifs', {'patient_id': 1, 'identifiant_ble': 'A4:CF:12:8B:3E:01', 'batterie': 76, 'dernier_sync': DateTime.now().subtract(const Duration(hours: 2)).toIso8601String()});
    }
    if (ids.contains(2)) {
      b.insert('antecedents', {'patient_id': 2, 'type': 'chronique', 'libelle': 'Hypertension essentielle', 'code_cim10': 'I10', 'date': '2010-01-20'});
      b.insert('antecedents', {'patient_id': 2, 'type': 'chronique', 'libelle': 'Diabète de type 2', 'code_cim10': 'E11.9', 'date': '2016-04-02'});
      b.insert('antecedents', {'patient_id': 2, 'type': 'chronique', 'libelle': 'Fibrillation auriculaire', 'code_cim10': 'I48.9', 'date': '2021-11-12'});
      b.insert('antecedents', {'patient_id': 2, 'type': 'traitement', 'libelle': 'Bisoprolol 5 mg (bêtabloquant)', 'date': '2021-11-15'});
      b.insert('antecedents', {'patient_id': 2, 'type': 'allergie', 'libelle': "Allergie à l'iode", 'code_cim10': 'Z88.8', 'date': '2019-02-01'});
      b.insert('seuils', {'patient_id': 2, 'pouls_min': 45, 'pouls_max': 110, 'temp_min': 36.0, 'temp_max': 38.0, 'spo2_min': 94});
      b.insert('dispositifs', {'patient_id': 2, 'identifiant_ble': 'A4:CF:12:8B:3E:02', 'batterie': 14, 'dernier_sync': DateTime.now().subtract(const Duration(minutes: 40)).toIso8601String()});
    }
    if (ids.contains(3)) {
      b.insert('antecedents', {'patient_id': 3, 'type': 'allergie', 'libelle': "Allergie à l'arachide", 'code_cim10': 'Z91.0', 'date': '2020-05-05'});
      b.insert('seuils', {'patient_id': 3, 'pouls_min': 70, 'pouls_max': 120, 'temp_min': 36.0, 'temp_max': 38.0, 'spo2_min': 94});
    }
    await b.commit(noResult: true);

    // Historique : une mesure de chaque type toutes les 2 h sur 30 jours.
    final Random r = Random(42);
    final DateTime maintenant = DateTime.now();
    final Map<int, List<double>> bases = {
      1: [76, 36.8, 97],
      2: [88, 36.9, 95],
      3: [98, 37.0, 98],
    };
    for (final int id in ids) {
      final List<double> base = bases[id]!;
      final Batch bm = db.batch();
      for (int h = 30 * 24; h >= 2; h -= 2) {
        final DateTime t = maintenant.subtract(Duration(hours: h));
        // Rythme circadien : pouls et température plus bas la nuit.
        final double nuit = (t.hour >= 0 && t.hour < 6) ? 1 : 0;
        final double pouls = base[0] - 8 * nuit + (r.nextDouble() - 0.5) * 14;
        final double temp = base[1] - 0.3 * nuit + (r.nextDouble() - 0.5) * 0.5;
        final double spo2 = (base[2] + (r.nextDouble() - 0.5) * 3).clamp(85, 100).toDouble();
        bm.insert('mesures', {'patient_id': id, 'type': 'pouls', 'valeur': pouls.roundToDouble(), 'date_heure': t.toIso8601String()});
        bm.insert('mesures', {'patient_id': id, 'type': 'temperature', 'valeur': (temp * 10).round() / 10, 'date_heure': t.toIso8601String()});
        bm.insert('mesures', {'patient_id': id, 'type': 'spo2', 'valeur': spo2.roundToDouble(), 'date_heure': t.toIso8601String()});
      }
      await bm.commit(noResult: true);
    }

    // Quelques alertes pour Youssef (patient 2).
    if (ids.contains(2)) {
      final DateTime t1 = maintenant.subtract(const Duration(hours: 5));
      final int m1 = await db.insert('mesures', {'patient_id': 2, 'type': 'pouls', 'valeur': 118.0, 'date_heure': t1.toIso8601String()});
      await db.insert('alertes', {'patient_id': 2, 'mesure_id': m1, 'niveau': 'attention', 'statut': 'nouvelle', 'date_heure': t1.toIso8601String(), 'motif': 'seuil'});
      final DateTime t2 = maintenant.subtract(const Duration(days: 3));
      final int m2 = await db.insert('mesures', {'patient_id': 2, 'type': 'spo2', 'valeur': 89.0, 'date_heure': t2.toIso8601String()});
      await db.insert('alertes', {'patient_id': 2, 'mesure_id': m2, 'niveau': 'urgence', 'statut': 'traitee', 'date_heure': t2.toIso8601String(), 'motif': 'seuil', 'maj_par': 'Dr Ben Salah', 'date_maj': t2.add(const Duration(minutes: 12)).toIso8601String()});
      await db.insert('alertes', {'patient_id': 2, 'niveau': 'attention', 'statut': 'nouvelle', 'date_heure': maintenant.subtract(const Duration(minutes: 40)).toIso8601String(), 'motif': 'batterie'});
    }
  }
}
