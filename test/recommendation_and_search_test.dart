import 'package:flutter_test/flutter_test.dart';
import 'package:open_campus/core/utils/search_keywords.dart';

void main() {
  test('SearchKeywords.tokenize splits, cleans punctuation, and deduplicates', () {
    expect(
      SearchKeywords.tokenize('  DBMS, notes?  notes  exam! '),
      equals(<String>['dbms', 'notes', 'exam']),
    );
    expect(SearchKeywords.tokenize('   '), isEmpty);
  });

  test('SearchKeywords.matchScore matches out-of-order keywords in a caption', () {
    const caption = 'Here are my DBMS semester exam prep notes!';
    final query = 'notes dbms';
    final keywords = SearchKeywords.tokenize(query);

    final matchScore = SearchKeywords.matchScore(
      rawQuery: query,
      keywords: keywords,
      haystack: caption,
    );
    expect(matchScore, greaterThan(0));

    final partialScore = SearchKeywords.matchScore(
      rawQuery: query,
      keywords: keywords,
      haystack: 'Only notes uploaded today',
    );
    expect(partialScore, greaterThan(0));
    expect(matchScore, greaterThan(partialScore));

    final missScore = SearchKeywords.matchScore(
      rawQuery: query,
      keywords: keywords,
      haystack: 'Football match highlights at 5pm',
    );
    expect(missScore, 0);
  });

  test('SearchKeywords.matchScore ranks exact phrase above scattered words', () {
    const query = 'exam notes';
    final keywords = SearchKeywords.tokenize(query);

    final exactScore = SearchKeywords.matchScore(
      rawQuery: query,
      keywords: keywords,
      haystack: 'Sharing my exam notes for everyone',
    );
    final scatteredScore = SearchKeywords.matchScore(
      rawQuery: query,
      keywords: keywords,
      haystack: 'Notes for the final semester exam',
    );
    expect(exactScore, greaterThan(scatteredScore));
  });
}
