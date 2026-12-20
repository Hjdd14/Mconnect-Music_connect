import 'package:flutter_test/flutter_test.dart';
import 'package:mconnect/core/network/cookie_utils.dart';

/// 回归：用户粘贴带属性段的 Cookie 时，属性段不能被当成 cookie 写进请求头。
///
/// 这是两份 `_parseCookieMap` 分叉时真实发生过的事故形状：网易那一份没剔除
/// `Path`/`Domain`/`Expires`，粘一次浏览器 Cookie 就永久污染请求头，而
/// `Expires` 的值带逗号和空格，后续按 `;` 切分的解析全被它带偏。
void main() {
  test('解析时剔除 Path / Domain / Expires / Secure / HttpOnly / SameSite', () {
    final parsed = parseCookieHeader(
      'MUSIC_U=abc123; Path=/; Domain=.music.163.com; '
      'Expires=Wed, 21 Oct 2026 07:28:00 GMT; Secure; HttpOnly; SameSite=Lax',
    );
    expect(parsed, {'MUSIC_U': 'abc123'});
  });

  test('保留真实键、忽略无等号片段、大小写不敏感地识别属性', () {
    final parsed = parseCookieHeader(
      'os=pc; appver=3.0.18.203152; MAX-AGE=3600; garbage; __csrf=deadbeef',
    );
    expect(parsed, {
      'os': 'pc',
      'appver': '3.0.18.203152',
      '__csrf': 'deadbeef',
    });
  });

  test('重复键后者覆盖前者（与浏览器一致）', () {
    expect(parseCookieHeader('a=1; a=2'), {'a': '2'});
  });

  test('重建后不含任何属性段，且空 map 得到空串', () {
    final rebuilt = buildCookieHeader(
      parseCookieHeader(
        'MUSIC_U=x; Path=/; Expires=Wed, 21 Oct 2026 07:28:00 GMT',
      ),
    );
    expect(rebuilt, 'MUSIC_U=x');
    expect(rebuilt.contains('Path'), isFalse);
    expect(rebuilt.contains('Expires'), isFalse);
    expect(buildCookieHeader({}), '');
  });

  test('合并：新 Cookie 覆盖同名键，旧键保留，属性段不进入结果', () {
    final merged = mergeCookieHeaders(
      'os=pc; appver=3.0.18.203152',
      'MUSIC_U=new; __csrf=tok; Path=/; Domain=.music.163.com',
    );
    final map = parseCookieHeader(merged);
    expect(map['os'], 'pc');
    expect(map['appver'], '3.0.18.203152');
    expect(map['MUSIC_U'], 'new');
    expect(map['__csrf'], 'tok');
    expect(map.containsKey('Path'), isFalse);
    expect(merged.contains('Path'), isFalse);
  });
}
