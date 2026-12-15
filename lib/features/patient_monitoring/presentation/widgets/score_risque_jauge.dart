import 'dart:math';

import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';
import '../../domain/metier/score_risque.dart';
import 'niveau_style.dart';

/// Jauge semi-circulaire vert / orange / rouge du score de risque.
class ScoreRisqueJauge extends StatelessWidget {
  const ScoreRisqueJauge({super.key, required this.score, this.taille = 150});

  final ScoreRisque score;
  final double taille;

  @override
  Widget build(BuildContext context) {
    final Color c = NiveauStyle.couleurRisque(score.niveau);
    return SizedBox(
      width: taille,
      height: taille * 0.62,
      child: TweenAnimationBuilder<double>(
        tween: Tween<double>(begin: 0, end: score.valeur / 100),
        duration: const Duration(milliseconds: 900),
        curve: Curves.easeOutCubic,
        builder: (BuildContext context, double v, Widget? child) {
          return CustomPaint(
            painter: _JaugePainter(v),
            child: child,
          );
        },
        child: Align(
          alignment: Alignment.bottomCenter,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                '${score.valeur}',
                style: TextStyle(
                  fontSize: taille * 0.22,
                  height: 1,
                  fontWeight: FontWeight.w900,
                  color: c,
                ),
              ),
              Text(
                score.niveau.libelle,
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: AppColors.textSecondary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _JaugePainter extends CustomPainter {
  _JaugePainter(this.valeur);

  final double valeur;

  @override
  void paint(Canvas canvas, Size size) {
    const double epaisseur = 14;
    final Rect rect = Rect.fromCircle(
      center: Offset(size.width / 2, size.height - 4),
      radius: size.width / 2 - epaisseur,
    );
    final Paint fond = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = epaisseur
      ..strokeCap = StrokeCap.round
      ..color = AppColors.surfaceGrey;
    canvas.drawArc(rect, pi, pi, false, fond);

    final Paint arc = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = epaisseur
      ..strokeCap = StrokeCap.round
      ..shader = const SweepGradient(
        startAngle: pi,
        endAngle: 2 * pi,
        colors: [AppColors.success, AppColors.warning, AppColors.danger],
        stops: [0.2, 0.5, 0.85],
      ).createShader(rect);
    if (valeur > 0) {
      canvas.drawArc(rect, pi, pi * valeur.clamp(0.0, 1.0), false, arc);
    }
  }

  @override
  bool shouldRepaint(_JaugePainter old) => old.valeur != valeur;
}

/// Détail des points du score (bottom sheet).
void afficherDetailScore(BuildContext context, ScoreRisque score) {
  showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (BuildContext ctx) {
      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Calcul du score de risque',
                style: Theme.of(ctx).textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
              ),
              const SizedBox(height: 4),
              const Text(
                'Adapté du NEWS2 (3 constantes mesurées sur 7) + terrain + alertes '
                'récentes + chaleur. Maximum : 18 points = 100.',
                style: TextStyle(color: AppColors.textSecondary),
              ),
              const SizedBox(height: 12),
              if (score.criteres.isEmpty)
                const Text('Aucune donnée récente'),
              for (final CritereScore c in score.criteres)
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: Text(c.libelle),
                  trailing: Text(
                    '+${c.points}',
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      color: c.points == 0
                          ? AppColors.textSecondary
                          : c.points >= 3
                              ? AppColors.danger
                              : AppColors.warning,
                    ),
                  ),
                ),
              const Divider(),
              Row(
                children: [
                  const Expanded(
                    child: Text('Score', style: TextStyle(fontWeight: FontWeight.bold)),
                  ),
                  Text(
                    '${score.valeur} / 100 · ${score.niveau.libelle}',
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      color: NiveauStyle.couleurRisque(score.niveau),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      );
    },
  );
}
