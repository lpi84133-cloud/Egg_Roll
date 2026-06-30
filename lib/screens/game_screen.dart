import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../game/models.dart';

class GameScreen extends StatefulWidget {
  const GameScreen({
    super.key,
    required this.levels,
    required this.startIndex,
  });

  final List<Level> levels;
  final int startIndex;

  @override
  State<GameScreen> createState() => _GameScreenState();
}

class _GameScreenState extends State<GameScreen>
    with SingleTickerProviderStateMixin {
  late int _currentIndex;
  late Level _level;
  bool _won = false;
  bool _playerWon = false;
  late final AnimationController _beamController;

  @override
  void initState() {
    super.initState();
    _currentIndex = widget.startIndex;
    _resetLevel();
    _beamController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 700),
    )..repeat(reverse: true);
  }

  @override
  void dispose() {
    _beamController.dispose();
    super.dispose();
  }

  void _resetLevel() {
    final Level src = widget.levels[_currentIndex];
    _level = Level(
      index: src.index,
      cols: src.cols,
      rows: src.rows,
      sun: src.sun,
      sunDirection: src.sunDirection,
      egg: src.egg,
      mirrors: src.mirrors
          .map((MirrorPiece m) => MirrorPiece(
                position: m.position,
                orientation: m.orientation,
                rotatable: m.rotatable,
              ))
          .toList(),
      brokenMirrors: src.brokenMirrors,
    );

    // Deterministically scramble starting orientations per-level so the
    // initial state is NOT already solved.
    final math.Random rng = math.Random(src.index * 1009 + 7);
    int attempts = 0;
    while (attempts < 60) {
      for (final MirrorPiece m in _level.mirrors) {
        if (rng.nextBool()) {
          m.rotate();
        }
      }
      if (!traceBeam(_level).hitEgg) break;
      attempts++;
    }
    // Final guard: if still solved, flip the first rotatable mirror.
    if (traceBeam(_level).hitEgg && _level.mirrors.isNotEmpty) {
      _level.mirrors.first.rotate();
    }

    _won = false;
    _playerWon = false;
  }

  void _onCellTap(int col, int row) {
    if (_won) return;
    MirrorPiece? mirror;
    for (final MirrorPiece m in _level.mirrors) {
      if (m.position.col == col && m.position.row == row) {
        mirror = m;
        break;
      }
    }
    if (mirror == null) return;
    if (!mirror.rotatable) return;
    setState(() {
      mirror!.rotate();
      final BeamResult result = traceBeam(_level);
      if (result.hitEgg) {
        _won = true;
        _playerWon = true;
        _onLevelComplete();
      }
    });
  }

  Future<void> _onLevelComplete() async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    final int currentUnlocked = prefs.getInt('unlocked_level') ?? 1;
    final int newUnlocked =
        math.min(widget.levels.length, math.max(currentUnlocked, _currentIndex + 2));
    await prefs.setInt('unlocked_level', newUnlocked);
    if (!mounted) return;
    await Future<void>.delayed(const Duration(milliseconds: 700));
    if (!mounted) return;
    _showWinDialog();
  }

  void _showWinDialog() {
    final bool hasNext = _currentIndex + 1 < widget.levels.length;
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (BuildContext context) {
        return Dialog(
          backgroundColor: Colors.transparent,
          insetPadding: const EdgeInsets.symmetric(horizontal: 32),
          child: Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: <Color>[Color(0xFFFFE9A8), Color(0xFFFFB347)],
              ),
              borderRadius: BorderRadius.circular(28),
              border: Border.all(color: Colors.white, width: 4),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                const Text(
                  'LEVEL COMPLETE!',
                  style: TextStyle(
                    fontSize: 24,
                    fontWeight: FontWeight.w900,
                    color: Colors.white,
                    letterSpacing: 1.4,
                    shadows: <Shadow>[
                      Shadow(
                        color: Color(0xFF8B4500),
                        offset: Offset(0, 2),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                const SizedBox(
                  width: 120,
                  height: 120,
                  child: CustomPaint(painter: _WinEggPainter()),
                ),
                const SizedBox(height: 16),
                _DialogButton(
                  label: hasNext ? 'NEXT LEVEL' : 'BACK TO MENU',
                  onTap: () {
                    Navigator.of(context).pop();
                    if (hasNext) {
                      setState(() {
                        _currentIndex++;
                        _resetLevel();
                      });
                    } else {
                      Navigator.of(this.context).pop(true);
                    }
                  },
                ),
                const SizedBox(height: 10),
                _DialogButton(
                  label: 'LEVELS',
                  secondary: true,
                  onTap: () {
                    Navigator.of(context).pop();
                    Navigator.of(this.context).pop(true);
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final BeamResult beam = traceBeam(_level);
    final bool levelSolved = beam.hitEgg;

    return Scaffold(
      body: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          Image.asset('assets/bglab.webp', fit: BoxFit.cover),
          Container(color: Colors.black.withValues(alpha: 0.45)),
          SafeArea(
            child: Column(
              children: <Widget>[
                _TopBar(
                  level: _level.index,
                  onBack: () => Navigator.of(context).pop(_playerWon),
                  onReset: () => setState(_resetLevel),
                ),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: LayoutBuilder(
                      builder:
                          (BuildContext context, BoxConstraints constraints) {
                        final double maxSide = math.min(
                          constraints.maxWidth,
                          constraints.maxHeight,
                        );
                        return Center(
                          child: SizedBox(
                            width: maxSide,
                            height: maxSide,
                            child: _GameBoard(
                              level: _level,
                              beam: beam,
                              onCellTap: _onCellTap,
                              beamAnimation: _beamController,
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 4, 20, 16),
                  child: AnimatedOpacity(
                    opacity: levelSolved ? 1 : 0.85,
                    duration: const Duration(milliseconds: 250),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 18, vertical: 12),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.35),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(color: Colors.white, width: 2),
                      ),
                      child: Row(
                        children: <Widget>[
                          Icon(
                            levelSolved
                                ? Icons.check_circle
                                : Icons.touch_app,
                            color: levelSolved
                                ? const Color(0xFF7CFF7C)
                                : Colors.white,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              levelSolved
                                  ? 'The beam reached the egg!'
                                  : 'Tap mirrors to rotate them and guide the beam to the egg.',
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _TopBar extends StatelessWidget {
  const _TopBar({
    required this.level,
    required this.onBack,
    required this.onReset,
  });

  final int level;
  final VoidCallback onBack;
  final VoidCallback onReset;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
      child: Row(
        children: <Widget>[
          _RoundButton(icon: Icons.arrow_back, onTap: onBack),
          const Spacer(),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: <Color>[Color(0xFFFFCB3D), Color(0xFFFF7A00)],
              ),
              borderRadius: BorderRadius.circular(22),
              border: Border.all(color: Colors.white, width: 3),
              boxShadow: <BoxShadow>[
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.25),
                  blurRadius: 6,
                  offset: const Offset(0, 3),
                ),
              ],
            ),
            child: Text(
              'LEVEL $level',
              style: const TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w900,
                color: Colors.white,
                letterSpacing: 1.2,
              ),
            ),
          ),
          const Spacer(),
          _RoundButton(icon: Icons.refresh, onTap: onReset),
        ],
      ),
    );
  }
}

class _RoundButton extends StatelessWidget {
  const _RoundButton({required this.icon, required this.onTap});
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 46,
        height: 46,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: <Color>[Color(0xFFFFCB3D), Color(0xFFFF7A00)],
          ),
          border: Border.all(color: Colors.white, width: 3),
          boxShadow: <BoxShadow>[
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.25),
              blurRadius: 6,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        child: Icon(icon, color: Colors.white, size: 24),
      ),
    );
  }
}

class _DialogButton extends StatelessWidget {
  const _DialogButton({
    required this.label,
    required this.onTap,
    this.secondary = false,
  });

  final String label;
  final VoidCallback onTap;
  final bool secondary;

  @override
  Widget build(BuildContext context) {
    final List<Color> colors = secondary
        ? const <Color>[Color(0xFFFFE9A8), Color(0xFFFFB347)]
        : const <Color>[Color(0xFFFFCB3D), Color(0xFFFF7A00)];
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: double.infinity,
        height: 52,
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: colors,
          ),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: Colors.white, width: 3),
        ),
        alignment: Alignment.center,
        child: Text(
          label,
          style: const TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.w900,
            color: Colors.white,
            letterSpacing: 1.2,
          ),
        ),
      ),
    );
  }
}

class _GameBoard extends StatelessWidget {
  const _GameBoard({
    required this.level,
    required this.beam,
    required this.onCellTap,
    required this.beamAnimation,
  });

  final Level level;
  final BeamResult beam;
  final void Function(int col, int row) onCellTap;
  final AnimationController beamAnimation;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final double side = math.min(constraints.maxWidth, constraints.maxHeight);
        final double cellSize =
            side / math.max(level.cols, level.rows).toDouble();
        final double boardW = cellSize * level.cols;
        final double boardH = cellSize * level.rows;

        return Center(
          child: SizedBox(
            width: boardW,
            height: boardH,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapUp: (TapUpDetails d) {
                final int col = (d.localPosition.dx / cellSize).floor();
                final int row = (d.localPosition.dy / cellSize).floor();
                if (col >= 0 &&
                    row >= 0 &&
                    col < level.cols &&
                    row < level.rows) {
                  onCellTap(col, row);
                }
              },
              child: AnimatedBuilder(
                animation: beamAnimation,
                builder: (BuildContext context, Widget? _) {
                  return CustomPaint(
                    size: Size(boardW, boardH),
                    painter: _BoardPainter(
                      level: level,
                      beam: beam,
                      cellSize: cellSize,
                      glow: beamAnimation.value,
                    ),
                  );
                },
              ),
            ),
          ),
        );
      },
    );
  }
}

class _BoardPainter extends CustomPainter {
  _BoardPainter({
    required this.level,
    required this.beam,
    required this.cellSize,
    required this.glow,
  });

  final Level level;
  final BeamResult beam;
  final double cellSize;
  final double glow;

  Offset _center(GridPoint p) =>
      Offset((p.col + 0.5) * cellSize, (p.row + 0.5) * cellSize);

  Rect _cellRect(int col, int row) =>
      Rect.fromLTWH(col * cellSize, row * cellSize, cellSize, cellSize);

  @override
  void paint(Canvas canvas, Size size) {
    _paintBoard(canvas, size);
    _paintTiles(canvas);
    _paintBeam(canvas);
    for (final GridPoint b in level.brokenMirrors) {
      _paintBroken(canvas, b);
    }
    for (final MirrorPiece m in level.mirrors) {
      _paintMirror(canvas, m);
    }
    _paintEmitter(canvas);
    _paintGoal(canvas);
  }

  void _paintBoard(Canvas canvas, Size size) {
    final RRect panel = RRect.fromRectAndRadius(
      Offset.zero & size,
      Radius.circular(cellSize * 0.28),
    );
    canvas.drawRRect(
      panel,
      Paint()..color = const Color(0xFF2C2118).withValues(alpha: 0.92),
    );
    canvas.drawRRect(
      panel,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = cellSize * 0.06
        ..color = const Color(0xFFFFCB3D),
    );
  }

  void _paintTiles(Canvas canvas) {
    final double gap = cellSize * 0.05;
    for (int r = 0; r < level.rows; r++) {
      for (int c = 0; c < level.cols; c++) {
        final Rect rect = _cellRect(c, r).deflate(gap);
        final RRect tile =
            RRect.fromRectAndRadius(rect, Radius.circular(cellSize * 0.14));
        final bool light = (c + r).isEven;
        canvas.drawRRect(
          tile,
          Paint()
            ..color = (light
                ? const Color(0xFFFFFFFF)
                : const Color(0xFFFFE9A8))
                .withValues(alpha: light ? 0.07 : 0.05),
        );
        canvas.drawRRect(
          tile,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1
            ..color = Colors.white.withValues(alpha: 0.08),
        );
      }
    }
  }

  /// Clamps an out-of-bounds grid point to the nearest edge pixel inside the
  /// board so the beam never goes past the yellow border.
  Offset _clampedCenter(GridPoint p) {
    final double boardW = level.cols * cellSize;
    final double boardH = level.rows * cellSize;
    final double margin = cellSize * 0.5; // half-cell: beam stops at the wall
    final double x = ((p.col + 0.5) * cellSize).clamp(margin, boardW - margin);
    final double y = ((p.row + 0.5) * cellSize).clamp(margin, boardH - margin);
    return Offset(x, y);
  }

  void _paintBeam(Canvas canvas) {
    if (beam.segments.isEmpty) return;
    final bool solved = beam.hitEgg;
    final Color beamColor =
        solved ? const Color(0xFF8BE36B) : const Color(0xFFFFD24A);

    // Build path starting from the sun. For out-of-bounds endpoints (beam
    // exits the board), clamp to the board edge so nothing escapes the frame.
    final Path path = Path();
    final Offset start = _center(level.sun);
    path.moveTo(start.dx, start.dy);
    for (int i = 0; i < beam.segments.length; i++) {
      final BeamSegment seg = beam.segments[i];
      final GridPoint toPoint = seg.to;
      final bool outOfBounds = toPoint.col < 0 ||
          toPoint.row < 0 ||
          toPoint.col >= level.cols ||
          toPoint.row >= level.rows;
      final Offset to =
          outOfBounds ? _clampedCenter(toPoint) : _center(toPoint);
      path.lineTo(to.dx, to.dy);
    }

    // Clip everything to the board interior so glow blur never leaks outside.
    canvas.save();
    canvas.clipRect(
      Rect.fromLTWH(0, 0, level.cols * cellSize, level.rows * cellSize),
    );

    final Paint glowPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeJoin = StrokeJoin.round
      ..strokeCap = StrokeCap.round
      ..strokeWidth = cellSize * 0.34
      ..color = beamColor.withValues(alpha: 0.28 + 0.20 * glow)
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, cellSize * 0.12);
    canvas.drawPath(path, glowPaint);

    final Paint midPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeJoin = StrokeJoin.round
      ..strokeCap = StrokeCap.round
      ..strokeWidth = cellSize * 0.13
      ..color = beamColor.withValues(alpha: 0.95);
    canvas.drawPath(path, midPaint);

    final Paint corePaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeJoin = StrokeJoin.round
      ..strokeCap = StrokeCap.round
      ..strokeWidth = cellSize * 0.05
      ..color = Colors.white.withValues(alpha: 0.95);
    canvas.drawPath(path, corePaint);

    canvas.restore();

    // Small impact marker at the wall where the beam stops (only when missed).
    if (!solved) {
      final BeamSegment last = beam.segments.last;
      final bool lastOut = last.to.col < 0 ||
          last.to.row < 0 ||
          last.to.col >= level.cols ||
          last.to.row >= level.rows;
      final Offset endPos =
          lastOut ? _clampedCenter(last.to) : _center(last.to);
      canvas.drawCircle(
        endPos,
        cellSize * 0.10,
        Paint()
          ..color = beamColor.withValues(alpha: 0.7)
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, cellSize * 0.04),
      );
    }
  }

  void _paintMirror(Canvas canvas, MirrorPiece m) {
    final Rect rect = _cellRect(m.position.col, m.position.row);
    final RRect tile = RRect.fromRectAndRadius(
      rect.deflate(cellSize * 0.06),
      Radius.circular(cellSize * 0.16),
    );
    // Tappable button-like tile.
    canvas.drawRRect(
      tile,
      Paint()..color = const Color(0xFFFFCB3D).withValues(alpha: 0.18),
    );
    canvas.drawRRect(
      tile,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = cellSize * 0.035
        ..color = const Color(0xFFFFCB3D).withValues(alpha: 0.85),
    );

    final double inset = cellSize * 0.24;
    late Offset p1;
    late Offset p2;
    if (m.orientation == MirrorOrientation.backslash) {
      p1 = Offset(rect.left + inset, rect.top + inset);
      p2 = Offset(rect.right - inset, rect.bottom - inset);
    } else {
      p1 = Offset(rect.left + inset, rect.bottom - inset);
      p2 = Offset(rect.right - inset, rect.top + inset);
    }

    canvas.drawLine(
      p1,
      p2,
      Paint()
        ..strokeCap = StrokeCap.round
        ..strokeWidth = cellSize * 0.22
        ..color = Colors.black.withValues(alpha: 0.25),
    );
    canvas.drawLine(
      p1,
      p2,
      Paint()
        ..strokeCap = StrokeCap.round
        ..strokeWidth = cellSize * 0.19
        ..color = const Color(0xFFB7C4CC),
    );
    canvas.drawLine(
      p1,
      p2,
      Paint()
        ..strokeCap = StrokeCap.round
        ..strokeWidth = cellSize * 0.11
        ..color = const Color(0xFF9BD7FF),
    );
    // Glossy highlight offset slightly along the perpendicular.
    final Offset dir = (p2 - p1);
    final double len = dir.distance;
    final Offset norm = Offset(-dir.dy / len, dir.dx / len) * (cellSize * 0.035);
    canvas.drawLine(
      p1 + norm,
      p2 + norm,
      Paint()
        ..strokeCap = StrokeCap.round
        ..strokeWidth = cellSize * 0.035
        ..color = Colors.white.withValues(alpha: 0.9),
    );
  }

  void _paintBroken(Canvas canvas, GridPoint p) {
    final Rect rect = _cellRect(p.col, p.row);
    final RRect tile = RRect.fromRectAndRadius(
      rect.deflate(cellSize * 0.08),
      Radius.circular(cellSize * 0.14),
    );
    canvas.drawRRect(
      tile,
      Paint()..color = const Color(0xFF1B1B1B).withValues(alpha: 0.7),
    );
    canvas.drawRRect(
      tile,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = cellSize * 0.03
        ..color = const Color(0xFF6E6E6E),
    );
    final Paint crack = Paint()
      ..strokeCap = StrokeCap.round
      ..strokeWidth = cellSize * 0.05
      ..color = const Color(0xFF8C8C8C);
    final Offset cc = rect.center;
    final double s = cellSize * 0.18;
    canvas.drawLine(cc + Offset(-s, -s), cc + Offset(s * 0.4, s * 0.2), crack);
    canvas.drawLine(cc + Offset(s, -s * 0.6), cc + Offset(-s * 0.3, s), crack);
    canvas.drawLine(cc + Offset(-s * 0.6, s * 0.7), cc + Offset(s, s * 0.1), crack);
  }

  void _paintEmitter(Canvas canvas) {
    final Offset c = _center(level.sun);
    final double r = cellSize * 0.26;

    // Outer glow.
    canvas.drawCircle(
      c,
      cellSize * 0.42,
      Paint()
        ..color = const Color(0xFFFFB300).withValues(alpha: 0.35 + 0.2 * glow)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, cellSize * 0.14),
    );

    // Rays.
    final Paint rayPaint = Paint()
      ..color = const Color(0xFFFFC93C)
      ..strokeWidth = cellSize * 0.05
      ..strokeCap = StrokeCap.round;
    for (int i = 0; i < 8; i++) {
      final double a = i * math.pi / 4 + glow * 0.3;
      final Offset d = Offset(math.cos(a), math.sin(a));
      canvas.drawLine(c + d * (r * 1.15), c + d * (r * 1.5), rayPaint);
    }

    // Body.
    canvas.drawCircle(
      c,
      r,
      Paint()
        ..shader = RadialGradient(
          colors: const <Color>[Color(0xFFFFF3B0), Color(0xFFFF8A00)],
        ).createShader(Rect.fromCircle(center: c, radius: r)),
    );
    canvas.drawCircle(
      c,
      r,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = cellSize * 0.03
        ..color = Colors.white,
    );

    // Direction arrow.
    final BeamDirection dir = level.sunDirection;
    final Offset dd = Offset(dir.dc.toDouble(), dir.dr.toDouble());
    final Offset tip = c + dd * (r + cellSize * 0.18);
    final Offset perp = Offset(-dd.dy, dd.dx) * (cellSize * 0.12);
    final Path arrow = Path()
      ..moveTo(tip.dx, tip.dy)
      ..lineTo((c + dd * r - perp).dx, (c + dd * r - perp).dy)
      ..lineTo((c + dd * r + perp).dx, (c + dd * r + perp).dy)
      ..close();
    canvas.drawPath(arrow, Paint()..color = Colors.white);
  }

  void _paintGoal(Canvas canvas) {
    final Offset c = _center(level.egg);
    final bool solved = beam.hitEgg;
    final Color ringColor =
        solved ? const Color(0xFF8BE36B) : const Color(0xFFFFCB3D);

    // Pulsing goal ring.
    canvas.drawCircle(
      c,
      cellSize * (0.40 + 0.04 * glow),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = cellSize * 0.05
        ..color = ringColor.withValues(alpha: 0.5 + 0.4 * glow),
    );

    if (solved) {
      canvas.drawCircle(
        c,
        cellSize * 0.42,
        Paint()
          ..color = const Color(0xFF8BE36B).withValues(alpha: 0.4)
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, cellSize * 0.16),
      );
    }

    // Egg body.
    final Rect eggRect = Rect.fromCenter(
      center: c.translate(0, cellSize * 0.02),
      width: cellSize * 0.42,
      height: cellSize * 0.54,
    );
    canvas.drawOval(
      eggRect,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(-0.3, -0.5),
          colors: const <Color>[Color(0xFFFFFDF5), Color(0xFFF6D98A)],
        ).createShader(eggRect),
    );
    canvas.drawOval(
      eggRect,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = cellSize * 0.02
        ..color = const Color(0xFFCBA24A),
    );
    // Glare.
    canvas.drawOval(
      Rect.fromCenter(
        center: c.translate(-cellSize * 0.08, -cellSize * 0.12),
        width: cellSize * 0.12,
        height: cellSize * 0.18,
      ),
      Paint()..color = Colors.white.withValues(alpha: 0.7),
    );
  }

  @override
  bool shouldRepaint(covariant _BoardPainter old) => true;
}

/// Standalone glowing egg used in the "Level Complete" dialog so only the
/// nice glowing egg is shown (matching the in-game solved goal).
class _WinEggPainter extends CustomPainter {
  const _WinEggPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final Offset c = Offset(size.width / 2, size.height / 2);
    final double u = size.shortestSide;

    // Green success glow.
    canvas.drawCircle(
      c,
      u * 0.42,
      Paint()
        ..color = const Color(0xFF8BE36B).withValues(alpha: 0.55)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, u * 0.10),
    );

    // Goal ring.
    canvas.drawCircle(
      c,
      u * 0.40,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = u * 0.045
        ..color = const Color(0xFF8BE36B),
    );

    // Egg body.
    final Rect eggRect = Rect.fromCenter(
      center: c.translate(0, u * 0.02),
      width: u * 0.46,
      height: u * 0.60,
    );
    canvas.drawOval(
      eggRect,
      Paint()
        ..shader = const RadialGradient(
          center: Alignment(-0.3, -0.5),
          colors: <Color>[Color(0xFFFFFDF5), Color(0xFFF6D98A)],
        ).createShader(eggRect),
    );
    canvas.drawOval(
      eggRect,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = u * 0.02
        ..color = const Color(0xFFCBA24A),
    );

    // Glare.
    canvas.drawOval(
      Rect.fromCenter(
        center: c.translate(-u * 0.09, -u * 0.13),
        width: u * 0.13,
        height: u * 0.20,
      ),
      Paint()..color = Colors.white.withValues(alpha: 0.75),
    );
  }

  @override
  bool shouldRepaint(covariant _WinEggPainter old) => false;
}
