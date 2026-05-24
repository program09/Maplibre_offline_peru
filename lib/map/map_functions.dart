import 'dart:convert';
import 'dart:developer';
import 'dart:io';
import 'dart:math' as Math;

import 'package:flutter/services.dart' show rootBundle;
import 'package:maplibre_gl/maplibre_gl.dart';
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';

class MapStyles {
  final MapLibreMapController? mapController;
  MapStyles(this.mapController);

  // Show Satellite Google Style from assets -> map_styles_google.json
  Future<void> loadSatelliteBaseStyle() async {
    if (mapController == null) return;
    try {
      await mapController!.setStyle('assets/map_styles_google.json');
      log('Satellite base style applied.');
    } catch (e) {
      log('Error applying satellite base style: \$e');
    }
  }

  void goTo(double lat, double lng) {
    mapController?.animateCamera(
      CameraUpdate.newCameraPosition(
        CameraPosition(target: LatLng(lat, lng), zoom: 15),
      ),
    );
  }

  // Show MBTiles with styles from assets -> map_styles.json
  Future<void> showMbtiles({
    required String mbtilesPath,
    bool darkMode = false,
  }) async {
    final mbtilesFile = File(mbtilesPath);

    final metadata = <String, String>{};
    final layerNames = <String>[];

    Database? db;

    try {
      db = await openDatabase(mbtilesFile.path, readOnly: true);

      final maps = await db.query('metadata', columns: ['name', 'value']);

      for (final row in maps) {
        final name = row['name'];
        final value = row['value'];

        if (name is String && value is String) {
          metadata[name] = value;
        }
      }

      final jsonStr = metadata['json'];

      if (jsonStr != null) {
        final decoded = jsonDecode(jsonStr);

        if (decoded is Map && decoded['vector_layers'] is List) {
          for (final layer in decoded['vector_layers']) {
            final id = layer['id'];

            if (id is String && id.isNotEmpty) {
              layerNames.add(id);
            }
          }
        }
      }
    } catch (e) {
      log('MBTiles metadata error: $e');
    } finally {
      await db?.close();
    }

    if (layerNames.isEmpty) {
      layerNames.add('layer0');
    }

    Map<String, dynamic> styleJsonMap;

    try {
      final styleStr = await rootBundle.loadString(
        darkMode ? 'assets/map_styles_dart.json' : 'assets/map_styles.json',
      );

      styleJsonMap = jsonDecode(
        styleStr.replaceAll('{mbtiles_path}', mbtilesFile.path),
      );
    } catch (_) {
      styleJsonMap = {
        "version": 8,
        "sources": {
          "offline": {"type": "vector", "url": "mbtiles://${mbtilesFile.path}"},
        },
        "layers": [
          {
            "id": "background",
            "type": "background",
            "paint": {"background-color": "#f4f3f0"},
          },
        ],
      };
    }

    final styleLayers =
        (styleJsonMap['layers'] as List?)?.cast<dynamic>() ?? [];

    const priorities = {
      'background': 0,
      'landuse': 1,
      'water_fill': 2,
      'leisure': 3,
      'building': 4,
      'road_casing': 5,
      'road_fill': 6,
      'road_minor': 7,
      'road_path': 8,
      'waterway': 9,
      'boundary': 10,
    };

    int resolvePriority(String id) {
      if (id.contains('background')) return 0;
      if (id.contains('landuse')) return 1;
      if (id.contains('water_fill')) return 2;
      if (id.contains('leisure')) return 3;
      if (id.contains('building')) return 4;
      if (id.contains('casing')) return 5;
      if (id.contains('fill_motorway') || id.contains('fill_major')) {
        return 6;
      }
      if (id.contains('road_minor')) return 7;
      if (id.contains('road_path')) return 8;
      if (id.contains('waterway')) return 9;
      if (id.contains('boundary')) return 10;

      return 99;
    }

    int insertIndex(String type) {
      final priority = priorities[type] ?? 99;

      for (int i = styleLayers.length - 1; i >= 0; i--) {
        final layer = styleLayers[i];

        if (layer is Map) {
          final id = layer['id']?.toString() ?? '';

          if (resolvePriority(id) <= priority) {
            return i + 1;
          }
        }
      }

      return styleLayers.length;
    }

    void addLayer(String type, Map<String, dynamic> layer) {
      styleLayers.insert(insertIndex(type), layer);
    }

    final styledSourceLayers = <String>{
      for (final layer in styleLayers)
        if (layer is Map && layer['source-layer'] != null)
          layer['source-layer'].toString(),
    };

    for (final layerName in layerNames) {
      if (styledSourceLayers.contains(layerName)) {
        continue;
      }

      final lower = layerName.toLowerCase();

      Map<String, dynamic> base(String type) => {
        "id": "${layerName}_$type",
        "type": type,
        "source": "offline",
        "source-layer": layerName,
      };

      if (lower.contains('water')) {
        addLayer('water_fill', {
          ...base('fill'),
          "filter": [
            "==",
            ["geometry-type"],
            "Polygon",
          ],
          "paint": {"fill-color": "#c9e8fc", "fill-opacity": 1.0},
        });

        addLayer('waterway', {
          ...base('line'),
          "filter": [
            "==",
            ["geometry-type"],
            "LineString",
          ],
          "paint": {"line-color": "#c9e8fc", "line-width": 2.0},
        });

        continue;
      }

      if (lower.contains('road') ||
          lower.contains('street') ||
          lower.contains('highway') ||
          lower.contains('transport') ||
          lower.contains('way') ||
          lower.contains('route')) {
        var roadType = 'road_minor';

        if (lower.contains('motorway') ||
            lower.contains('trunk') ||
            lower.contains('primary') ||
            lower.contains('secondary')) {
          roadType = 'road_casing';
        }

        if (lower.contains('path') ||
            lower.contains('footway') ||
            lower.contains('cycle')) {
          roadType = 'road_path';
        }

        addLayer(roadType, {
          ...base('line'),
          "filter": [
            "==",
            ["geometry-type"],
            "LineString",
          ],
          "layout": {"line-cap": "round", "line-join": "round"},
          "paint": {"line-color": "#ffffff", "line-width": 1.5},
        });

        continue;
      }

      if (lower.contains('building')) {
        addLayer('building', {
          ...base('fill'),
          "filter": [
            "==",
            ["geometry-type"],
            "Polygon",
          ],
          "paint": {
            "fill-color": "#e0deda",
            "fill-opacity": 0.8,
            "fill-outline-color": "#d6d4cf",
          },
        });

        continue;
      }

      if (lower.contains('park') ||
          lower.contains('forest') ||
          lower.contains('green') ||
          lower.contains('garden') ||
          lower.contains('leisure') ||
          lower.contains('nature')) {
        addLayer('landuse', {
          ...base('fill'),
          "filter": [
            "==",
            ["geometry-type"],
            "Polygon",
          ],
          "paint": {"fill-color": "#d0f0d0", "fill-opacity": 0.95},
        });

        continue;
      }

      if (lower.contains('bound') || lower.contains('border')) {
        addLayer('boundary', {
          ...base('line'),
          "filter": [
            "==",
            ["geometry-type"],
            "LineString",
          ],
          "paint": {
            "line-color": "#cbd5e1",
            "line-width": 1.0,
            "line-dasharray": [2, 2],
          },
        });

        continue;
      }

      addLayer('landuse', {
        ...base('fill'),
        "filter": [
          "==",
          ["geometry-type"],
          "Polygon",
        ],
        "paint": {"fill-color": "#eae8e4", "fill-opacity": 0.3},
      });

      addLayer('road_path', {
        ...base('line'),
        "filter": [
          "==",
          ["geometry-type"],
          "LineString",
        ],
        "paint": {"line-color": "#cbd5e1", "line-width": 1.0},
      });

      addLayer('road_path', {
        ...base('circle'),
        "filter": [
          "==",
          ["geometry-type"],
          "Point",
        ],
        "paint": {"circle-radius": 3, "circle-color": "#cbd5e1"},
      });
    }

    styleJsonMap['layers'] = styleLayers;

    final tempDir = await getTemporaryDirectory();

    final styleFile = File('${tempDir.path}/offline_style.json');

    await styleFile.writeAsString(jsonEncode(styleJsonMap));

    final controller = mapController;

    if (controller == null) {
      return;
    }

    await controller.setStyle(styleFile.path);

    Future<bool> moveToCenter() async {
      final center = metadata['center'];

      if (center == null) {
        return false;
      }

      final parts = center.split(',');

      if (parts.length < 2) {
        return false;
      }

      final lng = double.tryParse(parts[0]);
      final lat = double.tryParse(parts[1]);
      final zoom = parts.length >= 3 ? double.tryParse(parts[2]) ?? 12 : 12.0;

      if (lat == null || lng == null) {
        return false;
      }

      await controller.animateCamera(
        CameraUpdate.newCameraPosition(
          CameraPosition(target: LatLng(lat, lng), zoom: zoom),
        ),
      );

      return true;
    }

    Future<bool> moveToBounds() async {
      final bounds = metadata['bounds'];

      if (bounds == null) {
        return false;
      }

      final parts = bounds.split(',');

      if (parts.length != 4) {
        return false;
      }

      final minLng = double.tryParse(parts[0]);
      final minLat = double.tryParse(parts[1]);
      final maxLng = double.tryParse(parts[2]);
      final maxLat = double.tryParse(parts[3]);

      if ([minLng, minLat, maxLng, maxLat].contains(null)) {
        return false;
      }

      await controller.animateCamera(
        CameraUpdate.newCameraPosition(
          CameraPosition(
            target: LatLng((minLat! + maxLat!) / 2, (minLng! + maxLng!) / 2),
            zoom: 10,
          ),
        ),
      );

      return true;
    }

    if (await moveToCenter()) {
      return;
    }

    await moveToBounds();
  }

  Future<void> addPin() async {
    await mapController?.addSymbol(
      SymbolOptions(
        geometry: LatLng(-12.0464, -77.0428),
        iconImage: 'assets/location.png',
        iconSize: 0.1,
      ),
    );

    await mapController?.clearCircles();

    for (var i = 0; i < 10000; i++) {
      final random = Math.Random();
      final lat = -12.2500 + random.nextDouble() * 0.4;
      final lng = -77.2000 + random.nextDouble() * 0.3;
      await mapController?.addCircle(
        CircleOptions(
          geometry: LatLng(lat, lng),
          circleRadius: 10,
          circleColor: '#F87171',
          draggable: false,
        ),
      );
    }

    await mapController?.addLine(
      LineOptions(
        geometry: [
          LatLng(-12.0464, -77.0428),
          LatLng(-12.0400, -77.0423),
          LatLng(-12.0454, -77.0418),
          LatLng(-12.0400, -77.0413),
          LatLng(-12.0464, -77.0428),
        ],
        lineColor: '#F87171',
        lineWidth: 2,
        draggable: true,
      ),
    );

    // Ejemplo con el método addFill (anotación directa)
    await mapController?.addFill(
      FillOptions(
        geometry: [
          [
            LatLng(-12.0453, -77.0300),
            LatLng(-12.0600, -77.0150),
            LatLng(-12.0700, -77.0400),
            LatLng(-12.0550, -77.0550),
            LatLng(-12.0453, -77.0300),
          ],
        ],
        fillColor: '#FF0000',
        fillOpacity: 0.4,
      ),
    );
  }

  /// Carga features desde geodata.json y crea capas de los 4 tipos:
  /// - circle  → puntos (Geometry: Point)
  /// - symbol  → etiquetas sobre los puntos
  /// - line    → líneas de ejemplo
  /// - fill    → polígono de ejemplo
  ///
  /// El tap se maneja con onFeatureTapped en MapScreen.
  Future<void> cargarPuntosDesdeJson() async {
    if (mapController == null) return;

    try {
      // 1. Leer GeoJSON desde assets
      final String jsonString = await rootBundle.loadString(
        'assets/geodata.json',
      );
      final Map<String, dynamic> geojsonData = jsonDecode(jsonString);

      // ── FUENTE DE PUNTOS ────────────────────────────────────────────────────
      // addGeoJsonSource es el método correcto para que onFeatureTapped funcione
      await mapController!.addGeoJsonSource('source-puntos', geojsonData);

      // ── CAPA CIRCLE (puntos) ────────────────────────────────────────────────
      // enableInteraction: true  →  los taps se reportan en onFeatureTapped
      await mapController!.addCircleLayer(
        'source-puntos',
        'layer-circle',
        const CircleLayerProperties(
          circleColor: '#EF4444',
          circleRadius: 10.0,
          circleOpacity: 0.9,
          circleStrokeWidth: 2.0,
          circleStrokeColor: '#FFFFFF',
        ),
        enableInteraction: true,
      );

      // ── CAPA SYMBOL (etiquetas encima del círculo) ──────────────────────────
      // ── CAPA SYMBOL (etiquetas encima del círculo) ──────────────────────────
      await mapController!.addSymbolLayer(
        'source-puntos',
        'layer-symbol',
        const SymbolLayerProperties(
          textField: '{nombre}', 
          // 👇 AÑADE ESTA LÍNEA EXACTAMENTE ASÍ
          textFont: ['Open Sans Regular', 'Arial Unicode MS Regular'], 
          textSize: 12.0,
          textAnchor: 'bottom',
          textOffset: [0.0, -1.5],
          textColor: '#1E293B',
          textHaloColor: '#FFFFFF',
          textHaloWidth: 2.0,
          textAllowOverlap: true,
          textIgnorePlacement: true,
        ),
        enableInteraction: true,
      );

      // ── FUENTE DE LÍNEA de ejemplo ──────────────────────────────────────────
      final lineGeoJson = {
        'type': 'FeatureCollection',
        'features': [
          {
            'type': 'Feature',
            'id': 'linea-01',
            'geometry': {
              'type': 'LineString',
              'coordinates': [
                [-77.0428, -12.0464],
                [-77.0350, -12.0420],
                [-77.0248, -12.0384],
              ],
            },
            'properties': {'nombre': 'Ruta A', 'estado': 'activa'},
          },
        ],
      };
      await mapController!.addGeoJsonSource('source-linea', lineGeoJson);

      // ── CAPA LINE ───────────────────────────────────────────────────────────
      await mapController!.addLineLayer(
        'source-linea',
        'layer-line',
        const LineLayerProperties(
          lineColor: '#3B82F6',
          lineWidth: 3.0,
          lineOpacity: 0.85,
        ),
        enableInteraction: true,
      );

      // ── FUENTE DE POLÍGONO de ejemplo ───────────────────────────────────────
      final fillGeoJson = {
        'type': 'FeatureCollection',
        'features': [
          {
            'type': 'Feature',
            'id': 'zona-01',
            'geometry': {
              'type': 'Polygon',
              'coordinates': [
                [
                  [-77.0500, -12.0550],
                  [-77.0300, -12.0550],
                  [-77.0300, -12.0400],
                  [-77.0500, -12.0400],
                  [-77.0500, -12.0550],
                ],
              ],
            },
            'properties': {'nombre': 'Zona Centro', 'estado': 'activa'},
          },
        ],
      };
      await mapController!.addGeoJsonSource('source-fill', fillGeoJson);

      // ── CAPA FILL (polígono) ────────────────────────────────────────────────
      await mapController!.addFillLayer(
        'source-fill',
        'layer-fill',
        const FillLayerProperties(
          fillColor: '#8B5CF6',
          fillOpacity: 0.25,
          fillOutlineColor: '#7C3AED',
        ),
        enableInteraction: true,
      );

      log('✅ Capas cargadas: circle, symbol, line, fill');
    } catch (e) {
      log('❌ Error al cargar capas: \$e');
    }
  }
}
