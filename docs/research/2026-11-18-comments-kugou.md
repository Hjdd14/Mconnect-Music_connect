# 酷狗音乐 评论接口调研（只读 + 实测）

- **调研时间**：2026-11-18 15:49 – 16:10（Asia/Shanghai）
- **调研对象**：Mconnect（Flutter 多平台音乐聚合器）酷狗侧评论能力
- **探针环境**：本机 Windows，Node v24.20.0 直连公网；**无登录态**（没有任何 token / userid / 真实账号 Cookie），仅匿名设备参数
- **代码只读**：本轮未修改 lib/、pubspec.yaml、test/、android/、windows/、CHANGELOG.md、PROJECT.md、AGENTS.md，未跑 flutter build / pub get，未 commit
- **探针目录**：`tool/probe/kugou/`（脚本见文末清单）

---

## 0. 一句话结论

**酷狗评论可读可接，且签名算法项目里已经有了。** 读评论走 `POST https://gateway.kugou.com/mcomment/v1/cmtlist`，只需 3 个业务参数（`mixsongid` / `p` / `pagesize`）+ 一套公共参数 + 一个 `signature`，而该 `signature` 正是 `KugouApi._androidSignature` 已经在用的 `md5(salt + 排序参数串 + data + salt)`，salt 同为 `OIlwieks28dk2k092lksi2UIkp`。**不需要登录态**，匿名即可读全量评论与热词。

发评论通道存在（`commentsv3/add`），请求参数与 `key` 签名已复原，但**必须登录态**（无 token 实测返回 `10000 请登录后发送`）；本项目酷狗侧已有扫码登录（`KugouApi` 持有 token/userid），因此写评论在技术上是可做的，成本主要在 UI 与登录态复用。

**唯一的硬前置**：酷狗评论是按 **`mixsongid`（= `album_audio_id`，纯数字）** 索引，而 Mconnect 里酷狗 `Song.id` 是 **32 位 hash**。两者之间必须多一次 `getSongInfo` 反查（项目已有该接口，见 §2）。

---

## 1. 可用性总表

| 能力 | 接口 | 实测结果 | 需登录 |
|---|---|---|---|
| **歌曲评论列表** | `POST/GET https://gateway.kugou.com/mcomment/v1/cmtlist` | ✅ **200 / status=1 / err_code=0**，30 条，含 `count`、热词、分类 | 否 |
| **评论总数** | 无独立路由；`cmtlist` 响应里的 `count` / `combine_count` / `str_count` 即总数 | ✅ 711847（晴天） / 471348（稻香） | 否 |
| **二级回复（楼层）** | `POST https://gateway.kugou.com/mcomment/v1/hot_replylist` | ✅ **200 / status=1 / err_code=0**，10 条 | 否 |
| **发评论** | `POST https://gateway.kugou.com/index.php?r=commentsv3/add` + `x-router` | ⚠️ 路由与参数正确，无登录态被拦：`err_code=10000 请登录后发送` | **是** |
| 删评论 | `r=commentsv2/delcomment`（同 `index.php` 家族，key 签名同楼层） | 未实测（需登录态） | 是 |
| 独立评论数路由 | `/mcomment/v1/cmtcount` `/count` `/cmtnum` | ❌ `60020 无效 uri` | — |
| Web 老接口 | `www.kugou.com/yy/index.php?r=comment/show_list` 等 5 个变体 | ❌ 一律 `Access Deny !!!`（WAF 在应用层之前拦掉） | — |
| 移动老接口 | `mcomment.kugou.com/index.php?r=commentsv2/getCommentWithLike` | ❌ `10002 获取错误请重试`（该 action 存在，但不接受 signature 体系，需 `key` 参数——见 §6） | — |
| 新服务直连 | `https://m.comment.service.kugou.com/...` | ❌ TLS 证书主机名不匹配（`CERT verify failed`），HTTP 明文则 `Access Deny !!!` | — |
| `comcomment.kugou.com` | — | ❌ **NXDOMAIN**（域名不存在） | — |

---

## 2. 歌曲 → 评论 id 的映射（关键结论）

### 2.1 结论

- 评论索引键是 **`mixsongid`**，其值等于搜索结果 / `getSongInfo` 里的 **`album_audio_id`**（纯数字，如 `32100650`）。
- `hash`、`audio_id`（`20505418`）、`album_id`（`966846`）**都不能当 mixsongid 用**——实测全部 `err_code=10002 参数错误`。
- 响应里的 `childrenid` / `special_child_id`（如 `20505418`）是 **audio_id**，只在**楼层回复**接口里当 `childrenid` 用，不是评论列表的索引键。

### 2.2 项目里的现状（读代码确认）

- `lib/platform/kugou/kugou_platform.dart`：`getSongUrl(String songId)` 直接把 `songId` 当 hash 用（`getSongInfo(songId)` → `_playbackHashForQuality`），即 **`Song.id` = 32 位 hash**。
- 同文件 556 行已经在取 `album_audio_id` / `audio_id` / `mixsongid` 三选一来做取流，说明 `getSongInfo` 的响应里已经有 `album_audio_id`。
- 实测 `https://m.kugou.com/app/i/getSongInfo.php?cmd=playInfo&hash=B3A5...` → 返回 `album_audio_id = 32100650`（见 §7 证据 1）。
- 搜索接口 `mobilecdn.kugou.com/api/v3/search/song` 的每条结果也自带 `album_audio_id`（晴天 32100650、稻香 32042828）。

### 2.3 推荐映射路径

```
Song.id (hash) ──getSongInfo(hash)──> album_audio_id ──> cmtlist(mixsongid=album_audio_id)
```

- 反查接口：`https://m.kugou.com/app/i/getSongInfo.php?cmd=playInfo&hash=<HASH>`（HTTPS，项目 `KugouEndpoints.songInfo` 已有）。
- 优化点：搜索结果、榜单、专辑列表**本身就带 `album_audio_id`**，可以在解析 `Song` 时顺手缓存，避免打开评论面板时再发一次 `getSongInfo`。
- 如果 `Song` 模型不打算加字段，就用「hash → mixsongid」的 LRU 缓存（进程内 Map，容量 ~512）即可，成本可忽略。

---

## 3. 读评论：接口契约

### 3.1 请求

```
POST https://gateway.kugou.com/mcomment/v1/cmtlist?<query>
```

实测 **GET 与 POST 都可用**（同一组参数，响应字节数完全一致 110676），推荐 POST（语义正确、URL 不进日志）。

| 参数 | 值 | 说明 |
|---|---|---|
| `mixsongid` | `32100650` | **必填**，= `album_audio_id` |
| `p` | `1` | 页码，从 1 开始 |
| `pagesize` | `30` | **上限 50**（传 100 仍只回 50 条） |
| `code` | `fc4be23b4e972707f36b8a828a93ba8a` | **歌曲评论池固定 code**（专辑 `94f1792ced1df89aa68a7939eaf2efca`、歌单 `ca53b96fe5a1d9c22d71c8f522ef7c4f`） |
| `ver` | `6` | 评论接口版本 |
| `need_show_image` | `1` | 返回图片评论的 `images[]` |
| `show_classify` | `1` | 返回分类统计 `classify_list` |
| `show_hotword_list` | `1` | 返回评论热词 `hot_word_list` |
| `extdata` | `'0'` | 固定占位 |
| `dfid` | `'-'` | 设备指纹，**匿名可填 `-`** |
| `mid` | `BigInt('0x'+md5(guid)).toString()` | 39 位十进制串，见 §5 |
| `uuid` | `'-'` | 可填 `-` |
| `appid` | `1005` | 标准版 |
| `clientver` | `20489` | 标准版 |
| `clienttime` | 秒级时间戳 | 参与签名，**必须与签名时一致** |
| `signature` | 见 §5 | **缺了 → 10002；错了 → 20006** |

请求头：**只需要 `User-Agent`**。实测不带 `kg-rc` / `kg-thash` / `kg-rf` / `dfid` / `mid` / `clienttime` 头，照样 `status=1 err_code=0`（见 §7 证据 5）。

### 3.2 响应结构（实测字段）

顶层（摘要，全部为实测值）：

| 字段 | 值（晴天 32100650） | 含义 |
|---|---|---|
| `status` / `err_code` / `msg` | `1` / `0` / `success` | 成功标志 |
| `count` | `711847` | 评论总数（含回复） |
| `combine_count` | `711847` | 与 `count` 一致 |
| `str_count` | `"71w"` | 已格式化的展示用总数 |
| `childrenid` | `"20505418"` | = audio_id，**楼层接口的 childrenid** |
| `current_page` | `1` | 当前页 |
| `maxPage` | `5000` | 最大可翻页数 |
| `song_like_num` | `1774` | 歌曲点赞数 |
| `hot_word_list` | 19 条，如 `{"content":"晴天","count":23605}` | 评论热词 |
| `classify_list` | `[{"id":13,"label":"歌曲相关","cnt":55392},{"id":12,"label":"有图","cnt":10983}]` | 分类统计 |
| `captcha` | `0` | 是否需要验证码 |
| `cache_time` | `300` | 建议缓存秒数 |
| `hasRcmd` / `has_filter_risk_user` | `false` / `0` | 推荐位 / 风控过滤标记 |

`list[]` 单条（实测全字段，节选最有用的）：

| 字段 | 示例 | 说明 |
|---|---|---|
| `id` | `1723639894` | 评论 id（楼层接口的 `tid`） |
| `content` | `"听《晴天》已听3000多遍了，想要这个"` | 正文 |
| `user_id` / `user_name` / `user_pic` | `1072328892` / `"用户A"` / 头像 URL | 用户 |
| `addtime` | `"2025-12-26 19:46:04"` | **字符串时间**，非时间戳 |
| `like.count` | `39636` | 点赞数（`like.likenum` 同值） |
| `reply_num` | `491` | 二级回复数 |
| `location` | `"山东"` | IP 归属地 |
| `images` | `[{url,width,height}]` | 图片评论（`need_show_image=1` 时） |
| `extdata` | `{"city":"潍坊市","action":1,"updatetime":"..."}` | JSON 字符串 |
| `jump_keywords` | `[{start:2,title:"晴天",type:"song"}]` | 正文内可点击的歌曲名 |
| `udetail` | `{medal_type:"wise_man",...}` | 用户勋章 |
| `hash` / `album_id` / `album_audio_id` | `B3A5...` / `966846` / `32100650` | 关联歌曲信息 |
| `vipinfo` / `vinfo9` | — | VIP/认证信息，可忽略 |
| `is_reply` / `comments_num` | `0` / `0` | 列表层恒 0，楼层层才有值 |

**注意**：列表接口**不内嵌** `reply_list`，二级回复要单独调 `hot_replylist`（§4）。

### 3.3 分页验证（实测）

```
p1 first/last id = 1723639894 / 979758233   current_page=1
p2 first/last id = 929261707  / 1263659429  current_page=2
p3 first id      = 991838769   len=30
p2 与 p1 是否重叠 = false
p2.list[0].content = "为了听晴天，我看了一个又一个广告[可怜]"
```

→ 分页正常、无重叠、`p` 从 1 起。

### 3.4 pagesize 上限（实测）

```
pagesize=50  -> list.len=50  status=1 err=0
pagesize=100 -> list.len=50  status=1 err=0   ← 被服务端截到 50
```

---

## 4. 二级回复（楼层）

```
POST https://gateway.kugou.com/mcomment/v1/hot_replylist?<query>
```

参数：`childrenid`（**= cmtlist 响应里的 `childrenid` / `special_child_id`，即 audio_id**）、`tid`（= 主评论 `id`）、`mixsongid`、`p`、`pagesize`、`code`、`ver=6`、`need_show_image=1`、`show_classify=1`、`show_hotword_list=1` + 公共参数 + `signature`。

实测：

```
[floor childrenid=20505418 tid=1723639894] http=200 status=1 err=0 comments_num=491 current_page=1 list.len=10
[floor childrenid=2364     tid=1723639894] http=200 status=1 err=60102 msg=success
p1 ids=755716427,618256094,...  p2 ids=623841272,757429137,...  overlap=false
```

- `childrenid` 传 `special_id`（2364）会拿到 `err_code=60102`（失败）；传 audio_id（20505418）成功。**这是个容易踩的坑**。
- 回复对象字段与主评论类似，外加 `tid`（所属主评论）、`pid`、`puser`/`puser_id`（被回复人）、`ori_cmt_id`、`machine_tail`（如 `"循环11647次"`）、`nameplate_*`（勋章）。

---

## 5. 签名体系（与项目现有实现的关系）

### 5.1 结论：直接复用，不用新写

| 用途 | 算法 | 项目里是否已有 |
|---|---|---|
| `cmtlist` / `hot_replylist` 的 `signature` | `md5(salt + 按 key 排序的 "k=v" 串接 + data + salt)`，salt = `OIlwieks28dk2k092lksi2UIkp` | ✅ `KugouApi._androidSignature`（`kugou_api.dart`）**逐字相同** |
| `commentsv3/add` 等的 `key` | `md5(appid + salt + clientver + data)`，salt 同上 | ❌ 需新增（10 行） |
| `mid` | `BigInt('0x' + md5(guid)).toString()`（39 位十进制） | ❌ 项目用 `_mid`，值来自登录/设备流程；匿名场景需要一个本地生成的 GUID |

**签名敏感性实测**（证明服务端真的在校验）：

| 变体 | 结果 |
|---|---|
| 正确签名 | `status=1 err_code=0` |
| 签名时漏掉 `clienttime` | `err_code=20006 invalid signature` |
| 签名时多带一个不发送的参数 | `err_code=20006 invalid signature` |
| 换成 web salt（`NVPh5oo...`） | `err_code=20006 invalid signature` |
| 完全不带 `signature` | `err_code=10002 error signature` |

→ 说明签名覆盖**实际发送的全部参数**，一个都不能多、不能少。

### 5.2 匿名设备身份

- 实测：`guid = randomUUID()` → `mid = BigInt('0x'+md5(guid)).toString()` → 39 位十进制（如 `201111526450991124654056874526480233698`），`dfid='-'`、`uuid='-'`，**完全够用**。
- 项目现状：`KugouApi` 里 `_mid ?? 'mid'`（字面量 `'mid'`！）——这个占位值在取流接口里能过，但在评论接口里**会被当成非法 mid**。接入时必须保证 `mid` 是合法十进制串，或本地生成并持久化。

---

## 6. 发评论（写）

### 6.1 请求

```
POST https://gateway.kugou.com/index.php?r=commentsv3/add&<query>
Headers: x-router: m.comment.service.kugou.com
         Content-Type: application/json; charset=UTF-8
Body: {"data":{"content":"...","album_audio_id":"32100650","title":"","extdata":"","images":[]}}
```

| 参数 | 值 |
|---|---|
| `r` | `commentsv3/add` |
| `code` | `fc4be23b4e972707f36b8a828a93ba8a` |
| `childrenid` | audio_id（cmtlist 的 `childrenid`；源实现会先用 cmtlist 反查一次） |
| `childrenname` | `"周杰伦 - 晴天"`（`song_show_text`） |
| `kugouid` | 登录 userid（匿名传 0） |
| `clienttoken` | 登录 token（匿名传空） |
| `key` | `md5(appid + salt + clientver + clienttime + mid + body)` ← **注意 body 参与签名** |
| `ver` | `6` |
| `source` | `1` |
| 其余 | 公共参数同上；**不带 `signature`**（该家族用 `key`） |

### 6.2 错误码（实测 + 资料）

| err_code | msg | 触发条件 | 实测 |
|---|---|---|---|
| `10000` | 请登录后发送 | 缺 token / userid | ✅ 实测（两种 childrenid 都复现） |
| `20010` | 参数错误 | 参数缺失/不合法 | ✅ 实测（`mcomment/index.php?r=commentsv2/addComment`） |
| `10002` | 参数错误 / error signature | mixsongid 非法 / 无签名 | ✅ 实测 |
| `20006` | invalid signature | 签名与参数不匹配 | ✅ 实测 |
| `60020` | 无效 uri | 路由不存在 | ✅ 实测 |
| `60102` | — | childrenid 传错（传了 special_id） | ✅ 实测 |

### 6.3 可行性判断

- 通道打通到「只差登录态」这一步：路由、参数、`key` 签名、body 格式均已验证被服务端接受（否则会返回 `20010 参数错误`，而不是 `10000 请登录后发送`）。
- 项目已有酷狗扫码登录（`KugouApi` 持有 `_token` / `_userid`），因此**发评论技术上可做**。剩余工作量在 UI（输入框、登录态检查、失败提示）与风控（`captcha` 字段、`has_filter_risk_user`）。
- 风险：发评论属于写操作，被风控会连带影响登录态；建议只做「读」的默认上线，写作为可选开关。

---

## 7. 实测原始证据（截断）

**证据 1 — 搜索 / getSongInfo 拿到 hash 与 album_audio_id**
```
search 晴天: status 200, total=480
first = {"hash":"b3a52a7a958bf0aed0ebfba2e9a818b7", "songname":"晴天", "album_id":"966846", "album_audio_id":32100650, "audio_id":20505418, ...}
songInfo: hash=B3A52A7A958BF0AED0EBFBA2E9A818B7, albumid=966846, album_audio_id=32100650, audio_id=20505418
```

**证据 2 — 评论列表成功**
```
[POST signed] http=200 ms=179 len=110676
keys=status,err_code,msg,message,childrenid,count,combine_count,list,...,maxPage,song_like_num,...,hot_word_list,...,classify_list,...
status=1 err_code=0 msg=success
list.length=30
list[0]={"id":1723639894,"content":"听《晴天》已听3000多遍了，想要这个","user_id":1072328892,"user_name":"用户A",
         "addtime":"2025-12-26 19:46:04","reply_num":491,"like":{"count":39636,...},"location":"山东",
         "album_audio_id":32100650,"hash":"B3A52A7A958BF0AED0EBFBA2E9A818B7",...}
count=711847  combine_count=711847  str_count="71w"  maxPage=5000  song_like_num=1774  childrenid="20505418"
```

**证据 3 — 无签名 / 错签名的差异**
```
[POST no-sig] -> {"err_code":10002,"msg":"error signature","status":0}
[缺 clienttime 的签名] -> status=0 err=20006 msg=invalid signature
[web salt 签名]        -> status=0 err=20006 msg=invalid signature
```

**证据 4 — id 映射负面验证**
```
[mixsongid=hash]           http=400 err=10002 参数错误  list.len=0
[mixsongid=audio_id]       http=200 err=10002 参数错误  list.len=0
[mixsongid=999999999999]   http=200 err=10002 参数错误  list.len=0
[mixsongid=32100650]       http=200 status=1 err=0     list.len=30   ← 唯一正确
```

**证据 5 — 头部最小化**
```
[UA-only]                  http=200 status=1 err=0 len=2   ← 不带任何 kg-* 头也能通
[UA+dfid/mid/clienttime]   http=200 status=1 err=0 len=2
```

**证据 6 — 第二首歌交叉验证（稻香）**
```
song=稻香 hash=8909e1809908cd8e3bf6cf85d98b93f0 album_audio_id=32042828
cmtlist -> count=471348 list.len=3 首条="作者画了整整4个月，求推广[流泪][流泪]" childrenid=332453
```

**证据 7 — 失败路径**
```
mcomment.kugou.com/index.php?r=commentsv2/getCommentWithLike  -> {"err_code":10002,"msg":"获取错误请重试"}
www.kugou.com/yy/index.php?r=comment/show_list               -> 'Access Deny !!!'   (5 个 r= 变体全部)
https://m.comment.service.kugou.com/comment/v1/list          -> curl: SSL certificate hostname mismatch
http://m.comment.service.kugou.com/comment/v1/list           -> 'Access Deny !!!'
comcomment.kugou.com                                         -> NXDOMAIN
gateway.kugou.com/comment/v1/list (web 签名)                 -> 502 Bad Gateway (kws)
/mcomment/v1/cmtcount                                        -> {"err_code":60020,"msg":"无效 uri"}
```

---

## 8. Dart / Dio 接入方案

### 8.1 落点建议

- 新增 `KugouEndpoints.songComments = 'https://gateway.kugou.com/mcomment/v1/cmtlist'`、`songCommentFloor = '.../mcomment/v1/hot_replylist'`。
- 新增 `KugouApi.getSongComments(mixsongid, page, pageSize)` / `getCommentReplies(...)`，复用 `_signedAndroidParams`（它生成的 `signature` 与实测完全一致）。
- 注意 `_signedAndroidParams` 会把 `token`/`userid` 也拼进签名——这没问题（服务端要求签名覆盖全部发送参数），但**匿名时必须保证不发送 `token` 键**，否则签名与发送不一致会 20006。项目里是 `if (_token != null) 'token': _token`，已正确。
- `mid`：接入前把 `_mid ?? 'mid'` 的兜底改成「本地生成 GUID → calculateMid → 持久化到 Hive」，否则评论接口会因非法 mid 失败（取流接口能容忍）。

### 8.2 伪代码

```dart
// 1) hash -> mixsongid（带缓存）
static const _songCommentCode = 'fc4be23b4e972707f36b8a828a93ba8a';

Future<String?> mixSongIdFor(String hash) async {
  final cached = _mixCache[hash];
  if (cached != null) return cached;
  final res = await _api.getSongInfo(hash);            // 已有
  final id = res['album_audio_id']?.toString();        // 32100650
  if (id != null) _mixCache[hash] = id;
  return id;
}

// 2) 读评论
Future<KugouCommentPage> getSongComments({
  required String mixSongId,
  int page = 1,
  int pageSize = 30,                                   // 服务端上限 50
}) async {
  final params = _api.signedAndroidParams({            // 复用现有签名
    'ver': 6,
    'mixsongid': mixSongId,
    'p': page,
    'pagesize': pageSize.clamp(1, 50),
    'need_show_image': 1,
    'show_classify': 1,
    'show_hotword_list': 1,
    'extdata': '0',
    'code': _songCommentCode,
  });
  final resp = await _dio.post(
    KugouEndpoints.songComments,
    queryParameters: params,                           // 参数走 query，body 为空
    options: Options(headers: {'User-Agent': _mobileUa}),
  );
  final json = resp.data as Map<String, dynamic>;
  if (json['status'] != 1) throw KugouCommentException(json['err_code'], json['msg']);
  return KugouCommentPage(
    total: json['count'] as int? ?? 0,
    maxPage: json['maxPage'] as int? ?? 1,
    childrenId: json['childrenid']?.toString() ?? '',  // 楼层接口需要
    hotWords: (json['hot_word_list'] as List?) ?? const [],
    comments: (json['list'] as List? ?? const [])
        .map((e) => _parseComment(e as Map<String, dynamic>))
        .toList(),
  );
}

// 3) 楼层
Future<List<Comment>> getCommentReplies({
  required String mixSongId,
  required String childrenId,   // cmtlist.childrenid（audio_id），不是 special_id！
  required int tid,             // 主评论 id
  int page = 1,
}) async { /* 同构造，路径换成 hot_replylist，参数加 childrenid/tid */ }
```

### 8.3 解析注意

- `addtime` 是 `"2025-12-26 19:46:04"` **字符串**（北京时间），不是时间戳；`score` 字段才是排序用的数值。
- `like.count` 是点赞数；`reply_num` 是二级回复数。
- `content` 里含 `[流泪]` 这类表情标记，需要前端贴图；`jump_keywords` 给出可点击片段（`start` 索引 + `title`）。
- `user_pic`/`cover` 是 `http://` 的明文 URL（`imge.kugou.com`），在 Android 上需要 cleartext 例外或用已有图片代理；`images[].url` 是 `https://cmtimgbssdl.cloud.kugou.com`（可用）。
- `extdata` 是**二次编码的 JSON 字符串**，要 `jsonDecode` 两次才能拿到 `city`。

### 8.4 风险清单

| 风险 | 说明 | 缓解 |
|---|---|---|
| `mid` 非法 | 项目现在 `_mid ?? 'mid'`，评论接口会拒 | 本地生成 + 持久化 |
| 签名漂移 | 少/多一个参数即 20006 | 统一走 `_signedAndroidParams`，不要手拼 |
| `childrenid` 混用 | 传 `special_id` → 60102 | 明确用 `cmtlist.childrenid` |
| pagesize 上限 50 | 传大值静默截断 | clamp 到 50 |
| 明文图片 | `user_pic` 是 http | 走已有图片代理或 HTTPS 改写 |
| 无官方文档 | 全靠实测，随时可能变 | 失败降级为「评论暂不可用」，不要阻塞播放页 |
| 写评论风控 | 会被 `captcha`/`has_filter_risk_user` 拦 | 默认只读，写做开关 |

---

## 9. 仍存疑 / 未验证

1. **写评论全链路未跑通**（无登录态）：「`key` 签名 + body + token」三者是否同时被接受，只验证到 `10000 请登录后发送` 这一层（说明前面的校验已通过）。真正发出去需要一次真实扫码登录实测。
2. **未验证，但上游注释里出现过**：`comments/getCommentWithLike`（弹幕/动态池，参数 `childrenid`+`extdata=hash`）——本轮未测。
3. **服务端 `code` 是否会变**：`fc4be23b4e972707f36b8a828a93ba8a` 是硬编码在上游实现里的，实测有效；若失效，整个歌曲评论会返回空列表而不是报错。
4. **`hot_replylist` 的 `childrenid` 在部分歌曲上可能为空**（新歌无评论时 `childrenid` 仍返回 audio_id，实测正常）。

---

## 10. 探针脚本清单（`tool/probe/kugou/`）

| 文件 | 作用 |
|---|---|
| `01-resolve-ids.js` | 搜索 → `getSongInfo`，拿 hash / `album_audio_id` / `audio_id` |
| `02-comment-read-probe.js` | 11 条候选路径批量试探（web / mcomment / 新服务 / gateway） |
| `03-mcomment-matrix.js` | 老 `mcomment` 接口的参数/签名矩阵 |
| `04-diagnose.js` | 判定 `10002` 是否为通用错误、POST/GET 差异 |
| `05-web-sign-and-paths.js` | web 签名校准 + `mobileservice`/`mobilecdn` 路径试探 |
| `06-cmtlist.js` | **首个打通版本**：`gateway/mcomment/v1/cmtlist` |
| `07-cmtlist-detail.js` | 字段清单、热词、分类、分页、pagesize 上限 |
| `08-write-and-count.js` | 评论数、独立 count 路由、发评论错误码、id 映射负面验证 |
| `09-floor-and-headers.js` | 楼层接口、头部最小化、签名敏感性矩阵 |
| `10-floor-detail.js` | 楼层内容与分页 |
| `ref/` | 开源实现 `KuGouMusicApi` 的 `_comment.js` / `helper.js` / `config.json` 等参考副本（仅阅读） |

运行方式（任选其一）：

```bash
cd tool/probe/kugou && node 07-cmtlist-detail.js
```

---

*调研员：kugou-comments（team task-4）· 2026-11-18*
