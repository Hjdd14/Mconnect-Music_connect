# 三平台评论区接入方案（调研结论 → 可落地设计）

- 日期：2026-11-18
- 状态：**纯调研 + 设计，未改动任何既有文件**（`git status` 仅新增 `docs/research/` 与 `tool/`）
- 前置报告：
  - `docs/research/2026-11-18-comments-netease.md`（720 行，9 个探针在 `tool/probe/netease/`）
  - `docs/research/2026-11-18-comments-qq.md`（27.9 KB，证据 `tool/probe/qq/evidence-2026-11-18.json`）
  - `docs/research/2026-11-18-comments-kugou.md`（23.4 KB，10 个探针在 `tool/probe/kugou/`）
  - 代码优化审计：`docs/research/2026-11-18-optimization-audit.md`
  - 市场功能调研：`docs/research/2026-11-18-market-features.md`
- **lead 独立复核**：本报告里的关键结论都由 lead 用独立探针复跑过（`tool/probe/lead/*.mjs`），不复跑不写进结论。

---

## 0. 一句话结论

**三家都能读，两家半能写（只差登录态）。** 读评论全部**匿名可用、零加密**；发评论三家都要求平台登录态，而 Mconnect 三平台都已经有扫码登录并保存 Cookie —— 也就是说**发评论不需要任何新登录机制**，只是默认该不该开的问题。

| 平台 | 读评论 | 发评论 | 分页 | 前置依赖 | 综合难度 |
|---|---|---|---|---|---|
| 网易云 | ✅ 匿名，明文 `/api/`，零加密 | ✅ 接口通，需 `MUSIC_U`（匿名一律 `code:301`） | offset/limit，**上限 ~1100 条/曲** | 无（`Song.id` 直接可用） | **低** |
| QQ音乐 | ✅ 匿名，musicu 免签 | ✅ 接口通，需 `uin`+`qqmusic_key` | `PageNum`（最新可用） | **必须先把 songmid 换成数字 songid** | **中** |
| 酷狗 | ✅ 匿名，签名可复用项目现成实现 | ✅ 接口通，需 token（匿名 `10000 请登录`） | `p`/`pagesize`（已验证 3 页零重叠） | ① `hash → mixsongid` 反查 ② `mid` 占位值要修 | **中** |

---

## 1. 三平台实测矩阵（lead 已独立复核）

### 1.1 读评论

| 项 | 网易云 | QQ音乐 | 酷狗 |
|---|---|---|---|
| 端点 | `GET/POST https://music.163.com/api/v1/resource/comments/R_SO_4_{songId}` | `POST https://u.y.qq.com/cgi-bin/musicu.fcg` | `POST https://gateway.kugou.com/mcomment/v1/cmtlist` |
| 模块/方法 | — | `music.globalComment.CommentRead` / `GetNewCommentList` | — |
| 关键参数 | `offset`,`limit`（**query**） | `{BizType:1, BizId:"<数字songid>", PageSize:25, WithHot:1, PageNum}` | `mixsongid`,`p`,`pagesize`,`code`,`ver` + 公共参数 + `signature` |
| 需要登录 | 否 | 否 | 否 |
| 需要 Referer | 否（带上更稳） | **不需要** | **不需要**（只要 UA） |
| 需要签名 | 否 | 否 | **是**（复用 `KugouApi._androidSignature`） |
| 评论总数 | `total=1,969,866` | `data.TotalCmNum=340,950` | `count=711,848`（`str_count:"71w"`） |
| 热门 | `hotComments[15]`，**仅 offset=0** | `CommentList2`（`ListType=1`）26 条 | 无独立热评池（有 `hot_word_list` 19 条热词 + `classify_list`） |
| 单页上限 | `limit=100` | `PageSize=25`（>25 → `code 10000`） | `pagesize=50`（传 100 静默截 50） |
| 分页语义 | `offset` 递增 | `PageNum` 递增（已验证 0→`1!pSd1Sa`、1→`1!QTumWy`） | `p` 从 1（已验证 p1/2/3 互不重叠） |
| lead 复核结果 | ✅ 首页 200 + 20 条 + 15 热评 | ✅ `TotalCmNum=340950`、`PageNum` 翻页生效 | ✅ `status=1 err_code=0`、30 条/页 |

### 1.2 发评论

| 项 | 网易云 | QQ音乐 | 酷狗 |
|---|---|---|---|
| 端点 | `POST /api/v1/resource/comments/add?threadId=R_SO_4_{id}&content=…&csrf_token=…` | `music.globalComment.CommentWriteServer` / `AddComment` | `POST gateway.kugou.com/index.php?r=commentsv3/add`（+ 头 `x-router: m.comment.service.kugou.com`） |
| 匿名结果 | `{"code":301}`（83 B，无文案） | `code 1000` | `err_code 10000「请登录后发送」` |
| 需要什么 | `MUSIC_U` + `__csrf` | `uin` + `qqmusic_key` | `token` + `userid` |
| 项目现状 | 扫码登录后 `_captureCookie()` 已合并全部 `Set-Cookie` 并同步 `__csrf` → **Cookie 已在手里** | 扫码登录已存 Cookie | 扫码登录已持有 token/userid |
| 签名 | 无 | `comm.uin`/`g_tk` | `key = md5(appid+salt+clientver+clienttime+mid+body)`，**需新增 10 行** |

### 1.3 三处「静默失败」陷阱（实现时一定会踩）

1. **网易云参数位置**：`offset`/`limit` 放 body 时，只有请求显式带 `Content-Type: application/x-www-form-urlencoded` 才被解析；否则**整体丢弃、回落 offset=0/limit=10、HTTP 仍 200**。判据：被丢弃时响应 38,513 B / 10 条 / 首条 `5283361886`（含 15 条热评）；正确时 24,945 B / 20 条 / 首条 `3159514782`。
   - 项目里 `NeteaseApi.post()`（`netease_api.dart:193`）**已经**设了 `contentType: 'application/x-www-form-urlencoded'`，所以现成 `post()` 能用；但为了不受客户端默认行为影响，**统一走 query**。
2. **QQ 的 `BizId` 必须是数字 songid 的字符串**。传 songmid 不报错，只返回 `code 10000` + 空列表 + `TotalCmNum=0`。而 `lib/platform/qq/qq_platform.dart:400` 的 `_parseSong` 优先取 mid，**`Song.id` 就是 songmid** → 不能直接用。
3. **酷狗的 `mid` 兜底是字面量 `'mid'`**（`KugouApi` 里 `_mid ?? 'mid'`）。取流接口容忍它，评论接口直接拒。必须换成 `BigInt('0x'+md5(guid)).toString()` 并持久化。

### 1.4 实测不支持、方案里不要排期的能力

| 能力 | 结论 | 证据 |
|---|---|---|
| 网易云楼中楼 | ❌ `floor/get` 400、`hotflowdetail` 400、`comments/{id}` 400；只有列表内 `beReplied[0]` 可做引用展示，`showFloorComment` 100 条样本全空 | netease 报告 §1.8 |
| 网易云专辑/歌手评论区 | ❌ `R_AL_4_` / `R_VI_6_` 的 `total` 全为 0（评论区已关停） | netease 报告 §1.9 |
| 网易云 `/api/v2/...` | ❌ 404「接口未找到！」 | lead 复核 |
| QQ 老 `fcg_global_comment*` | ❌ 已下线：404 / 0 字节；同主机 `fcg_v8_toplist_cp` 对照组 200 / 250,137 B 排除网络因素 | qq 报告 §1 + lead 复核 |
| QQ 热评分页 | ⚠️ `GetHotCommentList` 恒 `code 10000`（lead 复核 3 个 PageNum 全 10000）；热门只能吃 `WithHot=1` 首屏那 26 条 | lead 复核 |
| 酷狗 web 老评论接口 | ❌ 5 个变体全 `Access Deny !!!`；`mcomment.kugou.com` 恒 10002；`comcomment.kugou.com` NXDOMAIN | kugou 报告 §1 |

---

## 2. 统一数据模型

放在 `lib/models/`（与既有领域模型同层）：

```dart
class MusicComment {
  final String id;              // 平台评论 id（楼层/引用用）
  final String content;         // 正文（已去 HTML？——三家都是纯文本，无需 strip）
  final DateTime? createdAt;
  final String authorName;
  final String? authorAvatar;   // 注意：两家是 http://，见 §5 风险
  final int likeCount;
  final bool likedByMe;
  final String? repliedToText;  // 被回复的原评论正文（网易 beReplied[0] / QQ RepliedComments）
  final String? repliedToAuthor;
}

class CommentPage {
  final List<MusicComment> hot;      // 仅首屏有值，之后空
  final List<MusicComment> latest;
  final int total;
  final bool hasMore;
  final String? nextCursor;          // 预留：QQ 若以后需要游标
}
```

> 不建 `replies`（楼中楼）字段：网易拿不到、酷狗要额外一跳、QQ 有 `RepliedComments` 但不完整。留 `repliedTo*` 两个字符串做「引用展示」即可，UI 不做「共 N 条回复」入口。

---

## 3. 平台接口扩展（沿用仓库既有约定）

`MusicPlatform`（`lib/platform/base/music_platform.dart`）已经有成熟的「能力声明 + 默认不支持」范式（`supportsDailyRecommendations`、`supportsArtistPage` …），照抄即可：

```dart
bool get supportsComments => false;
bool get supportsCommentPosting => false;

/// 必须是「返回真实数据」或「抛 UnsupportedActionException」，
/// 绝不能返回空列表假装"这首歌没评论" —— 见基类注释里的既有约定。
Future<CommentPage> getComments(
  String songId, {
  int offset = 0,
  int limit = 20,
}) async => throw UnsupportedActionException('comments');

Future<bool> postComment(String songId, String content) async => false;
```

**但三平台都有一个"评论用的 id 和 Song.id 不一样"的问题**，所以再加一层解析（带缓存，避免每次开面板都打一次网络）：

```dart
/// 把 [Song.id] 换成该平台评论区认识的 id。
/// 默认原样返回；QQ 要 songmid→数字 songid，酷狗要 hash→mixsongid。
Future<String?> resolveCommentTarget(String songId) async => songId;
```

实现落点：

| 平台 | 文件 | 说明 |
|---|---|---|
| 网易云 | `lib/platform/netease/netease_api.dart` + `netease_platform.dart` | 端点常量加进 `netease_endpoints.dart`；**不需要** `NeteaseCrypto` |
| QQ | `qq_api.dart` + `qq_platform.dart` | 复用现成 `musicu()` 封装；songmid→songid 用 `pf_song_detail_svr`（3.7 KB）或 `fcg_play_single_song.fcg`（1.5 KB） |
| 酷狗 | `kugou_api.dart` + `kugou_platform.dart` | 复用 `_androidSignature`（已验证逐字相同）；修 `_mid` 兜底；`getSongInfo` 已能拿 `album_audio_id` |

---

## 4. UI 方案（最小可用，不新开一级页面）

1. **入口**：播放页（`player_screen.dart`）歌词区下方加"评论"图标 + 数量角标；长按歌曲行菜单里也加一条。桌面端点开走 `showModalBottomSheet`（与现有音质弹窗同一范式）。
2. **面板**：一个 sheet，两个 tab —— 「热门」/「最新」。热门只在首屏有数据，切到"最新"走分页。
3. **行样式**：头像 + 昵称 + 时间（相对时间，复用现有格式化） + 正文 + 点赞数 + 引用块（若有 `repliedToText`）。
4. **分页**：滚动到底自动加载下一页；网易 offset 到 1100 后 `more:false` 自然停；酷狗 `maxPage=5000` 但 UI 只做"加载更多"。
5. **发评论**：底部输入框。未登录时置灰 + 一行提示"登录后可评论"（点它跳 `login_page`）。发成功后本地前插一条并 `total+1`，失败给 SnackBar + **带重试 action**（正好对上审计报告 P1「43 处 toast 只有 1 处有 action」的改法）。
6. **降级**：任一平台接口失败 → 该 tab 显示"暂时读不到评论"+ 重试按钮，**绝不影响播放**（QQ 报告已提醒：musicu 免签通道随时可能收紧）。

---

## 5. 风险与坑

| 风险 | 具体 | 应对 |
|---|---|---|
| **头像明文 http** | 网易 `http://p*.music.126.net`（100/100 实测）、QQ `http://thirdqq.qlogo.cn` | 复用现有 `network_security_config.xml` 的 126.net 明文白名单（**别收窄**）；QQ 侧做 `http→https` 重写 |
| **QQ 通道可能收紧** | web 端评论已切 `musics.fcg + sign + ag-1` 加密，musicu 免签属窗口期 | 接口层抽象 + 失败置灰，不做硬依赖 |
| **限流** | 三平台都可单曲高频翻页 | 同曲 60 s 内不重复拉首页，翻页间隔 ≥ 300 ms；沿用现有 `RetryInterceptor` 但**不要**给评论加重试风暴 |
| **内容合规** | 评论含用户生成内容，发评论经平台审核 | 只做展示与转发，不做本地过滤；失败码原样提示 |
| **unicode/表情** | 网易 `content` 含 `[呲牙]` 与 emoji，酷狗有富文本 | 三家都按纯文本渲染，不做 HTML 解析 |
| **评论区 id 与歌曲 id 不一致** | 见 §3 | `resolveCommentTarget` + LRU 缓存（~512） |

---

## 6. 工程量估算（含测试）

| 工作 | 人日 |
|---|---|
| 网易云读 + 写 + 解析器 + 单测 | 1.0 |
| 酷狗读（含 mid 修复、id 反查、签名复用）+ 单测 | 1.0 |
| QQ 读（含 id 转换、避免静默空结果）+ 单测 | 1.5 |
| 统一 `MusicComment`/`CommentPage` + 基类扩展 + `UnsupportedActionException` 路径 | 0.5 |
| UI（sheet / 双 tab / 分页 / 输入框 / 未登录态 / 降级 / i18n 三语） | 2.5 |
| 红→绿验证 `test/` | 0.5 |
| **合计** | **约 7 人日** |

建议排期顺序：**网易云（最快见效） → 酷狗 → QQ**。理由：网易云零前置依赖；酷狗只差 `mid` 与 id 反查；QQ 的 songmid 转换是唯一会拖出额外网络一跳的。

---

## 7. 测试策略（对齐 AGENTS.md §4 的红→绿要求）

1. **解析器单测**：把三份实测响应落成 fixture（`test/fixtures/comments/*.json`），断言 `hot/latest/total/hasMore` 与单条字段映射。
2. **参数位置回归**（网易云专属，必须写）：断言"第二次翻页的首条 `commentId` ≠ 第一次翻页的首条"。**只断言 200 + 非空会漏掉 body 被静默丢弃的坑。**
3. **id 解析回归**：QQ 用一个真实 `get_song_detail` fixture 断言 songmid→songid；酷狗断言 hash→mixsongid，并断言 `mid` 不是字面量 `'mid'`。
4. **未登录路径**：断言 `postComment` 在未登录时返回 `false` 且 UI 给出登录提示（而不是假装成功）。
5. **红→绿**：先把 UI 断言的期望值写成"有评论区"，用旧代码跑出失败，再实现，再转绿。与仓库既定流程一致。

---

## 8. 附录：lead 独立复核脚本

| 脚本 | 验证内容 |
|---|---|
| `tool/probe/lead/netease-comments.mjs` | 网易 v1 可用 / v2 404 |
| `tool/probe/lead/ne-decisive.mjs`、`ne-bodycheck.mjs`、`ne-ctype.mjs` | 参数位置与 Content-Type 依赖（决定性对照） |
| `tool/probe/lead/ne-page-ok.mjs`、`ne-limits.mjs` | 分页零重叠、limit>100 回落 20、offset>1000 空 |
| `tool/probe/lead/ne-post3.mjs` | 发评论匿名 `code:301`；参数放 body 则 400 |
| `tool/probe/lead/qq-verify.mjs`、`qq-verify2/3/4.mjs`、`qq-page.mjs` | musicu 读评论、`TotalCmNum`、`Comments` 嵌套、`PageNum` 翻页、`GetHotCommentList` 恒 10000 |
| `tool/probe/lead/kugou-verify.mjs`、`kugou-page.mjs` | 自己实现 `md5(salt+排序k=v+salt)` 签名打通 cmtlist，p1/2/3 零重叠 |

复跑方式：`node tool/probe/lead/<name>.mjs`（Node 24，无依赖）。
