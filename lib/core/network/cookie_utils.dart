/// Cookie 头的解析与重建 —— 三个平台共用的**唯一**实现。
///
/// 为什么要有这个文件：同一段逻辑曾经在 `qq_api.dart` 与 `netease_api.dart` 里各
/// 写了一份，而且语义已经分叉 —— QQ 会剔除 `Path`/`Domain`/`Expires` 这类属性段，
/// 网易不会。后果不是"小瑕疵"：用户从浏览器或第三方工具粘一段带属性的 Cookie
/// （`MUSIC_U=xxx; Path=/; Domain=.music.163.com; Expires=Wed, 21 Oct 2026 ...`）时，
/// `Path`/`Domain`/`Expires` 会被当成真正的 cookie 键值拼回请求头并**永久留存**，
/// 而 `Expires` 的值里带逗号和空格，后续任何按 `;` 切分的解析都会被它污染。
///
/// 这里取 QQ 那一份的语义（剔除属性段），因为它在 `qq_api.dart` 里已经带着这段
/// 踩坑注释跑了很久。
library;

/// Cookie 头里的属性名（大小写不敏感）。
///
/// 这些不是 cookie，是 Set-Cookie 的属性；把它们当键值往来传递会污染请求头。
const Set<String> cookieAttributeNames = {
  'path',
  'domain',
  'expires',
  'max-age',
  'secure',
  'httponly',
  'samesite',
};

/// 解析 `k=v; k=v` 形式的 Cookie 头（或 Set-Cookie）到 Map。
///
/// * 属性段（[cookieAttributeNames]）直接丢弃；
/// * 没有 `=` 的片段丢弃；
/// * 键保留原始大小写（Cookie 名大小写敏感），但属性判定用小写；
/// * 重复键后者覆盖前者（浏览器的行为）。
Map<String, String> parseCookieHeader(String raw) {
  final map = <String, String>{};
  for (final part in raw.split(';')) {
    final trimmed = part.trim();
    final eqIndex = trimmed.indexOf('=');
    if (eqIndex <= 0) continue;
    final name = trimmed.substring(0, eqIndex).trim();
    if (name.isEmpty) continue;
    if (cookieAttributeNames.contains(name.toLowerCase())) continue;
    map[name] = trimmed.substring(eqIndex + 1);
  }
  return map;
}

/// 把 Map 拼回 Cookie 头。空 map 返回空串（调用方据此决定是否清空请求头）。
String buildCookieHeader(Map<String, String> cookies) =>
    cookies.entries.map((e) => '${e.key}=${e.value}').join('; ');

/// 合并两段 Cookie 头：`existing` 打底，`incoming` 覆盖同名键，属性段全程剔除。
///
/// 平台登录后会下发新的 `Set-Cookie`（如网易的 `MUSIC_U` + `__csrf`），必须
/// 合并而不是整体替换，否则会丢掉登录前就带着的设备字段（`os`、`appver`…）。
String mergeCookieHeaders(String existing, String incoming) =>
    buildCookieHeader({
      ...parseCookieHeader(existing),
      ...parseCookieHeader(incoming),
    });
