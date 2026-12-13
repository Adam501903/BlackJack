import 'dart:convert';

import 'package:blackjack_game/blackjack_game.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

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
      home: const _LaunchPage(),
    );
  }
}

class _LaunchPage extends StatefulWidget {
  const _LaunchPage();

  @override
  State<_LaunchPage> createState() => _LaunchPageState();
}

class _LaunchPageState extends State<_LaunchPage> {
  final _backend = TextEditingController(text: 'http://localhost:3010');
  final _gameId = TextEditingController();
  final _playerId = TextEditingController(text: 'demo-player');
  final _playerName = TextEditingController(text: 'Demo Player');
  String? _error;
  bool _creating = false;

  @override
  void dispose() {
    _backend.dispose();
    _gameId.dispose();
    _playerId.dispose();
    _playerName.dispose();
    super.dispose();
  }

  void _openGame() {
    final backend = Uri.tryParse(_backend.text.trim());
    if (backend == null || !backend.hasScheme || backend.host.isEmpty) {
      setState(() => _error = 'Enter a valid backend URL.');
      return;
    }
    if (_gameId.text.trim().isEmpty ||
        _playerId.text.trim().isEmpty ||
        _playerName.text.trim().isEmpty) {
      setState(() => _error = 'Enter a game ID and your player ID and name.');
      return;
    }
    _navigateToGame(backend, _gameId.text.trim());
  }

  Future<void> _createPracticeGame() async {
    final backend = Uri.tryParse(_backend.text.trim());
    if (backend == null || !backend.hasScheme || backend.host.isEmpty) {
      setState(() => _error = 'Enter a valid backend URL.');
      return;
    }
    final playerId = _playerId.text.trim();
    final playerName = _playerName.text.trim();
    if (playerId.isEmpty || playerName.isEmpty) {
      setState(() => _error = 'Enter your player ID and name.');
      return;
    }

    setState(() {
      _creating = true;
      _error = null;
    });
    try {
      final response = await http
          .post(
            backend.replace(path: '/api/dev/games', query: null),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({'playerId': playerId, 'name': playerName}),
          )
          .timeout(const Duration(seconds: 8));
      final payload = jsonDecode(response.body);
      if (payload is! Map<String, dynamic>) {
        throw const FormatException(
            'The backend returned an invalid response.');
      }
      if (response.statusCode < 200 || response.statusCode >= 300) {
        final message = payload['message'];
        throw StateError(
            message is String ? message : 'Could not create a practice table.');
      }
      final data = payload['data'];
      if (data is! Map<String, dynamic> || data['gameId'] is! String) {
        throw const FormatException(
            'The backend response did not include a game ID.');
      }
      _navigateToGame(backend, data['gameId'] as String);
    } catch (error) {
      if (mounted) {
        setState(() => _error = 'Could not start a table: $error');
      }
    } finally {
      if (mounted) setState(() => _creating = false);
    }
  }

  void _navigateToGame(Uri backend, String gameId) {
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => BlackjackScreen(
        launch: GameLaunchConfig(
          gameId: gameId,
          backendOrigin: backend,
          viewerId: _playerId.text.trim(),
          viewerName: _playerName.text.trim(),
          role: GameViewerRole.player,
        ),
        host: StandaloneGameHost(
          playerId: _playerId.text.trim(),
          onReturn: () => Navigator.of(context).pop(),
        ),
      ),
    ));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Stack(
        children: [
          const Positioned.fill(child: _LauncherBackdrop()),
          SafeArea(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(22),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 480),
                  child: Container(
                    padding: const EdgeInsets.all(24),
                    decoration: BoxDecoration(
                      color: const Color(0xE811161B),
                      borderRadius: BorderRadius.circular(26),
                      border: Border.all(
                          color: Colors.white.withValues(alpha: 0.08)),
                      boxShadow: [
                        BoxShadow(
                            color: Colors.black.withValues(alpha: 0.38),
                            blurRadius: 40,
                            offset: const Offset(0, 18))
                      ],
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Container(
                              height: 50,
                              width: 50,
                              decoration: BoxDecoration(
                                color: const Color(0xFFD52B3E)
                                    .withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(16),
                                border: Border.all(
                                    color: const Color(0xFFD52B3E)
                                        .withValues(alpha: 0.42)),
                              ),
                              child: const Icon(Icons.style_rounded,
                                  color: Color(0xFFD52B3E)),
                            ),
                            const SizedBox(width: 14),
                            const Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text('BLACKJACK',
                                    style: TextStyle(
                                        fontWeight: FontWeight.w900,
                                        letterSpacing: 2,
                                        fontSize: 17)),
                                SizedBox(height: 4),
                                Text('A table for practice',
                                    style: TextStyle(
                                        color: Color(0xFF9AA2A9),
                                        fontSize: 12)),
                              ],
                            ),
                          ],
                        ),
                        const SizedBox(height: 24),
                        const Text(
                          'Join your table',
                          style: TextStyle(
                              fontSize: 23, fontWeight: FontWeight.w800),
                        ),
                        const SizedBox(height: 7),
                        const Text(
                          'Create a one-player practice table, or join a table started by the trusted launcher.',
                          style:
                              TextStyle(color: Color(0xFF9AA2A9), height: 1.45),
                        ),
                        const SizedBox(height: 20),
                        _field(_backend, 'Backend URL',
                            keyboard: TextInputType.url),
                        _field(_gameId, 'Game ID from dev:launch'),
                        Row(
                          children: [
                            Expanded(child: _field(_playerId, 'Player ID')),
                            const SizedBox(width: 10),
                            Expanded(
                                child: _field(_playerName, 'Display name')),
                          ],
                        ),
                        if (_error != null) ...[
                          const SizedBox(height: 4),
                          Text(_error!,
                              style: const TextStyle(
                                  color: Color(0xFFFF9A9F), fontSize: 12)),
                        ],
                        const SizedBox(height: 12),
                        SizedBox(
                          width: double.infinity,
                          child: FilledButton.icon(
                            onPressed: _creating ? null : _createPracticeGame,
                            icon: const Icon(Icons.play_arrow_rounded),
                            label: Text(_creating
                                ? 'Starting table…'
                                : 'Create practice table'),
                            style: FilledButton.styleFrom(
                              backgroundColor: const Color(0xFFD52B3E),
                              padding: const EdgeInsets.symmetric(vertical: 15),
                              textStyle: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: 0.6),
                            ),
                          ),
                        ),
                        const SizedBox(height: 9),
                        SizedBox(
                          width: double.infinity,
                          child: OutlinedButton(
                            onPressed: _creating ? null : _openGame,
                            child: const Text('Join existing table'),
                          ),
                        ),
                        const SizedBox(height: 16),
                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: const Color(0xFF281317),
                            borderRadius: BorderRadius.circular(13),
                            border: Border.all(
                                color: const Color(0xFFD52B3E)
                                    .withValues(alpha: 0.32)),
                          ),
                          child: const Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Icon(Icons.info_outline_rounded,
                                  color: Color(0xFFF17882), size: 17),
                              SizedBox(width: 9),
                              Expanded(
                                child: Text(
                                  'ElBat7a does not encourage gambling. Any chips won are for in-game play only and have no real-world monetary value.',
                                  style: TextStyle(
                                      color: Color(0xFFE3C6C9),
                                      fontSize: 11,
                                      height: 1.4),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 13),
                        const Text(
                          'Local demo auth only · no cash or prizes · practice table',
                          style:
                              TextStyle(color: Color(0xFF717B83), fontSize: 10),
                          textAlign: TextAlign.center,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _field(TextEditingController controller, String label,
      {TextInputType? keyboard}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: TextField(
        controller: controller,
        keyboardType: keyboard,
        style: const TextStyle(fontSize: 13),
        decoration: InputDecoration(
          labelText: label,
          filled: true,
          fillColor: const Color(0xFF0C1014),
          border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(13),
              borderSide: BorderSide.none),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(13),
            borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.07)),
          ),
          contentPadding:
              const EdgeInsets.symmetric(horizontal: 13, vertical: 15),
        ),
      ),
    );
  }
}

class _LauncherBackdrop extends StatelessWidget {
  const _LauncherBackdrop();

  @override
  Widget build(BuildContext context) {
    return const DecoratedBox(
      decoration: BoxDecoration(
        gradient: RadialGradient(
          center: Alignment(0.7, -0.8),
          radius: 1.2,
          colors: [Color(0xFF30191D), Color(0xFF111317), Color(0xFF090B0E)],
          stops: [0, 0.45, 1],
        ),
      ),
      child: SizedBox.expand(),
    );
  }
}
