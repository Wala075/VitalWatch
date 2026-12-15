# Module 2 — Patients & Suivi vital

Branche : `feature/suivi-patients` · Dossier : `lib/features/patient_monitoring/`

Le module tient le **dossier médical** du patient (antécédents codés CIM-10) et
**surveille ses constantes** (pouls, SpO₂, température) : seuils personnalisés,
classement Normal / Attention / Urgence, alertes, score de risque, courbes et export.

## 1. Frontières avec les autres modules (aucun doublon)

| Besoin | Module responsable | Ce que fait le module 2 |
|---|---|---|
| Créer un patient, un médecin, un compte | 1. Services & Personnel | lit la table `patients` (jamais d'écriture) |
| Dossier médical, seuils, mesures, alertes cliniques, score de risque | **2. Patients & Suivi vital** | tout |
| Connexion Bluetooth à la montre Mibro C2 | 3. Ambulances | reçoit les relevés via `SourcesVitales` (à la fusion) |
| SOS, appel à l'aide vocal, envoi d'une ambulance | 3. Ambulances | transmet ses alertes Urgence via `PasserelleUrgence` |
| Prescriptions, analyse des médicaments | 5. Ordonnances | note seulement le traitement au long cours (pour adapter les seuils) |

Règle : **le module 2 détecte, le module 3 intervient, le module 5 prescrit.**

## 2. APIs

### Les 2 APIs obligatoires du module (utilisées par aucun autre module)

| API | Appel | Métier avancé qu'elle alimente | Fichier |
|---|---|---|---|
| **WHO ICD-API** (CIM-10, OMS) | OAuth2 client credentials → `GET https://id.who.int/icd/release/10/2019/{code}` (fr, repli en) | code de diagnostic vérifié → seuils adaptés à la pathologie + points « terrain » du score | `data/icd/icd_api_service.dart` |
| **Open-Meteo** (gratuite, sans clé) | `GET geocoding-api.open-meteo.com/v1/search` puis `GET api.open-meteo.com/v1/forecast` | température ressentie × fragilité du patient → risque chaleur (score + seuil de fièvre 37,8 °C) | `data/meteo/open_meteo_service.dart` |

* ICD-API : jeton mis en cache jusqu'à expiration. L'OMS n'a pas de recherche texte en
  CIM-10 : l'autocomplétion utilise un catalogue embarqué (78 codes), puis le code choisi
  est vérifié en ligne. Clés : copier `assets/config/icd_api.example.json` en
  `assets/config/icd_api.json` (compte gratuit sur https://icd.who.int/icdapi). Sans clés
  ou hors ligne : catalogue local. Pour une version publiée, préférer
  `--dart-define=ICD_CLIENT_ID=… --dart-define=ICD_CLIENT_SECRET=…` (déjà pris en charge).
* Formulaire d'antécédent : la catégorie choisie (allergie, maladie chronique, chirurgie,
  traitement) filtre les codes proposés et adapte les champs ; un traitement n'a pas de code
  CIM-10. Sans clés, le code est marqué « Catalogue local » (pas d'erreur).
* Open-Meteo : ville = champ « adresse » du patient (Sousse par défaut), cache 30 min.
  Hors ligne : carte « Météo indisponible », le score est calculé sans la chaleur.

### APIs du projet (branches poussées, vérifié le 22/10/2026)

| Module | APIs |
|---|---|
| 1. Services & Personnel | EmailJS |
| 2. Patients & Suivi vital | WHO ICD-API, Open-Meteo |
| 3. Ambulances & Interventions | OSRM, Nominatim, tuiles OpenStreetMap, GPS, Bluetooth (montre Mibro), reconnaissance vocale |
| 4. Rendez-vous, 5. Ordonnances | branches pas encore poussées : ne pas reprendre WHO ICD-API ni Open-Meteo |

Retirés du module 2 le 22/10/2026 pour éviter les doublons : la lecture Bluetooth de la
montre (déjà faite par le module 3, avec le vrai protocole Mibro), le SOS (module 3) et
openFDA / analyse des médicaments (domaine du module 5).

### Services du téléphone (pas des APIs web)

Notifications locales (`flutter_local_notifications`), courbes (`fl_chart`), export
CSV / PDF (`pdf`, `share_plus`), QR code (`qr_flutter`), appel du contact d'urgence
(`url_launcher`).

## 3. Entités (SQLite, créées au 1er accès par `MonitoringDatabase`)

| Table | Champs |
|---|---|
| `antecedents` | id, patient_id, type (allergie/chronique/chirurgie/traitement), libelle, code_cim10, date |
| `dispositifs` | id, patient_id, identifiant_ble (unique), batterie, dernier_sync |
| `seuils` | id, patient_id (unique), pouls_min, pouls_max, temp_min, temp_max, spo2_min |
| `mesures` | id, patient_id, type (pouls/temperature/spo2), valeur, date_heure |
| `alertes` | id, patient_id, mesure_id, niveau, statut (nouvelle/vue/traitee), date_heure, motif (seuil/batterie), maj_par, date_maj |

Clés étrangères `ON DELETE CASCADE` vers `patients` : supprimer un patient (module 1)
supprime son dossier. Les tables sont créées par le module lui-même (`app_database.dart`
n'est pas modifié). Migration automatique des bases existantes (colonnes `maj_par`,
`date_maj`). Mesures de plus de 365 jours purgées au démarrage.

## 4. Métiers avancés (`domain/`)

| Règle | Détail | Fichier |
|---|---|---|
| Filtrage du signal | bornes physiologiques, rejet des pics (écart à la médiane), moyenne glissante sur 5, reset après 3 rejets (vrai changement) | `metier/filtre_signal.dart` |
| Classement | Normal / Attention (hors seuil) / Urgence (marge critique ou valeur critique absolue) | `metier/classificateur.dart` |
| Enregistrement et anti-doublon | 1 mesure / 15 s par grandeur en direct, sauf aggravation ; pas de nouvelle alerte identique pendant 10 min sauf Attention → Urgence | `presentation/controllers/suivi_direct_controller.dart`, `monitoring_manager.dart` |
| Seuils proposés | 7 tranches d'âge puis pathologies CIM-10 et traitements ; règles qui élargissent d'abord, règles qui restreignent ensuite : la plus protectrice gagne, quel que soit l'ordre du dossier | `metier/seuils_par_defaut.dart` |
| Score de risque 0–100 | adapté du NEWS2 (pouls, SpO₂, température avec les barèmes NEWS2, échelle 2 pour la BPCO) + âge + maladies chroniques + alertes 24 h + chaleur ; 18 points = 100 | `metier/score_risque.dart` |
| Risque chaleur | ressentie max 3 jours × fragilité (âge, cœur, BPCO, diabète, rein, diurétique) → 0 à 2 points, seuil de fièvre abaissé | `metier/risque_chaleur.dart` |
| Courbes | jour (30 min) / semaine (4 h) / mois (1 j) avec min–moy–max | `metier/agregation.dart` |
| Batterie de la montre | < 20 % : une seule alerte, close automatiquement après recharge | `monitoring_manager.dart` |
| Traçabilité des alertes | qui a pris en compte / traité l'alerte, et quand | `monitoring_manager.dart`, `alerte_repository.dart` |
| Fiche d'urgence QR | groupe sanguin, allergies, maladies, traitements, chirurgies, nom du contact — lisible hors ligne par l'appareil photo ; sans numéro ni date complète (sinon le téléphone ne propose que « Appeler ») ; le patient la montre aux secours, le personnel l'envoie ou l'imprime, l'ambulancier la lit | `presentation/screens/fiche_urgence_screen.dart` |
| Export | CSV (Excel FR) / PDF (synthèse, antécédents, alertes, mesures) | `data/services/export_service.dart` |

## 5. Droits d'accès

| | Admin | Médecin | Infirmier | Ambulancier | Patient |
|---|---|---|---|---|---|
| Dossiers visibles | tous | ses patients + son service | tous | tous (lecture) | le sien |
| Antécédents | ✔ | ✔ | ✔ | lecture | lecture |
| Seuils | ✔ | ✔ | lecture | lecture | lecture |
| Suivi en direct | ✔ | ✔ | ✔ | — | ✔ |
| Saisir une mesure | ✔ | ✔ | ✔ | — | ✔ |
| Supprimer une mesure | ✔ | ✔ | ✔ | — | — |
| Traiter les alertes | ✔ | ✔ | ✔ | — | — |
| Supprimer une alerte | ✔ | — | — | — | — |
| Export | ✔ | ✔ | ✔ | — | ✔ |

Contrôles : (1) la liste SQL est filtrée par périmètre ; (2) `DossierPatientScreen`
revérifie l'accès avant d'afficher (session vide = refus) ; (3) **chaque écriture** de
`MonitoringManager` vérifie le **droit du rôle** et le **périmètre du patient** (un
médecin ne peut pas modifier le dossier d'un patient d'un autre service, même avec son
identifiant). À la déconnexion, le suivi en direct est coupé.

## 6. Branchement avec le module 3 (à la fusion)

```dart
// Montre Mibro : le module 3 fournit ses relevés au suivi en direct du module 2.
SourcesVitales.fabriqueMontre = (Dispositif d) => MontreModule3Source(d);

// Alertes Urgence du module 2 -> intervention du module 3.
PasserelleUrgence.instance = PasserelleAmbulances(); // appelle creerDepuisAlerte(...)
```

Sur la branche seule, le suivi en direct utilise le **simulateur intégré** (stable,
tachycardie, bradycardie, désaturation) ou la saisie manuelle.

## 7. Tests

`flutter test test/features/patient_monitoring/metier_test.dart` — 45 tests : filtre,
classement, seuils (dont conflits de règles), score (dont maximum 18 points), courbes,
frontières entre modules, contrôle d'accès, export CSV, Open-Meteo + chaleur,
traitements, CIM-10 (recherche par catégorie).

## 8. Démonstration

Comptes : `admin@vitalwatch.tn / admin123` (tout), `medecin@vitalwatch.tn / medecin123`
(Dr Ben Salah, cardiologie), `nour.mansour@vitalwatch.tn / medecin123` (pédiatrie : voit
seulement Ines), `patient@vitalwatch.tn / patient123` (Sarra : son dossier).
Youssef Hammami a des alertes ouvertes et une batterie faible ; 30 jours d'historique
pour les 3 patients.

## 9. Fichiers communs modifiés (à annoncer au groupe)

* `pubspec.yaml` : fl_chart, flutter_local_notifications, qr_flutter, pdf, share_plus,
  path_provider, url_launcher (plus de flutter_blue_plus dans le module 2)
* `android/app/src/main/AndroidManifest.xml` : notifications, requête `tel`
* `android/app/build.gradle.kts` : desugaring (requis par flutter_local_notifications)
* `ios/Runner/Info.plist` : schéma `tel`
* `lib/features/home/presentation/screens/home_screen.dart` et `tabs/home_tab.dart` :
  navigation par rôle et bloc d'accueil avec les vraies données
* `.gitignore` : `assets/config/icd_api.json`
