import 'vpn_channel.dart';

int compareAetherScanResults(AetherScanResult a, AetherScanResult b) {
  final aPing = a.pingMs > 0 ? a.pingMs : double.infinity;
  final bPing = b.pingMs > 0 ? b.pingMs : double.infinity;
  return aPing.compareTo(bPing);
}

/// Merges live or final scan results, replacing stale RTT data for the same
/// endpoint.
List<AetherScanResult> mergeAetherScanResults(
  List<AetherScanResult> current,
  AetherScanResult next, {
  int limit = 3,
}) {
  final updated = [...current];
  final index = updated.indexWhere((item) => item.endpoint == next.endpoint);
  if (index < 0) {
    updated.add(next);
  } else {
    updated[index] = next;
  }
  updated.sort(compareAetherScanResults);
  final maxResults = limit < 1 ? 3 : limit;
  if (updated.length > maxResults) {
    updated.removeRange(maxResults, updated.length);
  }
  return updated;
}
