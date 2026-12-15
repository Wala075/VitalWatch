import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';
import '../../domain/metier/score_risque.dart';
import '../../domain/models/alerte.dart';
import '../../domain/models/type_mesure.dart';

/// Couleurs et icônes communes (jamais la couleur seule : toujours + icône/texte).
class NiveauStyle {
  NiveauStyle._();

  static Color couleur(NiveauAlerte n) {
    switch (n) {
      case NiveauAlerte.normal:
        return AppColors.success;
      case NiveauAlerte.attention:
        return AppColors.warning;
      case NiveauAlerte.urgence:
        return AppColors.danger;
    }
  }

  static IconData icone(NiveauAlerte n) {
    switch (n) {
      case NiveauAlerte.normal:
        return Icons.check_circle_rounded;
      case NiveauAlerte.attention:
        return Icons.warning_amber_rounded;
      case NiveauAlerte.urgence:
        return Icons.emergency_rounded;
    }
  }

  static Color couleurRisque(NiveauRisque n) {
    switch (n) {
      case NiveauRisque.faible:
        return AppColors.success;
      case NiveauRisque.modere:
        return AppColors.warning;
      case NiveauRisque.eleve:
        return AppColors.danger;
    }
  }

  static IconData iconeType(TypeMesure t) {
    switch (t) {
      case TypeMesure.pouls:
        return Icons.favorite_rounded;
      case TypeMesure.temperature:
        return Icons.thermostat_rounded;
      case TypeMesure.spo2:
        return Icons.water_drop_rounded;
    }
  }

  static Color couleurType(TypeMesure t) {
    switch (t) {
      case TypeMesure.pouls:
        return AppColors.danger;
      case TypeMesure.temperature:
        return AppColors.warning;
      case TypeMesure.spo2:
        return AppColors.indigo;
    }
  }

  static IconData iconeMotif(MotifAlerte m) {
    switch (m) {
      case MotifAlerte.seuil:
        return Icons.monitor_heart_outlined;
      case MotifAlerte.batterie:
        return Icons.battery_alert_rounded;
    }
  }
}

/// Pastille « Normal / Attention / Urgence ».
class NiveauBadge extends StatelessWidget {
  const NiveauBadge({super.key, required this.niveau, this.compact = false});

  final NiveauAlerte niveau;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final Color c = NiveauStyle.couleur(niveau);
    return Container(
      padding: EdgeInsets.symmetric(horizontal: compact ? 6 : 8, vertical: 3),
      decoration: BoxDecoration(
        color: c.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(NiveauStyle.icone(niveau), size: 14, color: c),
          const SizedBox(width: 4),
          Text(
            niveau.libelle,
            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: c),
          ),
        ],
      ),
    );
  }
}

/// Heure relative courte : « il y a 5 min ».
String ilYa(DateTime d) {
  final Duration e = DateTime.now().difference(d);
  if (e.inSeconds < 60) {
    return "à l'instant";
  }
  if (e.inMinutes < 60) {
    return 'il y a ${e.inMinutes} min';
  }
  if (e.inHours < 24) {
    return 'il y a ${e.inHours} h';
  }
  return 'il y a ${e.inDays} j';
}

String heure(DateTime d) =>
    '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
