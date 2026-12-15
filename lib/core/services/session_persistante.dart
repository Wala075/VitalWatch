import 'package:sqflite/sqflite.dart';

import '../../models/utilisateur.dart';
import 'app_database.dart';

/// « Rester connecté aujourd'hui » : la connexion est mémorisée jusqu'à
/// minuit (table `session_memorisee`, une seule ligne, créée au premier
/// accès). Le lendemain, il faut de nouveau l'email, le mot de passe et le
/// captcha. Une déconnexion efface la mémorisation.
class SessionPersistante {
  SessionPersistante._();

  static Future<void>? _creation;

  static Future<Database> _db() async {
    final Database db = await AppDatabase.instance.database;
    await (_creation ??= db.execute('''
      CREATE TABLE IF NOT EXISTS session_memorisee (
        id INTEGER PRIMARY KEY CHECK (id = 1),
        utilisateur_id INTEGER NOT NULL,
        jour TEXT NOT NULL
      )
    '''));
    return db;
  }

  /// 2026-10-25
  static String jour(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-'
      '${d.day.toString().padLeft(2, '0')}';

  /// La mémorisation n'est valable que le jour même.
  static bool estValide(String jourMemorise, DateTime maintenant) =>
      jourMemorise == jour(maintenant);

  static Future<void> memoriser(Utilisateur u) async {
    final int? id = u.id;
    if (id == null) return;
    try {
      final Database db = await _db();
      await db.insert(
        'session_memorisee',
        {'id': 1, 'utilisateur_id': id, 'jour': jour(DateTime.now())},
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    } catch (_) {
      // Pas de mémorisation possible : il faudra se reconnecter.
    }
  }

  /// Compte mémorisé aujourd'hui et toujours actif, sinon null.
  /// Les rôles et droits sont relus depuis la base (compte modifié entre-temps).
  static Future<Utilisateur?> restaurer() async {
    try {
      final Database db = await _db();
      final List<Map<String, Object?>> lignes =
          await db.query('session_memorisee', where: 'id = 1', limit: 1);
      if (lignes.isEmpty) return null;
      final Object? jourMemorise = lignes.first['jour'];
      if (jourMemorise is! String || !estValide(jourMemorise, DateTime.now())) {
        await oublier();
        return null;
      }
      final List<Map<String, Object?>> comptes = await db.query(
        'utilisateurs',
        where: 'id = ? AND actif = 1',
        whereArgs: [lignes.first['utilisateur_id']],
        limit: 1,
      );
      if (comptes.isEmpty) {
        // Compte supprimé ou désactivé depuis.
        await oublier();
        return null;
      }
      return Utilisateur.fromMap(comptes.first);
    } catch (_) {
      return null;
    }
  }

  static Future<void> oublier() async {
    try {
      final Database db = await _db();
      await db.delete('session_memorisee');
    } catch (_) {
      // Rien à effacer.
    }
  }
}
