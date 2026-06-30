import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';

/// Lightweight WebView used by the game menu for legal pages
/// (Privacy Policy / Support). Stays inside the SafeArea so the content
/// doesn't slide under the camera cutout in landscape.
class WebScreen extends StatefulWidget {
  const WebScreen({super.key, required this.title, required this.url});

  final String title;
  final String url;

  @override
  State<WebScreen> createState() => _WebScreenState();
}

class _WebScreenState extends State<WebScreen> {
  late final WebViewController _controller;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(const Color(0xFFFFF6E0))
      ..setNavigationDelegate(NavigationDelegate(
        onPageStarted: (_) {
          if (mounted) setState(() => _loading = true);
        },
        onPageFinished: (_) {
          if (mounted) setState(() => _loading = false);
        },
      ))
      ..loadRequest(Uri.parse(widget.url));
  }

  @override
  Widget build(BuildContext context) {
    final MediaQueryData media = MediaQuery.of(context);
    final bool landscape = media.orientation == Orientation.landscape;
    // Camera notch on Android usually sits on the long edge. In landscape
    // we explicitly apply left+right view paddings so the page never
    // extends under it.
    final EdgeInsets webPadding = landscape
        ? EdgeInsets.only(
            left: media.viewPadding.left,
            right: media.viewPadding.right,
          )
        : EdgeInsets.zero;

    return Scaffold(
      backgroundColor: const Color(0xFFFFF6E0),
      appBar: AppBar(
        title: Text(widget.title),
        backgroundColor: const Color(0xFFFF8A00),
        foregroundColor: Colors.white,
        elevation: 0,
      ),
      body: Padding(
        padding: webPadding,
        child: Stack(
          children: <Widget>[
            WebViewWidget(controller: _controller),
            if (_loading)
              const Center(
                child: CircularProgressIndicator(
                  color: Color(0xFFFF8A00),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
