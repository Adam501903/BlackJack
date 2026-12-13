enum GameViewerRole { player, spectator }

class GameLaunchConfig {
  const GameLaunchConfig({
    required this.gameId,
    required this.backendOrigin,
    required this.viewerId,
    required this.viewerName,
    required this.role,
    this.matchId,
    this.gameTypeId,
    this.initialPublicState,
  });

  final int? matchId;
  final int? gameTypeId;
  final String gameId;
  final Uri backendOrigin;
  final String viewerId;
  final String viewerName;
  final GameViewerRole role;
  final Map<String, Object?>? initialPublicState;
}
