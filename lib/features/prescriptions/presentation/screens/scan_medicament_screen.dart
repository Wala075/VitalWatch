import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

/// Scan du code-barres d'une boîte de médicament (pharmacien).
/// Renvoie le code lu (EAN-13, EAN-8, UPC, Code 128…).
class ScanMedicamentScreen extends StatefulWidget {
  const ScanMedicamentScreen({super.key});

  @override
  State<ScanMedicamentScreen> createState() => _ScanMedicamentScreenState();
}

class _ScanMedicamentScreenState extends State<ScanMedicamentScreen> {
  final MobileScannerController _controller = MobileScannerController(
    formats: const [
      BarcodeFormat.ean13,
      BarcodeFormat.ean8,
      BarcodeFormat.upcA,
      BarcodeFormat.upcE,
      BarcodeFormat.code128,
      BarcodeFormat.code39,
      BarcodeFormat.itf14,
    ],
  );
  bool _lu = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _detecter(BarcodeCapture capture) {
    if (_lu) {
      return;
    }
    for (final Barcode b in capture.barcodes) {
      final String? valeur = b.rawValue;
      if (valeur != null && valeur.isNotEmpty) {
        _lu = true;
        Navigator.pop(context, valeur);
        return;
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Scanner le médicament')),
      body: Stack(
        children: [
          MobileScanner(controller: _controller, onDetect: _detecter),
          Center(
            child: Container(
              width: 280,
              height: 160,
              decoration: BoxDecoration(
                border: Border.all(color: Colors.white, width: 3),
                borderRadius: BorderRadius.circular(24),
              ),
            ),
          ),
          const Positioned(
            left: 24,
            right: 24,
            bottom: 40,
            child: Text(
              'Placez le code-barres de la boîte dans le cadre',
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }
}
