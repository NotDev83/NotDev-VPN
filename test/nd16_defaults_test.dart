import 'package:flutter_test/flutter_test.dart';
import 'package:notdev_vpn/models/settings.dart';

void main() {
  test('dark theme is the default, saved choice preserved', () {
    expect(const DeviceSettings().themeMode, 'dark');
    expect(DeviceSettings.fromJson(const {}).themeMode, 'dark');
    final saved = DeviceSettings.fromJson(const {
      'theme': {'mode': 'light'},
    });
    expect(saved.themeMode, 'light');
  });

  test('UI scale defaults 150 on Linux, 100 elsewhere, steps of 25', () {
    const d = DeviceSettings();
    expect(d.effectiveUiScalePercent(isLinux: true), 150);
    expect(d.effectiveUiScalePercent(isLinux: false), 100);
    expect(
      DeviceSettings.fromJson(const {'uiScale': 175})
          .effectiveUiScalePercent(isLinux: true),
      175,
    );
    // Off-step / out-of-range saved values snap into 100-175 by 25.
    expect(DeviceSettings.fromJson(const {'uiScale': 160}).uiScalePercent, 150);
    expect(DeviceSettings.fromJson(const {'uiScale': 300}).uiScalePercent, 175);
    expect(DeviceSettings.fromJson(const {'uiScale': 50}).uiScalePercent, 100);
    // Round-trips through updated()/toJson.
    final updated = d.updated('uiScale', 125);
    expect(updated.uiScalePercent, 125);
    expect(DeviceSettings.fromJson(updated.toJson()).uiScalePercent, 125);
  });
}
