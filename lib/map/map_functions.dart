import 'dart:convert';
import 'dart:developer';
import 'dart:io';

import 'package:flutter/services.dart' show rootBundle;
import 'package:maplibre_gl/maplibre_gl.dart';
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:sqflite/sqflite.dart';

class MapFunctions {
  MapFunctions();

  MapLibreMapController? mapController;

  void goTo(double lat, double lng) {
    mapController?.animateCamera(
      CameraUpdate.newCameraPosition(
        CameraPosition(target: LatLng(lat, lng), zoom: 15),
      ),
    );

    showMbtiles();
  }

  void showMbtiles() async {
    // 1. Request permissions (useful for external storage)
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
      return;
    }

    // 2. Read MBTiles metadata using sqflite
    final Map<String, String> metadata = {};
    List<String> layerNames = [];

    Database? db;
    try {
      db = await openDatabase(mbtilesFile.path, readOnly: true);
      final List<Map<String, dynamic>> maps = await db.query(
        'metadata',
        columns: ['name', 'value'],
      );
      for (final row in maps) {
        final name = row['name'];
        final value = row['value'];
        if (name is String && value is String) {
          metadata[name] = value;
        }
      }

      // Extract vector layers from 'json' key if it exists
      final jsonStr = metadata['json'];
      if (jsonStr != null) {
        final decoded = jsonDecode(jsonStr);
        if (decoded is Map && decoded['vector_layers'] is List) {
          for (final layer in decoded['vector_layers']) {
            if (layer is Map && layer['id'] != null) {
              layerNames.add(layer['id'] as String);
            }
          }
        }
      }
      log('Read metadata from MBTiles successfully. Layers: $layerNames');
    } catch (e) {
      log('Error reading MBTiles database: $e');
    } finally {
      await db?.close();
    }

    // If no layers were found, use default 'layer0' as fallback
    if (layerNames.isEmpty) {
      layerNames = ['layer0'];
      log('No layers found in metadata, using fallback layer: layer0');
    }

    // 3. Load Style JSON from assets and construct dynamically
    Map<String, dynamic> styleJsonMap = {};
    try {
      final styleStr = await rootBundle.loadString('assets/map_styles.json');
      final updatedStyleStr = styleStr.replaceAll('{mbtiles_path}', mbtilesFile.path);
      styleJsonMap = jsonDecode(updatedStyleStr) as Map<String, dynamic>;
    } catch (e) {
      log('Error loading assets/map_styles.json: $e. Falling back to default styling.');
      // If loading the asset fails, construct a simple default style map
      styleJsonMap = {
        "version": 8,
        "sources": {
          "offline": {"type": "vector", "url": "mbtiles://${mbtilesFile.path}"},
        },
        "layers": [
          {
            "id": "background",
            "type": "background",
            "paint": {"background-color": "#f4f3f0"}
          }
        ]
      };
    }

    final List<dynamic> styleLayers = styleJsonMap['layers'] as List<dynamic>? ?? [];

    // Check which layers from the MBTiles are styled in the assets/map_styles.json
    final Set<String> styledSourceLayers = {};
    for (final layer in styleLayers) {
      if (layer is Map && layer['source-layer'] != null) {
        styledSourceLayers.add(layer['source-layer'] as String);
      }
    }

    // For any layer names found in MBTiles that are NOT styled, append smart fallbacks
    for (final layerName in layerNames) {
      if (!styledSourceLayers.contains(layerName)) {
        log('Layer "$layerName" not found in stylesheet. Generating fallback styles.');
        final lowerName = layerName.toLowerCase();

        if (lowerName.contains('water')) {
          // Fallback Water Fill
          styleLayers.add({
            "id": "${layerName}_fill",
            "type": "fill",
            "source": "offline",
            "source-layer": layerName,
            "filter": ["==", ["geometry-type"], "Polygon"],
            "paint": {
              "fill-color": "#c9e8fc",
              "fill-opacity": 1.0,
            }
          });
          // Fallback Waterway Line
          styleLayers.add({
            "id": "${layerName}_line",
            "type": "line",
            "source": "offline",
            "source-layer": layerName,
            "filter": ["==", ["geometry-type"], "LineString"],
            "paint": {
              "line-color": "#c9e8fc",
              "line-width": 2.0,
            }
          });
        } else if (lowerName.contains('road') ||
            lowerName.contains('street') ||
            lowerName.contains('highway') ||
            lowerName.contains('transport') ||
            lowerName.contains('way') ||
            lowerName.contains('route')) {
          // Fallback Road Line
          styleLayers.add({
            "id": "${layerName}_line",
            "type": "line",
            "source": "offline",
            "source-layer": layerName,
            "filter": ["==", ["geometry-type"], "LineString"],
            "layout": {
              "line-cap": "round",
              "line-join": "round",
            },
            "paint": {
              "line-color": "#ffffff",
              "line-width": 1.5,
            }
          });
        } else if (lowerName.contains('building')) {
          // Fallback Building Fill
          styleLayers.add({
            "id": "${layerName}_fill",
            "type": "fill",
            "source": "offline",
            "source-layer": layerName,
            "filter": ["==", ["geometry-type"], "Polygon"],
            "paint": {
              "fill-color": "#e0deda",
              "fill-opacity": 0.8,
              "fill-outline-color": "#d6d4cf",
            }
          });
        } else if (lowerName.contains('park') ||
            lowerName.contains('forest') ||
            lowerName.contains('green') ||
            lowerName.contains('garden') ||
            lowerName.contains('leisure') ||
            lowerName.contains('nature')) {
          // Fallback Park/Green Fill
          styleLayers.add({
            "id": "${layerName}_fill",
            "type": "fill",
            "source": "offline",
            "source-layer": layerName,
            "filter": ["==", ["geometry-type"], "Polygon"],
            "paint": {
              "fill-color": "#d0f0d0",
              "fill-opacity": 0.95,
            }
          });
        } else if (lowerName.contains('bound') || lowerName.contains('border')) {
          // Fallback Boundary Line
          styleLayers.add({
            "id": "${layerName}_line",
            "type": "line",
            "source": "offline",
            "source-layer": layerName,
            "filter": ["==", ["geometry-type"], "LineString"],
            "paint": {
              "line-color": "#cbd5e1",
              "line-width": 1.0,
              "line-dasharray": [2, 2],
            }
          });
        } else {
          // General Neutral Fallback (Polygon)
          styleLayers.add({
            "id": "${layerName}_fill",
            "type": "fill",
            "source": "offline",
            "source-layer": layerName,
            "filter": ["==", ["geometry-type"], "Polygon"],
            "paint": {
              "fill-color": "#eae8e4",
              "fill-opacity": 0.3,
            }
          });
          // General Neutral Fallback (LineString)
          styleLayers.add({
            "id": "${layerName}_line",
            "type": "line",
            "source": "offline",
            "source-layer": layerName,
            "filter": ["==", ["geometry-type"], "LineString"],
            "paint": {
              "line-color": "#cbd5e1",
              "line-width": 1.0,
            }
          });
          // General Neutral Fallback (Point)
          styleLayers.add({
            "id": "${layerName}_circle",
            "type": "circle",
            "source": "offline",
            "source-layer": layerName,
            "filter": ["==", ["geometry-type"], "Point"],
            "paint": {
              "circle-radius": 3,
              "circle-color": "#cbd5e1",
            }
          });
        }
      }
    }

    styleJsonMap['layers'] = styleLayers;
    final styleJson = jsonEncode(styleJsonMap);

    // 4. Write the style JSON to a temporary file
    final tempDir = await getTemporaryDirectory();
    final styleFile = File('${tempDir.path}/offline_style.json');
    await styleFile.writeAsString(styleJson);
    log('Style file created at ${styleFile.path}');

    // 5. Apply style and move camera to map center
    if (mapController != null) {
      await mapController!.setStyle(styleFile.path);
      log('Applied dynamic MBTiles style');

      // Try to center camera based on center or bounds from metadata
      bool cameraMoved = false;

      final centerStr = metadata['center'];
      if (centerStr != null) {
        final parts = centerStr.split(',');
        if (parts.length >= 2) {
          final lng = double.tryParse(parts[0]);
          final lat = double.tryParse(parts[1]);
          double zoom = 12.0;
          if (parts.length >= 3) {
            zoom = double.tryParse(parts[2]) ?? 12.0;
          }
          if (lat != null && lng != null) {
            log(
              'Centering camera on MBTiles center: Lat $lat, Lng $lng, Zoom $zoom',
            );
            mapController!.animateCamera(
              CameraUpdate.newCameraPosition(
                CameraPosition(target: LatLng(lat, lng), zoom: zoom),
              ),
            );
            cameraMoved = true;
          }
        }
      }

      if (!cameraMoved) {
        final boundsStr = metadata['bounds'];
        if (boundsStr != null) {
          final parts = boundsStr.split(',');
          if (parts.length == 4) {
            final minLng = double.tryParse(parts[0]);
            final minLat = double.tryParse(parts[1]);
            final maxLng = double.tryParse(parts[2]);
            final maxLat = double.tryParse(parts[3]);
            if (minLng != null &&
                minLat != null &&
                maxLng != null &&
                maxLat != null) {
              final centerLat = (minLat + maxLat) / 2;
              final centerLng = (minLng + maxLng) / 2;
              log(
                'Centering camera on MBTiles bounds center: Lat $centerLat, Lng $centerLng',
              );
              mapController!.animateCamera(
                CameraUpdate.newCameraPosition(
                  CameraPosition(
                    target: LatLng(centerLat, centerLng),
                    zoom: 10,
                  ),
                ),
              );
              cameraMoved = true;
            }
          }
        }
      }

      if (!cameraMoved) {
        log(
          'No center or bounds found in metadata. Camera remains at current position.',
        );
      }
    }
  }
}
