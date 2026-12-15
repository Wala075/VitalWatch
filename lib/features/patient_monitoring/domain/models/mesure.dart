import 'type_mesure.dart';

/// Mesure vitale enregistrée (déjà filtrée).
class Mesure {
  const Mesure({
    this.id,
    required this.patientId,
    required this.type,
    required this.valeur,
    required this.dateHeure,
  });

  final int? id;
  final int patientId;
  final TypeMesure type;
  final double valeur;
  final DateTime dateHeure;

  String get valeurFormatee => type.formater(valeur);

  Mesure copyWith({int? id}) {
    return Mesure(
      id: id ?? this.id,
      patientId: patientId,
      type: type,
      valeur: valeur,
      dateHeure: dateHeure,
    );
  }

  factory Mesure.fromMap(Map<String, Object?> map) {
    return Mesure(
      id: map['id'] as int?,
      patientId: map['patient_id'] as int,
      type: TypeMesureInfos.depuisNom(map['type'] as String),
      valeur: (map['valeur'] as num).toDouble(),
      dateHeure: DateTime.parse(map['date_heure'] as String),
    );
  }

  Map<String, Object?> toMap() {
    return {
      'patient_id': patientId,
      'type': type.name,
      'valeur': valeur,
      'date_heure': dateHeure.toIso8601String(),
    };
  }
}

/// Lecture brute reçue du capteur (avant filtrage).
class LectureBrute {
  const LectureBrute(this.type, this.valeur, this.dateHeure);

  final TypeMesure type;
  final double valeur;
  final DateTime dateHeure;
}
