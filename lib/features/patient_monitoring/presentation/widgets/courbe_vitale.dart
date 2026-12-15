import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';
import '../../domain/metier/agregation.dart';
import '../../domain/models/seuil.dart';
import '../../domain/models/type_mesure.dart';
import 'niveau_style.dart';

/// Courbe d'une constante (moyennes par tranche) avec bande min–max
/// et lignes de seuils pointillées.
class CourbeVitale extends StatelessWidget {
  const CourbeVitale({
    super.key,
    required this.type,
    required this.points,
    required this.periode,
    required this.debut,
    this.seuil,
  });

  final TypeMesure type;
  final List<PointCourbe> points;
  final PeriodeCourbe periode;
  final DateTime debut;
  final Seuil? seuil;

  double _x(DateTime d) => d.difference(debut).inMinutes / 60.0;

  String _etiquetteX(double heures) {
    final DateTime d = debut.add(Duration(minutes: (heures * 60).round()));
    switch (periode) {
      case PeriodeCourbe.jour:
        return '${d.hour.toString().padLeft(2, '0')}h';
      case PeriodeCourbe.semaine:
        const List<String> jours = ['lun', 'mar', 'mer', 'jeu', 'ven', 'sam', 'dim'];
        return jours[d.weekday - 1];
      case PeriodeCourbe.mois:
        return '${d.day}/${d.month}';
    }
  }

  @override
  Widget build(BuildContext context) {
    if (points.isEmpty) {
      return const SizedBox(
        height: 180,
        child: Center(
          child: Text(
            'Aucune mesure sur la période',
            style: TextStyle(color: AppColors.textSecondary),
          ),
        ),
      );
    }

    final Color c = NiveauStyle.couleurType(type);
    final Seuil? s = seuil;
    final double? sMin = s?.min(type);
    final double? sMax = s?.max(type);

    double minY = points.first.min;
    double maxY = points.first.max;
    for (final PointCourbe p in points) {
      if (p.min < minY) {
        minY = p.min;
      }
      if (p.max > maxY) {
        maxY = p.max;
      }
    }
    if (sMin != null && sMin < minY) {
      minY = sMin;
    }
    if (sMax != null && sMax > maxY) {
      maxY = sMax;
    }
    final double marge = type == TypeMesure.temperature ? 0.5 : 5;
    minY = (minY - marge).floorToDouble();
    maxY = (maxY + marge).ceilToDouble();
    if (type == TypeMesure.spo2 && maxY > 100) {
      maxY = 100;
    }

    final double maxX = periode.duree.inMinutes / 60.0;
    final double intervalleX = periode == PeriodeCourbe.jour
        ? 6
        : periode == PeriodeCourbe.semaine
            ? 24
            : 24 * 7;

    final List<FlSpot> moy = [];
    final List<FlSpot> bas = [];
    final List<FlSpot> haut = [];
    for (final PointCourbe p in points) {
      final double x = _x(p.date);
      moy.add(FlSpot(x, double.parse(p.moyenne.toStringAsFixed(1))));
      bas.add(FlSpot(x, p.min));
      haut.add(FlSpot(x, p.max));
    }

    return SizedBox(
      height: 200,
      child: LineChart(
        LineChartData(
          minX: 0,
          maxX: maxX,
          minY: minY,
          maxY: maxY,
          clipData: const FlClipData.all(),
          gridData: FlGridData(
            drawVerticalLine: false,
            getDrawingHorizontalLine: (double v) =>
                FlLine(color: AppColors.divider, strokeWidth: 1),
          ),
          borderData: FlBorderData(show: false),
          titlesData: FlTitlesData(
            topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
            rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
            leftTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                reservedSize: 36,
                getTitlesWidget: (double v, TitleMeta meta) => Text(
                  v.toStringAsFixed(type == TypeMesure.temperature ? 1 : 0),
                  style: const TextStyle(fontSize: 10, color: AppColors.textSecondary),
                ),
              ),
            ),
            bottomTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                reservedSize: 22,
                interval: intervalleX,
                getTitlesWidget: (double v, TitleMeta meta) => Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    _etiquetteX(v),
                    style: const TextStyle(fontSize: 10, color: AppColors.textSecondary),
                  ),
                ),
              ),
            ),
          ),
          extraLinesData: ExtraLinesData(
            horizontalLines: [
              if (sMin != null)
                HorizontalLine(
                  y: sMin,
                  color: AppColors.warning,
                  strokeWidth: 1.5,
                  dashArray: [6, 4],
                ),
              if (sMax != null)
                HorizontalLine(
                  y: sMax,
                  color: AppColors.danger,
                  strokeWidth: 1.5,
                  dashArray: [6, 4],
                ),
            ],
          ),
          betweenBarsData: [
            BetweenBarsData(
              fromIndex: 1,
              toIndex: 2,
              color: c.withValues(alpha: 0.12),
            ),
          ],
          lineBarsData: [
            LineChartBarData(
              spots: moy,
              isCurved: true,
              preventCurveOverShooting: true,
              color: c,
              barWidth: 2.5,
              dotData: FlDotData(show: points.length < 40),
            ),
            LineChartBarData(
              spots: bas,
              isCurved: true,
              preventCurveOverShooting: true,
              color: Colors.transparent,
              barWidth: 0,
              dotData: const FlDotData(show: false),
            ),
            LineChartBarData(
              spots: haut,
              isCurved: true,
              preventCurveOverShooting: true,
              color: Colors.transparent,
              barWidth: 0,
              dotData: const FlDotData(show: false),
            ),
          ],
          lineTouchData: LineTouchData(
            touchTooltipData: LineTouchTooltipData(
              getTooltipItems: (List<LineBarSpot> spots) {
                final List<LineTooltipItem?> res = [];
                for (final LineBarSpot sp in spots) {
                  if (sp.barIndex != 0) {
                    res.add(null);
                    continue;
                  }
                  final PointCourbe p = points[sp.spotIndex];
                  res.add(LineTooltipItem(
                    '${type.formater(p.moyenne)}\n'
                    'min ${p.min.toStringAsFixed(type.decimales)} · '
                    'max ${p.max.toStringAsFixed(type.decimales)}',
                    const TextStyle(color: Colors.white, fontSize: 11),
                  ));
                }
                return res;
              },
            ),
          ),
        ),
      ),
    );
  }
}
