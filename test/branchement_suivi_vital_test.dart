import 'package:flutter_test/flutter_test.dart';

import 'package:projet/features/ambulance_dispatch/presentation/providers/branchement_suivi_vital.dart';
import 'package:projet/features/patient_monitoring/data/capteurs/source_vitale.dart';
import 'package:projet/features/patient_monitoring/domain/models/dispositif.dart';
import 'package:projet/features/patient_monitoring/domain/passerelle_urgence.dart';

void main() {
  test('Module 3 branché sur le module 2 : montre et passerelle urgence', () {
    expect(SourcesVitales.montreDisponible, isFalse);
    expect(PasserelleUrgence.instance.disponible, isFalse);

    brancherSuiviVital();

    expect(SourcesVitales.montreDisponible, isTrue);
    expect(PasserelleUrgence.instance, isA<PasserelleAmbulances>());
    expect(PasserelleUrgence.instance.disponible, isTrue);

    const Dispositif montre = Dispositif(patientId: 1, identifiantBle: 'A4:CF:12:8B:3E:01');
    final SourceVitale source = SourcesVitales.fabriqueMontre!(montre);
    expect(source, isA<MontreModule3Source>());
    expect(source.identifiant, 'A4:CF:12:8B:3E:01');
    expect(source.nom, 'Montre Mibro C2');
  });
}
