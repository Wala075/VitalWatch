import 'dart:async';

import '../core/services/session_persistante.dart';
import '../models/utilisateur.dart';

/// Session utilisateur globale.
/// À migrer vers Provider/Riverpod une fois le state management choisi.
class Session {
  Session._();

  static Utilisateur? utilisateur;

  static bool get estConnecte => utilisateur != null;

  /// Déconnexion : efface aussi la connexion mémorisée pour aujourd'hui.
  static void fermer() {
    utilisateur = null;
    unawaited(SessionPersistante.oublier());
  }
}
