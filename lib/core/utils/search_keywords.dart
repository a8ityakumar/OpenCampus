/// Shared keyword tokenization and relevance scoring helpers for client and
/// server search across posts, captions, filenames, and member profiles.
abstract final class SearchKeywords {
  /// Splits [rawQuery] into distinct lowercase searchable keywords (up to [maxTerms]).
  /// Strips common punctuation so queries like `"DBMS, notes?"` match cleanly.
  static List<String> tokenize(String rawQuery, {int maxTerms = 8}) {
    final cleaned = rawQuery
        .toLowerCase()
        .replaceAll(RegExp(r'[,()\\"\x27%;:*?!@#]+'), ' ')
        .trim();
    if (cleaned.isEmpty) return const <String>[];

    final seen = <String>{};
    final tokens = <String>[];
    for (final part in cleaned.split(RegExp(r'\s+'))) {
      final token = part.trim();
      if (token.isEmpty) continue;
      if (seen.add(token)) {
        tokens.add(token);
        if (tokens.length >= maxTerms) break;
      }
    }
    return tokens;
  }

  /// Scores how strongly [haystack] matches [rawQuery] / [keywords].
  /// Returns `0` when no keyword matches. Exact phrase matches receive a bonus
  /// so exact hits rank above partial keyword matches.
  static int matchScore({
    required String rawQuery,
    required List<String> keywords,
    required String haystack,
  }) {
    if (keywords.isEmpty) return 1;
    final lowerHaystack = haystack.toLowerCase();
    var matchedCount = 0;
    for (final keyword in keywords) {
      if (lowerHaystack.contains(keyword)) {
        matchedCount += 1;
      }
    }
    if (matchedCount == 0) return 0;

    final phrase = rawQuery.trim().toLowerCase();
    final exactBonus =
        phrase.isNotEmpty && lowerHaystack.contains(phrase) ? 2 : 0;
    final allWordsBonus = matchedCount == keywords.length ? 1 : 0;
    return matchedCount + exactBonus + allWordsBonus;
  }
}
