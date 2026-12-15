/// Erreur métier du module 2, affichable telle quelle.
class MonitoringException implements Exception {
  const MonitoringException(this.message);

  final String message;

  @override
  String toString() => message;
}
