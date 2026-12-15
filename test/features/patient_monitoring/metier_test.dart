import 'package:flutter_test/flutter_test.dart';

import 'package:projet/features/patient_monitoring/data/capteurs/simulateur_source.dart';
import 'package:projet/features/patient_monitoring/data/capteurs/source_vitale.dart';
import 'package:projet/features/patient_monitoring/data/icd/cim10_catalogue.dart';
import 'package:projet/features/patient_monitoring/data/icd/icd_api_service.dart';
import 'package:projet/features/patient_monitoring/data/meteo/open_meteo_service.dart';
import 'package:projet/features/patient_monitoring/data/services/export_service.dart';
import 'package:projet/features/patient_monitoring/domain/acces_patients.dart';
import 'package:projet/features/patient_monitoring/domain/metier/agregation.dart';
import 'package:projet/features/patient_monitoring/domain/metier/risque_chaleur.dart';
import 'package:projet/features/patient_monitoring/domain/metier/classificateur.dart';
import 'package:projet/features/patient_monitoring/domain/metier/filtre_signal.dart';
import 'package:projet/features/patient_monitoring/domain/metier/score_risque.dart';
import 'package:projet/features/patient_monitoring/domain/metier/seuils_par_defaut.dart';
import 'package:projet/features/patient_monitoring/domain/models/alerte.dart';
import 'package:projet/features/patient_monitoring/domain/models/antecedent.dart';
import 'package:projet/features/patient_monitoring/domain/models/mesure.dart';
import 'package:projet/features/patient_monitoring/domain/models/meteo.dart';
import 'package:projet/features/patient_monitoring/domain/models/seuil.dart';
import 'package:projet/features/patient_monitoring/domain/models/type_mesure.dart';
import 'package:projet/features/patient_monitoring/domain/monitoring_manager.dart';
import 'package:projet/features/patient_monitoring/domain/monitoring_permissions.dart';
import 'package:projet/features/patient_monitoring/domain/passerelle_urgence.dart';
import 'package:projet/features/patient_monitoring/presentation/screens/fiche_urgence_screen.dart';
import 'package:projet/models/patient.dart';
import 'package:projet/models/utilisateur.dart';

const Seuil seuilAdulte = Seuil(
  patientId: 1,
  poulsMin: 50,
  poulsMax: 100,
  tempMin: 36,
  tempMax: 38,
  spo2Min: 94,
);

void main() {
  group('Filtrage du signal', () {
    test('rejette les valeurs hors bornes physiologiques', () {
      final FiltreSignal f = FiltreSignal();
      expect(f.ajouter(TypeMesure.pouls, 0).rejetee, isTrue);
      expect(f.ajouter(TypeMesure.spo2, 120).rejetee, isTrue);
      expect(f.ajouter(TypeMesure.temperature, 50).rejetee, isTrue);
    });

    test('moyenne glissante sur 5 valeurs', () {
      final FiltreSignal f = FiltreSignal(taille: 5);
      double? v;
      for (final double x in [70, 72, 74, 76, 78, 80]) {
        v = f.ajouter(TypeMesure.pouls, x).valeurLissee;
      }
      // Fenêtre = 72..80 -> moyenne 76
      expect(v, 76);
    });

    test('rejette un pic isolé puis suit un vrai changement de niveau', () {
      final FiltreSignal f = FiltreSignal(taille: 5, rejetsAvantReset: 3);
      for (final double x in [75, 76, 74, 75]) {
        f.ajouter(TypeMesure.pouls, x);
      }
      final ResultatFiltre pic = f.ajouter(TypeMesure.pouls, 150);
      expect(pic.rejetee, isTrue);
      expect(f.ajouter(TypeMesure.pouls, 76).rejetee, isFalse);

      // 3 valeurs élevées consécutives = changement réel (tachycardie).
      expect(f.ajouter(TypeMesure.pouls, 130).rejetee, isTrue);
      expect(f.ajouter(TypeMesure.pouls, 132).rejetee, isTrue);
      final ResultatFiltre r = f.ajouter(TypeMesure.pouls, 131);
      expect(r.rejetee, isFalse);
      expect(r.valeurLissee, closeTo(131, 0.01));
    });

    test('médiane', () {
      expect(FiltreSignal.mediane([3, 1, 2]), 2);
      expect(FiltreSignal.mediane([4, 1, 2, 3]), 2.5);
    });
  });

  group('Classement Normal / Attention / Urgence', () {
    test('pouls', () {
      expect(Classificateur.classer(TypeMesure.pouls, 75, seuilAdulte), NiveauAlerte.normal);
      expect(Classificateur.classer(TypeMesure.pouls, 110, seuilAdulte), NiveauAlerte.attention);
      expect(Classificateur.classer(TypeMesure.pouls, 125, seuilAdulte), NiveauAlerte.urgence);
      expect(Classificateur.classer(TypeMesure.pouls, 45, seuilAdulte), NiveauAlerte.attention);
      expect(Classificateur.classer(TypeMesure.pouls, 38, seuilAdulte), NiveauAlerte.urgence);
    });

    test('température', () {
      expect(Classificateur.classer(TypeMesure.temperature, 37.2, seuilAdulte), NiveauAlerte.normal);
      expect(Classificateur.classer(TypeMesure.temperature, 38.6, seuilAdulte), NiveauAlerte.attention);
      expect(Classificateur.classer(TypeMesure.temperature, 39.8, seuilAdulte), NiveauAlerte.urgence);
    });

    test('SpO2 (pas de maximum)', () {
      expect(Classificateur.classer(TypeMesure.spo2, 100, seuilAdulte), NiveauAlerte.normal);
      expect(Classificateur.classer(TypeMesure.spo2, 92, seuilAdulte), NiveauAlerte.attention);
      expect(Classificateur.classer(TypeMesure.spo2, 88, seuilAdulte), NiveauAlerte.urgence);
    });

    test('valeur critique absolue = urgence même avec seuils larges', () {
      const Seuil large = Seuil(
        patientId: 1, poulsMin: 30, poulsMax: 220, tempMin: 34, tempMax: 41, spo2Min: 80,
      );
      expect(Classificateur.classer(TypeMesure.spo2, 82, large), NiveauAlerte.urgence);
    });
  });

  group('Seuils par défaut', () {
    test('selon l\'âge', () {
      expect(SeuilsParDefaut.proposer(patientId: 1, age: 4).seuil.poulsMax, 140);
      expect(SeuilsParDefaut.proposer(patientId: 1, age: 35).seuil.poulsMin, 50);
      expect(SeuilsParDefaut.proposer(patientId: 1, age: 70).seuil.poulsMax, 110);
    });

    test('BPCO : SpO2 min 88 %', () {
      final SeuilPropose p = SeuilsParDefaut.proposer(
        patientId: 1,
        age: 68,
        antecedents: const [
          Antecedent(patientId: 1, type: TypeAntecedent.chronique, libelle: 'BPCO', codeCim10: 'J44.9'),
        ],
      );
      expect(p.seuil.spo2Min, 88);
      expect(p.justifications.length, greaterThan(1));
    });

    test('bêtabloquant + fibrillation auriculaire', () {
      final SeuilPropose p = SeuilsParDefaut.proposer(
        patientId: 2,
        age: 50,
        antecedents: const [
          Antecedent(patientId: 2, type: TypeAntecedent.chronique, libelle: 'FA', codeCim10: 'I48.9'),
          Antecedent(patientId: 2, type: TypeAntecedent.traitement, libelle: 'Bisoprolol 5 mg'),
        ],
      );
      expect(p.seuil.poulsMin, 45);
      expect(p.seuil.poulsMax, 110);
    });

    test('les allergies ne modifient pas les seuils', () {
      final SeuilPropose p = SeuilsParDefaut.proposer(
        patientId: 1,
        age: 30,
        antecedents: const [
          Antecedent(patientId: 1, type: TypeAntecedent.allergie, libelle: 'Pénicilline', codeCim10: 'J44'),
        ],
      );
      expect(p.seuil.spo2Min, 94);
    });

    test('les seuils proposés sont toujours valides', () {
      for (final int age in [0, 2, 5, 10, 15, 40, 80]) {
        final Seuil s = SeuilsParDefaut.proposer(patientId: 1, age: age).seuil;
        expect(MonitoringManager.validerSeuil(s), isNull, reason: 'âge $age');
      }
    });

    test('insuffisance cardiaque + FA : la limite la plus protectrice (100) gagne', () {
      const Antecedent ic = Antecedent(
          patientId: 1, type: TypeAntecedent.chronique, libelle: 'IC', codeCim10: 'I50.9');
      const Antecedent fa = Antecedent(
          patientId: 1, type: TypeAntecedent.chronique, libelle: 'FA', codeCim10: 'I48.9');
      final SeuilPropose a = SeuilsParDefaut.proposer(patientId: 1, age: 50, antecedents: const [ic, fa]);
      final SeuilPropose b = SeuilsParDefaut.proposer(patientId: 1, age: 50, antecedents: const [fa, ic]);
      expect(a.seuil.poulsMax, 100);
      // L'ordre des antécédents dans le dossier ne change rien.
      expect(b.seuil.poulsMax, a.seuil.poulsMax);
      expect(a.justifications.last, contains('plus protectrice'));
    });

    test('cardiopathie ischémique + grossesse : 90 bpm retenu', () {
      final SeuilPropose p = SeuilsParDefaut.proposer(
        patientId: 1,
        age: 32,
        antecedents: const [
          Antecedent(patientId: 1, type: TypeAntecedent.chronique, libelle: 'Grossesse', codeCim10: 'O24.4'),
          Antecedent(patientId: 1, type: TypeAntecedent.chronique, libelle: 'Angor', codeCim10: 'I20.9'),
        ],
      );
      expect(p.seuil.poulsMax, 90);
    });

    test('combinaison extrême : seuils toujours cohérents', () {
      final SeuilPropose p = SeuilsParDefaut.proposer(
        patientId: 1,
        age: 0,
        antecedents: const [
          Antecedent(patientId: 1, type: TypeAntecedent.chronique, libelle: 'Cardiopathie', codeCim10: 'I25.9'),
        ],
      );
      expect(MonitoringManager.validerSeuil(p.seuil), isNull);
    });
  });

  group('Contrôles métier', () {
    test('validation des seuils', () {
      const Seuil inverse = Seuil(
        patientId: 1, poulsMin: 100, poulsMax: 60, tempMin: 36, tempMax: 38, spo2Min: 94,
      );
      expect(MonitoringManager.validerSeuil(inverse), isNotNull);
      expect(MonitoringManager.validerSeuil(seuilAdulte), isNull);
    });

    test('identifiant BLE', () {
      expect(MonitoringManager.identifiantBleValide('A4:CF:12:8B:3E:01'), isTrue);
      expect(MonitoringManager.identifiantBleValide('A4CF128B3E01'), isFalse);
      expect(
        MonitoringManager.identifiantBleValide('3F2504E0-4F89-11D3-9A0C-0305E82C3301'),
        isTrue,
      );
    });

    test('format CIM-10', () {
      expect(IcdApiService.codeValide('I10'), isTrue);
      expect(IcdApiService.codeValide('e11.9'), isTrue);
      expect(IcdApiService.codeValide('Z88.0'), isTrue);
      expect(IcdApiService.codeValide('110'), isFalse);
      expect(IcdApiService.codeValide('I1'), isFalse);
    });

    test('catalogue CIM-10 : recherche sans accents et par code', () {
      expect(Cim10Catalogue.rechercher('penicilline').first.code, 'Z88.0');
      expect(Cim10Catalogue.rechercher('J45').first.code, 'J45.9');
      expect(Cim10Catalogue.rechercher('diabete').length, greaterThanOrEqualTo(2));
    });

    test('catalogue CIM-10 : plusieurs mots et filtre par catégorie', () {
      expect(Cim10Catalogue.rechercher('diabete type 2').first.code, 'E11.9');
      expect(Cim10Catalogue.categorie('Z88.0'), TypeAntecedent.allergie);
      expect(Cim10Catalogue.categorie('Z95.5'), TypeAntecedent.chirurgie);
      expect(Cim10Catalogue.categorie('E11.9'), TypeAntecedent.chronique);
      final List<Cim10Entree> allergies =
          Cim10Catalogue.rechercher('', type: TypeAntecedent.allergie);
      expect(allergies, isNotEmpty);
      for (final Cim10Entree e in allergies) {
        expect(Cim10Catalogue.categorie(e.code), TypeAntecedent.allergie, reason: e.code);
      }
      // Un diabète n'est pas proposé dans la catégorie « Allergie ».
      expect(Cim10Catalogue.rechercher('diabete', type: TypeAntecedent.allergie), isEmpty);
    });
  });

  group('Score de risque (NEWS2)', () {
    test('patient stable = faible', () {
      final ScoreRisque s = CalculScoreRisque.calculer(
        dernieres: {TypeMesure.pouls: 72, TypeMesure.spo2: 98, TypeMesure.temperature: 36.8},
        age: 30,
      );
      expect(s.niveau, NiveauRisque.faible);
      expect(s.valeur, lessThan(30));
    });

    test('un paramètre à 3 points = élevé', () {
      final ScoreRisque s = CalculScoreRisque.calculer(
        dernieres: {TypeMesure.pouls: 72, TypeMesure.spo2: 89, TypeMesure.temperature: 36.8},
        age: 30,
      );
      expect(s.niveau, NiveauRisque.eleve);
      expect(s.valeur, greaterThanOrEqualTo(60));
    });

    test('terrain + alertes = modéré', () {
      final ScoreRisque s = CalculScoreRisque.calculer(
        dernieres: {TypeMesure.pouls: 95, TypeMesure.spo2: 96, TypeMesure.temperature: 37},
        age: 70,
        antecedents: const [
          Antecedent(patientId: 1, type: TypeAntecedent.chronique, libelle: 'HTA', codeCim10: 'I10'),
        ],
      );
      expect(s.niveau, NiveauRisque.modere);
    });

    test('échelle BPCO : SpO2 89 % ne compte pas', () {
      expect(CalculScoreRisque.pointsSpo2(89, echelle2: true), 0);
      expect(CalculScoreRisque.pointsSpo2(89), 3);
    });

    test('alerte urgence ouverte = élevé', () {
      final ScoreRisque s = CalculScoreRisque.calculer(
        dernieres: const {},
        age: 30,
        alertesRecentes: [
          Alerte(
            patientId: 1,
            niveau: NiveauAlerte.urgence,
            dateHeure: DateTime.now(),
            motif: MotifAlerte.seuil,
          ),
        ],
      );
      expect(s.niveau, NiveauRisque.eleve);
    });

    test('100 seulement au maximum atteignable (18 points)', () {
      final List<Antecedent> chroniques = const [
        Antecedent(patientId: 1, type: TypeAntecedent.chronique, libelle: 'HTA', codeCim10: 'I10'),
        Antecedent(patientId: 1, type: TypeAntecedent.chronique, libelle: 'Diabète', codeCim10: 'E11.9'),
        Antecedent(patientId: 1, type: TypeAntecedent.chronique, libelle: 'Rein', codeCim10: 'N18.3'),
      ];
      final List<Alerte> urgences = [
        Alerte(patientId: 1, niveau: NiveauAlerte.urgence, dateHeure: DateTime.now()),
        Alerte(patientId: 1, niveau: NiveauAlerte.urgence, dateHeure: DateTime.now()),
      ];
      const Map<TypeMesure, double> critiques = {
        TypeMesure.pouls: 30,
        TypeMesure.spo2: 80,
        TypeMesure.temperature: 34,
      };
      expect(CalculScoreRisque.totalMax, 18);
      final ScoreRisque max = CalculScoreRisque.calculer(
        dernieres: critiques,
        age: 70,
        antecedents: chroniques,
        alertesRecentes: urgences,
        pointsChaleur: 2,
      );
      expect(max.valeur, 100);
      final ScoreRisque sansChaleur = CalculScoreRisque.calculer(
        dernieres: critiques,
        age: 70,
        antecedents: chroniques,
        alertesRecentes: urgences,
      );
      expect(sansChaleur.valeur, 89); // 16 / 18
    });
  });

  group('Courbes jour / semaine / mois', () {
    test('regroupement par tranche avec min / moyenne / max', () {
      final DateTime debut = DateTime(2026, 1, 1);
      final List<Mesure> m = [
        Mesure(patientId: 1, type: TypeMesure.pouls, valeur: 60, dateHeure: debut.add(const Duration(minutes: 5))),
        Mesure(patientId: 1, type: TypeMesure.pouls, valeur: 80, dateHeure: debut.add(const Duration(minutes: 20))),
        Mesure(patientId: 1, type: TypeMesure.pouls, valeur: 90, dateHeure: debut.add(const Duration(minutes: 45))),
      ];
      final List<PointCourbe> p = Agregation.regrouper(
        m,
        debut: debut,
        fin: debut.add(const Duration(hours: 1)),
        pas: const Duration(minutes: 30),
      );
      expect(p.length, 2);
      expect(p.first.moyenne, 70);
      expect(p.first.min, 60);
      expect(p.first.max, 80);
      expect(p.last.nb, 1);
    });
  });

  group('Frontières avec les autres modules', () {
    test('branche seule : pas de montre ni de module 3 branchés', () async {
      expect(SourcesVitales.montreDisponible, isFalse);
      expect(PasserelleUrgence.instance.disponible, isFalse);
      expect(
        await PasserelleUrgence.instance.transmettreUrgence(
          patientId: 1,
          alerteId: 1,
          critique: true,
        ),
        isFalse,
      );
    });

    test('le module 3 peut brancher sa montre sans changer le module 2', () {
      SourcesVitales.fabriqueMontre = (_) => SimulateurSource();
      expect(SourcesVitales.montreDisponible, isTrue);
      SourcesVitales.fabriqueMontre = null;
      expect(SourcesVitales.montreDisponible, isFalse);
    });
  });

  group("Contrôle d'accès (périmètre des patients)", () {
    Patient patient(int id, {int? medecinId, int? serviceId}) => Patient(
          id: id,
          nom: 'N$id',
          prenom: 'P$id',
          cin: '0000000$id',
          dateNaissance: DateTime(1990),
          sexe: 'M',
          telephone: '+21620000000',
          medecinId: medecinId,
          serviceId: serviceId,
        );

    final Patient sarra = patient(1, medecinId: 1, serviceId: 1);
    final Patient youssef = patient(2, medecinId: 2, serviceId: 1);
    final Patient ines = patient(3, medecinId: 4, serviceId: 3);

    test('admin / infirmier / ambulancier : tous les patients', () {
      const PerimetrePatients p = PerimetrePatients.tous();
      expect(p.autorise(sarra) && p.autorise(youssef) && p.autorise(ines), isTrue);
    });

    test('médecin : ses patients + son service, pas les autres', () {
      const PerimetrePatients p = PerimetrePatients.medecin(1, 1);
      expect(p.autorise(sarra), isTrue); // son patient
      expect(p.autorise(youssef), isTrue); // même service (cardiologie)
      expect(p.autorise(ines), isFalse); // pédiatrie, autre médecin
      expect(p.clauseSql(seulementMiens: true).sql, 'p.medecin_id = ?');
    });

    test('patient : uniquement son dossier', () {
      const PerimetrePatients p = PerimetrePatients.patient(1);
      expect(p.autorise(sarra), isTrue);
      expect(p.autorise(youssef), isFalse);
      expect(p.clauseSql().args, [1]);
    });

    test('compte non relié : aucun patient', () {
      const PerimetrePatients p = PerimetrePatients.aucun();
      expect(p.vide, isTrue);
      expect(p.autorise(sarra), isFalse);
      expect(p.clauseSql().sql, '1 = 0');
    });

    test('droits par rôle', () {
      expect(Role.patient.gererSeuils, isFalse);
      expect(Role.medecin.gererSeuils, isTrue);
      expect(Role.infirmier.gererSeuils, isFalse);
      expect(Role.patient.saisirMesures, isTrue);
      expect(Role.patient.supprimerMesures, isFalse);
      expect(Role.patient.gererDossier, isFalse);
      expect(Role.ambulancier.gererDossier, isFalse);
      expect(Role.ambulancier.gererCapteurs, isFalse);
      expect(Role.admin.traiterAlertes, isTrue);
      expect(Role.patient.traiterAlertes, isFalse);
    });
  });

  group("Fiche d'urgence (QR)", () {
    test('tout le dossier utile, sans numéro de téléphone ni date complète', () {
      final Patient p = Patient(
        id: 2,
        nom: 'Hammami',
        prenom: 'Youssef',
        cin: '11223344',
        dateNaissance: DateTime(1975, 11, 2),
        sexe: 'M',
        telephone: '+21697456123',
        groupeSanguin: 'O+',
        contactUrgenceNom: 'Amel Hammami',
        contactUrgenceTel: '+21698111222',
      );
      final String qr = FicheUrgence.texte(p, const [
        Antecedent(patientId: 2, type: TypeAntecedent.allergie, libelle: "Allergie à l'iode", codeCim10: 'Z88.8'),
        Antecedent(patientId: 2, type: TypeAntecedent.chronique, libelle: 'Diabète de type 2', codeCim10: 'E11.9'),
        Antecedent(patientId: 2, type: TypeAntecedent.traitement, libelle: 'Bisoprolol 5 mg'),
        Antecedent(patientId: 2, type: TypeAntecedent.chirurgie, libelle: 'Stent coronaire', codeCim10: 'Z95.5'),
      ], le: DateTime(2026, 10, 22));
      expect(qr, contains("ALLERGIES : Allergie à l'iode (Z88.8)"));
      expect(qr, contains('Diabète de type 2 (E11.9)'));
      expect(qr, contains('Bisoprolol 5 mg'));
      expect(qr, contains('Stent coronaire (Z95.5)'));
      expect(qr, contains("Contact d'urgence : Amel Hammami"));
      expect(qr, contains('octobre 2026'));
      expect(qr.contains('216'), isFalse);
      expect(qr.contains('98111222'), isFalse);
      expect(RegExp(r'\d{2}/\d{2}/\d{4}').hasMatch(qr), isFalse);
    });
  });

  group('Export', () {
    test('CSV avec classement', () {
      final String csv = ExportService.genererCsv([
        Mesure(patientId: 1, type: TypeMesure.spo2, valeur: 92, dateHeure: DateTime(2026, 1, 1, 8)),
      ], seuilAdulte);
      final List<String> lignes = csv.trim().split('\n');
      expect(lignes.first, 'date_heure;type;valeur;unite;classement');
      expect(lignes[1], contains('SpO2;92;%;Attention'));
    });
  });

  group('API Open-Meteo + métier chaleur', () {
    Meteo meteo(double ressentie) => Meteo(
          lieu: Lieu.parDefaut,
          temperature: ressentie - 2,
          ressentie: ressentie,
          humidite: 50,
          jours: const [],
          miseAJour: DateTime(2026, 7, 15),
        );

    test('lecture du JSON Open-Meteo (géocodage + prévision)', () {
      final Lieu? l = OpenMeteoService.lireLieu({
        'results': [
          {'name': 'Sousse', 'latitude': 35.82, 'longitude': 10.63, 'country': 'Tunisie'},
        ],
      });
      expect(l?.nom, 'Sousse');
      expect(OpenMeteoService.lireLieu({'generationtime_ms': 0.5}), isNull);

      final Meteo m = OpenMeteoService.lireMeteo({
        'current': {
          'temperature_2m': 36.4,
          'apparent_temperature': 39.1,
          'relative_humidity_2m': 40,
        },
        'daily': {
          'time': ['2026-07-15', '2026-07-16', '2026-07-17'],
          'temperature_2m_max': [37.0, 41.2, 35.0],
          'apparent_temperature_max': [39.5, 43.0, 36.0],
        },
      }, Lieu.parDefaut);
      expect(m.temperature, 36.4);
      expect(m.jours.length, 3);
      expect(m.ressentieMaxPrevue, 43.0);
    });

    test('niveaux de chaleur', () {
      expect(EvaluationChaleur.niveau(28), NiveauChaleur.aucun);
      expect(EvaluationChaleur.niveau(34), NiveauChaleur.vigilance);
      expect(EvaluationChaleur.niveau(39), NiveauChaleur.canicule);
      expect(EvaluationChaleur.niveau(43), NiveauChaleur.extreme);
    });

    test('canicule : patient fragile = 2 points + seuil de fièvre abaissé', () {
      final RisqueChaleur r = EvaluationChaleur.evaluer(
        meteo: meteo(40),
        age: 72,
        antecedents: const [
          Antecedent(patientId: 1, type: TypeAntecedent.chronique, libelle: 'HTA', codeCim10: 'I10'),
        ],
      );
      expect(r.points, 2);
      expect(r.vulnerabilites.length, 2);
      expect(r.ajuster(seuilAdulte).tempMax, 37.8);
    });

    test('canicule : patient non fragile = 1 point, seuils inchangés', () {
      final RisqueChaleur r = EvaluationChaleur.evaluer(meteo: meteo(40), age: 30);
      expect(r.points, 1);
      expect(r.ajuster(seuilAdulte).tempMax, 38);
    });

    test('la chaleur entre dans le score de risque', () {
      final ScoreRisque sans = CalculScoreRisque.calculer(
        dernieres: {TypeMesure.pouls: 72},
        age: 70,
      );
      final ScoreRisque avec = CalculScoreRisque.calculer(
        dernieres: {TypeMesure.pouls: 72},
        age: 70,
        pointsChaleur: 2,
      );
      expect(avec.valeur, greaterThan(sans.valeur));
      expect(avec.niveau, NiveauRisque.modere);
    });
  });

  group('Traitements (sans API médicament : rôle du module Ordonnances)', () {
    test('bêtabloquant reconnu dans le libellé, avec ou sans accents', () {
      for (final String libelle in ['Métoprolol 50 mg', 'BÊTABLOQUANT', 'Bisoprolol 5 mg (bêtabloquant)']) {
        final SeuilPropose p = SeuilsParDefaut.proposer(
          patientId: 2,
          age: 50,
          antecedents: [
            Antecedent(patientId: 2, type: TypeAntecedent.traitement, libelle: libelle),
          ],
        );
        expect(p.seuil.poulsMin, 45, reason: libelle);
      }
    });

    test("une allergie au bisoprolol n'est pas un traitement bêtabloquant", () {
      final SeuilPropose p = SeuilsParDefaut.proposer(
        patientId: 2,
        age: 50,
        antecedents: const [
          Antecedent(patientId: 2, type: TypeAntecedent.allergie, libelle: 'Allergie au bisoprolol'),
        ],
      );
      expect(p.seuil.poulsMin, 50);
    });

    test('diurétique : patient fragile à la chaleur', () {
      final List<String> v = EvaluationChaleur.vulnerabilites(40, const [
        Antecedent(patientId: 1, type: TypeAntecedent.traitement, libelle: 'Furosémide 40 mg'),
      ]);
      expect(v, contains('Traitement diurétique'));
    });
  });
}
