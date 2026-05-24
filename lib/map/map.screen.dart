import 'package:flutter/material.dart';
import 'package:maplibre_gl/maplibre_gl.dart';
import 'package:maps_offline/map/map_functions.dart';

class MapScreen extends StatefulWidget {
  const MapScreen({super.key});

  @override
  State<MapScreen> createState() => _MapScreenState();
}

class _MapScreenState extends State<MapScreen> {
  final functions = MapFunctions();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Mapas'),
        actions: [
          ElevatedButton(
            onPressed: () => functions.goTo(-12.0464, -77.0428),
            child: const Text('Ir a Lima'),
          ),
        ],
      ),
      body: Stack(
        children: [
          MapLibreMap(
            // ignore: avoid_redundant_argument_values --- EXAMPLE ---
            // styleString: 'https://demotiles.maplibre.org/style.json',
            onMapCreated: (c) => functions.mapController = c,
            initialCameraPosition: const CameraPosition(
              target: LatLng(0, 0),
              zoom: 1.0,
            ),
          ),
        ],
      ),
    );
  }
}
