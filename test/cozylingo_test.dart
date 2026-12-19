// CozyLingo Open 词库导入：词书规模、精选词合并、插画地址与缓存。
import 'package:flutter_test/flutter_test.dart';
import 'package:zhanyan/core/repositories/content_repository.dart';
import 'package:zhanyan/core/services/illustration_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('导入 12,594 词并按考试分组', () async {
    final repo = await ContentRepository.load();
    expect(repo.allWords.length, greaterThanOrEqualTo(12594));
    int count(String id) => repo.builtinBooks.firstWhere((b) => b.id == id).words.length;
    expect(count('junior'), greaterThanOrEqualTo(1317));
    expect(count('toefl'), greaterThanOrEqualTo(9163));
    expect(count('sat'), greaterThanOrEqualTo(3731));
    expect(count('gre'), greaterThanOrEqualTo(4546));
    expect(count('primary'), greaterThanOrEqualTo(800)); // 人教 PEP 三~六年级
    expect(count('nce1'), greaterThanOrEqualTo(850));
    expect(count('nce2'), greaterThanOrEqualTo(800));
    expect(count('nce3'), greaterThanOrEqualTo(1000));
    expect(count('nce4'), greaterThanOrEqualTo(750));
    // 短语与 CozyLingo 之外的词也有释义；CozyLingo 里有的词带插画
    expect(repo.lookup('thank you')?.meaning, contains('谢谢'));
    expect(repo.lookup('conceited')!.meaning, contains('自负'));
    for (final b in repo.builtinBooks) {
      expect(b.words.every((w) => w.meaning.isNotEmpty), isTrue, reason: b.id);
    }

    final howl = repo.lookup('howling')!;
    expect(howl.word, 'howl');
    expect(howl.meaning, contains('咆哮'));
    expect(howl.imageUrl, 'cozylingo:howl');
    expect(howl.phoneticUs, startsWith('/'));
  });

  test('精选词保留 emoji / 助记并补上插画，各词书共用同一份', () async {
    final repo = await ContentRepository.load();
    final cet4 = repo.builtinBooks.firstWhere((b) => b.id == 'cet4');
    final first = cet4.words.first; // 精选词排在前面
    expect(first.emoji, isNotEmpty);
    final w = repo.lookup(first.word)!;
    expect(w.emoji, first.emoji);
    if (w.imageUrl != null) expect(IllustrationService.isCozyLingo(w.imageUrl), isTrue);
    // 不重复
    expect(cet4.words.map((e) => e.id).toSet().length, cet4.words.length);
  });

  test('紧凑行解析与插画 id', () {
    final w = ContentRepository.cozyWordFromRow(
        ['carbon dioxide', '', '', 'n. 二氧化碳', 'ex', '例', '', 'carbon-dioxide']);
    expect(w.id, 'carbon dioxide');
    expect(w.imageUrl, 'cozylingo:carbon-dioxide');
    expect(IllustrationService.urlsFor('carbon-dioxide', IllustrationSize.thumb).first,
        'https://cdn.jsdelivr.net/gh/litchixx-ob/cozylingo-open@$kCozyLingoCommit/public/thumb/carbon-dioxide.webp');
    expect(IllustrationService.urlsFor('howl', IllustrationSize.full).length, 3);
  });

  test('署名文本包含 CC BY 4.0 与 BSD 版权声明', () {
    expect(kCozyLingoAttribution, contains('CC BY 4.0'));
    expect(kCozyLingoAttribution, contains('KyleBing'));
  });
}
