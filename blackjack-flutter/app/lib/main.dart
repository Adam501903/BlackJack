// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import 'lobby_flow.dart';

void main() {
  runApp(const BlackjackStandaloneApp());
}

class BlackjackStandaloneApp extends StatelessWidget {
  const BlackjackStandaloneApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Blackjack',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        brightness: Brightness.dark,
        colorScheme: ColorScheme.fromSeed(
            seedColor: const Color(0xFFD52B3E), brightness: Brightness.dark),
        scaffoldBackgroundColor: const Color(0xFF090B0E),
        useMaterial3: true,
      ),
      home: const LobbyBrowserPage(),
    );
  }
}
