import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'capture/screen_capture.dart';
import 'cast_controller.dart';
import 'network/cast_server.dart';
import 'ui/home_screen.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  final controller = CastController(
    capture: AndroidScreenCapture(),
    server: CastServer(loadAsset: rootBundle.loadString),
  );
  runApp(RapidNetApp(controller: controller));
}

class RapidNetApp extends StatelessWidget {
  const RapidNetApp({super.key, required this.controller});
  final CastController controller;

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'RapidNet',
    debugShowCheckedModeBanner: false,
    theme: ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      scaffoldBackgroundColor: const Color(0xFF0C1822),
      colorScheme: ColorScheme.fromSeed(
        seedColor: const Color(0xFF61E3D5),
        brightness: Brightness.dark,
        surface: const Color(0xFF14232F),
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: Color(0xFF0C1822),
        surfaceTintColor: Colors.transparent,
        centerTitle: false,
        elevation: 0,
      ),
      inputDecorationTheme: const InputDecorationTheme(
        border: OutlineInputBorder(
          borderRadius: BorderRadius.all(Radius.circular(12)),
        ),
        contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 14),
      ),
    ),
    home: HomeScreen(controller: controller),
  );
}
