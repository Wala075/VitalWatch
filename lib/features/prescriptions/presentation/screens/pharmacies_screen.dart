import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart' show LatLng;
import 'package:url_launcher/url_launcher.dart';

import '../../../../core/services/app_database.dart';
import '../../../../core/theme/app_colors.dart';
import '../../data/api/pharmacies_api.dart';
import '../widgets/elements_ui.dart';

/// Patient : carte des pharmacies de toute la Tunisie (OpenStreetMap) et
/// liste des plus proches de son adresse.
///
/// La liste enregistrée dans l'app s'affiche tout de suite, puis elle est
/// mise à jour en ligne si un serveur Overpass répond.
class PharmaciesScreen extends StatefulWidget {
  const PharmaciesScreen({super.key, required this.patientId});

  final int patientId;

  @override
  State<PharmaciesScreen> createState() => _PharmaciesScreenState();
}

class _PharmaciesScreenState extends State<PharmaciesScreen> {
  /// Vue de départ : tout le pays.
  static const LatLng _centreTunisie = LatLng(34.2, 9.6);
  static const double _zoomTunisie = 6.2;
  static const double _zoomVille = 13.5;

  /// Nombre de pharmacies affichées dans l'onglet Liste.
  static const int _maxListe = 50;

  final PharmaciesApi _api = PharmaciesApi();
  final MapController _carte = MapController();

  List<Pharmacie> _pharmacies = [];
  PositionPatient? _position;
  String? _adresse;
  bool _chargement = true;
  bool _miseAJour = false;
  bool _enLigne = false;
  int _vue = 0;

  @override
  void initState() {
    super.initState();
    _charger();
  }

  @override
  void dispose() {
    _carte.dispose();
    super.dispose();
  }

  Future<void> _charger() async {
    setState(() {
      _chargement = _pharmacies.isEmpty;
      _miseAJour = true;
    });

    // 1. Liste enregistrée : affichage immédiat.
    if (_pharmacies.isEmpty) {
      final List<Pharmacie> locales = await _api.enregistrees();
      if (!mounted) {
        return;
      }
      setState(() {
        _pharmacies = _trier(locales, _position);
        _chargement = locales.isEmpty;
      });
    }

    // 2. Position du patient d'après l'adresse de sa fiche.
    if (_position == null) {
      final String adresse = await _lireAdresse();
      final PositionPatient? position = await _api.positionDepuisAdresse(adresse);
      if (!mounted) {
        return;
      }
      setState(() {
        _adresse = adresse.isEmpty ? null : adresse;
        _position = position;
        _pharmacies = _trier(_pharmacies, position);
      });
    }

    // 3. Mise à jour en ligne.
    final List<Pharmacie>? recentes = await _api.enLigne();
    if (!mounted) {
      return;
    }
    setState(() {
      if (recentes != null) {
        _pharmacies = _trier(recentes, _position);
        _enLigne = true;
      }
      _chargement = false;
      _miseAJour = false;
    });
  }

  Future<String> _lireAdresse() async {
    try {
      final db = await AppDatabase.instance.database;
      final List<Map<String, Object?>> rows = await db.query(
        'patients',
        columns: ['adresse'],
        where: 'id = ?',
        whereArgs: [widget.patientId],
        limit: 1,
      );
      if (rows.isNotEmpty) {
        return ((rows.first['adresse'] as String?) ?? '').trim();
      }
    } catch (_) {
      // Sans adresse, la carte du pays reste utilisable.
    }
    return '';
  }

  /// Nouvelle liste triée : par distance si la position est connue, sinon par nom.
  static List<Pharmacie> _trier(List<Pharmacie> liste, PositionPatient? position) {
    final List<Pharmacie> res = List<Pharmacie>.of(liste);
    if (position == null) {
      res.sort((Pharmacie a, Pharmacie b) => a.nom.compareTo(b.nom));
    } else {
      res.sort(
        (Pharmacie a, Pharmacie b) =>
            PharmaciesApi.distanceKm(position, a).compareTo(PharmaciesApi.distanceKm(position, b)),
      );
    }
    return res;
  }

  Future<void> _ouvrirLien(Uri uri, String erreur) async {
    bool ouvert = false;
    try {
      ouvert = await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      ouvert = false;
    }
    if (!ouvert && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(erreur)));
    }
  }

  void _itineraire(Pharmacie p) {
    _ouvrirLien(PharmaciesApi.itineraire(p), 'Aucune application de cartes installée');
  }

  void _appeler(String telephone) {
    // Plusieurs numéros possibles, séparés par « ; » : on garde le premier.
    final String numero = telephone.split(';').first.replaceAll(RegExp(r'[^0-9+]'), '');
    _ouvrirLien(Uri(scheme: 'tel', path: numero), "Impossible d'ouvrir le téléphone");
  }

  String? _distance(Pharmacie p) {
    final PositionPatient? position = _position;
    if (position == null) {
      return null;
    }
    return '${PharmaciesApi.distanceKm(position, p).toStringAsFixed(1)} km';
  }

  /// Fiche d'une pharmacie touchée sur la carte ou dans la liste.
  void _fiche(Pharmacie p) {
    final String? distance = _distance(p);
    final String? telephone = p.telephone;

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
                Text(p.nom, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
                const SizedBox(height: 10),
                if (distance != null) _Info(Icons.near_me_outlined, '$distance de votre adresse'),
                _Info(Icons.place_outlined, p.adresse ?? 'Adresse non renseignée'),
                if (telephone != null) _Info(Icons.phone_outlined, telephone),
                if (p.horaires != null) _Info(Icons.schedule_rounded, p.horaires!),
                const SizedBox(height: 14),
                FilledButton.icon(
                  onPressed: () {
                    Navigator.pop(ctx);
                    _itineraire(p);
                  },
                  icon: const Icon(Icons.directions_rounded),
                  label: const Text('Itinéraire'),
                ),
                if (telephone != null)
                  OutlinedButton.icon(
                    onPressed: () {
                      Navigator.pop(ctx);
                      _appeler(telephone);
                    },
                    icon: const Icon(Icons.phone_rounded),
                    label: const Text('Appeler'),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final String etat = _enLigne
        ? 'à jour'
        : _miseAJour
            ? 'mise à jour…'
            : 'liste enregistrée';

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            EnTetePage(
              surtitre: _pharmacies.isEmpty
                  ? 'Toute la Tunisie'
                  : '${_pharmacies.length} en Tunisie · $etat',
              titre: 'Pharmacies',
            ),
            if (_pharmacies.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
                child: SegmentedButton<int>(
                  segments: const [
                    ButtonSegment<int>(
                      value: 0,
                      icon: Icon(Icons.map_outlined),
                      label: Text('Carte'),
                    ),
                    ButtonSegment<int>(
                      value: 1,
                      icon: Icon(Icons.format_list_bulleted_rounded),
                      label: Text('Liste'),
                    ),
                  ],
                  selected: {_vue},
                  onSelectionChanged: (Set<int> s) => setState(() => _vue = s.first),
                ),
              ),
            Expanded(
              child: _chargement
                  ? const Center(child: CircularProgressIndicator())
                  : _pharmacies.isEmpty
                      ? _vide()
                      : IndexedStack(
                          index: _vue,
                          sizing: StackFit.expand,
                          children: [_vueCarte(), _vueListe()],
                        ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _vide() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.location_off_outlined, size: 48, color: AppColors.textSecondary),
            const SizedBox(height: 12),
            const Text(
              'Les serveurs OpenStreetMap ne répondent pas. Vérifiez votre connexion internet.',
              textAlign: TextAlign.center,
              style: TextStyle(color: AppColors.textSecondary),
            ),
            const SizedBox(height: 16),
            TextButton.icon(
              onPressed: _charger,
              icon: const Icon(Icons.refresh_rounded),
              label: const Text('Réessayer'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _vueCarte() {
    final PositionPatient? position = _position;
    final LatLng? moi = position == null ? null : LatLng(position.latitude, position.longitude);

    return Stack(
      fit: StackFit.expand,
      children: [
        FlutterMap(
          mapController: _carte,
          options: MapOptions(
            initialCenter: _centreTunisie,
            initialZoom: _zoomTunisie,
            minZoom: 5,
            maxZoom: 18,
            // Vue éloignée : toucher la carte rapproche de l'endroit touché.
            onTap: (TapPosition _, LatLng p) {
              final double zoom = _carte.camera.zoom;
              if (zoom < _CouchePharmacies.zoomDetail) {
                _carte.move(p, zoom + 2.5);
              }
            },
            interactionOptions: const InteractionOptions(
              flags: InteractiveFlag.all & ~InteractiveFlag.rotate,
            ),
          ),
          children: [
            TileLayer(
              urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
              userAgentPackageName: 'tn.vitalwatch.app',
            ),
            _CouchePharmacies(pharmacies: _pharmacies, onTap: _fiche),
            if (moi != null)
              MarkerLayer(
                markers: [
                  Marker(
                    point: moi,
                    width: 24,
                    height: 24,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: AppColors.indigo,
                        shape: BoxShape.circle,
                        border: Border.all(color: Colors.white, width: 4),
                      ),
                    ),
                  ),
                ],
              ),
            SimpleAttributionWidget(source: const Text('OpenStreetMap contributors')),
          ],
        ),
        Positioned(
          right: 16,
          top: 12,
          child: Column(
            children: [
              if (moi != null) ...[
                FloatingActionButton.small(
                  heroTag: 'pharmacies_moi',
                  tooltip: 'Près de chez moi',
                  onPressed: () => _carte.move(moi, _zoomVille),
                  child: const Icon(Icons.my_location_rounded),
                ),
                const SizedBox(height: 8),
              ],
              FloatingActionButton.small(
                heroTag: 'pharmacies_pays',
                tooltip: 'Toute la Tunisie',
                onPressed: () => _carte.move(_centreTunisie, _zoomTunisie),
                child: const Icon(Icons.zoom_out_map_rounded),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _vueListe() {
    final int total = _pharmacies.length < _maxListe ? _pharmacies.length : _maxListe;
    final String? adresse = _adresse;

    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 40),
      itemCount: total + 1,
      separatorBuilder: (_, _) => const SizedBox(height: 8),
      itemBuilder: (BuildContext context, int i) {
        if (i == 0) {
          return Text(
            _position == null
                ? 'Votre adresse est introuvable : pharmacies triées par nom.'
                : 'Les plus proches de votre adresse ($adresse)',
            style: const TextStyle(color: AppColors.textSecondary),
          );
        }
        final Pharmacie p = _pharmacies[i - 1];
        final String details =
            [_distance(p), p.adresse].whereType<String>().join(' · ');
        return Card(
          margin: EdgeInsets.zero,
          child: ListTile(
            leading: const Icon(Icons.local_pharmacy_outlined, color: AppColors.primary),
            title: Text(p.nom, style: const TextStyle(fontWeight: FontWeight.w700)),
            subtitle: details.isEmpty ? null : Text(details),
            trailing: IconButton(
              tooltip: 'Itinéraire',
              icon: const Icon(Icons.directions_rounded, color: AppColors.primary),
              onPressed: () => _itineraire(p),
            ),
            onTap: () => _fiche(p),
          ),
        );
      },
    );
  }
}

/// Pharmacies sur la carte : des points quand on voit tout le pays (rapide
/// même avec des centaines de pharmacies), des icônes à toucher de près.
class _CouchePharmacies extends StatelessWidget {
  const _CouchePharmacies({required this.pharmacies, required this.onTap});

  static const double zoomDetail = 11.5;

  final List<Pharmacie> pharmacies;
  final ValueChanged<Pharmacie> onTap;

  @override
  Widget build(BuildContext context) {
    final MapCamera camera = MapCamera.of(context);

    if (camera.zoom < zoomDetail) {
      return CircleLayer(
        circles: [
          for (final Pharmacie p in pharmacies)
            CircleMarker(
              point: LatLng(p.latitude, p.longitude),
              radius: camera.zoom < 8 ? 4 : 6,
              color: AppColors.success,
              borderColor: Colors.white,
              borderStrokeWidth: 1,
            ),
        ],
      );
    }

    final LatLngBounds zone = camera.visibleBounds;
    return MarkerLayer(
      markers: [
        for (final Pharmacie p in pharmacies)
          if (zone.contains(LatLng(p.latitude, p.longitude)))
            Marker(
              point: LatLng(p.latitude, p.longitude),
              width: 36,
              height: 36,
              child: GestureDetector(
                onTap: () => onTap(p),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: AppColors.success,
                    shape: BoxShape.circle,
                    border: Border.all(color: Colors.white, width: 2),
                  ),
                  child: const Icon(Icons.local_pharmacy_rounded, color: Colors.white, size: 20),
                ),
              ),
            ),
      ],
    );
  }
}

class _Info extends StatelessWidget {
  const _Info(this.icone, this.texte);

  final IconData icone;
  final String texte;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icone, size: 18, color: AppColors.textSecondary),
          const SizedBox(width: 8),
          Expanded(child: Text(texte)),
        ],
      ),
    );
  }
}
