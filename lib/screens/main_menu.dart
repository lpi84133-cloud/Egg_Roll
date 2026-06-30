import 'package:flutter/material.dart';

import 'level_select.dart';
import 'web_screen.dart';

class MainMenu extends StatelessWidget {
  const MainMenu({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SizedBox.expand(
        child: Stack(
          fit: StackFit.expand,
          children: <Widget>[
            Image.asset('assets/bg.webp', fit: BoxFit.cover),
            Container(color: Colors.black.withValues(alpha: 0.08)),
            SafeArea(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 28),
                child: Column(
                  children: <Widget>[
                    const SizedBox(height: 12),
                    Expanded(
                      flex: 5,
                      child: Center(
                        child: Image.asset(
                          'assets/logo.webp',
                          fit: BoxFit.contain,
                        ),
                      ),
                    ),
                    Expanded(
                      flex: 5,
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: <Widget>[
                          _MenuButton(
                            label: 'PLAY',
                            primary: true,
                            onTap: () => Navigator.of(context).push(
                              MaterialPageRoute<void>(
                                builder: (_) => const LevelSelect(),
                              ),
                            ),
                          ),
                          const SizedBox(height: 16),
                          _MenuButton(
                            label: 'PRIVACY POLICY',
                            onTap: () => Navigator.of(context).push(
                              MaterialPageRoute<void>(
                                builder: (_) => const WebScreen(
                                  title: 'Privacy Policy',
                                  url:
                                      'https://eggrroll.com/privacy-policy.html',
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 16),
                          _MenuButton(
                            label: 'SUPPORT',
                            onTap: () => Navigator.of(context).push(
                              MaterialPageRoute<void>(
                                builder: (_) => const WebScreen(
                                  title: 'Support',
                                  url: 'https://eggrroll.com/support.html',
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 20),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MenuButton extends StatefulWidget {
  const _MenuButton({
    required this.label,
    required this.onTap,
    this.primary = false,
  });

  final String label;
  final VoidCallback onTap;
  final bool primary;

  @override
  State<_MenuButton> createState() => _MenuButtonState();
}

class _MenuButtonState extends State<_MenuButton> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final List<Color> colors = widget.primary
        ? const <Color>[Color(0xFFFFCB3D), Color(0xFFFF7A00)]
        : const <Color>[Color(0xFFFFE9A8), Color(0xFFFFB347)];
    return GestureDetector(
      onTapDown: (_) => setState(() => _pressed = true),
      onTapUp: (_) => setState(() => _pressed = false),
      onTapCancel: () => setState(() => _pressed = false),
      onTap: widget.onTap,
      child: AnimatedScale(
        scale: _pressed ? 0.97 : 1.0,
        duration: const Duration(milliseconds: 90),
        child: Container(
          width: double.infinity,
          height: widget.primary ? 70 : 58,
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: colors,
            ),
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: Colors.white, width: 3),
            boxShadow: <BoxShadow>[
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.25),
                blurRadius: 10,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          alignment: Alignment.center,
          child: Text(
            widget.label,
            style: TextStyle(
              fontSize: widget.primary ? 28 : 20,
              fontWeight: FontWeight.w900,
              color: Colors.white,
              letterSpacing: 1.4,
              shadows: const <Shadow>[
                Shadow(
                  color: Color(0xFF8B4500),
                  blurRadius: 0,
                  offset: Offset(0, 2),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
