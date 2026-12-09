# QQ音乐评论接口调研（2026-11-18）

> 调研时间：**2026-11-18**（CST）
> 探针环境：本机 Windows 直连公网，Node v24.20.0 内置 `fetch`，**无任何 Cookie / 未登录态**
> 证据文件：`tool/probe/qq/evidence-2026-11-18.json`（12 条原始请求 + 完整响应）
> 探针脚本：`tool/probe/qq/01…16*.js`（可复跑，见附录 A）

---

## 0. 结论先行

| 问题 | 实测结论 |
|---|---|
| 老 `fcg_global_comment*` 还能用吗 | **已下线**。同主机任意路径都是 404 / 0 字节；同主机其他接口 200 / 250 KB，所以不是网络或 UA 问题。 |
| musicu `comm` 模块能读评论吗 | **能，且完全免登录、免 Referer、免 sign**。返回体 50 KB～120 KB，含昵称/头像/正文/点赞/时间/回复数。 |
| 任务书给的 `GetComments` / `GetHotComments` 对吗 | **不对**。真实方法名是 `GetHotCommentList` / `GetNewCommentList` / `GetReplyCommentList`，且参数是 **PascalCase**。照任务书的名字调，恒定 `req.code = 40000`。 |
| BizId 用 songmid 还是数字 id | **必须是数字 songid 的字符串形式**（`"97773"`）。传 songmid → `code 10000` + 空列表 + `TotalCmNum=0`（**不报错，静默返回空**，这是最坑的地方）。传 JSON number → `code 10006`。 |
| 项目现有 id 能直接用吗 | **不能**。`lib/platform/qq/qq_platform.dart:400-460` 的 `_parseSong` 优先取 `mid`，所以 `Song.id` = songmid。必须先做 mid → songid。 |
| 转换路径 | 已实测通：`music.pf_song_detail_svr / get_song_detail_yqq`（3.7 KB）或老 `fcg_play_single_song.fcg`（1.5 KB），两者都在响应里同时给 `id` 与 `mid`。 |
| 能发评论吗 | 接口通，但**必须登录态**。匿名 → `code 1000`；伪造 `qqmusic_key` → `code 500026`。本轮无 Cookie，无法完成阳性用例。 |
| 分页 | 老接口已死；新接口**两种模式**：热门用 `PageNum` 偏移（0/1/2 不重叠），最新用 `LastCommentSeqNo` 游标（传 `PageNum` 无效，0/1/2 返回**字节完全相同**）。 |
| Dart/Dio 落地 | **低风险**。就是现成的 `QqApi.musicu()` POST JSON，一请求拿全（`WithHot=1` 时热门+最新+近期热评三块一次到位）。 |

一句话：**读评论完全可行且无需登录；卡点只有一个 —— 我们手里是 songmid，接口要 songid，得加一次 30 行左右的转换调用。**

---

## 1. 老 `fcg_global_comment*` 接口：实测已下线

### 1.1 请求

```
GET https://c.y.qq.com/base/fcgi-bin/fcg_global_comment_hot
    ?format=json&inCharset=utf-8&outCharset=utf-8&notice=0&platform=yqq.json
    &needNewCode=0&domain=qq.com&ct=24&cv=101010&biztype=1&cmd=6
    &topid=0039MnYb0qxYhV&pagenum=0&pagesize=25
Referer: https://y.qq.com/n/ryqq/songDetail/0039MnYb0qxYhV
```

### 1.2 实测结果

| 试验 | 结果 |
|---|---|
| `fcg_global_comment_hot?topid=<songmid>` | **HTTP 404，0 字节**，`content-type: text/html` |
| `fcg_global_comment_hot?topid=<songid>` | 404，0 字节 |
| `fcg_global_comment?pagenum=0/1/2` | 全部 404，0 字节 |
| 加 `Referer` / 去掉 `Referer` | 无差别，都 404 |
| 改 `POST application/x-www-form-urlencoded` | **HTTP 501 `bad request`**（网关层：路由根本没注册） |
| **对照组**：同主机 `/v8/fcg-bin/fcg_v8_toplist_cp.fcg`（项目在用） | **HTTP 200，250137 字节，code 0** |
| **对照组**：同主机 `/soso/fcgi-bin/client_search_cp` | **HTTP 200，code 0** |

结论：**不是被封 IP、不是 UA 被拒、不是缺 Cookie**——同一次运行里同主机的其他 fcgi 全部正常，只有 `/base/fcgi-bin/fcg_global_comment*` 这两个路径 404。老评论接口在 2026-11 前后已被摘除路由。

> 证据：`evidence-2026-11-18.json` → `legacy_hot`（404/0B）与 `control_toplist`（200/250137B）。
> 复现：`node tool/probe/qq/02_fcg_comments.js`、`03_reachability.js`。

### 1.3 备选：web 端自己走哪条路

用 Chromium 打开 `https://y.qq.com/n/ryqq/songDetail/0039MnYb0qxYhV`，网络面板中评论区的数据来自
`POST https://u6.y.qq.com/cgi-bin/musics.fcg`（注意 **musics**，带 `sign=` 与 `encoding=ag-1`，响应是加密二进制）。
即 web 端已切到签名 + 加密通道；但它**同一套模块名在 `musicu.fcg` 上免签也能用**（见第 2 节），这是本报告的核心发现。

---

## 2. musicu `comm` 模块：读评论（可用）

### 2.1 真实模块/方法表（从 web bundle 反查，实测验证）

> 方法名不是任务书里写的 `GetComments` / `GetHotComments`。它们是从
> `https://y.qq.com/ryqq/js/common.chunk.<hash>.js` 里直接读出来的（见附录 B），再用实测逐条确认。

| 用途 | module | method | 参数风格 |
|---|---|---|---|
| 热门评论 | `music.globalComment.CommentRead` | **`GetHotCommentList`** | PascalCase |
| 最新评论（可带热门） | `music.globalComment.CommentRead` | **`GetNewCommentList`** | PascalCase |
| 楼中楼回复 | `music.globalComment.CommentRead` | **`GetReplyCommentList`** | PascalCase |
| 评论总数 | `music.globalComment.GlobalCommentRead` | **`GetCommentCount`** | **snake_case**（`request_list` / `biz_type` / `biz_id`） |
| 发表评论 | `music.globalComment.CommentWriteServer` | **`AddComment`** | PascalCase，需登录 |
| 删除评论 | `music.globalComment.CommentWriteServer` | **`DelComment`** | `{CommentId}`，需登录 |

`BizType`（业务类型）取值，来自 bundle 的 `song/playList/album/mv` 分支：**song=1, album=2, playList=3, mv=5**。

### 2.2 请求（热门，最少参数即可跑通）

```http
POST https://u.y.qq.com/cgi-bin/musicu.fcg
Content-Type: application/json

{
  "comm": {"ct": 24, "cv": 101010, "format": "json", "inCharset": "utf-8",
           "outCharset": "utf-8", "notice": 0, "platform": "yqq.json",
           "needNewCode": 1, "uin": "0"},
  "req_0": {
    "module": "music.globalComment.CommentRead",
    "method": "GetHotCommentList",
    "param": {"BizType": 1, "BizId": "97773", "LastCommentSeqNo": "",
              "PageSize": 20, "PageNum": 0, "HotType": 1,
              "WithAirborne": 0, "PicEnable": 1}
  }
}
```

**header 实测无关紧要**（好消信，接入零成本）：

| 变体 | 结果 |
|---|---|
| `Content-Type: application/json` + `Referer` + `Origin` | code 0，n=6 |
| 只留 `Content-Type`（无 Referer/Origin） | code 0，n=6 |
| `Content-Type: text/plain` | code 0，n=6 |
| **完全不带 `Content-Type`** | code 0，n=6 |
| `GET .../musicu.fcg?format=json&data=<urlencode(body)>` | code 0，n=6 |
| **不带任何 Cookie**（全部以上） | 全部 code 0 |

> 结论：musicu 读路径 **不需要 Referer 校验、不需要 Cookie、不需要 `sign`**。
> `sign` 只在 `musics.fcg`（web 端 `needSign` 分支）才需要，见 bundle 里
> `url.replace("cgi-bin/musicu.fcg","cgi-bin/musics.fcg")` + `?encoding=ag-1&sign=` 那段。

### 2.3 返回结构（热门，`PageSize=5`，实测 50843 B）

```jsonc
{
  "code": 0,                                   // 外层恒 0，别拿它判成败
  "req_0": {
    "code": 0,                                 // ← 真正的业务码看这里
    "data": {
      "TotalCmNum": 340950,                    // 该歌曲评论总数
      "AllowComment": 1,                        // 0 = 该曲关闭评论（此时列表恒空）
      "MaxShowPageNum": 0,
      "CommentList": {                          // ← 主列表
        "Total": 3964,                          // 热门池总数（≠ 总评论数）
        "HasMore": 1,
        "NextOffset": 0,
        "ListType": 1,                          // 1=热门 3=最新 5=回复
        "Comments": [
          {
            "CmId": "1!TxSkfjKt5l1lSaHqoevu1C-dPEXjaokJwlz98WSpp3k*",
            "Nick": "十九八七…",
            "Avatar": "https://pic6.y.qq.com/qqmusic/avatar/...",
            "Content": "等到专辑的那天也许我会比较好一点",
            "PraiseNum": 22564,
            "PubTime": 1657067930,              // Unix 秒
            "ReplyCnt": 165,
            "Location": "广东",
            "SeqNo": "1126432054968940032",
            "VipIcon": "https://y.qq.com/mediastyle/lv-icon/v10/vip/1x/svip8.png",
            "Pic": "",                          // 图片评论（可空）
            "RepliedComments": [],              // 首屏预览回复（可空）
            "IsSelf": 0, "State": 3
          }
          // …
        ]
      },
      "CommentList2": {"Total": 0, "HasMore": 0, "ListType": 1, "Comments": [ /* 固定 5 条「近期热评」 */ ]},
      "CommentList3": {"Total": 0, "HasMore": 0, "ListType": 0, "Comments": []},
      "Airborne":    {"Comments": []},
      "FromComment": {"Comments": []}
    }
  }
}
```

单条评论可用字段共 73 个（实测计数），UI 只需要其中十来个：
`CmId / Nick / Avatar / Content / PraiseNum / PubTime / ReplyCnt / Location / PhoneType / Medal / VipIcon / Pic / RepliedComments / SeqNo / IsSelf`。

> **坑 1**：`Avatar` 经常是 `http://thirdqq.qlogo.cn/...`（明文）。Android 9+ 默认禁明文，接入时要么重写为 `https://`，要么在 `network_security_config` 放行——本项目已有同类问题记录（见 `docs/kugou-cleartext-probe.md`）。
> **坑 2**：外层 `code` 永远是 0，成败只能看 `req_0.code`。照抄 `res['code'] == 0` 会把失败当成功（`qq_platform.dart` 里 `likeSong` 那类 `code==0 || result==100` 的判据在这里不适用）。

### 2.4 一次拿「热门 + 最新 + 近期热评」：`WithHot = 1`

`GetNewCommentList` 把 `WithHot` 置 1，一份响应里给三块（实测 `PageSize=20`）：

| 键 | ListType | 内容 | 实测 n / Total |
|---|---|---|---|
| `CommentList` | 3 | 最新评论 | 20 / **340950** |
| `CommentList2` | 1 | 热门评论 | 21 / **3964** |
| `CommentList3` | 1 | 「近期热评」精选 | 5 / 5 |

也就是说 **UI 首屏只要一次请求**，不用分别打热门和最新。这一条是本轮最省事的接入点。

### 2.5 分页：两种模式，别搞混

**热门（`GetHotCommentList`）→ `PageNum` 偏移翻页有效**

| PageNum | 条数 | 与上一页重叠 | 首条 |
|---|---|---|---|
| 0 | 11 | — | "等到专辑的那天也许我会比较好一点" |
| 1 | 10 | **0** | "花海和晴天的前奏我觉得真的是音乐一响…" |
| 2 | 10 | **0** | "还记得那一年，我才读初二。情窦初开的喜欢…" |

> 注意 PageNum=0 那一页多出 1 条（`PageSize=10` 返 11 条），是首屏置顶位。`PageSize` 与返回条数的关系实测为 **n = PageSize + 1**（5→6、10→11、20→21、25→26）。

**最新（`GetNewCommentList`）→ `PageNum` 完全无效，必须用 `LastCommentSeqNo` 游标**

| 试验 | 结果 |
|---|---|
| `PageNum = 0 / 1 / 2` | **三次响应字节完全相同**（都是 85905/85924 B，首条 `SeqNo=1704907555995667457`） |
| `LastCommentSeqNo = <上一页最后一条的 SeqNo>` | **换页成功，与上一页重叠 0 条** |
| `FromCommentId = <上一页最后一条的 CmId>` | **无效**，返回第一页 |
| 连续 3 次游标翻页（page 2→3→4） | 每页 20 条，条条不同，可无限往下 |

游标翻页实现就是：`LastCommentSeqNo = 本页最后一条 .SeqNo`，`SeqNo` 是字符串型（如 `"1704659643269172995"`），**按字符串原样回传，不要转数字**（19 位，转 double 会丢精度）。

**`PageSize` 上限 = 25**（26 及以上一律 `code 10000`）：

| PageSize | 18 | 20 | 25 | **26** | 50 | 100 |
|---|---|---|---|---|---|---|
| 结果 | OK | OK | OK | **10000** | 10000 | 10000 |

### 2.6 楼中楼回复

```json
{"module":"music.globalComment.CommentRead","method":"GetReplyCommentList",
 "param":{"RootCmId":"<热评 CmId>","LastCommentSeqNo":"","PageSize":10,
          "LastRankScore":"","RankType":0,"PicEnable":1,"PageNum":0}}
→ req_0.code 0，CommentList.Total=165，ListType=5，返回 10 条
```

`RootCmId` 就是父评论的 `CmId`。`CommentList.Total` = 该条回复数，与父评论的 `ReplyCnt` 一致（实测 165 = 165）。

### 2.7 评论总数（独立轻量接口）

```json
{"module":"music.globalComment.GlobalCommentRead","method":"GetCommentCount",
 "param":{"request_list":[{"biz_type":1,"biz_id":"97773","biz_sub_type":0}]}}
→ {"req_0":{"code":0,"data":{"response_list":[
     {"biz_id":"97773","biz_sub_type":0,"biz_type":1,"count":340950}]}}}
```

207 字节，可用来在歌曲卡片上先显示「评论 34.1 万」而不拉正文。注意这**一个接口用 snake_case**（`biz_type`/`biz_id`），和上面三个 PascalCase 的不一致——这是 QQ 自己的历史包袱，接入时必须分开写。

### 2.8 频率

`node 12_headers_ratelimit.js` 连续 10 次热门读取：**10/10 全 code 0，单次 105～125 ms，总计 1128 ms，无任何限流或验证码**。

---

## 3. 关键难点：songmid ≠ songid（本章是接入的前置条件）

### 3.1 实测：BizId 传什么

同一首歌《晴天》，两种 id 各打一次（其余参数完全相同）：

| BizId | 类型 | `req_0.code` | `TotalCmNum` | `CommentList.Comments` |
|---|---|---|---|---|
| `"0039MnYb0qxYhV"`（songmid） | string | **10000** | **0** | **0** |
| `{"BizId": 97773}`（数字） | number | **10006** | — | — |
| `"97773"`（songid，字符串） | string | **0** | **340950** | 21 |

第二首歌交叉验证（《稻香》）：`"449205"` → code 0，`TotalCmNum = 90827`；`"003aAYrm3GE0Ac"`（mid）→ code 10000、0 条。

专辑同理：`BizType=2` 时 BizId 要**数字 album id**（`"8220"` → 11216 条；`"000MkMni19ClKG"`（album mid）→ 10000）。

> **最危险的失败模式**：传 songmid 时接口 **HTTP 200 + req.code 10000 + 空列表 + TotalCmNum 0**，看起来像「这首歌没人评论」。如果前端不判 `code`，用户会以为真没评论。接入时必须把 `code != 0` 当错误抛出，绝不能当空列表。

### 3.2 项目现状：我们手里只有 songmid

`lib/platform/qq/qq_platform.dart:400-411`：

```dart
Song _parseSong(dynamic raw) {
  final s = _asMap(raw);
  final songId = _firstText([
    s['mid'],        // ← 第一个候选就是 mid
    s['songmid'],
    s['songMid'],
    s['strMediaMid'],
    s['id'],
    s['songid'],
  ]) ?? '';
```

配合 `qq_platform.dart:647` 的注释 `// songId is the song mid for QQ`（`likeSong` 把 songId 同时当 songMid 和 songId 传），可以确定：**`Song.id` 对 QQ 平台就是 songmid**。

`lib/models/song.dart` 也只有 `final String id;`，**没有数字 id 字段**。所以「现有 id 直接拿去读评论」——**不行**。

### 3.3 转换路径（都已实测通，选一条）

**方案 A（推荐）：musicu `pf_song_detail_svr`**

```jsonc
POST https://u.y.qq.com/cgi-bin/musicu.fcg
{"comm":{"ct":19,"cv":1845},
 "req_0":{"module":"music.pf_song_detail_svr","method":"get_song_detail_yqq",
          "param":{"song_mid":"0039MnYb0qxYhV","song_id":0,"song_type":0}}}
→ req_0.code 0，HTTP 3792 B
   req_0.data.track_info = {"id": 97773, "mid": "0039MnYb0qxYhV",
                            "name": "晴天",
                            "album": {"id": 8220, "mid": "000MkMni19ClKG"}}
```

一次拿到 songid **和 albumid**（评论 album 也能用）。同一模块的 `get_song_detail`（去掉 `_yqq`）返回 9232 B，字段更全，同样 code 0。

**方案 B（最轻）：老单曲接口，1.5 KB，无需 comm**

```
GET https://c.y.qq.com/v8/fcg-bin/fcg_play_single_song.fcg?songmid=0039MnYb0qxYhV&format=json
→ 200, 1511 B, data[0].id = 97773, data[0].mid = "0039MnYb0qxYhV",
  data[0].album = {"id": 8220, "mid": "000MkMni19ClKG"}
```

**方案 C（不推荐）：搜索接口**。`client_search_cp` 也同时给 `mid` 和 `id`（晴天 → `0039MnYb0qxYhV` / `97773`），但要靠歌名+歌手匹配，会串歌。

**已排除的方案**（实测失败，列出来省得别人再试）：

| 尝试 | 结果 |
|---|---|
| `music.trackInfo.UnifiedEntry / GetTrackInfo`（`mid_list`/`mids`/`songmid` 三种参数名） | `code 500003 / subcode 860100001`，模块不存在 |
| `music.trackInfo.InfoServer / GetTrackInfo` | 同上 500003 |
| `music.songlist.SongListServer / GetSongInfo` | 同上 500003 |
| `music.musichallSong.SongInfoServer / GetSongInfo` | `code 40000` |
| `music.pf_song_detail_svr / get_song_detail_by_mid` | `code 500005` |
| `music.vkey.GetVkey`（项目已在用） | code 0 但 `midurlinfo` 里**只有 songmid，没有数字 id**，救不了 |

---

## 4. 发评论：接口通，但要登录态

### 4.1 参数（从 web bundle 读出，与实测错误码吻合）

```json
{"comm":{"ct":24,"cv":101010,"uin":"<QQ号>","g_tk":<bkn>},
 "req_0":{"module":"music.globalComment.CommentWriteServer","method":"AddComment",
          "param":{"BizType":1,"BizId":"97773","Content":"正文",
                   "RepliedCmId":"","BgCardId":null}}}
```

- `BizType`/`BizId`：同读路径（数字 songid 字符串）。
- `Content`：正文。bundle 里另有 300 字长度约束（页面上「300」字数提示），客户端应先截断。
- `RepliedCmId`：回复某条评论时填它的 `CmId`；发主贴留空串。
- `BgCardId`：评论背景卡，普通发帖传 `null`（bundle 里是 `BgCardId: c?.ID`）。

### 4.2 必需 Cookie

bundle 只能证明服务端要 `comm.uin` + `comm.g_tk`（`uin: u.a.getUin().toString()`），Cookie 侧的名字要按项目现有登录实现来：

| Cookie | 说明 | 依据 |
|---|---|---|
| `uin=o0<QQ号>` | 账号 uin（`o0` 前缀是 QQ 的 uin 编码约定） | 任务书线索 + 项目 `QqApi` 登录流程已解析 `uin/musicuin`（`qq_api.dart:150`） |
| `qqmusic_key`（`qm_keyst`） | 音乐平台票据，失效即 `code 500026` | 任务书线索；本轮用伪造值实测到 500026，**真实 Cookie 未验证** |

> 未验证项：本轮没有任何真实登录票据，上面两个 Cookie 名来自任务书线索与项目现有代码，不是本轮实测结论。写路径的**阳性用例需要下一轮带已登录账号补测**。

同步要求 `comm.uin` 与 `comm.g_tk`：项目 `QqApi` 已有 `_gTk`（`qq_api.dart:24`，DJB2(p_skey) & 0x7FFFFFFF），登录流程里已经算好，直接复用即可。

### 4.3 错误码（实测）

| `req_0.code` | 触发方式 | 含义（推断） |
|---|---|---|
| **1000** | 无 Cookie 调 `AddComment` / `DelComment` | 未登录 / 票据缺失 |
| **500026** | 带伪造 `Cookie: uin=o000000000; qqmusic_key=0000…` | 登录态无效 / 票据被拒 |
| **20015** | bundle 里 `AddComment` 显式特判并当成功（`? null : reject`） | 业务性拒绝但不算失败（推测为「评论成功但触发审核」一类），UI 不该报错 |
| 10000 | 读路径参数结构不合法（songmid、PageSize>25、HotType=0/2） | 参数校验失败 |
| 10006 | `BizId` 传 JSON number | 类型错误 |
| 40000 | 模块名或方法名不存在 | 路由/参数未知 |
| 500003 + subcode 860100001 | 模块不存在 | 路由不存在 |
| 500005 | 方法存在但入参不被识别 | 参数错误 |

> 本轮**没有登录 Cookie，发评论的阳性用例未完成**。上表 1000 / 500026 是实测；20015 来自 bundle 代码，未实测。

---

## 5. Dart / Dio 接入方案

### 5.1 可行性与改动面

| 项 | 评估 |
|---|---|
| 传输层 | 直接复用 `QqApi.musicu()`（`qq_api.dart:209-220`，POST JSON）。零新依赖。 |
| 鉴权 | **读路径零鉴权**。写路径复用现有 Cookie 注入（`QqApi.setCookie`）+ `_gTk`。 |
| 接口抽象 | `lib/platform/base/music_platform.dart` 目前**完全没有评论能力**（`grep -rn comment lib/` 无相关命中）。需要新增 `getComments`/`postComment` 与 `supportsComments`，按现有「默认不支持 / 覆盖才实现」的约定写（同 `supportsArtistPage` 那一组，`music_platform.dart:154-179`）。 |
| 数据模型 | 新增 `Comment` 模型（约 12 字段）。`Song` **不改**，避免动共享模型和数据库迁移。 |
| 额外往返 | 每首歌首次读评论多一次 mid→songid（3.7 KB 或 1.5 KB），可 LRU 缓存（`Map<String,int>`，几百条足够）。 |

### 5.2 伪代码（贴合项目现有写法）

```dart
// lib/platform/qq/qq_api.dart —— 新增
Future<Map<String, dynamic>> songDetailByMid(String songMid) {
  return musicu({
    'comm': {'ct': 19, 'cv': 1845},
    'req_0': {
      'module': 'music.pf_song_detail_svr',
      'method': 'get_song_detail_yqq',
      'param': {'song_mid': songMid, 'song_id': 0, 'song_type': 0},
    },
  });
}

Future<Map<String, dynamic>> getComments(
  String numericSongId, {          // 注意：字符串！不能传 int
  int pageSize = 20,
  String? lastSeqNo,               // 只对「最新」生效的游标
  int pageNum = 0,                 // 只对「热门」生效的偏移
}) {
  return musicu({
    'comm': {'ct': 19, 'cv': 1845},
    'req_0': {
      'module': 'music.globalComment.CommentRead',
      'method': 'GetNewCommentList',
      'param': {
        'BizType': 1,
        'BizId': numericSongId,
        'LastCommentSeqNo': lastSeqNo ?? '',
        'PageSize': pageSize,          // 上限 25
        'PageNum': pageNum,
        'FromCommentId': '',
        'WithHot': 1,                  // 一份响应同时给最新+热门+近期热评
        'PicEnable': 1,
        'LastTotal': 0,
        'LastTotalVer': '0',
      },
    },
  });
}
```

```dart
// lib/platform/qq/qq_platform.dart —— 新增 override
final Map<String, String> _midToSongId = {};   // LRU 或直接 Map 即可

Future<String> _numericSongId(String songMid) async {
  final cached = _midToSongId[songMid];
  if (cached != null) return cached;
  final res = await _api.songDetailByMid(songMid);
  final info = QqApi.moduleOf(res, 'req_0')['data']?['track_info'];
  final id = info?['id']?.toString();
  if (id == null || id.isEmpty) {
    throw SongNotAvailableException(platform: platformName);   // 已有异常类型
  }
  _midToSongId[songMid] = id;
  return id;
}

@override
bool get supportsComments => true;

@override
Future<CommentPage> getComments(String songId, {String? cursor}) async {
  final numeric = await _numericSongId(songId);          // songId 是 songmid
  final res = await _api.getComments(numeric, lastSeqNo: cursor);
  final module = QqApi.moduleOf(res, 'req_0');
  final code = module['code'];
  if (code != 0) {
    // 关键：绝不能在 code != 0 时返回空列表 —— 那会把
    // 「传错 id / 越界 PageSize」显示成「这首歌没人评论」。
    throw apiExceptionOf(Exception('QQ 评论接口 code=$code'));
  }
  final data = module['data'] as Map<String, dynamic>? ?? const {};
  ...
}
```

### 5.3 三条必须写进代码注释的坑

1. **外层 `code` 恒 0**，一律判 `req_0.code`。`res['code'] == 0` 在这条链路上毫无意义。
2. **`BizId` 必须是字符串型数字 songid**。传 songmid 不报错、只返回空 + `TotalCmNum=0`，是最容易上线后才发现的那种 bug。
3. **两套分页语义不能混**：热门用 `PageNum`，最新用 `LastCommentSeqNo`（`SeqNo` 是 19 位字符串，别转数字）。`GetNewCommentList` 传 `PageNum` 会被忽略且**不报错**。

### 5.4 风险清单

| 风险 | 级别 | 说明 / 对策 |
|---|---|---|
| songmid → songid 多一跳 | 低 | 1.5～3.7 KB，本地缓存后每首歌只付一次。 |
| 静默空结果（songmid / 越界 PageSize） | **高** | 必须把 `req.code != 0` 当错误；对 `code==0 且 TotalCmNum==0` 也要跟 `AllowComment` 一起判（`AllowComment=0` 才是真的「关闭评论」）。 |
| `Avatar` 明文 http | 中 | Android 9+ 需 `https` 重写或放行明文；项目已有同类记录。 |
| 无 `sign` 的 musicu 读路径 | 低 | 实测免签可用；但 web 端已整体切到 `musics.fcg + sign + ag-1 加密`，说明官方在收紧。**musicu 这条免签通道是随时可能被关的临时窗口**，应做成可降级（失败就把评论区置灰，不要影响播放）。 |
| 发评论需登录票据 | 中 | 复用现有 Cookie/`_gTk`；票据失效时 `code 1000/500026`，应映射成项目已有的「会话过期」错误，触发重新登录提示。 |
| 内容审核 | 中 | 评论会进审核；bundle 里特意把 `code 20015` 当成功。发完不要立刻乐观插入本地列表，回读一次。 |
| 频率 | 低 | 10 次连发无限流（~110 ms/次）。仍应在前端做「下拉刷新节流」，别在滚动时每帧请求。 |

---

## 6. 结论与建议下一步

1. **读评论可以立刻排期**：musicu 免签、免 Cookie、免 Referer，一次请求（`WithHot=1`）拿全首屏。
2. **必须先补 mid → songid**：这是唯一的前置工作，推荐 `pf_song_detail_svr/get_song_detail_yqq`（顺带拿 albumid，专辑评论以后也能用）。
3. **发评论需要登录态**，接口与参数已确认，缺的只是一份带 `qqmusic_key` 的真实 Cookie 做阳性验证；建议下一轮用已登录账号补这条用例，并把 `20015` 的真实语义测出来。
4. **不要把老 fcg 接口写进方案**：2026-11-18 实测 404，任何"先老接口兜底"的设计都是死代码。
5. 若后续要接专辑/MV 评论：`BizType=2`（专辑，BizId = 数字 albumid）已实测可用（《晴天》专辑 11216 条）；`BizType=3`（歌单）与 `5`（MV）返回 code 0 但本次取的 id 均 0 条，未进一步验证。

---

## 附录 A：探针清单（可复跑）

| 脚本 | 作用 |
|---|---|
| `tool/probe/qq/lib.js` | 共用 fetch/裁剪封装（Node 24 内置 fetch，无依赖） |
| `01_search_ids.js` / `01b_search_variants.js` | musicu 桌面搜索 vs 老 `client_search_cp`，确认后者才同时给 mid 和 id |
| `02_fcg_comments.js` | 老 `fcg_global_comment*` 全变体（songmid/songid/Referer/POST/游标） |
| `03_reachability.js` | 同主机对照组，证明 404 不是网络问题 |
| `04_musicu_comments.js` | 任务书给的错误方法名（`GetComments`/`GetHotComments`）→ 恒定 40000 |
| `05_musicu_matrix.js` | 2 主机 × 2 comm × 2 方法 × 6 参数形状 = 48 组，全 40000（排除"参数小改就能通"的猜测） |
| `06_correct_methods.js` | **真方法名 + PascalCase** 首次跑通 |
| `07_full_shape.js` | 完整字段表、回复、计数、类型敏感（string vs number） |
| `08_pagination.js` | `PageNum` 无效 / `LastCommentSeqNo` 游标有效 / `FromCommentId` 无效 |
| `09_appstyle_and_write.js` / `09b_resolve_ids.js` | app 的 `comm{ct:19,cv:1845}`、第二首歌、写路径错误码、专辑 bizType |
| `10_mid_to_songid.js` / `11_songdetail_ids.js` | 5 条转换路径排除 + 2 条可用路径 |
| `12_headers_ratelimit.js` | header 无关性 + GET 形式 + 10 次连发 |
| `13_shape_details.js` / `14_bounds.js` / `15_ceilings.js` | 三块列表语义、PageSize 上限 25、热门偏移翻页 |
| `16_evidence_dump.js` | 一次性重放 12 条结论请求 → `evidence-2026-11-18.json` |

运行方式（Windows，bash 语法）：

```bash
cd <repo>
node tool/probe/qq/16_evidence_dump.js
```

## 附录 B：方法名是怎么查出来的（可复用套路）

1. 浏览器打开 `https://y.qq.com/n/ryqq/songDetail/0039MnYb0qxYhV`，从网络面板拿到 JS chunk 列表。
2. 下载 `/ryqq/js/common.chunk.*.js` 与 `/ryqq/js/vendor.chunk.*.js`。
3. `grep -o "globalComment[A-Za-z.]*"` → 命中 `music.globalComment.CommentRead` / `CommentWriteServer` / `GlobalCommentRead` / `CommentAsset`。
4. 用 `indexOf` 取上下文 700 字符，直接读到打包后的调用点，拿到**方法名、参数键名大小写、默认值**。
5. 再逐条打真请求验证（`04`→`06` 的对比就是"按猜测调 vs 按 bundle 调"的差别）。

> 这套"读 bundle → 提参数 → 实测验证"比在网上翻第三方 SDK 快且准：本报告里所有 PascalCase 键名、`HotType=1`、`WithHot`、`PageSize≤25` 都来自 bundle 原文 + 实测双确认。
