import 'package:flutter_test/flutter_test.dart';

import 'package:projet/core/services/session_persistante.dart';

void main() {
  test('Connexion mémorisée valable seulement le jour même', () {
    final DateTime soir = DateTime(2026, 10, 25, 23, 59);
    final DateTime lendemain = DateTime(2026, 10, 26, 0, 1);
    final String jour = SessionPersistante.jour(DateTime(2026, 10, 25, 8));
    expect(jour, '2026-10-25');
    expect(SessionPersistante.estValide(jour, soir), isTrue);
    expect(SessionPersistante.estValide(jour, lendemain), isFalse);
  });
}
