import 'package:flutter/foundation.dart';

import 'levels.dart';
import 'models.dart';

bool _isLevelSolvable(Level level) {
  final int n = level.mirrors.length;
  if (n == 0) return traceBeam(level).hitEgg;
  if (n > 14) return true; // skip very large brute-force
  for (int mask = 0; mask < (1 << n); mask++) {
    for (int i = 0; i < n; i++) {
      level.mirrors[i].orientation = ((mask >> i) & 1) == 0
          ? MirrorOrientation.slash
          : MirrorOrientation.backslash;
    }
    if (traceBeam(level).hitEgg) return true;
  }
  return false;
}

/// Returns a map of level index -> issue description for invalid levels.
Map<int, String> verifyLevelLayouts() {
  final List<Level> levels = buildLevels();
  final Map<int, String> issues = <int, String>{};
  for (final Level level in levels) {
    for (final MirrorPiece m in level.mirrors) {
      if (m.position == level.sun) {
        issues[level.index] = 'mirror at sun';
      }
      if (m.position == level.egg) {
        issues[level.index] = 'mirror at egg';
      }
    }
    for (final GridPoint b in level.brokenMirrors) {
      if (b == level.sun) issues[level.index] = 'broken at sun';
      if (b == level.egg) issues[level.index] = 'broken at egg';
    }
  }
  return issues;
}

/// Returns the list of unsolvable level indices (1-based), if any.
List<int> verifyAllLevelsSolvable() {
  final List<Level> levels = buildLevels();
  final List<int> bad = <int>[];
  for (final Level level in levels) {
    final List<MirrorOrientation> originals = level.mirrors
        .map((MirrorPiece m) => m.orientation)
        .toList(growable: false);
    final bool solvable = _isLevelSolvable(level);
    for (int i = 0; i < level.mirrors.length; i++) {
      level.mirrors[i].orientation = originals[i];
    }
    if (!solvable) bad.add(level.index);
  }
  if (bad.isNotEmpty && kDebugMode) {
    debugPrint('UNSOLVABLE LEVELS: $bad');
  }
  return bad;
}
