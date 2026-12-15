/// Catégories d'antécédents du dossier médical.
enum TypeAntecedent { allergie, chronique, chirurgie, traitement }

extension TypeAntecedentInfos on TypeAntecedent {
  String get libelle {
    switch (this) {
      case TypeAntecedent.allergie:
        return 'Allergie';
      case TypeAntecedent.chronique:
        return 'Maladie chronique';
      case TypeAntecedent.chirurgie:
        return 'Chirurgie';
      case TypeAntecedent.traitement:
        return 'Traitement';
    }
  }

  String get libellePluriel {
    switch (this) {
      case TypeAntecedent.allergie:
        return 'Allergies';
      case TypeAntecedent.chronique:
        return 'Maladies chroniques';
      case TypeAntecedent.chirurgie:
        return 'Chirurgies';
      case TypeAntecedent.traitement:
        return 'Traitements';
    }
  }

  static TypeAntecedent depuisNom(String nom) {
    for (final TypeAntecedent t in TypeAntecedent.values) {
      if (t.name == nom) {
        return t;
      }
    }
    return TypeAntecedent.chronique;
  }
}

class Antecedent {
  const Antecedent({
    this.id,
    required this.patientId,
    required this.type,
    required this.libelle,
    this.codeCim10,
    this.date,
  });

  final int? id;
  final int patientId;
  final TypeAntecedent type;
  final String libelle;

  /// Code CIM-10 officiel (ex : I10), validé via l'API OMS.
  final String? codeCim10;

  /// Date du diagnostic / de l'intervention / du début du traitement.
  final DateTime? date;

  factory Antecedent.fromMap(Map<String, Object?> map) {
    final String? d = map['date'] as String?;
    return Antecedent(
      id: map['id'] as int?,
      patientId: map['patient_id'] as int,
      type: TypeAntecedentInfos.depuisNom(map['type'] as String),
      libelle: map['libelle'] as String,
      codeCim10: map['code_cim10'] as String?,
      date: d == null || d.isEmpty ? null : DateTime.parse(d),
    );
  }

  Map<String, Object?> toMap() {
    final DateTime? d = date;
    return {
      'patient_id': patientId,
      'type': type.name,
      'libelle': libelle,
      'code_cim10': codeCim10,
      'date': d?.toIso8601String().substring(0, 10),
    };
  }
}
