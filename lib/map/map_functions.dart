import 'dart:convert';
import 'dart:developer';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/services.dart' show rootBundle;
import 'package:maplibre_gl/maplibre_gl.dart';
import 'package:path_provider/path_provider.dart';

class MapStyles {
  final MapLibreMapController? mapController;
  MapStyles(this.mapController);

  Future<void> loadSatelliteBaseStyle() async {
    if (mapController == null) return;
    try {
      await mapController!.setStyle('assets/map_styles_google.json');
      log('Satellite base style applied.');
    } catch (e) {
      log('Error applying satellite base style: \$e');
    }
  }

  void goToPosition(
    MapLibreMapController mapController, {
    required LatLng latLng,
    double zoom = 16,
    Duration duration = const Duration(seconds: 1),
  }) {
    mapController.animateCamera(
      CameraUpdate.newCameraPosition(CameraPosition(target: latLng, zoom: 15)),
      duration: duration,
    );
  }

  Future<bool> showMbtiles(
    MapLibreMapController mapController, {
    required String mbtilesPath,
    bool darkMode = false,
  }) async {
    final mbtilesFile = File(mbtilesPath);
    if (!await mbtilesFile.exists()) return false;

    // final metadata = <String, String>{};
    // Database? db;
    // try {
    //   db = await openDatabase(mbtilesFile.path, readOnly: true);
    //   final maps = await db.query('metadata', columns: ['name', 'value']);
    //   for (final row in maps) {
    //     metadata[row['name'] as String] = row['value'] as String;
    //   }
    // } catch (_) {
    //   return false;
    // } finally {
    //   await db?.close();
    // }

    try {
      final styleStr = await rootBundle.loadString(
        darkMode ? 'assets/map_styles_dart.json' : 'assets/map_styles.json',
      );

      final finalStyle = styleStr.replaceAll(
        '{mbtiles_path}',
        mbtilesFile.path,
      );
      final tempFile = File(
        '${(await getTemporaryDirectory()).path}/offline_style.json',
      );
      await tempFile.writeAsString(finalStyle);
      await mapController.setStyle(tempFile.path);
      // _applyCameraPosition(mapController, metadata);
      // mapController.moveCamera(CameraUpdate.tiltTo(30.0));
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<LatLngBounds> getBoundsVisibleRegion(
    MapLibreMapController mapController,
  ) async {
    final visibleRegion = await mapController.getVisibleRegion();
    final latLng = visibleRegion.northeast;
    final latLng2 = visibleRegion.southwest;
    final bounds = LatLngBounds(northeast: latLng, southwest: latLng2);
    return bounds;
  }

  double onChangeZoom(MapLibreMapController mapController) {
    final zoom = mapController.cameraPosition?.zoom ?? 0.0;
    return zoom;
  }

  // void _applyCameraPosition(
  //   MapLibreMapController controller,
  //   Map<String, String> metadata,
  // ) {
  //   final centerStr = metadata['center'];
  //   if (centerStr == null) return;

  //   final parts = centerStr.split(',');
  //   if (parts.length < 2) return;

  //   final lng = double.tryParse(parts[0]);
  //   final lat = double.tryParse(parts[1]);
  //   final zoom = parts.length >= 3 ? double.tryParse(parts[2]) ?? 12.0 : 12.0;

  //   if (lat != null && lng != null) {
  //     controller.moveCamera(
  //       CameraUpdate.newCameraPosition(
  //         CameraPosition(target: LatLng(lat, lng), zoom: zoom, tilt: 60),
  //       ),
  //     );
  //   }
  // }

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
      final random = math.Random();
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
