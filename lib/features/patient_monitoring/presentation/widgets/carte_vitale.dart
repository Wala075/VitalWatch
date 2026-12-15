import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';
import '../../domain/models/alerte.dart';
import '../../domain/models/type_mesure.dart';
import 'niveau_style.dart';

/// Carte d'une constante vitale : valeur, classement et mini-tracé direct.
class CarteVitale extends StatelessWidget {
  const CarteVitale({
    super.key,
    required this.type,
    this.valeur,
    this.niveau,
    this.serie = const [],
    this.sousTitre,
  });

  final TypeMesure type;
  final double? valeur;
  final NiveauAlerte? niveau;
  final List<double> serie;
  final String? sousTitre;

  @override
  Widget build(BuildContext context) {
    final double? v = valeur;
    final NiveauAlerte? n = niveau;
    final Color accent = n == null || n == NiveauAlerte.normal
        ? NiveauStyle.couleurType(type)
        : NiveauStyle.couleur(n);
    final String? st = sousTitre;

    return AnimatedContainer(
      duration: const Duration(milliseconds: 300),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: n == NiveauAlerte.urgence
              ? AppColors.danger
              : n == NiveauAlerte.attention
                  ? AppColors.warning.withValues(alpha: 0.6)
                  : Colors.transparent,
          width: 2,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(NiveauStyle.iconeType(type), color: accent, size: 20),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  type.libelle,
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    color: AppColors.textSecondary,
                  ),
                ),
              ),
              if (n != null) NiveauBadge(niveau: n, compact: true),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                v == null ? '--' : v.toStringAsFixed(type.decimales),
                style: const TextStyle(
                  fontSize: 32,
                  height: 1,
                  fontWeight: FontWeight.w900,
                  color: AppColors.textPrimary,
                ),
              ),
              const SizedBox(width: 4),
              Padding(
                padding: const EdgeInsets.only(bottom: 3),
                child: Text(
                  type.unite,
                  style: const TextStyle(color: AppColors.textSecondary),
                ),
              ),
            ],
          ),
          if (st != null) ...[
            const SizedBox(height: 2),
            Text(st, style: const TextStyle(fontSize: 11, color: AppColors.textSecondary)),
          ],
          const SizedBox(height: 8),
          SizedBox(
            height: 34,
            width: double.infinity,
            child: CustomPaint(painter: _Sparkline(serie, accent)),
          ),
        ],
      ),
    );
  }
}

class _Sparkline extends CustomPainter {
  _Sparkline(this.valeurs, this.couleur);

  final List<double> valeurs;
  final Color couleur;

  @override
  void paint(Canvas canvas, Size size) {
    if (valeurs.length < 2) {
      final Paint p = Paint()
        ..color = AppColors.divider
        ..strokeWidth = 2;
      canvas.drawLine(Offset(0, size.height / 2), Offset(size.width, size.height / 2), p);
      return;
    }
    double mn = valeurs.first;
    double mx = valeurs.first;
    for (final double v in valeurs) {
      if (v < mn) {
        mn = v;
      }
      if (v > mx) {
        mx = v;
      }
    }
    final double plage = (mx - mn).abs() < 1e-6 ? 1 : mx - mn;
    final Path path = Path();
    for (int i = 0; i < valeurs.length; i++) {
      final double x = size.width * i / (valeurs.length - 1);
      final double y = size.height - (valeurs[i] - mn) / plage * (size.height - 4) - 2;
      if (i == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = couleur
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.2
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(_Sparkline old) => true;
}
