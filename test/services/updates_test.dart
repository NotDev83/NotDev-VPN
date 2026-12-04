import 'package:flutter_test/flutter_test.dart';
import 'package:bpb/services/updates.dart';

void main() {
  group('NotDev desktop development versions', () {
    test('parses normal-product ND revisions', () {
      expect(UpdateChecker.parseDesktopVersion('1.3.2-ND1'), '1.3.2-ND1');
      expect(UpdateChecker.parseDesktopVersion('v1.3.2-ND12'), '1.3.2-ND12');
    });

    test('parses Firefox ND revisions and ignores only its product marker', () {
      expect(UpdateChecker.parseDesktopVersion('1.3.2-ND1 F'), '1.3.2-ND1');
      expect(UpdateChecker.parseDesktopVersion('v1.3.5-ND2 F'), '1.3.5-ND2');
    });

    test('continues to accept official and legacy build labels', () {
      expect(UpdateChecker.parseDesktopVersion('v1.3.5'), '1.3.5');
      expect(UpdateChecker.parseDesktopVersion('1.3.2 Build 27'), '1.3.2');
      expect(UpdateChecker.parseDesktopVersion('1.3.2-D1'), isNull);
    });

    test('prioritizes upstream version numbers over ND counters', () {
      expect(compareVersions('1.3.2-ND1', '1.3.2'), greaterThan(0));
      expect(compareVersions('1.3.2-ND2 F', '1.3.2-ND1'), greaterThan(0));
      expect(compareVersions('1.3.5', '1.3.2-ND1 F'), greaterThan(0));
      expect(compareVersions('1.3.5-ND2', '1.3.3-ND7'), greaterThan(0));
      expect(compareVersions('1.3.5-ND1', '1.3.5-ND2 F'), lessThan(0));
      expect(compareVersions('1.3.2-ND1 F', '1.3.2-ND1'), 0);
    });
  });
}
