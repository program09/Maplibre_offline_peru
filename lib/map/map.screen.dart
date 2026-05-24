import 'dart:developer';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:maplibre_gl/maplibre_gl.dart';
import 'package:maps_offline/map/map_functions.dart';
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';

class MapScreen extends StatefulWidget {
  const MapScreen({super.key});

  @override
  State<MapScreen> createState() => _MapScreenState();
}

class _MapScreenState extends State<MapScreen> {
  MapLibreMapController? _mapController;
  MapStyles? _functions;
  double _currentZoom = 1.0;

  Future<String> pathmbt() async {
    try {
      await Permission.storage.request();
      await Permission.manageExternalStorage.request();
    } catch (e) {
      log('Error requesting permissions: $e');
    }

    final List<String> pathsToCheck = [];

    // User's original path (External storage root, e.g., /storage/emulated/0/mbtiles/output.mbtiles on Android)
    try {
      final extDir = await getExternalStorageDirectory();
      if (extDir != null) {
        final path = extDir.path;
        final index = path.indexOf('/Android/data/');
        final base = (index != -1)
            ? Directory(path.substring(0, index))
            : extDir;
        pathsToCheck.add('${base.path}/mbtiles/output.mbtiles');
      }
    } catch (_) {}

    // Safe App Documents paths (no permissions required)
    String appDocPath = '';
    try {
      final appDocDir = await getApplicationDocumentsDirectory();
      appDocPath = appDocDir.path;
      pathsToCheck.add('$appDocPath/output.mbtiles');
      pathsToCheck.add('$appDocPath/mbtiles/output.mbtiles');
    } catch (_) {}

    // Temp path
    try {
      final tempDir = await getTemporaryDirectory();
      pathsToCheck.add('${tempDir.path}/output.mbtiles');
    } catch (_) {}

    File? mbtilesFile;
    for (final p in pathsToCheck) {
      final file = File(p);
      log('Checking if MBTiles exists at: $p');
      if (await file.exists()) {
        mbtilesFile = file;
        log('Found MBTiles file at: $p');
        break;
      }
    }

    if (mbtilesFile == null) {
      log('MBTiles file not found in any of the checked locations.');
      if (appDocPath.isNotEmpty) {
        log(
          'TIP: You can copy your output.mbtiles file to the app documents directory: $appDocPath/output.mbtiles',
        );
      }
      return '';
    }

    return mbtilesFile.path;
  }

  @override
  void dispose() {
    _mapController?.dispose();
    super.dispose();
  }

  bool themes = false;
  bool switchDark() {
    themes = !themes;
    return themes;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Mapas'),
        actions: [
          ElevatedButton(
            onPressed: () async {
              await _functions?.showMbtiles(
                mbtilesPath: await pathmbt(),
                darkMode: switchDark(),
              );
            },
            child: const Text('Dark'),
          ),
        ],
      ),
      body: Stack(
        children: [
          MapLibreMap(
            onMapCreated: (MapLibreMapController controller) async {
              _mapController = controller;
              _functions = MapStyles(_mapController);
              await _functions!.showMbtiles(
                mbtilesPath: await pathmbt(),
                darkMode: false,
              );
            },
            initialCameraPosition: const CameraPosition(
              target: LatLng(0, 0),
              zoom: 1.0,
            ),
            onStyleLoadedCallback: () {
              final zoom = _mapController?.cameraPosition?.zoom ?? 1.0;
              debugPrint('INITIAL ZOOM => $zoom');
              if (mounted) setState(() => _currentZoom = zoom);
            },
            onCameraMove: (CameraPosition position) {
              debugPrint('ZOOM => ${position.zoom}');
              if (mounted) setState(() => _currentZoom = position.zoom);
            },
            onCameraIdle: () {
              final zoom = _mapController?.cameraPosition?.zoom ?? _currentZoom;
              debugPrint('CAMERA IDLE $zoom');
              if (mounted) setState(() => _currentZoom = zoom);
            },
            myLocationEnabled: true,
            compassEnabled: true,
            myLocationTrackingMode: MyLocationTrackingMode.tracking,
            zoomGesturesEnabled: true,
            scrollGesturesEnabled: true,
            rotateGesturesEnabled: true,
            tiltGesturesEnabled: true,
            doubleClickZoomEnabled: true,
            trackCameraPosition: true,
          ),
          // Zoom level indicator overlay
          Positioned(
            bottom: 24,
            right: 16,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: Colors.black.withOpacity(0.65),
                borderRadius: BorderRadius.circular(20),
                boxShadow: const [
                  BoxShadow(
                    color: Colors.black26,
                    blurRadius: 6,
                    offset: Offset(0, 2),
                  ),
                ],
              ),
              child: Text(
                'Zoom: ${_currentZoom.toStringAsFixed(2)}',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 0.5,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
