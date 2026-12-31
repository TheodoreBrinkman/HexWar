# Understudy

Serverless host failover for Godot 4.5+ multiplayer, in pure GDScript. One player's machine hosts the match; a second
one (the shadow) runs a warm copy and takes over in about a quarter of a second if the host crashes or quits, with no
reload and no reconnect. A third keeps a standby copy for when both fail at once. In strict mode (deterministic game
rules) the shadow also checks the host tick by tick and reports any difference.

Use it: extend `UnderstudyGame` with your rules (`step`, `save_state`, `load_state`, `add_player`, `remove_player`),
add an `UnderstudySession` node, set its `game_factory` and `input_source`, and call `host()` or `join()`. Draw
`session.display_game()`. No plugin needs enabling: the classes are available as soon as this folder is in your project.

- `core/`: the session, the runner, prediction, the wire format, the game interface.
- `net/`: transports: ENet (LAN, direct IP) and Steam (GodotSteam, relays).
- `determinism/`: `UnderstudyMath` (dsin, dcos, datan2, dsqrt, dlength) and `UnderstudyRecorder`.
- `tools/`: `understudy_lint.gd` (risky calls in your rules) and `understudy_replay.gd` (record/replay desync checker).

Full documentation, the demo, measured results and the test harness: see the repository's README.md,
ARCHITECTURE.md and LESSONS.md.

Dual licensed CC0-1.0 or MIT-0 (see LICENSE in this folder).
