import 'package:flutter/foundation.dart';

@immutable
class GridPoint {
  const GridPoint(this.col, this.row);
  final int col;
  final int row;

  @override
  bool operator ==(Object other) =>
      other is GridPoint && other.col == col && other.row == row;

  @override
  int get hashCode => Object.hash(col, row);

  GridPoint translate(int dc, int dr) => GridPoint(col + dc, row + dr);
}

enum BeamDirection { up, down, left, right }

extension BeamDirectionDelta on BeamDirection {
  int get dc {
    switch (this) {
      case BeamDirection.left:
        return -1;
      case BeamDirection.right:
        return 1;
      case BeamDirection.up:
      case BeamDirection.down:
        return 0;
    }
  }

  int get dr {
    switch (this) {
      case BeamDirection.up:
        return -1;
      case BeamDirection.down:
        return 1;
      case BeamDirection.left:
      case BeamDirection.right:
        return 0;
    }
  }

  double get angleRadians {
    switch (this) {
      case BeamDirection.right:
        return 0;
      case BeamDirection.down:
        return 1.5707963267948966; // pi / 2
      case BeamDirection.left:
        return 3.141592653589793; // pi
      case BeamDirection.up:
        return -1.5707963267948966;
    }
  }
}

/// Mirror orientation: slash `/` or backslash `\`.
enum MirrorOrientation { slash, backslash }

extension MirrorReflect on MirrorOrientation {
  BeamDirection reflect(BeamDirection incoming) {
    switch (this) {
      case MirrorOrientation.slash:
        // `/`  : right->up, up->right, left->down, down->left.
        switch (incoming) {
          case BeamDirection.right:
            return BeamDirection.up;
          case BeamDirection.up:
            return BeamDirection.right;
          case BeamDirection.left:
            return BeamDirection.down;
          case BeamDirection.down:
            return BeamDirection.left;
        }
      case MirrorOrientation.backslash:
        // `\`  : right->down, down->right, left->up, up->left.
        switch (incoming) {
          case BeamDirection.right:
            return BeamDirection.down;
          case BeamDirection.down:
            return BeamDirection.right;
          case BeamDirection.left:
            return BeamDirection.up;
          case BeamDirection.up:
            return BeamDirection.left;
        }
    }
  }
}

class MirrorPiece {
  MirrorPiece({
    required this.position,
    required this.orientation,
    this.rotatable = true,
  });

  final GridPoint position;
  MirrorOrientation orientation;
  final bool rotatable;

  void rotate() {
    orientation = orientation == MirrorOrientation.slash
        ? MirrorOrientation.backslash
        : MirrorOrientation.slash;
  }
}

class Level {
  Level({
    required this.index,
    required this.cols,
    required this.rows,
    required this.sun,
    required this.sunDirection,
    required this.egg,
    required this.mirrors,
    this.brokenMirrors = const <GridPoint>[],
  });

  final int index;
  final int cols;
  final int rows;
  final GridPoint sun;
  final BeamDirection sunDirection;
  final GridPoint egg;
  final List<MirrorPiece> mirrors;
  final List<GridPoint> brokenMirrors;
}

class BeamSegment {
  const BeamSegment(this.from, this.to, this.direction);
  final GridPoint from;
  final GridPoint to;
  final BeamDirection direction;
}

class BeamResult {
  const BeamResult({required this.segments, required this.hitEgg});
  final List<BeamSegment> segments;
  final bool hitEgg;
}

/// Traces the light beam starting from [level.sun] in [level.sunDirection].
/// Returns the list of beam segments and whether the egg was hit.
BeamResult traceBeam(Level level) {
  final Map<GridPoint, MirrorPiece> mirrorMap = <GridPoint, MirrorPiece>{
    for (final MirrorPiece m in level.mirrors) m.position: m,
  };
  final Set<GridPoint> broken = level.brokenMirrors.toSet();

  final List<BeamSegment> segments = <BeamSegment>[];
  BeamDirection dir = level.sunDirection;
  GridPoint cursor = level.sun;
  bool hit = false;
  final Set<String> visited = <String>{};

  for (int step = 0; step < 200; step++) {
    final GridPoint next = cursor.translate(dir.dc, dir.dr);
    if (next.col < 0 ||
        next.row < 0 ||
        next.col >= level.cols ||
        next.row >= level.rows) {
      segments.add(BeamSegment(cursor, next, dir));
      break;
    }

    if (next == level.egg) {
      segments.add(BeamSegment(cursor, next, dir));
      hit = true;
      break;
    }

    if (broken.contains(next)) {
      segments.add(BeamSegment(cursor, next, dir));
      break;
    }

    final MirrorPiece? mirror = mirrorMap[next];
    if (mirror != null) {
      segments.add(BeamSegment(cursor, next, dir));
      dir = mirror.orientation.reflect(dir);
      cursor = next;
      final String key = '${cursor.col},${cursor.row},$dir';
      if (visited.contains(key)) {
        break;
      }
      visited.add(key);
      continue;
    }

    cursor = next;
  }

  return BeamResult(segments: segments, hitEgg: hit);
}
