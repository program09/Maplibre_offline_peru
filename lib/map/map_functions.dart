import 'dart:developer';
import 'dart:io';

import 'package:maplibre_gl/maplibre_gl.dart';
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';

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
    // Request storage permission if not granted
    await Permission.manageExternalStorage.request();
    final extDir = await getExternalStorageDirectory();
    if (extDir == null) return;

    // Build path to the MBTiles file (stored at /mbtiles/output.mbtiles)
    final path = extDir.path;
    final index = path.indexOf('/Android/data/');
    final base = (index != -1) ? Directory(path.substring(0, index)) : extDir;
    final mbtilesFile = File('${base.path}/mbtiles/output.mbtiles');
    if (!await mbtilesFile.exists()) {
      log('MBTiles file not found at ${mbtilesFile.path}');
      return;
    }

    // Create a simple MapLibre style that loads the vector MBTiles as a source
    final styleJson =
        '''
    {
      "version": 8,
      "sources": {
        "offline": {
          "type": "vector",
          "url": "mbtiles://${mbtilesFile.path}"
        }
      },
      "layers": [
        {
          "id": "offline-fill",
          "type": "fill",
          "source": "offline",
          "source-layer": "layer0",
          "paint": { "fill-color": "#00FF00", "fill-opacity": 0.6 }
        }
      ]
    }
    ''';
    // Write the style JSON to a temporary file and apply it
    final tempDir = await getTemporaryDirectory();
    final styleFile = File('${tempDir.path}/offline_style.json');
    await styleFile.writeAsString(styleJson);
    // Verify that the file was written correctly
    if (await styleFile.exists()) {
      log('Style file created at ${styleFile.path}');
    } else {
      log('Failed to create style file at ${styleFile.path}');
    }
    // Apply the style from the temporary file
    await mapController?.setStyle(Uri.file(styleFile.path).toString());
    log('Applied MBTiles style from ${mbtilesFile.path}');
  }
}
