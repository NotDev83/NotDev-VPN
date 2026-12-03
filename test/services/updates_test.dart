import 'package:flutter_test/flutter_test.dart';
import 'package:bpb/services/updates.dart';

void main() {
  group('NotDev desktop development versions', () {
    test('parses Standard D revision labels', () {
      expect(UpdateChecker.parseDesktopVersion('1.3.2-D1'), '1.3.2-D1');
      expect(UpdateChecker.parseDesktopVersion('v1.3.2-D12'), '1.3.2-D12');
    });

    test('parses Firefox ND revision labels with the F product marker', () {
      expect(UpdateChecker.parseDesktopVersion('1.3.2-ND1 F'), '1.3.2-ND1');
      expect(UpdateChecker.parseDesktopVersion('v1.3.5-ND2 F'), '1.3.5-ND2');
    });

    test('continues to accept official and legacy build labels', () {
      expect(UpdateChecker.parseDesktopVersion('v1.3.5'), '1.3.5');
      expect(UpdateChecker.parseDesktopVersion('1.3.2 Build 27'), '1.3.2');
    });

    test('compares upstream versions before development revision counters', () {
      expect(compareVersions('1.3.2-D1', '1.3.2'), greaterThan(0));
      expect(compareVersions('1.3.2-ND2 F', '1.3.2-D1'), greaterThan(0));
      expect(compareVersions('1.3.5', '1.3.2-ND1 F'), greaterThan(0));
      expect(compareVersions('1.3.2-ND1 F', '1.3.2-ND2 F'), lessThan(0));
      expect(compareVersions('1.3.2-D1', '1.3.2-ND1 F'), 0);
    });
  });
}
