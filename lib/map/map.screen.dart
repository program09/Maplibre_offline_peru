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

  // Estado del feature tapeado
  String? _tappedFeatureId;
  String? _tappedLayerId;
  String? _tappedFeatureName;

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

  bool _isSettingStyle = false;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Mapas'),
        actions: [
          ElevatedButton(
            onPressed: () async {
              // await _functions?.addPin();
              _functions?.cargarPuntosDesdeJson();
            },
            child: const Text('Agregar Pin'),
          ),
          ElevatedButton(
            onPressed: () async {
              await _functions?.showMbtiles(
                _mapController!,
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

              // ✅ CORRECTO para capas GeoJSON (addGeoJsonSource + addCircleLayer/etc.)
              // onCircleTapped SOLO funciona con addCircle() (anotaciones), NO con capas GeoJSON.
              controller.onFeatureTapped.add((
                point,
                coordinates,
                id,
                layerId,
                annotation,
              ) {
                log('📌 Feature tapped → id: $id | layer: $layerId');

                if (mounted) {
                  setState(() {
                    _tappedFeatureId = id;
                    _tappedLayerId = layerId;
                    // El nombre viene en las properties del GeoJSON
                    // (No disponible directamente aquí — usar queryRenderedFeatures si se necesita)
                    _tappedFeatureName = null; // se actualiza más abajo
                  });

                  // Consultar propiedades del feature
                  _mapController
                      ?.queryRenderedFeatures(point, [layerId], null)
                      .then((features) {
                        if (features.isNotEmpty && mounted) {
                          final props =
                              features.first['properties']
                                  as Map<String, dynamic>?;
                          setState(() {
                            _tappedFeatureName =
                                props?['nombre']?.toString() ?? id;
                          });
                          log('📋 Properties: $props');
                        }
                      });
                }
              });
            },
            initialCameraPosition: const CameraPosition(
              target: LatLng(0, 0),
              zoom: 1.0,
            ),
            onUserLocationUpdated: (location) {
              log('User location updated => ${location.position}');
            },
            onCameraTrackingChanged: (mode) {
              log('Camera tracking changed => $mode');
            },
            
            onStyleLoadedCallback: () async {
              if (!_isSettingStyle) {
                _isSettingStyle = true;

                final String path = await pathmbt();

                if (path.isNotEmpty) {
                  await _functions!.showMbtiles(
                    _mapController!,
                    mbtilesPath: path,
                    darkMode: false,
                  );
                } else {
                  await _functions?.loadSatelliteBaseStyle();
                }
              }
              final zoom = _mapController?.cameraPosition?.zoom ?? 1.0;
              debugPrint('INITIAL ZOOM => $zoom');
              if (mounted) setState(() => _currentZoom = zoom);
            },
            onCameraMove: (CameraPosition position) async {
              debugPrint('ZOOM change => ${position.zoom}');
              if (mounted) setState(() => _currentZoom = position.zoom);
              // await _functions?.getBoundsVisibleRegion(_mapController!);
            },
            onCameraIdle: () {
              final zoom = _mapController?.cameraPosition?.zoom ?? _currentZoom;
              debugPrint('CAMERA IDLE $zoom');
              if (mounted) setState(() => _currentZoom = zoom);
            },
            onMapClick: (point, coordinates) {
              _functions?.onChangeZoom(_mapController!);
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
            translucentTextureSurface: true,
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

          // Feature tap info overlay
          if (_tappedFeatureId != null)
            Positioned(
              bottom: 80,
              left: 16,
              right: 16,
              child: AnimatedOpacity(
                opacity: _tappedFeatureId != null ? 1.0 : 0.0,
                duration: const Duration(milliseconds: 250),
                child: Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(16),
                    boxShadow: const [
                      BoxShadow(
                        color: Colors.black26,
                        blurRadius: 12,
                        offset: Offset(0, 4),
                      ),
                    ],
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(
                          color: const Color(0xFFEF4444).withOpacity(0.12),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: const Icon(
                          Icons.place_rounded,
                          color: Color(0xFFEF4444),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              _tappedFeatureName ?? _tappedFeatureId!,
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                                fontSize: 14,
                                color: Color(0xFF1E293B),
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              'ID: $_tappedFeatureId',
                              style: const TextStyle(
                                fontSize: 11,
                                color: Color(0xFF64748B),
                              ),
                            ),
                            Text(
                              'Capa: $_tappedLayerId',
                              style: const TextStyle(
                                fontSize: 11,
                                color: Color(0xFF94A3B8),
                              ),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        icon: const Icon(
                          Icons.close,
                          size: 18,
                          color: Color(0xFF94A3B8),
                        ),
                        onPressed: () =>
                            setState(() => _tappedFeatureId = null),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
