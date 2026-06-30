import 'package:flutter_test/flutter_test.dart';

import 'package:eggrollgame/game/verify.dart';

void main() {
  test('all 40 levels are solvable', () {
    final List<int> bad = verifyAllLevelsSolvable();
    expect(bad, isEmpty,
        reason: 'These levels have no solution: $bad');
  });

  test('no level has mirror/broken on sun or egg', () {
    final Map<int, String> issues = verifyLevelLayouts();
    expect(issues, isEmpty, reason: 'Layout issues: $issues');
  });
}
