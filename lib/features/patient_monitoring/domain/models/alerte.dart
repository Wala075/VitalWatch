import 'type_mesure.dart';

/// Classement d'une mesure.
enum NiveauAlerte { normal, attention, urgence }

extension NiveauAlerteInfos on NiveauAlerte {
  String get libelle {
    switch (this) {
      case NiveauAlerte.normal:
        return 'Normal';
      case NiveauAlerte.attention:
        return 'Attention';
      case NiveauAlerte.urgence:
        return 'Urgence';
    }
  }

  int get gravite => index;

  static NiveauAlerte depuisNom(String nom) {
    for (final NiveauAlerte n in NiveauAlerte.values) {
      if (n.name == nom) {
        return n;
      }
    }
    return NiveauAlerte.attention;
  }
}

/// Cycle de vie d'une alerte.
enum StatutAlerte { nouvelle, vue, traitee }

extension StatutAlerteInfos on StatutAlerte {
  String get libelle {
    switch (this) {
      case StatutAlerte.nouvelle:
        return 'Nouvelle';
      case StatutAlerte.vue:
        return 'Prise en compte';
      case StatutAlerte.traitee:
        return 'Traitée';
    }
  }

  static StatutAlerte depuisNom(String nom) {
    for (final StatutAlerte s in StatutAlerte.values) {
      if (s.name == nom) {
        return s;
      }
    }
    return StatutAlerte.nouvelle;
  }
}

/// Origine de l'alerte (le SOS du patient est géré par le module 3).
enum MotifAlerte { seuil, batterie }

extension MotifAlerteInfos on MotifAlerte {
  String get libelle {
    switch (this) {
      case MotifAlerte.seuil:
        return 'Seuil dépassé';
      case MotifAlerte.batterie:
        return 'Batterie faible';
    }
  }

  static MotifAlerte depuisNom(String? nom) {
    for (final MotifAlerte m in MotifAlerte.values) {
      if (m.name == nom) {
        return m;
      }
    }
    return MotifAlerte.seuil;
  }
}

class Alerte {
  const Alerte({
    this.id,
    required this.patientId,
    this.mesureId,
    required this.niveau,
    this.statut = StatutAlerte.nouvelle,
    required this.dateHeure,
    this.motif = MotifAlerte.seuil,
    this.majPar,
    this.dateMaj,
  });

  final int? id;
  final int patientId;

  /// Mesure à l'origine de l'alerte (null pour une alerte batterie).
  final int? mesureId;
  final NiveauAlerte niveau;
  final StatutAlerte statut;
  final DateTime dateHeure;
  final MotifAlerte motif;

  /// Traçabilité : soignant qui a pris en compte / traité l'alerte en dernier,
  /// et quand (null tant que l'alerte est nouvelle).
  final String? majPar;
  final DateTime? dateMaj;

  bool get estOuverte => statut != StatutAlerte.traitee;

  factory Alerte.fromMap(Map<String, Object?> map) {
    return Alerte(
      id: map['id'] as int?,
      patientId: map['patient_id'] as int,
      mesureId: map['mesure_id'] as int?,
      niveau: NiveauAlerteInfos.depuisNom(map['niveau'] as String),
      statut: StatutAlerteInfos.depuisNom(map['statut'] as String),
      dateHeure: DateTime.parse(map['date_heure'] as String),
      motif: MotifAlerteInfos.depuisNom(map['motif'] as String?),
      majPar: map['maj_par'] as String?,
      dateMaj: map['date_maj'] == null ? null : DateTime.parse(map['date_maj'] as String),
    );
  }

  Map<String, Object?> toMap() {
    return {
      'patient_id': patientId,
      'mesure_id': mesureId,
      'niveau': niveau.name,
      'statut': statut.name,
      'date_heure': dateHeure.toIso8601String(),
      'motif': motif.name,
      'maj_par': majPar,
      'date_maj': dateMaj?.toIso8601String(),
    };
  }
}

/// Alerte enrichie avec sa mesure et le nom du patient (affichage).
class AlerteDetail {
  const AlerteDetail({
    required this.alerte,
    this.type,
    this.valeur,
    this.patientNom,
  });

  final Alerte alerte;
  final TypeMesure? type;
  final double? valeur;
  final String? patientNom;

  String get description {
    final TypeMesure? t = type;
    final double? v = valeur;
    if (alerte.motif == MotifAlerte.seuil && t != null && v != null) {
      return '${t.libelle} : ${t.formater(v)}';
    }
    return alerte.motif.libelle;
  }
}
