/// OpenCampus application version constants (keep synced with pubspec.yaml).
class AppVersion {
  const AppVersion._();

  /// Semantic version name (`MAJOR.MINOR.PATCH`).
  static const String current = '3.1.1';

  /// Monotonically increasing Android/iOS build number.
  static const int buildNumber = 18;

  /// Display label (`v3.0.0`).
  static const String displayLabel = 'v$current';

  /// Compares two semantic version strings numerically (`2.13.0` > `2.9.0`).
  /// Returns negative if [a] < [b], zero if equal, positive if [a] > [b].
  static int compare(String a, String b) {
    final pa = _parseParts(a);
    final pb = _parseParts(b);
    final len = pa.length > pb.length ? pa.length : pb.length;
    for (var i = 0; i < len; i++) {
      final va = i < pa.length ? pa[i] : 0;
      final vb = i < pb.length ? pb[i] : 0;
      if (va != vb) return va.compareTo(vb);
    }
    return 0;
  }

  static List<int> _parseParts(String raw) {
    final cleaned = raw.trim().replaceFirst(RegExp(r'^[vV]'), '').split('+').first.split('-').first;
    if (cleaned.isEmpty) return const <int>[0];
    return cleaned.split('.').map((part) => int.tryParse(part.trim()) ?? 0).toList(growable: false);
  }
}
