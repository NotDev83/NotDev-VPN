class TrafficUsageDay {
  final int vpnUp;
  final int vpnDown;
  final int directUp;
  final int directDown;

  const TrafficUsageDay({
    this.vpnUp = 0,
    this.vpnDown = 0,
    this.directUp = 0,
    this.directDown = 0,
  });

  int get upload => vpnUp + directUp;
  int get download => vpnDown + directDown;
  int get total => upload + download;

  TrafficUsageDay add({
    int vpnUp = 0,
    int vpnDown = 0,
    int directUp = 0,
    int directDown = 0,
  }) => TrafficUsageDay(
    vpnUp: this.vpnUp + vpnUp,
    vpnDown: this.vpnDown + vpnDown,
    directUp: this.directUp + directUp,
    directDown: this.directDown + directDown,
  );

  factory TrafficUsageDay.fromJson(Map<String, dynamic> json) => TrafficUsageDay(
    vpnUp: _nonNegative(json['vpnUp']),
    vpnDown: _nonNegative(json['vpnDown']),
    directUp: _nonNegative(json['directUp']),
    directDown: _nonNegative(json['directDown']),
  );

  Map<String, int> toJson() => {
    'vpnUp': vpnUp,
    'vpnDown': vpnDown,
    'directUp': directUp,
    'directDown': directDown,
  };

  static int _nonNegative(Object? value) =>
      value is num ? value.toInt().clamp(0, 1 << 62).toInt() : 0;
}
