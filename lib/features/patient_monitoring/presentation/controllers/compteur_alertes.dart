import 'package:flutter/foundation.dart';

import '../../../../shared_providers/session.dart';
import '../../data/alerte_repository.dart';
import '../../domain/acces_patients.dart';

/// Nombre d'alertes ouvertes du périmètre de l'utilisateur connecté
/// (pastille de l'onglet « Alertes » de la barre de navigation).
class CompteurAlertes extends ValueNotifier<int> {
  CompteurAlertes._() : super(0);

  static final CompteurAlertes instance = CompteurAlertes._();

  Future<void> rafraichir() async {
    try {
      final PerimetrePatients p = await AccesPatients.perimetre(Session.utilisateur);
      value = await AlerteRepository().compterOuvertesPerimetre(p);
    } catch (_) {
      value = 0;
    }
  }
}
