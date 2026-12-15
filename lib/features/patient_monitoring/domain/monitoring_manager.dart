import '../../../models/patient.dart';
import '../../../models/utilisateur.dart';
import '../../../shared_providers/session.dart';
import '../data/alerte_repository.dart';
import '../data/antecedent_repository.dart';
import '../data/dispositif_repository.dart';
import '../data/icd/cim10_catalogue.dart';
import '../data/icd/icd_api_service.dart';
import '../data/meteo/open_meteo_service.dart';
import '../data/mesure_repository.dart';
import '../data/monitoring_database.dart';
import '../data/patient_suivi_repository.dart';
import '../data/seuil_repository.dart';
import '../data/services/notification_service.dart';
import 'acces_patients.dart';
import 'metier/classificateur.dart';
import 'metier/risque_chaleur.dart';
import 'metier/score_risque.dart';
import 'metier/seuils_par_defaut.dart';
import 'models/alerte.dart';
import 'models/antecedent.dart';
import 'models/dispositif.dart';
import 'models/meteo.dart';
import 'models/mesure.dart';
import 'models/seuil.dart';
import 'models/type_mesure.dart';
import 'monitoring_exception.dart';
import 'monitoring_permissions.dart';
import 'passerelle_urgence.dart';

/// Résultat de l'enregistrement d'une mesure.
class ResultatMesure {
  const ResultatMesure(this.mesure, this.niveau, this.alerte);

  final Mesure mesure;
  final NiveauAlerte niveau;

  /// Alerte créée (null si normal ou si une alerte identique est déjà ouverte).
  final Alerte? alerte;
}

/// Règles métier du module Patients & Suivi vital.
///
/// Point d'entrée unique des écritures du module : chaque écriture vérifie
/// 1. le DROIT du rôle connecté ([MonitoringPermissions]) ;
/// 2. le PÉRIMÈTRE : le patient concerné fait partie des patients que ce
///    compte a le droit de voir ([AccesPatients]).
class MonitoringManager {
  MonitoringManager({
    AntecedentRepository? antecedents,
    DispositifRepository? dispositifs,
    SeuilRepository? seuils,
    MesureRepository? mesures,
    AlerteRepository? alertes,
    PatientSuiviRepository? patients,
    IcdApiService? icd,
    OpenMeteoService? meteo,
    NotificationService? notifications,
  })  : _antecedents = antecedents ?? AntecedentRepository(),
        _dispositifs = dispositifs ?? DispositifRepository(),
        _seuils = seuils ?? SeuilRepository(),
        _mesures = mesures ?? MesureRepository(),
        _alertes = alertes ?? AlerteRepository(),
        _patients = patients ?? PatientSuiviRepository(),
        _icd = icd ?? IcdApiService(),
        _meteo = meteo ?? OpenMeteoService(),
        _notifications = notifications ?? NotificationService.instance;

  final AntecedentRepository _antecedents;
  final DispositifRepository _dispositifs;
  final SeuilRepository _seuils;
  final MesureRepository _mesures;
  final AlerteRepository _alertes;
  final PatientSuiviRepository _patients;
  final IcdApiService _icd;
  final OpenMeteoService _meteo;
  final NotificationService _notifications;

  /// Pas de nouvelle alerte du même type tant que la précédente est ouverte
  /// et récente, sauf aggravation (attention -> urgence).
  static const Duration delaiAntiRepetition = Duration(minutes: 10);

  // =====================================================================
  // Contrôle d'accès (en plus de l'interface)
  // =====================================================================

  /// Droit du rôle : une action interdite lève une [MonitoringException].
  static void _exiger(bool Function(Role r) droit, String action) {
    final Role? r = Session.utilisateur?.role;
    if (r == null || !droit(r)) {
      throw MonitoringException('Action non autorisée pour votre rôle : $action');
    }
  }

  /// Périmètre : le patient doit faire partie des patients visibles par le
  /// compte connecté (ex. un médecin ne modifie pas le dossier d'un patient
  /// d'un autre service, même en connaissant son identifiant).
  Future<void> _exigerAcces(int patientId) async {
    final Patient? p = await _patients.parId(patientId);
    final PerimetrePatients perimetre =
        await AccesPatients.perimetre(Session.utilisateur, repo: _patients);
    if (p == null || !perimetre.autorise(p)) {
      throw const MonitoringException('Ce patient ne fait pas partie de votre périmètre');
    }
  }

  /// Même contrôle pour une ligne existante (antécédent, mesure, alerte…).
  Future<void> _exigerAccesLigne(String table, int id) async {
    final int? patientId = await MonitoringDatabase.instance.patientDe(table, id);
    if (patientId == null) {
      throw const MonitoringException('Élément introuvable');
    }
    await _exigerAcces(patientId);
  }

  // =====================================================================
  // Antécédents
  // =====================================================================

  Future<List<Antecedent>> antecedents(int patientId) =>
      _antecedents.parPatient(patientId);

  /// Contrôles : libellé obligatoire, date non future, format CIM-10,
  /// pas de doublon. Le code est vérifié auprès de l'OMS quand c'est possible.
  /// Renvoie un message d'information (ex : intitulé officiel OMS).
  Future<String?> enregistrerAntecedent(Antecedent a) async {
    _exiger((Role r) => r.gererDossier, 'modifier le dossier');
    await _exigerAcces(a.patientId);
    final int? id = a.id;
    if (id != null) {
      // Une modification ne peut pas déplacer un antécédent vers un autre dossier.
      final int? proprietaire = await MonitoringDatabase.instance.patientDe('antecedents', id);
      if (proprietaire != a.patientId) {
        throw const MonitoringException('Antécédent introuvable dans ce dossier');
      }
    }
    if (a.libelle.trim().length < 2) {
      throw const MonitoringException('Le libellé est obligatoire');
    }
    final DateTime? d = a.date;
    if (d != null && d.isAfter(DateTime.now())) {
      throw const MonitoringException('La date ne peut pas être dans le futur');
    }
    String? info;
    final String? code = a.codeCim10;
    if (code != null && code.isNotEmpty) {
      if (!IcdApiService.codeValide(code)) {
        throw const MonitoringException(
          'Code CIM-10 invalide (format : lettre + 2 chiffres, ex : I10, E11.9)',
        );
      }
      try {
        final Cim10Entree? officiel = await _icd.chercherCode(code);
        if (officiel == null) {
          throw MonitoringException("Le code $code n'existe pas dans la CIM-10 (OMS)");
        }
        info = 'Code vérifié OMS : ${officiel.titre}';
      } on IcdApiException catch (e) {
        final String? local = Cim10Catalogue.titre(code);
        final String raison = e.nonConfiguree ? 'vérification OMS non configurée' : 'OMS injoignable';
        info = local != null
            ? 'Code du catalogue local : $local ($raison)'
            : 'Code enregistré sans vérification ($raison)';
      }
    }
    if (await _antecedents.existe(a)) {
      throw const MonitoringException('Cet antécédent est déjà enregistré');
    }
    if (id == null) {
      await _antecedents.inserer(a);
    } else {
      await _antecedents.modifier(a);
    }
    return info;
  }

  Future<void> supprimerAntecedent(int id) async {
    _exiger((Role r) => r.gererDossier, 'modifier le dossier');
    await _exigerAccesLigne('antecedents', id);
    await _antecedents.supprimer(id);
  }

  // =====================================================================
  // Seuils
  // =====================================================================

  /// Seuils du patient ; à défaut, seuils proposés (non enregistrés).
  Future<Seuil> seuilEffectif(Patient p) async {
    final Seuil? s = await _seuils.parPatient(p.id!);
    if (s != null) {
      return s;
    }
    return (await proposerSeuils(p)).seuil;
  }

  Future<Seuil?> seuilEnregistre(int patientId) => _seuils.parPatient(patientId);

  Future<SeuilPropose> proposerSeuils(Patient p) async {
    final List<Antecedent> a = await _antecedents.parPatient(p.id!);
    return SeuilsParDefaut.proposer(patientId: p.id!, age: p.age, antecedents: a);
  }

  /// Contrôles de cohérence des seuils.
  static String? validerSeuil(Seuil s) {
    if (s.poulsMin < 30 || s.poulsMax > 220) {
      return 'Pouls : seuils entre 30 et 220 bpm';
    }
    if (s.poulsMin >= s.poulsMax) {
      return 'Pouls : le minimum doit être inférieur au maximum';
    }
    if (s.poulsMax - s.poulsMin < 20) {
      return 'Pouls : écart d\'au moins 20 bpm entre min et max';
    }
    if (s.tempMin < 34 || s.tempMax > 41) {
      return 'Température : seuils entre 34 et 41 °C';
    }
    if (s.tempMin >= s.tempMax) {
      return 'Température : le minimum doit être inférieur au maximum';
    }
    if (s.spo2Min < 80 || s.spo2Min > 99) {
      return 'SpO₂ : seuil minimum entre 80 et 99 %';
    }
    return null;
  }

  Future<void> enregistrerSeuil(Seuil s) async {
    _exiger((Role r) => r.gererSeuils, 'modifier les seuils');
    await _exigerAcces(s.patientId);
    final String? erreur = validerSeuil(s);
    if (erreur != null) {
      throw MonitoringException(erreur);
    }
    await _seuils.enregistrer(s);
  }

  Future<void> reinitialiserSeuil(int patientId) async {
    _exiger((Role r) => r.gererSeuils, 'modifier les seuils');
    await _exigerAcces(patientId);
    await _seuils.supprimer(patientId);
  }

  // =====================================================================
  // Montre associée au patient (la connexion Bluetooth est au module 3)
  // =====================================================================

  Future<List<Dispositif>> dispositifs(int patientId) =>
      _dispositifs.parPatient(patientId);

  static final RegExp _formatMac =
      RegExp(r'^([0-9A-Fa-f]{2}:){5}[0-9A-Fa-f]{2}$');
  static final RegExp _formatUuid = RegExp(
      r'^[0-9A-Fa-f]{8}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{12}$');

  static bool identifiantBleValide(String id) {
    final String v = id.trim();
    return _formatMac.hasMatch(v) || _formatUuid.hasMatch(v);
  }

  /// Une montre n'appartient qu'à un seul patient à la fois.
  Future<int> associerDispositif(Dispositif d) async {
    _exiger((Role r) => r.gererCapteurs, 'associer une montre');
    await _exigerAcces(d.patientId);
    final String id = d.identifiantBle.trim().toUpperCase();
    if (!identifiantBleValide(id)) {
      throw const MonitoringException(
        'Identifiant invalide (adresse MAC AA:BB:CC:DD:EE:FF ou UUID)',
      );
    }
    final Dispositif? existant = await _dispositifs.parIdentifiant(id);
    if (existant != null && existant.id != d.id) {
      if (existant.patientId == d.patientId) {
        throw const MonitoringException('Cette montre est déjà associée à ce patient');
      }
      throw const MonitoringException(
        'Cette montre est associée à un autre patient : dissociez-la d\'abord',
      );
    }
    final Dispositif aEnregistrer = Dispositif(
      id: d.id,
      patientId: d.patientId,
      identifiantBle: id,
      batterie: d.batterie,
      dernierSync: d.dernierSync,
    );
    if (d.id == null) {
      return _dispositifs.inserer(aEnregistrer);
    }
    await _dispositifs.modifier(aEnregistrer);
    return d.id!;
  }

  Future<void> supprimerDispositif(int id) async {
    _exiger((Role r) => r.gererCapteurs, 'dissocier une montre');
    await _exigerAccesLigne('dispositifs', id);
    await _dispositifs.supprimer(id);
  }

  Future<void> marquerSynchro(int dispositifId) =>
      _dispositifs.majSynchro(dispositifId, date: DateTime.now());

  /// Mise à jour batterie + alerte batterie faible (une seule à la fois,
  /// close automatiquement après recharge).
  Future<void> majBatterie(Patient p, Dispositif d, int niveau) async {
    final int? id = d.id;
    if (id != null) {
      await _dispositifs.majSynchro(id, batterie: niveau, date: DateTime.now());
    }
    final int patientId = p.id!;
    if (niveau >= Dispositif.seuilBatterieFaible) {
      await _alertes.cloreParMotif(patientId, MotifAlerte.batterie);
      return;
    }
    final Alerte? ouverte =
        await _alertes.derniereOuverte(patientId, motif: MotifAlerte.batterie);
    if (ouverte != null) {
      return;
    }
    await _alertes.inserer(Alerte(
      patientId: patientId,
      niveau: NiveauAlerte.attention,
      dateHeure: DateTime.now(),
      motif: MotifAlerte.batterie,
    ));
    await _notifications.notifier(
      titre: 'Batterie faible – ${p.nomComplet}',
      message: 'Montre à $niveau % : pensez à la recharger',
      niveau: NiveauAlerte.attention,
    );
  }

  // =====================================================================
  // Mesures & alertes
  // =====================================================================

  /// Enregistre une mesure (déjà filtrée ou saisie manuelle), la classe
  /// selon les seuils et crée l'alerte + notification si nécessaire.
  /// Une alerte Urgence est aussi transmise au module 3 s'il est branché.
  Future<ResultatMesure> enregistrerMesure(Patient p, Mesure m, Seuil seuil) async {
    _exiger((Role r) => r.saisirMesures, 'saisir une mesure');
    final int patientId = p.id!;
    if (m.patientId != patientId) {
      throw const MonitoringException('La mesure ne correspond pas à ce patient');
    }
    await _exigerAcces(patientId);
    if (m.valeur < m.type.borneMin || m.valeur > m.type.borneMax) {
      throw MonitoringException(
        '${m.type.libelle} : valeur impossible (${m.type.formater(m.valeur)})',
      );
    }
    if (m.dateHeure.isAfter(DateTime.now().add(const Duration(minutes: 5)))) {
      throw const MonitoringException('La date de mesure est dans le futur');
    }
    final int id = await _mesures.inserer(m);
    final Mesure enregistree = m.copyWith(id: id);
    final NiveauAlerte niveau = Classificateur.classer(m.type, m.valeur, seuil);
    if (niveau == NiveauAlerte.normal) {
      return ResultatMesure(enregistree, niveau, null);
    }

    final Alerte? precedente = await _alertes.derniereOuverte(
      patientId,
      motif: MotifAlerte.seuil,
      type: m.type,
    );
    final bool repetition = precedente != null &&
        m.dateHeure.difference(precedente.dateHeure) < delaiAntiRepetition &&
        precedente.niveau.gravite >= niveau.gravite;
    if (repetition) {
      return ResultatMesure(enregistree, niveau, null);
    }

    final Alerte alerte = Alerte(
      patientId: patientId,
      mesureId: id,
      niveau: niveau,
      dateHeure: m.dateHeure,
    );
    final int alerteId = await _alertes.inserer(alerte);
    await _notifications.notifier(
      titre: '${niveau == NiveauAlerte.urgence ? 'URGENCE' : 'Attention'} – '
          '${p.nomComplet}',
      message: Classificateur.expliquer(m.type, m.valeur, seuil),
      niveau: niveau,
    );
    if (niveau == NiveauAlerte.urgence) {
      await _transmettreUrgence(
        patientId,
        alerteId,
        Classificateur.estCritique(m.type, m.valeur),
      );
    }
    return ResultatMesure(
      enregistree,
      niveau,
      Alerte(
        id: alerteId,
        patientId: patientId,
        mesureId: id,
        niveau: niveau,
        dateHeure: alerte.dateHeure,
      ),
    );
  }

  /// Le module 2 détecte, le module 3 intervient (voir [PasserelleUrgence]).
  /// Une erreur côté module 3 ne bloque jamais le suivi.
  Future<void> _transmettreUrgence(int patientId, int alerteId, bool critique) async {
    final PasserelleUrgence passerelle = PasserelleUrgence.instance;
    if (!passerelle.disponible) {
      return;
    }
    try {
      await passerelle.transmettreUrgence(
        patientId: patientId,
        alerteId: alerteId,
        critique: critique,
      );
    } catch (_) {
      // Le module 3 gère ses propres erreurs ; l'alerte reste enregistrée ici.
    }
  }

  Future<void> supprimerMesure(int id) async {
    _exiger((Role r) => r.supprimerMesures, 'supprimer une mesure');
    await _exigerAccesLigne('mesures', id);
    await _mesures.supprimer(id);
  }

  /// Prise en compte / traitement, avec le nom du soignant (traçabilité).
  Future<void> changerStatutAlerte(int id, StatutAlerte s) async {
    _exiger((Role r) => r.traiterAlertes, 'traiter une alerte');
    await _exigerAccesLigne('alertes', id);
    final Utilisateur? u = Session.utilisateur;
    final String auteur = u == null
        ? 'Inconnu'
        : (u.nomComplet.isEmpty ? u.email : u.nomComplet);
    await _alertes.changerStatut(id, s, par: auteur);
  }

  Future<void> supprimerAlerte(int id) async {
    _exiger((Role r) => r == Role.admin, 'supprimer une alerte');
    await _exigerAccesLigne('alertes', id);
    await _alertes.supprimer(id);
  }

  // =====================================================================
  // Score de risque
  // =====================================================================

  Future<ScoreRisque> scoreRisque(
    Patient p, {
    Map<TypeMesure, double>? direct,
    RisqueChaleur? chaleur,
  }) async {
    final int id = p.id!;
    final Map<TypeMesure, double> valeurs = {};
    final Map<TypeMesure, Mesure> dernieres = await _mesures.dernieres(id);
    dernieres.forEach((TypeMesure t, Mesure m) {
      // Mesure de moins de 24 h seulement.
      if (DateTime.now().difference(m.dateHeure) < const Duration(hours: 24)) {
        valeurs[t] = m.valeur;
      }
    });
    if (direct != null) {
      valeurs.addAll(direct);
    }
    final List<AlerteDetail> alertes = await _alertes.lister(
      patientId: id,
      ouvertesSeulement: true,
      depuis: DateTime.now().subtract(const Duration(hours: 24)),
    );
    final List<Alerte> brutes = [];
    for (final AlerteDetail a in alertes) {
      brutes.add(a.alerte);
    }
    return CalculScoreRisque.calculer(
      dernieres: valeurs,
      age: p.age,
      antecedents: await _antecedents.parPatient(id),
      alertesRecentes: brutes,
      pointsChaleur: chaleur?.points ?? 0,
      libelleChaleur: chaleur == null
          ? 'Chaleur'
          : '${chaleur.niveauChaleur.libelle} '
              '(${chaleur.meteo.ressentieMaxPrevue.round()} °C ressentis)',
    );
  }

  // =====================================================================
  // API Open-Meteo : risque lié à la chaleur
  // =====================================================================

  /// Météo de la ville du patient croisée avec sa fragilité.
  /// null si la météo est indisponible (hors ligne) : l'app continue.
  Future<RisqueChaleur?> risqueChaleur(Patient p) async {
    try {
      final Meteo meteo = await _meteo.meteoPourAdresse(p.adresse);
      return EvaluationChaleur.evaluer(
        meteo: meteo,
        age: p.age,
        antecedents: await _antecedents.parPatient(p.id!),
      );
    } on MeteoException {
      return null;
    }
  }
}
