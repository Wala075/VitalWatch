import '../../domain/models/antecedent.dart';
import 'icd_api_service.dart';

/// Extrait de la CIM-10 (OMS, révision 2019) : codes fréquents en suivi
/// ambulatoire, utilisé hors ligne et pour l'autocomplétion par mot-clé
/// (l'API OMS ne propose pas de recherche textuelle sur la CIM-10).
class Cim10Catalogue {
  Cim10Catalogue._();

  static const Map<String, String> codes = {
    // Allergies (antécédents personnels d'allergie)
    'Z88.0': 'Allergie personnelle à la pénicilline',
    'Z88.1': 'Allergie personnelle à d\'autres antibiotiques',
    'Z88.2': 'Allergie personnelle aux sulfamides',
    'Z88.3': 'Allergie personnelle à d\'autres agents anti-infectieux',
    'Z88.4': 'Allergie personnelle aux anesthésiques',
    'Z88.5': 'Allergie personnelle aux narcotiques',
    'Z88.6': 'Allergie personnelle aux analgésiques',
    'Z88.8': 'Allergie personnelle à d\'autres médicaments (iode…)',
    'Z91.0': 'Allergie personnelle, autre que médicamenteuse (aliments, arachide…)',
    'T78.4': 'Allergie, sans précision',
    'L23.9': 'Dermite allergique de contact',
    'J30.4': 'Rhinite allergique, sans précision',
    'T78.2': 'Choc anaphylactique, sans précision',
    // Cardio-vasculaire
    'I10': 'Hypertension essentielle (primitive)',
    'I11.9': 'Cardiopathie hypertensive sans insuffisance cardiaque',
    'I20.9': 'Angine de poitrine, sans précision',
    'I21.9': 'Infarctus aigu du myocarde, sans précision',
    'I25.9': 'Cardiopathie ischémique chronique, sans précision',
    'I48.9': 'Fibrillation et flutter auriculaires, sans précision',
    'I49.9': 'Arythmie cardiaque, sans précision',
    'I50.9': 'Insuffisance cardiaque, sans précision',
    'I63.9': 'Infarctus cérébral, sans précision',
    'I64': 'Accident vasculaire cérébral, non précisé',
    'I73.9': 'Maladie vasculaire périphérique, sans précision',
    'I80.2': 'Phlébite et thrombophlébite des veines profondes',
    'I26.9': 'Embolie pulmonaire sans cœur pulmonaire aigu',
    // Respiratoire
    'J45.9': 'Asthme, sans précision',
    'J44.9': 'Maladie pulmonaire obstructive chronique (BPCO)',
    'J96.1': 'Insuffisance respiratoire chronique',
    'J47': 'Bronchectasie',
    'J18.9': 'Pneumopathie, sans précision',
    'G47.3': 'Apnée du sommeil',
    'E84.9': 'Mucoviscidose, sans précision',
    // Métabolique / endocrinien
    'E10.9': 'Diabète sucré de type 1, sans complication',
    'E11.9': 'Diabète sucré de type 2, sans complication',
    'E66.9': 'Obésité, sans précision',
    'E78.5': 'Hyperlipidémie, sans précision',
    'E03.9': 'Hypothyroïdie, sans précision',
    'E05.9': 'Thyréotoxicose (hyperthyroïdie), sans précision',
    // Rein / digestif
    'N18.9': 'Maladie rénale chronique, sans précision',
    'K21.9': 'Reflux gastro-œsophagien sans œsophagite',
    'K74.6': 'Cirrhose du foie, autre et sans précision',
    'K50.9': 'Maladie de Crohn, sans précision',
    // Neurologie / psychiatrie
    'G40.9': 'Épilepsie, sans précision',
    'G20': 'Maladie de Parkinson',
    'G30.9': 'Maladie d\'Alzheimer, sans précision',
    'G35': 'Sclérose en plaques',
    'G43.9': 'Migraine, sans précision',
    'F32.9': 'Épisode dépressif, sans précision',
    'F41.1': 'Anxiété généralisée',
    // Immunité / infections / tumeurs
    'B20': 'Maladie due au VIH',
    'B18.1': 'Hépatite virale chronique B',
    'D70': 'Agranulocytose (neutropénie)',
    'D84.9': 'Déficit immunitaire, sans précision',
    'Z94.0': 'Greffe de rein',
    'C50.9': 'Tumeur maligne du sein, sans précision',
    'C34.9': 'Tumeur maligne des bronches ou du poumon',
    'C18.9': 'Tumeur maligne du côlon, sans précision',
    'D50.9': 'Anémie par carence en fer, sans précision',
    'D57.1': 'Drépanocytose sans crise',
    // Rhumatologie
    'M06.9': 'Polyarthrite rhumatoïde, sans précision',
    'M81.9': 'Ostéoporose, sans précision',
    'M54.5': 'Lombalgie basse',
    // Chirurgies / états post-opératoires
    'K35.8': 'Appendicite aiguë (appendicectomie)',
    'K80.2': 'Calcul de la vésicule biliaire (cholécystectomie)',
    'Z95.0': 'Présence d\'un stimulateur cardiaque',
    'Z95.1': 'Présence d\'un pontage aorto-coronaire',
    'Z95.5': 'Présence d\'une angioplastie coronaire avec stent',
    'Z96.6': 'Présence d\'implants articulaires orthopédiques (prothèse)',
    'Z90.4': 'Absence acquise d\'une partie du tube digestif',
    'Z98.8': 'Autres états post-chirurgicaux précisés',
    // Traitements au long cours
    'Z92.1': 'Antécédents personnels d\'anticoagulothérapie',
    'Z92.2': 'Antécédents personnels de chimiothérapie',
    'Z92.3': 'Antécédents personnels d\'irradiation (radiothérapie)',
    'Z92.8': 'Autres antécédents personnels de traitement médical',
    // Grossesse
    'O24.4': 'Diabète sucré survenant au cours de la grossesse',
    'O13': 'Hypertension gestationnelle',
    'Z33': 'Grossesse constatée fortuitement',
  };

  static String sansAccent(String s) {
    const String avec = 'àâäáãéèêëíìîïóòôöõúùûüçñœ';
    const String sans = 'aaaaaeeeeiiiiooooouuuucno';
    final StringBuffer b = StringBuffer();
    for (final int r in s.toLowerCase().runes) {
      final String ch = String.fromCharCode(r);
      final int i = avec.indexOf(ch);
      b.write(i < 0 ? ch : sans[i]);
    }
    return b.toString();
  }

  /// Catégorie d'antécédent d'un code : sert à proposer, dans le
  /// formulaire, les codes qui correspondent à la catégorie choisie.
  static TypeAntecedent categorie(String code) {
    final String c = code.trim().toUpperCase();
    for (final String p in ['Z88', 'Z91.0', 'T78', 'L23', 'J30']) {
      if (c.startsWith(p)) {
        return TypeAntecedent.allergie;
      }
    }
    for (final String p in ['Z95', 'Z96', 'Z90', 'Z98', 'K35', 'K80']) {
      if (c.startsWith(p)) {
        return TypeAntecedent.chirurgie;
      }
    }
    if (c.startsWith('Z92')) {
      return TypeAntecedent.traitement;
    }
    return TypeAntecedent.chronique;
  }

  /// Recherche par code (« E11 ») ou par mots du titre (« diabete type 2 »,
  /// sans accents, tous les mots doivent apparaître). Avec [type], seuls les
  /// codes de cette catégorie sont renvoyés. Saisie vide : les codes de la
  /// catégorie (suggestions).
  static List<Cim10Entree> rechercher(
    String saisie, {
    TypeAntecedent? type,
    int limite = 15,
  }) {
    final String qCode = saisie.trim().toUpperCase();
    final List<String> mots = [];
    for (final String m in sansAccent(saisie.trim()).split(RegExp(r'\s+'))) {
      if (m.isNotEmpty) {
        mots.add(m);
      }
    }
    final List<Cim10Entree> parCode = [];
    final List<Cim10Entree> parTexte = [];
    codes.forEach((String code, String titre) {
      if (type != null && categorie(code) != type) {
        return;
      }
      if (code.startsWith(qCode)) {
        parCode.add(Cim10Entree(code: code, titre: titre));
        return;
      }
      final String t = sansAccent(titre);
      bool tous = mots.isNotEmpty;
      for (final String m in mots) {
        if (!t.contains(m)) {
          tous = false;
        }
      }
      if (tous) {
        parTexte.add(Cim10Entree(code: code, titre: titre));
      }
    });
    final List<Cim10Entree> res = [...parCode, ...parTexte];
    return res.length > limite ? res.sublist(0, limite) : res;
  }

  static String? titre(String code) => codes[code.trim().toUpperCase()];
}
