import 'dart:async';

import 'package:socket_io_client/socket_io_client.dart' as io;

import '../models/game_launch_config.dart';
import '../models/game_snapshot.dart';
import '../models/action_id.dart';

class GameSocketClient {
  GameSocketClient({
    required this.launch,
    required this.token,
    required this.onSnapshot,
    required this.onStatus,
    required this.onError,
  });

  final GameLaunchConfig launch;
  final String token;
  final void Function(GameSnapshot snapshot) onSnapshot;
  final void Function(bool connected) onStatus;
  final void Function(String message) onError;
  io.Socket? _socket;

  void connect() {
    final socket = io.io(
      launch.backendOrigin.toString(),
      io.OptionBuilder()
          .setTransports(['websocket', 'polling'])
          .setAuth({'token': token})
          .enableForceNew()
          .enableReconnection()
          .build(),
    );
    _socket = socket;
    socket.onConnect((_) {
      onStatus(true);
      socket.emitWithAck(
        'join-game',
        {'gameId': launch.gameId, 'playerId': launch.viewerId},
        ack: _handleSnapshot,
      );
    });
    socket.onDisconnect((_) => onStatus(false));
    socket.onConnectError((error) {
      onStatus(false);
      onError('Connection failed: $error');
    });
    socket.on('game-state-sync', _handleSnapshot);
    socket.on('move-error', (dynamic data) {
      final message = data is Map ? data['message'] : null;
      onError(message is String ? message : 'That move was not accepted.');
    });
    socket.on('error', (dynamic data) {
      final message = data is Map ? data['message'] : null;
      onError(message is String
          ? message
          : 'The game server rejected the request.');
    });
  }

  void placeBet(int amount, int revision) {
    _emitWithAck('place-bet', {
      'amount': amount,
      'actionId': createActionId(),
      'expectedRevision': revision,
    });
  }

  void action(String type, int revision) {
    _emitWithAck('game-action', {
      'type': type,
      'actionId': createActionId(),
      'expectedRevision': revision,
    });
  }

  void continuePractice(int revision) {
    _emitControl('continue-game', revision);
  }

  void restartPractice(int revision) {
    _emitControl('restart-game', revision);
  }

  Future<void> leaveGame() =>
      _request('leave-game', 'The server did not confirm leaving the table.');

  /// Game over: Restart for the lobby owner, Ready for everyone else.
  Future<void> rematch() =>
      _request('rematch', 'The server did not accept the rematch.');

  Future<void> _request(String event, String fallbackError) async {
    final socket = _socket;
    if (socket == null || !socket.connected) {
      throw StateError('The table is disconnected.');
    }
    final completer = Completer<void>();
    socket.emitWithAck(
      event,
      {'gameId': launch.gameId},
      ack: (dynamic response) {
        if (response is Map && response['success'] == true) {
          completer.complete();
        } else {
          final message = response is Map ? response['message'] : null;
          completer.completeError(
              StateError(message is String ? message : fallbackError));
        }
      },
    );
    await completer.future.timeout(const Duration(seconds: 8));
  }

  void dispose() {
    _socket?.dispose();
    _socket = null;
  }

  void _emitWithAck(String event, Map<String, Object> payload) {
    final socket = _socket;
    if (socket == null || !socket.connected) {
      onError(
          'You are reconnecting. Wait for the table to sync before trying again.');
      return;
    }
    socket.emitWithAck(
      event,
      payload,
      ack: (dynamic response) {
        if (response is Map && response['success'] != true) {
          onError('The game server rejected the request.');
        }
      },
    );
  }

  void _emitControl(String event, int revision) {
    _emitWithAck(event, {
      'actionId': createActionId(),
      'expectedRevision': revision,
    });
  }

  void _handleSnapshot(dynamic data) {
    try {
      if (data is! Map) {
        throw const FormatException('Snapshot is not an object');
      }
      final snapshot = GameSnapshot.fromJson(
          data.map((key, value) => MapEntry(key.toString(), value)));
      if (snapshot.gameId != launch.gameId) {
        throw const FormatException('Snapshot belongs to another game');
      }
      onSnapshot(snapshot);
    } on FormatException catch (error) {
      onError(error.message);
    }
  }
}
