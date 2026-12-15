/// Montre connectée (Mibro C2) associée à un patient.
/// La connexion Bluetooth elle-même est gérée par le module 3 (Ambulances) :
/// le module 2 enregistre seulement quelle montre appartient à quel patient.
class Dispositif {
  const Dispositif({
    this.id,
    required this.patientId,
    required this.identifiantBle,
    this.batterie,
    this.dernierSync,
  });

  /// En dessous : alerte batterie faible.
  static const int seuilBatterieFaible = 20;

  final int? id;
  final int patientId;

  /// Adresse MAC (Android) ou UUID (iOS) du périphérique.
  final String identifiantBle;

  /// Niveau de batterie en % (null si jamais synchronisé).
  final int? batterie;
  final DateTime? dernierSync;

  bool get batterieFaible {
    final int? b = batterie;
    return b != null && b < seuilBatterieFaible;
  }

  Dispositif copyWith({int? id, int? batterie, DateTime? dernierSync}) {
    return Dispositif(
      id: id ?? this.id,
      patientId: patientId,
      identifiantBle: identifiantBle,
      batterie: batterie ?? this.batterie,
      dernierSync: dernierSync ?? this.dernierSync,
    );
  }

  factory Dispositif.fromMap(Map<String, Object?> map) {
    final String? s = map['dernier_sync'] as String?;
    return Dispositif(
      id: map['id'] as int?,
      patientId: map['patient_id'] as int,
      identifiantBle: map['identifiant_ble'] as String,
      batterie: map['batterie'] as int?,
      dernierSync: s == null ? null : DateTime.parse(s),
    );
  }

  Map<String, Object?> toMap() {
    return {
      'patient_id': patientId,
      'identifiant_ble': identifiantBle,
      'batterie': batterie,
      'dernier_sync': dernierSync?.toIso8601String(),
    };
  }
}
