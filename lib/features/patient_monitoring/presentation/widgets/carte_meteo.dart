import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';
import '../../domain/metier/risque_chaleur.dart';
import '../../domain/models/meteo.dart';

/// Carte « Météo & chaleur » (API Open-Meteo) du suivi patient.
class CarteMeteo extends StatelessWidget {
  const CarteMeteo({super.key, this.risque, this.chargement = false});

  final RisqueChaleur? risque;
  final bool chargement;

  static Color couleur(int points, NiveauChaleur n) {
    if (points >= 2) {
      return AppColors.danger;
    }
    if (points == 1 || n != NiveauChaleur.aucun) {
      return AppColors.warning;
    }
    return AppColors.success;
  }

  static const List<String> _jours = ['lun', 'mar', 'mer', 'jeu', 'ven', 'sam', 'dim'];

  @override
  Widget build(BuildContext context) {
    final RisqueChaleur? r = risque;
    if (r == null) {
      return _cadre(
        AppColors.textSecondary,
        Row(
          children: [
            const Icon(Icons.cloud_off_rounded, color: AppColors.textSecondary),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                chargement ? 'Chargement de la météo…' : 'Météo indisponible (hors ligne)',
                style: const TextStyle(color: AppColors.textSecondary),
              ),
            ),
            if (chargement)
              const SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
          ],
        ),
      );
    }

    final Meteo m = r.meteo;
    final Color c = couleur(r.points, r.niveauChaleur);
    return _cadre(
      c,
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                r.niveauChaleur == NiveauChaleur.aucun
                    ? Icons.wb_sunny_outlined
                    : Icons.thermostat_auto_rounded,
                color: c,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Météo · ${m.lieu.nom}',
                  style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: c.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  r.niveauChaleur.libelle,
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: c),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                '${m.temperature.round()}°',
                style: const TextStyle(fontSize: 34, height: 1, fontWeight: FontWeight.w900),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Ressentie ${m.ressentie.round()} °C · humidité ${m.humidite.round()} %',
                  style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
                ),
              ),
              for (final JourMeteo j in m.jours.skip(1))
                Padding(
                  padding: const EdgeInsets.only(left: 10),
                  child: Column(
                    children: [
                      Text(
                        _jours[j.date.weekday - 1],
                        style: const TextStyle(fontSize: 11, color: AppColors.textSecondary),
                      ),
                      Text(
                        '${j.temperatureMax.round()}°',
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                    ],
                  ),
                ),
            ],
          ),
          if (r.vulnerable && r.niveauChaleur != NiveauChaleur.aucun) ...[
            const SizedBox(height: 10),
            Text(
              'Patient fragile : ${r.vulnerabilites.join(', ')}',
              style: TextStyle(fontSize: 12, color: c, fontWeight: FontWeight.w600),
            ),
          ],
          for (final String conseil in r.conseils)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.check_circle_outline, size: 14, color: c),
                  const SizedBox(width: 6),
                  Expanded(child: Text(conseil, style: const TextStyle(fontSize: 12))),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _cadre(Color c, Widget child) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: c.withValues(alpha: 0.35), width: 1.5),
      ),
      child: child,
    );
  }
}
