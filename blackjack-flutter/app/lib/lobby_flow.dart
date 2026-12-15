import 'dart:async';
import 'dart:convert';

import 'package:blackjack_game/blackjack_game.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

class LobbyBrowserPage extends StatefulWidget {
  const LobbyBrowserPage({super.key});

  @override
  State<LobbyBrowserPage> createState() => _LobbyBrowserPageState();
}

class _LobbyBrowserPageState extends State<LobbyBrowserPage> {
  final _backend = TextEditingController(
      text: const String.fromEnvironment('BACKEND',
          defaultValue: 'http://localhost:3010'));
  final _playerId = TextEditingController(text: 'player-1');
  final _playerName = TextEditingController(text: 'Player 1');
  int _maxPlayers = 2;
  bool _isPrivate = false;
  List<Map<String, dynamic>> _lobbies = [];
  String? _error;
  bool _busy = false;
  bool _loadingLobbies = false;
  late final Timer _lobbyPoller;

  @override
  void initState() {
    super.initState();
    _refreshLobbies();
    _lobbyPoller =
        Timer.periodic(const Duration(seconds: 5), (_) => _refreshLobbies());
  }

  @override
  void dispose() {
    _lobbyPoller.cancel();
    _backend.dispose();
    _playerId.dispose();
    _playerName.dispose();
    super.dispose();
  }

  Uri? _backendUri() {
    final uri = Uri.tryParse(_backend.text.trim());
    if (uri == null || !uri.hasScheme || uri.host.isEmpty) {
      setState(() => _error = 'Enter a valid backend URL.');
      return null;
    }
    return uri;
  }

  Uri _lobbiesUri(Uri backend, [String? lobbyId, String? action]) =>
      backend.replace(
        path:
            '/api/dev/lobbies${lobbyId == null ? '' : '/$lobbyId'}${action == null ? '' : '/$action'}',
        query: null,
      );

  Future<Map<String, dynamic>> _send(
    Uri uri, {
    Map<String, Object?>? body,
  }) async {
    final response = body == null
        ? await http.get(uri).timeout(const Duration(seconds: 8))
        : await http
            .post(
              uri,
              headers: {'Content-Type': 'application/json'},
              body: jsonEncode(body),
            )
            .timeout(const Duration(seconds: 8));
    final decoded = jsonDecode(response.body);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('The backend returned an invalid response.');
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final message = decoded['message'];
      throw StateError(message is String ? message : 'Lobby request failed.');
    }
    return decoded;
  }

  Future<void> _refreshLobbies() async {
    if (_loadingLobbies) return;
    final backend = _backendUri();
    if (backend == null) return;
    setState(() {
      _loadingLobbies = true;
      _error = null;
    });
    try {
      final response = await _send(_lobbiesUri(backend));
      final lobbies = response['lobbies'];
      if (lobbies is! List) {
        throw const FormatException('The backend did not return a lobby list.');
      }
      if (mounted) {
        setState(() {
          _lobbies = lobbies
              .whereType<Map>()
              .map((lobby) => Map<String, dynamic>.from(lobby))
              .toList();
        });
      }
    } catch (error) {
      if (mounted) setState(() => _error = 'Could not load lobbies: $error');
    } finally {
      if (mounted) setState(() => _loadingLobbies = false);
    }
  }

  Future<void> _createLobby() async {
    final backend = _backendUri();
    if (backend == null) return;
    final playerId = _playerId.text.trim();
    final name = _playerName.text.trim();
    if (playerId.isEmpty || name.isEmpty) {
      setState(() => _error = 'Enter your player ID and display name.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final lobby = await _send(
        _lobbiesUri(backend),
        body: {
          'playerId': playerId,
          'name': name,
          'maxPlayers': _maxPlayers,
          'isPrivate': _isPrivate,
        },
      );
      if (mounted) _openLobby(backend, lobby);
    } catch (error) {
      if (mounted) setState(() => _error = 'Could not create lobby: $error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _joinLobby(Map<String, dynamic> lobby) async {
    final backend = _backendUri();
    if (backend == null) return;
    final playerId = _playerId.text.trim();
    final name = _playerName.text.trim();
    if (playerId.isEmpty || name.isEmpty) {
      setState(() => _error = 'Enter your player ID and display name.');
      return;
    }
    String? passcode;
    if (lobby['isPrivate'] == true) {
      passcode = await _askPasscode();
      if (passcode == null) return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final joined = await _send(
        _lobbiesUri(backend, lobby['id'] as String, 'join'),
        body: {
          'playerId': playerId,
          'name': name,
          if (passcode != null) 'passcode': passcode,
        },
      );
      // They typed it to get in, so keep it: they may need to invite others if they become the host.
      if (mounted) {
        _openLobby(
            backend, {...joined, if (passcode != null) 'passcode': passcode});
      }
    } catch (error) {
      await _refreshLobbies();
      if (mounted) setState(() => _error = 'Could not join lobby: $error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<String?> _askPasscode() async {
    final controller = TextEditingController();
    final code = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Private lobby'),
        content: TextField(
          controller: controller,
          autofocus: true,
          keyboardType: TextInputType.number,
          maxLength: 4,
          decoration: const InputDecoration(labelText: '4-digit passcode'),
          onSubmitted: (value) => Navigator.of(context).pop(value.trim()),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(controller.text.trim()),
            child: const Text('Join'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (code == null) return null;
    if (!RegExp(r'^\d{4}$').hasMatch(code)) {
      setState(() => _error = 'The passcode must be 4 digits.');
      return null;
    }
    return code;
  }

  void _openLobby(Uri backend, Map<String, dynamic> lobby) {
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => LobbyWaitingPage(
        backend: backend,
        lobby: lobby,
        playerId: _playerId.text.trim(),
        playerName: _playerName.text.trim(),
      ),
    ));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Stack(
        children: [
          const Positioned.fill(child: _LobbyBackdrop()),
          SafeArea(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(22),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 520),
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
                          offset: const Offset(0, 18),
                        )
                      ],
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const _LobbyBrand(),
                        const SizedBox(height: 24),
                        const Text(
                          'Create or join a lobby',
                          style: TextStyle(
                              fontSize: 23, fontWeight: FontWeight.w800),
                        ),
                        const SizedBox(height: 7),
                        const Text(
                          'Create a public lobby or join one that is waiting for players on this backend.',
                          style:
                              TextStyle(color: Color(0xFF9AA2A9), height: 1.45),
                        ),
                        const SizedBox(height: 20),
                        _field(_backend, 'Backend URL',
                            keyboard: TextInputType.url),
                        Row(
                          children: [
                            Expanded(
                                child: _field(_playerId, 'Your player ID')),
                            const SizedBox(width: 10),
                            Expanded(
                                child: _field(_playerName, 'Display name')),
                          ],
                        ),
                        DropdownButtonFormField<int>(
                          initialValue: _maxPlayers,
                          decoration: _decoration('Lobby size'),
                          dropdownColor: const Color(0xFF11161B),
                          items: [2, 3, 4, 5]
                              .map((size) => DropdownMenuItem(
                                    value: size,
                                    child: Text('$size players'),
                                  ))
                              .toList(),
                          onChanged: _busy
                              ? null
                              : (value) => setState(
                                  () => _maxPlayers = value ?? _maxPlayers),
                        ),
                        const SizedBox(height: 12),
                        SegmentedButton<bool>(
                          segments: const [
                            ButtonSegment(
                                value: false,
                                icon: Icon(Icons.public_rounded),
                                label: Text('Public')),
                            ButtonSegment(
                                value: true,
                                icon: Icon(Icons.lock_rounded),
                                label: Text('Private')),
                          ],
                          selected: {_isPrivate},
                          onSelectionChanged: _busy
                              ? null
                              : (value) =>
                                  setState(() => _isPrivate = value.first),
                        ),
                        if (_error != null) ...[
                          const SizedBox(height: 10),
                          Text(
                            _error!,
                            style: const TextStyle(
                                color: Color(0xFFFF9A9F), fontSize: 12),
                          ),
                        ],
                        const SizedBox(height: 12),
                        SizedBox(
                          width: double.infinity,
                          child: FilledButton.icon(
                            onPressed: _busy ? null : _createLobby,
                            icon: const Icon(Icons.add_rounded),
                            label: Text(_busy
                                ? 'Please wait…'
                                : 'Create ${_isPrivate ? 'private' : 'public'} lobby'),
                            style: FilledButton.styleFrom(
                              backgroundColor: const Color(0xFFD52B3E),
                              padding: const EdgeInsets.symmetric(vertical: 15),
                              textStyle:
                                  const TextStyle(fontWeight: FontWeight.w800),
                            ),
                          ),
                        ),
                        const SizedBox(height: 24),
                        Row(
                          children: [
                            const Expanded(
                              child: Text(
                                'OPEN LOBBIES',
                                style: TextStyle(
                                  color: Color(0xFFE5BD76),
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: 1.2,
                                ),
                              ),
                            ),
                            IconButton(
                              tooltip: 'Refresh lobbies',
                              onPressed:
                                  _loadingLobbies ? null : _refreshLobbies,
                              icon: _loadingLobbies
                                  ? const SizedBox(
                                      width: 18,
                                      height: 18,
                                      child: CircularProgressIndicator(
                                          strokeWidth: 2),
                                    )
                                  : const Icon(Icons.refresh_rounded),
                            ),
                          ],
                        ),
                        if (_lobbies.isEmpty)
                          const Padding(
                            padding: EdgeInsets.symmetric(vertical: 12),
                            child: Text(
                              'No open lobbies right now. Create one to get started.',
                              style: TextStyle(
                                  color: Color(0xFF9AA2A9), height: 1.4),
                            ),
                          )
                        else
                          ..._lobbies.map(_lobbyCard),
                        const SizedBox(height: 14),
                        const _PracticeDisclaimer(),
                        const SizedBox(height: 12),
                        const Center(
                          child: Text(
                            'Development lobby service · practice chips only',
                            style: TextStyle(
                                color: Color(0xFF717B83), fontSize: 10),
                          ),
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

  Widget _lobbyCard(Map<String, dynamic> lobby) {
    final players = (lobby['players'] as List? ?? const [])
        .whereType<Map>()
        .map((player) => Map<String, dynamic>.from(player))
        .toList();
    final maxPlayers = lobby['maxPlayers'] as int? ?? 2;
    final full = players.length >= maxPlayers;
    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: const Color(0xFF0C1014),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
      ),
      child: Row(
        children: [
          Icon(
              lobby['isPrivate'] == true
                  ? Icons.lock_rounded
                  : Icons.groups_rounded,
              color: const Color(0xFFE5BD76)),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  players.map((player) => player['name']).join(', '),
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 3),
                Text(
                  '${players.length} / $maxPlayers players',
                  style:
                      const TextStyle(color: Color(0xFF9AA2A9), fontSize: 11),
                ),
              ],
            ),
          ),
          OutlinedButton(
            onPressed: _busy || full ? null : () => _joinLobby(lobby),
            child: Text(full ? 'Full' : 'Join'),
          ),
        ],
      ),
    );
  }
}

class LobbyWaitingPage extends StatefulWidget {
  const LobbyWaitingPage({
    super.key,
    required this.backend,
    required this.lobby,
    required this.playerId,
    required this.playerName,
  });

  final Uri backend;
  final Map<String, dynamic> lobby;
  final String playerId;
  final String playerName;

  @override
  State<LobbyWaitingPage> createState() => _LobbyWaitingPageState();
}

class _LobbyWaitingPageState extends State<LobbyWaitingPage> {
  late Map<String, dynamic> _lobby = widget.lobby;
  late final Timer _poller;
  String? _error;
  bool _busy = false;
  bool _openingGame = false;
  String? _openedGameId;

  @override
  void initState() {
    super.initState();
    _openIfStarted();
    _poller =
        Timer.periodic(const Duration(seconds: 2), (_) => _refreshLobby());
  }

  @override
  void dispose() {
    _poller.cancel();
    // Leaving the waiting room frees the seat and hands ownership to the next player.
    unawaited(http
        .post(
          _lobbyUri('leave'),
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode({'playerId': widget.playerId}),
        )
        .then<void>((_) {}, onError: (_) {}));
    super.dispose();
  }

  Uri _lobbyUri([String? action]) => widget.backend.replace(
        path:
            '/api/dev/lobbies/${widget.lobby['id']}${action == null ? '' : '/$action'}',
        query: null,
      );

  Future<Map<String, dynamic>> _send(
    Uri uri, {
    Map<String, Object?>? body,
  }) async {
    final response = body == null
        ? await http.get(uri).timeout(const Duration(seconds: 8))
        : await http
            .post(
              uri,
              headers: {'Content-Type': 'application/json'},
              body: jsonEncode(body),
            )
            .timeout(const Duration(seconds: 8));
    final decoded = jsonDecode(response.body);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('The backend returned an invalid response.');
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final message = decoded['message'];
      throw StateError(message is String ? message : 'Lobby request failed.');
    }
    return decoded;
  }

  Future<void> _refreshLobby() async {
    if (_busy || _openingGame) return;
    try {
      final lobby = await _send(_lobbyUri());
      if (!mounted) return;
      setState(() {
        _lobby = lobby;
        _error = null;
      });
      _openIfStarted();
    } catch (error) {
      if (mounted) setState(() => _error = 'Could not refresh lobby: $error');
    }
  }

  Future<void> _startGame() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final lobby = await _send(
        _lobbyUri('start'),
        body: {'playerId': widget.playerId},
      );
      if (!mounted) return;
      setState(() => _lobby = lobby);
      _openIfStarted();
    } catch (error) {
      if (mounted) setState(() => _error = 'Could not start game: $error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _openIfStarted() {
    final gameId = _lobby['gameId'];
    if (_openingGame ||
        gameId is! String ||
        gameId == _openedGameId ||
        !mounted) {
      return;
    }
    _openingGame = true;
    _openedGameId = gameId;
    Navigator.of(context)
        .push(MaterialPageRoute<void>(
          builder: (_) => BlackjackScreen(
            launch: GameLaunchConfig(
              gameId: gameId,
              backendOrigin: widget.backend,
              viewerId: widget.playerId,
              viewerName: widget.playerName,
              role: GameViewerRole.player,
            ),
            host: StandaloneGameHost(
              playerId: widget.playerId,
              onReturn: () => Navigator.of(context).pop(),
            ),
          ),
        ))
        .then((_) => _returnedFromGame());
  }

  /// Players who chose Play again stay for the rematch; players who left the game leave this room too.
  Future<void> _returnedFromGame() async {
    _openingGame = false;
    await _refreshLobby();
    if (!mounted) return;
    final players = _lobby['players'] as List? ?? const [];
    final stillIn = players
        .whereType<Map>()
        .any((player) => player['id'] == widget.playerId);
    if (_error != null || !stillIn) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final players = (_lobby['players'] as List? ?? const [])
        .whereType<Map>()
        .map((player) => Map<String, dynamic>.from(player))
        .toList();
    final maxPlayers = _lobby['maxPlayers'] as int? ?? 2;
    final isOwner = _lobby['ownerId'] == widget.playerId;
    final started = _lobby['status'] == 'STARTED';
    // ENDED: the last game is over and the host hasn't pressed Restart yet.
    final awaitingRestart = _lobby['status'] == 'ENDED';
    return Scaffold(
      appBar: AppBar(title: const Text('Blackjack lobby')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: ListView(
            padding: const EdgeInsets.all(22),
            shrinkWrap: true,
            children: [
              Text(
                started
                    ? 'Starting game…'
                    : awaitingRestart
                        ? 'Waiting for the host to restart'
                        : 'Waiting for players',
                style:
                    const TextStyle(fontSize: 24, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 8),
              Text(
                '${players.length} / $maxPlayers seats filled',
                style: const TextStyle(color: Color(0xFF9AA2A9)),
              ),
              // Kept from creating or joining; polls never carry it, so everyone in the party sees it but outsiders don't.
              if (widget.lobby['passcode'] is String) ...[
                const SizedBox(height: 14),
                SelectableText(
                  'Private lobby passcode: ${widget.lobby['passcode']}',
                  style: const TextStyle(
                      color: Color(0xFFE5BD76),
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 1.5),
                ),
              ],
              const SizedBox(height: 20),
              ...players.map((player) => ListTile(
                    leading: CircleAvatar(
                      backgroundColor: const Color(0xFFD52B3E),
                      child: Text(
                        (player['name'] as String? ?? '?')
                            .characters
                            .first
                            .toUpperCase(),
                      ),
                    ),
                    title: Text(player['name'] as String? ?? 'Player'),
                    subtitle: Text('ID: ${player['id']}'),
                    trailing: player['id'] == _lobby['ownerId']
                        ? const Text('HOST',
                            style: TextStyle(
                                color: Color(0xFFE5BD76), fontSize: 11))
                        : null,
                  )),
              if (!started && !awaitingRestart)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 12),
                  child: Text(
                    'Ask other players to refresh the lobby list and join (share the passcode if this lobby is private). The host can also start alone against the dealer.',
                    style: TextStyle(color: Color(0xFF9AA2A9), height: 1.4),
                  ),
                ),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Text(_error!,
                      style: const TextStyle(color: Color(0xFFFF9A9F))),
                ),
              if (!started)
                FilledButton.icon(
                  onPressed:
                      _busy || !isOwner || awaitingRestart ? null : _startGame,
                  icon: const Icon(Icons.play_arrow_rounded),
                  label: Text(_busy
                      ? 'Starting…'
                      : isOwner
                          ? 'Start game'
                          : 'Waiting for host to start'),
                  style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFFD52B3E)),
                )
              else
                const Center(child: CircularProgressIndicator()),
              const SizedBox(height: 12),
              const _PracticeDisclaimer(),
            ],
          ),
        ),
      ),
    );
  }
}

class _LobbyBrand extends StatelessWidget {
  const _LobbyBrand();

  @override
  Widget build(BuildContext context) => Row(
        children: [
          Container(
            height: 50,
            width: 50,
            decoration: BoxDecoration(
              color: const Color(0xFFD52B3E).withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                  color: const Color(0xFFD52B3E).withValues(alpha: 0.42)),
            ),
            child: const Icon(Icons.style_rounded, color: Color(0xFFD52B3E)),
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
              Text('MULTIPLAYER PRACTICE',
                  style: TextStyle(color: Color(0xFF9AA2A9), fontSize: 12)),
            ],
          ),
        ],
      );
}

class _PracticeDisclaimer extends StatelessWidget {
  const _PracticeDisclaimer();

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: const Color(0xFF281317),
          borderRadius: BorderRadius.circular(13),
          border: Border.all(
              color: const Color(0xFFD52B3E).withValues(alpha: 0.32)),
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
                    color: Color(0xFFE3C6C9), fontSize: 11, height: 1.4),
              ),
            ),
          ],
        ),
      );
}

class _LobbyBackdrop extends StatelessWidget {
  const _LobbyBackdrop();

  @override
  Widget build(BuildContext context) => const DecoratedBox(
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

Widget _field(TextEditingController controller, String label,
    {TextInputType? keyboard}) {
  return Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: TextField(
      controller: controller,
      keyboardType: keyboard,
      style: const TextStyle(fontSize: 13),
      decoration: _decoration(label),
    ),
  );
}

InputDecoration _decoration(String label) => InputDecoration(
      labelText: label,
      filled: true,
      fillColor: const Color(0xFF0C1014),
      border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(13), borderSide: BorderSide.none),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(13),
        borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.07)),
      ),
      contentPadding: const EdgeInsets.symmetric(horizontal: 13, vertical: 15),
    );
