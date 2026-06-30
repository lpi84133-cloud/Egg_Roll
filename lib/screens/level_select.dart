import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../game/levels.dart';
import '../game/models.dart';
import 'game_screen.dart';

class LevelSelect extends StatefulWidget {
  const LevelSelect({super.key});

  @override
  State<LevelSelect> createState() => _LevelSelectState();
}

class _LevelSelectState extends State<LevelSelect> {
  late final List<Level> _levels;
  int _unlocked = 1;

  @override
  void initState() {
    super.initState();
    _levels = buildLevels();
    _loadProgress();
  }

  Future<void> _loadProgress() async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    setState(() {
      _unlocked = prefs.getInt('unlocked_level') ?? 1;
    });
  }

  Future<void> _openLevel(int index) async {
    if (index > _unlocked) return;
    final bool? won = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => GameScreen(levels: _levels, startIndex: index - 1),
      ),
    );
    if (won == true) {
      _loadProgress();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          Image.asset('assets/bg21.webp', fit: BoxFit.cover),
          Container(color: Colors.black.withValues(alpha: 0.15)),
          SafeArea(
            child: Column(
              children: <Widget>[
                Padding(
                  padding: const EdgeInsets.fromLTRB(8, 8, 16, 8),
                  child: Row(
                    children: <Widget>[
                      _CircleIconButton(
                        icon: Icons.arrow_back,
                        onTap: () => Navigator.of(context).pop(),
                      ),
                      const Expanded(
                        child: Center(
                          child: Text(
                            'SELECT LEVEL',
                            style: TextStyle(
                              fontSize: 26,
                              fontWeight: FontWeight.w900,
                              color: Colors.white,
                              letterSpacing: 1.6,
                              shadows: <Shadow>[
                                Shadow(
                                  color: Colors.black54,
                                  blurRadius: 6,
                                  offset: Offset(0, 2),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 48),
                    ],
                  ),
                ),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 16, vertical: 8),
                    child: GridView.builder(
                      itemCount: _levels.length,
                      gridDelegate:
                          const SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: 4,
                        crossAxisSpacing: 14,
                        mainAxisSpacing: 14,
                      ),
                      itemBuilder: (BuildContext context, int i) {
                        final int level = i + 1;
                        final bool unlocked = level <= _unlocked;
                        return _LevelTile(
                          level: level,
                          unlocked: unlocked,
                          onTap: () => _openLevel(level),
                        );
                      },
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

class _CircleIconButton extends StatelessWidget {
  const _CircleIconButton({required this.icon, required this.onTap});
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 48,
        height: 48,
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
              blurRadius: 8,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        child: Icon(icon, color: Colors.white, size: 26),
      ),
    );
  }
}

class _LevelTile extends StatelessWidget {
  const _LevelTile({
    required this.level,
    required this.unlocked,
    required this.onTap,
  });

  final int level;
  final bool unlocked;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: unlocked ? onTap : null,
      child: AnimatedOpacity(
        opacity: unlocked ? 1 : 0.5,
        duration: const Duration(milliseconds: 200),
        child: Container(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: unlocked
                  ? const <Color>[Color(0xFFFFE9A8), Color(0xFFFFB347)]
                  : const <Color>[Color(0xFFB0B0B0), Color(0xFF707070)],
            ),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: Colors.white, width: 3),
            boxShadow: <BoxShadow>[
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.25),
                blurRadius: 6,
                offset: const Offset(0, 3),
              ),
            ],
          ),
          alignment: Alignment.center,
          child: unlocked
              ? Text(
                  '$level',
                  style: const TextStyle(
                    fontSize: 28,
                    fontWeight: FontWeight.w900,
                    color: Colors.white,
                    shadows: <Shadow>[
                      Shadow(
                        color: Color(0xFF8B4500),
                        blurRadius: 0,
                        offset: Offset(0, 2),
                      ),
                    ],
                  ),
                )
              : const Icon(Icons.lock, color: Colors.white, size: 28),
        ),
      ),
    );
  }
}
