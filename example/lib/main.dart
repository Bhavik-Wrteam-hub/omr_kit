import 'package:flutter/material.dart';

import 'create_page.dart';

void main() => runApp(const ExampleApp());

/// Creates, scans and scores answer sheets with omr_kit.
class ExampleApp extends StatelessWidget {
  const ExampleApp({super.key});

  @override
  Widget build(BuildContext context) {
    const seed = Color(0xFF1565C0);
    return MaterialApp(
      title: 'omr_kit example',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(colorSchemeSeed: seed),
      darkTheme: ThemeData(colorSchemeSeed: seed, brightness: Brightness.dark),
      home: const CreatePage(),
    );
  }
}
