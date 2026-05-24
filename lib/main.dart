import 'package:flutter/material.dart';
import 'package:maps_offline/map/map.screen.dart';
import 'package:permission_handler/permission_handler.dart';
import 'home_screen.dart';

void main() {
  runApp(const MainApp());
}

class MainApp extends StatelessWidget {
  const MainApp({super.key});

  Future<void> initializeApp() async {
    WidgetsFlutterBinding.ensureInitialized();

    try {
      await Permission.storage.request();
      await Permission.manageExternalStorage.request();
      await Permission.location.request();
      await Permission.locationAlways.request();
      await Permission.locationWhenInUse.request();
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    initializeApp();
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Maps Offline',
      initialRoute: '/',
      routes: {
        '/': (context) => const HomeScreen(),
        '/map': (context) => const MapScreen(),
      },
    );
  }
}
