import 'type_mesure.dart';

/// Seuils d'alerte personnalisés d'un patient.
class Seuil {
  const Seuil({
    this.id,
    required this.patientId,
    required this.poulsMin,
    required this.poulsMax,
    required this.tempMin,
    required this.tempMax,
    required this.spo2Min,
  });

  final int? id;
  final int patientId;
  final double poulsMin;
  final double poulsMax;
  final double tempMin;
  final double tempMax;
  final double spo2Min;

  /// Borne basse du type (null si non suivie).
  double? min(TypeMesure t) {
    switch (t) {
      case TypeMesure.pouls:
        return poulsMin;
      case TypeMesure.temperature:
        return tempMin;
      case TypeMesure.spo2:
        return spo2Min;
    }
  }

  /// Borne haute du type (null : pas de maximum pour la SpO2).
  double? max(TypeMesure t) {
    switch (t) {
      case TypeMesure.pouls:
        return poulsMax;
      case TypeMesure.temperature:
        return tempMax;
      case TypeMesure.spo2:
        return null;
    }
  }

  Seuil copyWith({int? id, int? patientId}) {
    return Seuil(
      id: id ?? this.id,
      patientId: patientId ?? this.patientId,
      poulsMin: poulsMin,
      poulsMax: poulsMax,
      tempMin: tempMin,
      tempMax: tempMax,
      spo2Min: spo2Min,
    );
  }

  factory Seuil.fromMap(Map<String, Object?> map) {
    return Seuil(
      id: map['id'] as int?,
      patientId: map['patient_id'] as int,
      poulsMin: (map['pouls_min'] as num).toDouble(),
      poulsMax: (map['pouls_max'] as num).toDouble(),
      tempMin: (map['temp_min'] as num).toDouble(),
      tempMax: (map['temp_max'] as num).toDouble(),
      spo2Min: (map['spo2_min'] as num).toDouble(),
    );
  }

  Map<String, Object?> toMap() {
    return {
      'patient_id': patientId,
      'pouls_min': poulsMin,
      'pouls_max': poulsMax,
      'temp_min': tempMin,
      'temp_max': tempMax,
      'spo2_min': spo2Min,
    };
  }
}
