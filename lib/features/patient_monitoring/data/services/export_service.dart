import 'dart:io';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:share_plus/share_plus.dart';

import '../../../../core/utils/formatters.dart';
import '../../../../models/patient.dart';
import '../../domain/metier/agregation.dart';
import '../../domain/metier/classificateur.dart';
import '../../domain/models/alerte.dart';
import '../../domain/models/antecedent.dart';
import '../../domain/models/mesure.dart';
import '../../domain/models/seuil.dart';
import '../../domain/models/type_mesure.dart';

/// Export du suivi d'un patient en CSV (tableur) ou PDF (rapport).
class ExportService {
  static String _horodatage(DateTime d) =>
      '${Formatters.date(d)} ${d.hour.toString().padLeft(2, '0')}:'
      '${d.minute.toString().padLeft(2, '0')}';

  static String _nomFichier(Patient p, String ext) {
    final DateTime n = DateTime.now();
    final String base = '${p.nom}_${p.prenom}'
        .replaceAll(RegExp(r'[^A-Za-z0-9_]'), '')
        .toLowerCase();
    return 'vitalwatch_${base}_${Formatters.dateIso(n)}.$ext';
  }

  /// Contenu CSV (séparateur « ; » pour Excel en français).
  static String genererCsv(List<Mesure> mesures, Seuil? seuil) {
    final StringBuffer b = StringBuffer();
    b.writeln('date_heure;type;valeur;unite;classement');
    for (final Mesure m in mesures) {
      final String niveau = seuil == null
          ? ''
          : Classificateur.classer(m.type, m.valeur, seuil).libelle;
      b.writeln('${m.dateHeure.toIso8601String()};${m.type.libelleSimple};'
          '${m.valeur.toStringAsFixed(m.type.decimales)};'
          '${m.type == TypeMesure.temperature ? 'C' : m.type.unite};$niveau');
    }
    return b.toString();
  }

  Future<File> exporterCsv({
    required Patient patient,
    required List<Mesure> mesures,
    Seuil? seuil,
  }) async {
    final Directory dir = await getTemporaryDirectory();
    final File f = File('${dir.path}/${_nomFichier(patient, 'csv')}');
    // BOM UTF-8 : accents corrects à l'ouverture dans Excel.
    await f.writeAsString('﻿${genererCsv(mesures, seuil)}');
    return f;
  }

  Future<File> exporterPdf({
    required Patient patient,
    required List<Mesure> mesures,
    required List<Antecedent> antecedents,
    required List<AlerteDetail> alertes,
    required DateTime debut,
    required DateTime fin,
    Seuil? seuil,
  }) async {
    final pw.Document doc = pw.Document(
      title: 'Suivi vital - ${patient.nomComplet}',
      author: 'VitalWatch',
    );
    const PdfColor teal = PdfColor.fromInt(0xFF0E7C7B);

    final List<List<String>> lignesStats = [];
    for (final TypeMesure t in TypeMesure.values) {
      final List<Mesure> du = [];
      for (final Mesure m in mesures) {
        if (m.type == t) {
          du.add(m);
        }
      }
      final StatsMesures? s = Agregation.stats(du);
      final String unite = t == TypeMesure.temperature ? 'C' : t.unite;
      lignesStats.add([
        t.libelleSimple,
        s == null ? '-' : '${s.min.toStringAsFixed(t.decimales)} $unite',
        s == null ? '-' : '${s.moyenne.toStringAsFixed(1)} $unite',
        s == null ? '-' : '${s.max.toStringAsFixed(t.decimales)} $unite',
        '${s?.nb ?? 0}',
      ]);
    }

    // Tableau limité aux 400 dernières mesures (lisibilité du rapport).
    final List<Mesure> recentes =
        mesures.length > 400 ? mesures.sublist(mesures.length - 400) : mesures;

    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(32),
        header: (pw.Context c) => pw.Container(
          padding: const pw.EdgeInsets.only(bottom: 8),
          decoration: const pw.BoxDecoration(
            border: pw.Border(bottom: pw.BorderSide(color: teal, width: 2)),
          ),
          child: pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              pw.Text('VitalWatch - Rapport de suivi vital',
                  style: pw.TextStyle(color: teal, fontWeight: pw.FontWeight.bold)),
              pw.Text('Page ${c.pageNumber}/${c.pagesCount}',
                  style: const pw.TextStyle(fontSize: 9)),
            ],
          ),
        ),
        build: (pw.Context c) => [
          pw.SizedBox(height: 12),
          pw.Text(patient.nomComplet,
              style: pw.TextStyle(fontSize: 20, fontWeight: pw.FontWeight.bold)),
          pw.Text(
            'CIN ${patient.cin}  |  ${patient.age} ans  |  '
            'Groupe sanguin ${patient.groupeSanguin ?? '-'}',
          ),
          pw.Text('Periode : ${_horodatage(debut)} au ${_horodatage(fin)}',
              style: const pw.TextStyle(color: PdfColors.grey700)),
          pw.SizedBox(height: 16),
          if (seuil != null) ...[
            _titre('Seuils personnalises'),
            pw.Text(
              'Pouls ${seuil.poulsMin.toInt()}-${seuil.poulsMax.toInt()} bpm  |  '
              'Temperature ${seuil.tempMin}-${seuil.tempMax} C  |  '
              'SpO2 min ${seuil.spo2Min.toInt()} %',
            ),
            pw.SizedBox(height: 12),
          ],
          _titre('Synthese'),
          pw.TableHelper.fromTextArray(
            headers: ['Mesure', 'Min', 'Moyenne', 'Max', 'Nb'],
            data: lignesStats,
            headerStyle: pw.TextStyle(color: PdfColors.white, fontWeight: pw.FontWeight.bold),
            headerDecoration: const pw.BoxDecoration(color: teal),
            cellAlignment: pw.Alignment.centerLeft,
          ),
          pw.SizedBox(height: 12),
          _titre('Antecedents'),
          if (antecedents.isEmpty) pw.Text('Aucun antecedent renseigne'),
          for (final Antecedent a in antecedents)
            pw.Bullet(
              text: '${a.type.libelle} : ${a.libelle}'
                  '${a.codeCim10 == null ? '' : ' (CIM-10 ${a.codeCim10})'}',
            ),
          pw.SizedBox(height: 12),
          _titre('Alertes (${alertes.length})'),
          if (alertes.isEmpty) pw.Text('Aucune alerte sur la periode'),
          if (alertes.isNotEmpty)
            pw.TableHelper.fromTextArray(
              headers: ['Date', 'Niveau', 'Motif', 'Statut'],
              data: [
                for (final AlerteDetail a in alertes)
                  [
                    _horodatage(a.alerte.dateHeure),
                    a.alerte.niveau.libelle,
                    _ascii(a.description),
                    a.alerte.statut.libelle,
                  ],
              ],
              headerDecoration: const pw.BoxDecoration(color: PdfColors.grey300),
              cellStyle: const pw.TextStyle(fontSize: 9),
            ),
          pw.SizedBox(height: 12),
          _titre('Mesures (${recentes.length} dernieres)'),
          pw.TableHelper.fromTextArray(
            headers: ['Date', 'Mesure', 'Valeur', 'Classement'],
            data: [
              for (final Mesure m in recentes)
                [
                  _horodatage(m.dateHeure),
                  m.type.libelleSimple,
                  '${m.valeur.toStringAsFixed(m.type.decimales)} '
                      '${m.type == TypeMesure.temperature ? 'C' : m.type.unite}',
                  seuil == null
                      ? '-'
                      : Classificateur.classer(m.type, m.valeur, seuil).libelle,
                ],
            ],
            headerDecoration: const pw.BoxDecoration(color: PdfColors.grey300),
            cellStyle: const pw.TextStyle(fontSize: 8),
          ),
        ],
      ),
    );

    final Uint8List octets = await doc.save();
    final Directory dir = await getTemporaryDirectory();
    final File f = File('${dir.path}/${_nomFichier(patient, 'pdf')}');
    await f.writeAsBytes(octets);
    return f;
  }

  static pw.Widget _titre(String t) => pw.Padding(
        padding: const pw.EdgeInsets.only(bottom: 6),
        child: pw.Text(t,
            style: pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold)),
      );

  /// La police PDF standard ne gère pas certains symboles (₂, …).
  static String _ascii(String s) =>
      s.replaceAll('₂', '2').replaceAll('°', '').replaceAll('…', '...');

  Future<void> partager(File f, {required String sujet}) async {
    await SharePlus.instance.share(
      ShareParams(files: [XFile(f.path)], subject: sujet, text: sujet),
    );
  }
}
