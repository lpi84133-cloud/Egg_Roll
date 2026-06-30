// What the user sees when the app cold-starts:
//   • [web]      → WebView portal (gateway returned a URL)
//   • [native]   → the actual mirror-puzzle game
//   • [initial]  → routing has never been resolved yet (first install)
enum LaunchMode {
  initial,
  web,
  native;

  static LaunchMode parse(String? raw) {
    switch (raw) {
      case 'web':
        return LaunchMode.web;
      case 'native':
        return LaunchMode.native;
      default:
        return LaunchMode.initial;
    }
  }

  String persistKey() {
    switch (this) {
      case LaunchMode.web:
        return 'web';
      case LaunchMode.native:
        return 'native';
      case LaunchMode.initial:
        return 'initial';
    }
  }
}
