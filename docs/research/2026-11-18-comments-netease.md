# 网易云音乐评论接口调研（Mconnect 接入可行性）

- **调研时间**：2026-11-18
- **探针环境**：本机直连（Windows / Node v24.20.0），**无登录态**（无 `MUSIC_U`，只有伪造的桌面端指纹 Cookie）
- **样本歌曲**：`186016`（《晴天》，周杰伦，专辑《叶惠美》 id `18905`）
- **探针脚本**：`tool/probe/netease/probe.mjs` ~ `probe7.mjs`，原始响应落盘在 `tool/probe/netease/out/`
- **只读约束**：本轮未改动 `lib/`、`pubspec.yaml`、`test/`、`android/`、`windows/` 等任何既有文件；结论全部来自真实 HTTP 往返。

---

## 0 结论先行

1. **评论可以匿名读，且不需要任何加密。** `POST https://music.163.com/api/v1/resource/comments/R_SO_4_{songId}`（表单编码）实测 HTTP 200 / `code:200`，首屏 20 条评论 + 15 条热评 + `total`/`more`，**即使不带任何 Cookie 也照样返回**。Mconnect 现有的 `NeteaseApi.post()` 加一个端点常量就能跑通，不需要登录、不需要 weapi/eapi、不需要 `NeteaseCrypto`。
2. **热评不用单独请求。** 经典 `hotflow` 路径在匿名下恒返回 `code:400 java.lang.Exception: illegal resourceId!`（试了 9 种参数组合）；但歌曲线程的普通列表响应里自带 `hotComments[]`（15 条）和 `moreHot:true`，够做「热门评论」区块。
3. **两处硬限制必须写进实现**：`limit > 100` 会被服务端**静默回退成 20**（不是钳到 100）；`offset > 1000` 一律返回空数组且 `more:false`。单首歌最多翻到约 1100 条（`offset=1000&limit=100` 实测仍返回 100 条）。
4. **发评论必须有登录态。** `/api/v1/resource/comments/add`、`/weapi/.../add`、`/eapi/.../add` 三种包法在匿名下都返回 `code:301`（`data:null`，83 字节），且**登录校验先于参数校验** —— 空 `content`、伪造 `MUSIC_U`、不存在的 `threadId` 拿到的都是同一个 301，无法用响应体区分参数错。本轮无账号，**「发评论成功」这条链路未验证**，只验证了「不发出去」。
5. **`NeteaseCrypto` 的算法与线上能跑通的参考实现一致，但仍是零运行验证的死代码。** 我用 Node 独立实现了一遍 weapi（AES-CBC 双层 + RSA）并**成功拿到评论**，说明算法本身对；同时实测出「RSA 必须是无填充裸模幂」—— 加 PKCS#1 v1.5 填充后响应体直接变空。Dart 侧用 `pc.RSAEngine()`，读 pointycastle 3.9.1 源码确认它是裸模幂（`lib/asymmetric/rsa.dart` 无填充逻辑，仅左补零到 `outputBlockSize`），行为与实测通过的参考实现相同。**算法可信，但没有测试覆盖，接入前必须补一个集成测试。**

---

## 1 读评论

### 1.1 端点矩阵（全部实测，2026-11-18 15:50~16:05）

| # | 端点 | 方法 | 加密 | 结果 | 证据 |
|---|---|---|---|---|---|
| 1 | `/api/v1/resource/comments/R_SO_4_{id}?csrf_token=` | POST form | 无 | **可用**，`code:200`，51,689 B，20 条 + 15 热评 + `total:1969866` | `out/01_plain_v1_post.json` |
| 2 | `/api/v2/resource/comments/R_SO_4_{id}` | GET | 无 | **不存在**，`code:404 "接口未找到！"`（31 B） | `out/02_plain_v2_get.json` |
| 3 | `/api/resource/comments/R_SO_4_{id}?rid=&offset=&limit=&total=` | GET | 无 | **可用**，但**精简版**：顶层只有 `totalCount/code/comments/total/more`（13,116 B，**无 `hotComments`**） | `probe7.mjs` |
| 4 | `/weapi/v1/resource/comments/R_SO_4_{id}?csrf_token=` | POST form | weapi | **可用**，51,689 B —— 与 #1 **字节数完全相同** | `out/05_weapi_v1.json` |
| 5 | `https://interface.music.163.com/eapi/v1/resource/comments/R_SO_4_{id}` | POST form | eapi | **可用**，51,689 B，与 #1 相同 | `out/10_eapi_read.json` |
| 6 | `/api/v1/resource/comments/hotflow` | POST/GET 共 9 种参数 | 无 | **全部失败**：`code:400 java.lang.Exception: illegal resourceId!` | `out/08_hot_flow.json` |
| 7 | `/api/v1/resource/comments/{commentId}` | POST/GET | 无 | **失败**：`code:400 illegal resourceId!`（裸 commentId 不是合法资源 id） | `probe2.mjs` |
| 8 | `/api/resource/comment/floor/get`（回复楼层） | POST | 无 | **失败**：`code:400 参数错误`；`/api/v1/...` 版 404；`/weapi/...` 版返回**空响应体（0 字节）** | `probe3.mjs` |

> `/api/v2/...` 是 NeteaseCloudMusicApi 里常见写法，但在 `music.163.com` 域名下实测不存在（404 `接口未找到！`，字段名是 `message` 而不是 `msg`）。任务书里这条线索**不成立**，请勿照抄。

### 1.2 请求规范（可直接照此实现）

```
POST https://music.163.com/api/v1/resource/comments/R_SO_4_186016?csrf_token=
Content-Type: application/x-www-form-urlencoded
User-Agent: <与仓库现有 NeteaseApi 相同的桌面端 UA>
Cookie: <可为空；建议沿用 _initCookie() 的指纹 Cookie>

rid=R_SO_4_186016&offset=0&limit=20&total=true&csrf_token=
```

实测的宽容度（这些**都不是**必需项，别把它们写成前提）：

| 条件 | 结果 |
|---|---|
| 完全不带 Cookie | 200，20 条，`total:1969866` |
| 只带 `__csrf` 一个 Cookie | 200，20 条 |
| 不带 `Referer`/`Origin` | 200，3 条 |
| `csrf_token` 填乱码 `deadbeefdeadbeef` | 200，正常返回 |
| 改用 GET + query 传参 | 200，3 条（可用） |
| 改用 `application/json` 请求体（或 body 缺 form Content-Type） | 200，但**参数被忽略**，回落 `offset=0`/`limit=10` —— **参数必须走 query**（见 §1.10） |
| `rid` 与 URL 路径里的 id 不一致（路径 186016 / `rid=R_SO_4_1`） | 200，返回**路径**那首（186016）的评论 —— 路径优先 |

响应 `Content-Type: text/plain;charset=UTF-8`（不是 `application/json`）。仓库 `NeteaseApi._parseResponse()` 已同时处理 `Map` 与 `String`，这条不用改。

### 1.3 参数表

| 参数 | 必填 | 实测取值 | 说明 |
|---|---|---|---|
| URL 路径末段 threadId | 是 | `R_SO_4_{songId}` | 歌曲线程。**路径决定数据源**，写裸 id 返回 400 |
| `rid` | 是（表单） | 同上 | 与路径同值即可；不同值不生效 |
| `offset` | 是 | `0 .. 1000` | 超过 1000 → 空数组 + `more:false` |
| `limit` | 是 | `1 .. 100` | **>100 静默变 20**；100 时响应 156,312 B |
| `total` | 否 | `true`/`false` | **无效果**：`total` 永远返回（`total:false` 与不传都是 1969866） |
| `csrf_token` | 否 | 空串 | 读接口不校验（乱填也 200） |
| `commentId` | 否 | 某条评论 id | 传了会**多返回一个 `currentComment` 键**（该评论本体），列表内容不变；适合"定位到某条评论" |

`limit` 实测表：

| limit | 返回条数 |
|---|---|
| 1 | 1 |
| 100 | 100 |
| 101 | **20** |
| 200 | **20** |
| 500 | **20** |

### 1.4 响应结构

顶层键（`/api/v1`，实测 10 个）：

```
isMusician  userId  topComments  moreHot  hotComments  commentBanner  code  comments  total  more
```

- `total`：评论总数（《晴天》= 1,969,866）。UI 要格式化（196.9 万）。
- `more`：**是否还有下一页** —— 服务端权威判断（实测 MV 线程 `total:436`、`offset=430&limit=20` 返回 15 条 + `more:false`）。
- `hotComments[]`：热评 15 条，字段与普通评论完全相同，`likedCount` 极高（样本首条 `commentId:4956438` / `likedCount:823208`）。
- `moreHot`：`true`，表示热评还有更多（但没有可用的翻页接口，见 §1.8）。
- `topComments`：实测空数组。`commentBanner`：实测 `null`。
- `userId`：匿名下 `-1`（登录后应为本人 uid）。`isMusician`：`false`。

单条评论（28 个键，实测）：

```
user  beReplied  pendantData  showFloorComment  status  commentId  content
richContent  contentResource  time  timeStr  needDisplayTime  likedCount
expressionUrl  contentStickerExt  commentLocationType  parentCommentId
decoration  repliedMark  grade  userBizLevels  ipLocation  owner  medal
likeAnimationMap  favorited  aiCommentLabel  liked
```

关键字段语义（都实测确认过）：

| 字段 | 含义 / 实测值 |
|---|---|
| `commentId` | 评论 id（样本 5283361886） |
| `content` | 正文；表情是**文本形式**（如 `我09年的哦[呲牙]`），需要 App 自己替换或原样显示 |
| `richContent` | 实测与 `content` 同值的字符串；含图片/复杂表情时形状可能不同 —— **未验证** |
| `time` | 毫秒时间戳（1618057027143 → 2021-04-10） |
| `timeStr` | `2021-04-10`（可直接显示） |
| `likedCount` | 点赞数；100 条样本区间 162 ~ 43,777 |
| `user.nickname` / `user.avatarUrl` | 昵称 / 头像；**头像 100/100 都是 `http://p*.music.126.net/...`**（明文） |
| `user.userId` | 用户 id（样本 10000003） |
| `beReplied[]` | **被回复的那条原评论**，不是回复本身。键为 `user / beRepliedCommentId / content / richContent / status / expressionUrl / contentStickerExt / ipLocation` |
| `parentCommentId` | 本条的父评论 id（`0` 表示顶层） |
| `ipLocation` | `{ip:null, location:'', userId:null}` —— **匿名下 100/100 的 `location` 都是空串** |
| `liked` / `favorited` | 恒 `false`（未登录，没有"我点过赞"这回事） |
| `showFloorComment` | 100 条样本里 **0 条**有值 → 拿不到"共 N 条回复"的计数 |
| `decoration` / `medal` / `pendantData` | 装扮/勋章/挂件，样本多为空，可忽略 |

精简版 `/api/resource/comments` 只给 5 个顶层键，**没有 `hotComments`**，每条评论也少了 `decoration`/`vipRights` 等大字段（13 KB vs 51 KB）。只做纯列表、要省流量时是备选；但热评区块只能砍掉。

### 1.5 分页语义与硬上限（最容易踩的地方）

| offset | limit | 返回条数 | `more` |
|---|---|---|---|
| 0 | 20 | 20 | true |
| 20 | 20 | 20（首条 `3159514782`，与第 0 页无重叠） | true |
| 40 | 20 | 20（首条 `3155372112`） | true |
| 980 | 20 | 20 | true |
| 1000 | 20 | 20 | true |
| 1000 | 100 | **100** | true |
| 1015 | 20 | **0** | **false** |
| 1019 / 1020 / 2000 / 5000 | 20 | 0 | false |

结论：

- **上限在 `offset` 上，不在总条数上**：`offset=1000` 仍能取满 100 条，单首歌可达约 `1000+100=1100` 条；`offset>=1015` 才归零。
- 归零时服务端**同时把 `more` 置 false**，所以"无限滚动到 1000 条后自然停住"是安全的 —— UI 会得到"没有更多了"，而不是错误。
- **翻页结果不保证严格连续**：第 0 页末条 `3159775567`、第 1 页首条 `3159514782`（中间有被服务端过滤掉的条目）。**不要用"上一页末条 id == 下一页首条 id"判断重复/完整**，只用 `offset += limit` 递增。
- **同一 offset 连续 3 次结果完全一致**（`same01:true, same12:true`），短时间内稳定，可以做"返回列表保持位置"。

> **分页参数位置（必须写死）**：**参数一律用 query string 传递。放 body（无论 form 还是 JSON）都会被丢弃，并静默回落到 `offset=0`/`limit=10`，HTTP 仍返回 200** —— 不报错、只是永远第一页，是最难排查的一类故障。字节级判据：query 版 20 条 / 24,945 B / 首条 `3159514782`；body 被丢弃版 10 条 / 38,513 B / 首条 `5283361886`（多出来的 15 条 `hotComments` 正是「被当成首页」的指纹）。决定性对照见 §1.10。

### 1.6 匿名能读到什么 / 读不到什么

**匿名就能拿到（实测）**：评论正文、`commentId`、昵称、头像 URL、用户 id、点赞数、时间、`ipLocation` 结构、`beReplied` 引用块、`parentCommentId`、热评 15 条、`total`/`more`。**不需要任何 Cookie、不需要 `MUSIC_U`、不需要签名。**

**匿名拿不到（实测）**：

- `ipLocation.location` 恒为空串（100/100）—— **UI 不要渲染"IP 属地"栏**，否则是空白。
- `liked`/`favorited` 恒 `false`，顶层 `userId` 为 `-1` —— 没有"我的点赞状态"。
- `showFloorComment` 为空 → **没有回复总数**（见 §1.8）。
- 写操作一律 `code:301`（见 §2）。

**未验证（没有账号）**：登录后 `ipLocation.location` 是否返回真实属地、`liked` 是否随本人点赞翻转。这些缺口不影响"匿名只读"这个方案。

### 1.7 其他资源线程（同一套 API，线程前缀不同）

| 资源 | 线程 id 格式 | 实测 | 备注 |
|---|---|---|---|
| 歌曲 | `R_SO_4_{songId}` | ✅ 1,969,866 条 | 主用例 |
| 歌单 | `A_PL_0_{playlistId}` | ✅ 320,230 条（云音乐热歌榜 3778678） | 字段与歌曲一致 |
| MV | `R_MV_5_{mvId}` | ✅ 436 / 1,470 / 233 条 | **不返回 `hotComments`**（`hot:0`）；`more`/收尾行为一致 |
| 专辑 | `R_AL_4_{albumId}` | ⚠️ `code:200` 但 `total:0`（叶惠美 18905 / 孤勇者 137142551 / 起风了 74715426 全为 0） | 专辑评论已无数据，**不要做专辑评论区** |
| 歌手 | `R_VI_6_{artistId}` | ⚠️ `code:200`，`total:0`（6452 周杰伦 / 3684 林俊杰） | 同上 |

### 1.8 评论的回复（楼层）：这块是残的

- 列表里每条评论自带 `beReplied[]` 引用块（**被回复内容**，实测最多 1 条），足够做"引用式显示"。
- **拿不到"某条评论下的完整回复列表"**：`/api/resource/comment/floor/get` → `400 参数错误`；`/api/v1/resource/comment/floor/get` → `404 接口未找到！`；`/weapi/resource/comment/floor/get` → **空响应体（0 字节）**；`/api/v1/resource/comments/{commentId}` → `400 illegal resourceId!`。
- 100 条样本里 3 条带 `beReplied`，每条 1 个引用；`showFloorComment` 全空 → **既没有"共 N 条回复"，也没有入口**。
- **落地建议**：评论区只做"顶层评论 + 引用块"；「查看回复」本轮不具备可实现的接口，不要设计它。后续要补必须重新探（大概率要登录态 + weapi，路径未知）。

### 1.9 限流表现

连续 20 次 `/api/v1/resource/comments` 请求（同一 IP、同一 Cookie、无延迟）：HTTP 全部 200，`code` 全部 200，单次 53 ~ 129 ms（首屏首包 221 ms 含握手）。**未出现** `-460` 或 403/429。

结论：只读接口对匿名小流量不敏感。但这是**单机单 IP 的 20 次**，不能推断大规模并发下的表现 —— 生产仍要加客户端节流（建议同曲目 60 s 内不重复拉首页、翻页间隔 ≥ 300 ms）。

---

### 1.10 参数位置矩阵（body vs query）—— 决定性对照

这条是本轮最阴的坑，并且两位探针的结论看起来相反，所以做了 A/B/C/D 四组对照（`probe8.mjs` / `probe9.mjs`）：

| 组 | 请求 | 参数放哪 | 结果 |
|---|---|---|---|
| A | `POST /api/v1/resource/comments/R_SO_4_186016` | body 是 form 文本，且**显式带 `Content-Type: application/x-www-form-urlencoded`** | `code:200`，**20 条**，首条 `3159514782`（= 第 2 页，24,945 B）—— 仅此一种 body 形态被解析 |
| A2 | 同上，同样 form 文本但**缺 Content-Type 头** | body 形同废纸 | `code:200`，**10 条**，首条 `5283361886`（= 第 1 页，38,513 B）—— 与「body 被丢弃」完全一致 |
| B | 同上 + `?rid=&offset=20&limit=20` | **只在 query**，无 body | `code:200`，**20 条**，首条 `3159514782`（与 A **逐字节相同**，24,945 B） |
| C | 同上 | **JSON body**（`application/json`） | `code:200`，**10 条**，首条 `5283361886`（= 第 1 页，参数被完全丢弃） |
| D | 同上，offset=0 表单 body | 只在表单 body | `code:200`，20 条 + **热评 15 条**，首条 `5283361886` |
| E | `?offset=40&limit=20` + body 里 `offset=0` | 两边冲突 | 返回 **offset=40** 那一页（`3155372112`）→ **query 优先** |
| F | `?offset=60` / `?offset=100` | 只在 query | 20 条，首条 `3149438542` / `3138234420`，与前面各页零重叠 |

**机制（`probe10.mjs` 八组复测，2026-11-18 16:1x）**：服务端只在请求**显式声明 `Content-Type: application/x-www-form-urlencoded`** 时才去解析 body；缺这个头（很多客户端默认发 `text/plain` 或 `application/json`）时 body 被整体丢弃，参数回落成 `offset=0`、`limit=10`，HTTP 照样 200。实测签名完全对得上：

| # | 形态 | 字节 | 条数 | 首条 commentId | 结论 |
|---|---|---|---|---|---|
| 1 | 仅 query | 24,945 | 20 | 3159514782 | ✅ 生效 |
| 2 | form body + 正确 Content-Type | 24,945 | 20 | 3159514782 | 被解析（唯此一种） |
| 3 | form body + `?csrf_token=` + 正确 Content-Type | 24,945 | 20 | 3159514782 | 被解析 |
| 4 | form body + `charset=UTF-8` | 24,945 | 20 | 3159514782 | 被解析 |
| 5 | **form 文本但缺 Content-Type** | **38,513** | **10** | **5283361886** | ❌ 被丢弃（= 首页 + 15 热评） |
| 6 | JSON body | 38,513 | 10 | 5283361886 | ❌ 被丢弃 |
| 7 | query(offset=20) + body(offset=40) | 24,945 | 20 | 3159514782 | query 优先 |
| 8 | GET + query | 24,945 | 20 | 3159514782 | 生效 |

另一位探针的「永远同 10 条 / 38,513 B」正是 5、6 两行 —— 请求体没被当作 form 解析。**两种观测不矛盾，但结论统一：不要依赖 body。** 靠 `Content-Type` 头发没发、客户端换了序列化方式（axios 默认 JSON、fetch 传对象、Dio 的 Map + json 头）就会静默退化，而且**没有任何错误信号**。

**无论怎么解释，落地结论只有一条，而且这条应当写死：**

> 网易云明文 `/api/` 的 `offset`/`limit`/`threadId`/`content` **一律放 query string**。放 body（无论 form 还是 JSON）都可能被丢弃，并静默回落到 `offset=0`/`limit=10`，HTTP 仍 200。

发评论接口同样按 query 传（`probe9.mjs` 六组矩阵）：

| 组 | 参数位置 | 结果 |
|---|---|---|
| body 表单 | `threadId`/`content`/`csrf_token` | `{"code":301,…}`（83 B，未登录） |
| query | 同上 | `{"code":301,…}` |
| query + body 都放 | 同上 | `{"code":301,…}` |
| 缺 `csrf_token`（body / query 各一组） | — | `{"code":301,…}` |
| 空 `content` | body | `{"code":301,…}` |

另一路探针在 add 上观察到 body-only 返回 `{"code":400,"message":"参数错误"}` —— 对应的是**参数根本没到达服务端**的情形（JSON body 或缺 `threadId`）。两者不矛盾：**参数没被解析时 add 报 400 参数错误，解析到了但没登录才报 301**。我这六组全部解析成功（都到 301），所以 add 用 query 是最稳的写法，和 list 保持一致。

---

## 2 发评论

### 2.1 端点与参数（形状确认，权限未确认）

```
POST https://music.163.com/api/v1/resource/comments/add?threadId=R_SO_4_186016&content=<正文>&csrf_token=<csrf>
Content-Type: application/x-www-form-urlencoded
Cookie: MUSIC_U=<登录票据>; __csrf=<csrf>
```

（按 §1.10 的结论，参数放 query；body 留空或重复一份都可以。）

回复某条评论时追加 `commentId=<父评论id>`（对应响应体里的 `parentCommentId`）。正文需要 URL 编码（中文、`[呲牙]` 这类表情文本都要编码）。

### 2.2 实测结果：全部 301

| 场景 | 请求包法 | HTTP | 响应体 |
|---|---|---|---|
| 匿名，正文 `probe` | 明文 `/api/v1`（body 表单 / query / 两者都放） | 200 | `{"code":301,"message":null,"debugInfo":null,"data":null,"failData":null,"msg":null}`（83 B） |
| 匿名 | `/weapi/v1/resource/comments/add` | 200 | 同上 301 |
| 匿名 | `/eapi/v1/resource/comments/add`（interface 域，eapi 签名） | 200 | 同上 301 |
| 伪造 `MUSIC_U=fake...` + 假 csrf | 明文 | 200 | 同上 301 |
| `content=''` | 明文 | 200 | 同上 301 |
| 不存在的 `threadId=R_SO_4_999999999999999` | 明文 | 200 | 同上 301 |

解读：

- `301` = **未登录 / 登录态无效**（网易云惯例码）。`message`/`msg` 都是 `null`，**没有任何可读错误文案** —— UI 只能自己映射成「请先登录网易云」。
- 带 `__csrf` cookie + `csrf_token` 参数仍是 301 → **不是 csrf 问题，纯粹缺 `MUSIC_U`**。
- 登录校验发生在参数校验**之前**（解析成功的请求一律 301，空正文也一样）。所以「参数错该返回什么码」本轮**无法测**；唯一旁证是 add 在参数没解析到时报 `400 参数错误`。
- 关键判断：**eapi 签名不是发评论的必要条件** —— 不签名（明文）、不带 deviceId 也照样能到达登录校验层。真正缺的只有 `MUSIC_U`。
- **未验证**：带真实 `MUSIC_U` 的成功路径、返回体（正常应是新评论对象 + `code:200`）、`-460`（频率限制）阈值、其他失败码（如内容敏感的 `-447`）。本轮没有账号，不做猜测。

### 2.3 登录票据从哪来

仓库已有扫码登录链路（`NeteaseEndpoints.qrKey` / `qrCheck`，`NeteaseApi.checkQr`），成功后服务端 `Set-Cookie` 下发 `MUSIC_U`，而 `_captureCookie()` 已经把**所有** `Set-Cookie` 合并进 `_cookie` 并同步 `__csrf`。也就是说：**用户扫码登录过网易云，发评论的 Cookie 就已经在 `NeteaseApi` 里了**，不需要新机制。发评论时把 `_csrf` 放进 query 的 `csrf_token` 即可。

---

## 3 三条加密路线的实测对比

| 路线 | 实测 | 成本 | 建议 |
|---|---|---|---|
| 明文 `/api/v1/resource/comments/...` | ✅ 200，51,689 B（limit=20） | 0（复用 `NeteaseApi`） | **采用** |
| weapi（AES-CBC 双层 + RSA） | ✅ 200，28,351 B（limit=3），内容与明文一致 | 需要 `NeteaseCrypto`（死代码，无测试） | 不做；留作明文被关停时的逃生门 |
| eapi（AES-ECB + MD5 摘要） | ✅ 200，28,351 B（limit=3），内容与明文一致 | 需要 `NeteaseCrypto.encryptEapi` + interface 域名 | 不做；同理 |

### 3.1 「weapi 返回 200 + 空 body」是加密无效，不是路径被封

`probe8.mjs` 的 H 组把两种请求并排打了一次：

| 请求 | status | content-type | content-length | body |
|---|---|---|---|---|
| 正确 weapi（裸 RSA encSecKey + 双层 AES params） | 200 | `text/plain;charset=UTF-8` | — | **28,351 B**，`code:200`，3 条评论 |
| 故意乱传 `params=x` | 200 | `application/json;charset=UTF-8` | `0` | **0 字节** |

所以「200 + 空 body」是**参数无法解密时的固定表现**（服务端返回空串），不是路径层被拦。正确实现能拿到完整评论数据；eapi 同理（正确签名 28,351 B，`code:200`）。结论不变：**不往加密上投入**，但「weapi/eapi 已被封」这个判断不成立，别当既成事实写进方案。

### 3.2 weapi 的坑：RSA 必须无填充

把 16 字节随机 secret **按字节反转**后做**裸模幂**（`m^65537 mod n`，结果左补零到 256 位十六进制）：

| encSecKey 生成方式 | 结果 |
|---|---|
| 裸模幂（无填充） | `{"code":200,"comments":[……3 条]}` ✅ |
| PKCS#1 v1.5 填充（`00 02 PS 00 data`，128 B 块） | **响应体为空（0 字节）** ❌ |

任何用 `node:crypto.publicEncrypt`、`RSA/ECB/PKCS1Padding`、或 pointycastle 的 OAEP/PKCS1 封装来做 encSecKey 的实现都会失败。**必须是裸 RSA。**

### 3.3 `NeteaseCrypto` 代码审查（只读，未改）

- `encryptRequest()`：`params = AES-CBC(AES-CBC(json, '0CoJUm6Qyw8W8jud'), secret, '0102030405060708')`，顺序与我用 Node 跑通的实现一致。
- `_rsaEncrypt()`：`utf8.encode(secret).reversed` → `pc.RSAEngine()` 公钥加密 → 十六进制拼接。读 pointycastle 3.9.1 `lib/asymmetric/rsa.dart` 确认：`RSAEngine` **没有任何填充逻辑**，`_convertInput` 直接 `decodeBigIntWithSign`，`_convertOutput` 在 `forEncryption` 时把短输出**左补零到 `outputBlockSize`（128 B）** —— 与实测通过的裸模幂行为等价。
- `encryptEapi()`：`nobody{url}use{json}md5forencrypt` + `url-36cd479b6b5-json-36cd479b6b5-md5` → AES-128-ECB（key `e82ckenh8dichen8`）→ 大写 hex，与跑通的 eapi 写法一致。
- 但：**全仓库零 import、零测试、从未被运行过**。结论只能是「**算法与线上参考实现一致，工程上仍未验证**」。

---

## 4 Flutter / Dart 接入可行性

**可以直接复用 `NeteaseApi` + `createPlatformDio`，零新依赖。**

1. **匿名只读完全够用。** 评论列表不需要登录、不需要 `NeteaseCrypto`、不需要 `MUSIC_U`。注意现有 `NeteaseApi.post()` 把参数放在 body，而按 §1.10 的结论评论接口应把参数拼到 query —— `NeteaseApi.get(path, query: …)` 正是这个语义，评论列表优先用它；发评论需要一个「POST 但参数走 query」的变体（Dio 里 `dio.post(path, queryParameters: …)` 即可，不必新依赖）。
2. **发评论复用现有登录态。** `_captureCookie` 已把扫码登录拿到的 `MUSIC_U`/`__csrf` 收进 `_cookie`；`isLoggedIn` 为 false 时直接禁用输入框，不要发出去撞 301。
3. **三平台都行**：`music.163.com` 是 HTTPS，Android/iOS/Windows 都不涉及明文限制。**只有评论头像**是 `http://p*.music.126.net` —— 而 `android/app/src/main/res/xml/network_security_config.xml` 里已有 `126.net` 的 `cleartextTrafficPermitted="true"` 白名单，**头像能正常加载，不需要改配置**（若哪天收窄白名单，评论头像会集体变白框）。
4. **不做的事**：不引入 weapi/eapi 请求路径；不实现「查看回复列表」；不做专辑/歌手评论区（实测 0 条）。

---

## 5 风险与坑（按踩坑概率排序）

1. **参数位置（body vs query）。** 见 §1.10：JSON body 会被整体忽略且仍回 200 —— 不报错、只是永远第一页。**统一放 query**。
2. **`limit > 100` 静默回退 20。** 传 101/200/500 都只回 20 条且 `code` 仍是 200；不做断言就会以为「这首歌唱评论只有 20 条」。实现里 `limit` 必须钳在 `1..100`。
3. **`offset > 1000` 返回空 + `more:false`。** 无限滚动必须在 `offset` 到 1000 时停请求；「空数组」不等于「接口挂了」。
4. **`more` 是唯一可信的翻页信号。** `total` 永远返回（`total=false` 无效），且 `total` 与「能翻到多少条」无关（196 万条只给到 1100 条）。
5. **`hotComments` 只在首页（`offset=0`）。** `offset=20`/`40` 的响应里没有热评（`probe8.mjs` G 组：`offset=20` 响应 24,945 B 无热评，`offset=0` 响应 51,689 B 带 15 条）。而且**热评与 `comments` 内容不重叠**，UI 要做「热门 / 最新」两个 tab，不能合并去重当一列。
6. **响应是 `text/plain`。** 换 HTTP 客户端时（例如绕开 `_parseResponse` 直接 `dio.get<Map>`）会拿不到 Map。
7. **头像全是 `http://`，域名 `*.music.126.net`。** 依赖现有 Android 明文白名单；iOS/Windows 不受限。
8. **`ipLocation.location` 匿名恒空。** 不要设计「IP 属地」标签。
9. **热评只在歌曲线程有。** 歌单/MV 线程没有 `hotComments`（MV 实测 `hot:0`）。UI 按字段存在与否决定是否显示热评区块。
10. **没有回复列表接口。** 只有 `beReplied` 引用块（1 条），`showFloorComment` 也是空 → 连「共 N 条回复」都没有。
11. **`hotflow` / `hotflowdetail` 匿名恒 400。** 已试 11 种组合，全部 `java.lang.Exception: illegal resourceId!`，别再花时间。
12. **单曲 196 万条 `total`。** 格式化成「196.9 万」；不要拿 `total` 算页数（上限 1100 条，算出来 9 万多页）。
13. **明文接口无签名、无风控校验。** 本仓库已有 20+ 个明文端点在用同一套假设，评论接口的风险面与它们相同。生产加客户端节流（同曲目 60 s 内不重复拉首页、翻页 ≥300 ms）。

### 5.1 线程前缀对照（Mconnect 只需 `R_SO_4_`）

| 资源 | 前缀 | 实测 | Mconnect 是否需要 |
|---|---|---|---|
| 歌曲 | `R_SO_4_{songId}` | 1,969,866 条 | **需要**（播放页/歌词页评论） |
| 歌单 | `A_PL_0_{playlistId}` | 320,230 条 | 可选（歌单详情页） |
| MV | `R_MV_5_{mvId}` | 436 / 1,470 / 233 条 | 不需要（App 无 MV 页） |
| 专辑 | `R_AL_4_{albumId}` | 三张专辑全为 0 | 不需要 |
| 歌手 | `R_VI_6_{artistId}` | 两位歌手全为 0 | 不需要 |

结论：**只实现 `R_SO_4_` 一条线程**，其余前缀保留在常量里备用即可。

### 5.2 二级回复（楼中楼）：需要的额外请求拿不到

| 尝试 | 结果 |
|---|---|
| `beReplied[]`（已在列表里） | ✅ 可用，但只有**被回复的那条原评论**（1 条），不是回复列表 |
| `showFloorComment`（列表字段） | ❌ 100 条样本 0 条有值 → 无回复计数、无入口 |
| `/api/v1/resource/comments/{commentId}` | ❌ `400 illegal resourceId!` |
| `/api/resource/comment/floor/get`、`/api/v1/resource/comment/floor/get`、`/weapi/resource/comment/floor/get` | ❌ 400 / 404 / 空 body |
| `/api/v1/resource/comments/hotflowdetail` | ❌ `400 illegal resourceId!`（61 B） |
| `/api/v1/resource/comments/A_SO_4_{id}?commentId=` | ⚠️ `code:200` 但 `total:0`、`comments:0`（线程前缀不对，等同空结果） |

**结论**：楼中楼**只能用列表里自带的 `beReplied[0]` 做引用式显示**，不做「查看全部回复」。若产品坚持要，需要重新开一轮带登录态的探测。

### 5.3 UI 必需字段（按重要度）

| 字段 | 用途 | 匿名可用 |
|---|---|---|
| `user.nickname` | 昵称 | ✅ |
| `user.avatarUrl` | 头像（`http://`，见 §5 第 7 条） | ✅ |
| `content` | 正文（含 `[呲牙]` 文本表情） | ✅ |
| `time` / `timeStr` | 相对时间 / 绝对日期 | ✅ |
| `likedCount` | 点赞数（样本 162 ~ 43,777；热评最高 823,208） | ✅ |
| `commentId` | 列表 key、回复时的 `parentCommentId` | ✅ |
| `beReplied[]` | 引用块（被回复内容 + 昵称） | ✅ |
| `aiCommentLabel` | AI 生成评论标记（字段存在；样本里未出现非空值，**展示前需判空**） | ✅（存在性） |
| `ipLocation` | 属地 —— 匿名恒空，**建议不展示** | ❌ 内容为空 |
| `liked` / `favorited` | 本人点赞态 —— 匿名恒 false，**不展示** | ❌ |
| `showFloorComment` | 回复入口 —— 恒空，**不展示** | ❌ |

---

## 6 可直接落地的 Dart 伪代码

> 以下代码**不写入 `lib/`**，只作为实现草图。

### 6.1 端点常量（建议加到 `NeteaseEndpoints`）

```dart
/// 评论线程前缀，拼 threadId 使用：/api/v1/resource/comments/R_SO_4_{songId}。
///
/// 实测（2026-11-18，匿名无 Cookie）：HTTP 200 / code:200，首屏返回
/// comments[]（limit 条）+ hotComments[]（15 条，仅 offset=0）+ total + more。
/// 硬限制：limit 只能 1..100（>100 静默回退成 20）；offset > 1000 返回空数组
/// 且 more:false；offset/limit 必须放 query string（JSON body 被整体忽略）。
static const String commentsByThreadPrefix = '/api/v1/resource/comments/';

/// 发评论（实测匿名一律 code:301；参数走 query，未解析时才是 400 参数错误）。
static const String commentAdd = '/api/v1/resource/comments/add';

static String commentThreadSong(String songId) => 'R_SO_4_$songId';
static String commentThreadPlaylist(String playlistId) => 'A_PL_0_$playlistId';
```

### 6.2 `NeteaseApi` 方法（参数走 query）

```dart
/// 拉一页评论。limit 必须 ≤100（服务端对 >100 静默回退成 20）。
Future<Map<String, dynamic>> getComments({
  required String threadId,
  int offset = 0,
  int limit = 20,
  CancelToken? cancelToken,
}) {
  return get(
    '`{NeteaseEndpoints.commentsByThreadPrefix}$threadId',
    query: {
      'rid': threadId,
      'offset': offset.clamp(0, 1000),
      'limit': limit.clamp(1, 100),
      'total': 'true',           // 实测无效果，保留以贴合服务端预期
      'csrf_token': _csrf ?? '', // 读接口不校验，乱填也 200
    },
    cancelToken: cancelToken,
  );
}

/// 发评论 / 回复。仅登录态可用；参数按 §1.10 走 query。
/// code:200 成功（未验证）；code:301 未登录（响应体无可读文案）。
Future<Map<String, dynamic>> addComment({
  required String threadId,
  required String content,
  String? parentCommentId,
}) {
  return post(
    NeteaseEndpoints.commentAdd,
    query: {
      'threadId': threadId,
      'content': content,
      'csrf_token': _csrf ?? '',
      if (parentCommentId != null) 'commentId': parentCommentId,
    },
  );
}
```

> 现有 `NeteaseApi.post()` 只接受 `params`（走 body）。要落地上面两个方法，需要给 `post()` 加一个可选 `query` 参数（Dio 的 `post(..., queryParameters: …)` 原生支持），或直接用 `_dio.post(path, queryParameters: …)`。**这是本轮唯一需要动 `lib/` 的地方，且是加参数、不改既有调用。**

### 6.3 模型与解析

```dart
class NeteaseComment {
  const NeteaseComment({
    required this.id,
    required this.content,
    required this.likedCount,
    required this.time,
    required this.nickname,
    this.avatarUrl,
    this.userId,
    this.parentCommentId,
    this.repliedTo,
    this.aiLabel,
  });

  final int id;
  final String content;
  final int likedCount;
  final DateTime time;        // time 是毫秒时间戳
  final String nickname;
  final String? avatarUrl;    // 实测 100/100 是 http://p*.music.126.net
  final int? userId;
  final int? parentCommentId;
  final RepliedTo? repliedTo; // beReplied[0]：被回复的那条原评论
  final String? aiLabel;      // aiCommentLabel，样本里恒为空，展示前判空

  static NeteaseComment fromJson(Map<String, dynamic> j) {
    final user = (j['user'] as Map?)?.cast<String, dynamic>();
    final replied = (j['beReplied'] as List?)?.cast<Map>();
    final first = (replied != null && replied.isNotEmpty)
        ? replied.first.cast<String, dynamic>()
        : null;
    return NeteaseComment(
      id: (j['commentId'] as num).toInt(),
      content: j['content']?.toString() ?? '',
      likedCount: (j['likedCount'] as num?)?.toInt() ?? 0,
      time: DateTime.fromMillisecondsSinceEpoch((j['time'] as num).toInt()),
      nickname: user?['nickname']?.toString() ?? '',
      avatarUrl: user?['avatarUrl']?.toString(),
      userId: (user?['userId'] as num?)?.toInt(),
      parentCommentId: (j['parentCommentId'] as num?)?.toInt(),
      repliedTo: first == null
          ? null
          : RepliedTo(
              commentId: (first['beRepliedCommentId'] as num?)?.toInt() ?? 0,
              nickname: first['user']?['nickname']?.toString() ?? '',
              content: first['content']?.toString() ?? '',
            ),
      aiLabel: j['aiCommentLabel']?.toString(),
    );
  }
}

class RepliedTo {
  const RepliedTo({required this.commentId, required this.nickname, required this.content});
  final int commentId;
  final String nickname;
  final String content;
}

class NeteaseCommentPage {
  const NeteaseCommentPage({
    required this.comments,
    required this.hotComments,
    required this.total,
    required this.hasMore,
    required this.moreHot,
  });

  final List<NeteaseComment> comments;
  final List<NeteaseComment> hotComments; // 仅 offset=0 有；后续页为空
  final int total;
  final bool hasMore;                     // 唯一可信的翻页信号
  final bool moreHot;

  static NeteaseCommentPage fromJson(Map<String, dynamic> j) {
    List<NeteaseComment> parse(dynamic raw) => (raw as List? ?? const [])
        .map((e) => NeteaseComment.fromJson((e as Map).cast<String, dynamic>()))
        .toList(growable: false);
    return NeteaseCommentPage(
      comments: parse(j['comments']),
      hotComments: parse(j['hotComments']),
      total: (j['total'] as num?)?.toInt() ?? 0,
      hasMore: j['more'] == true,
      moreHot: j['moreHot'] == true,
    );
  }
}
```

### 6.4 分页控制（把两个硬上限写死）

```dart
class CommentPager {
  CommentPager(this._api, this.threadId);
  final NeteaseApi _api;
  final String threadId;

  static const int pageSize = 20;
  static const int maxOffset = 1000; // 实测 1015 起返回空 + more:false

  final List<NeteaseComment> items = [];
  int _offset = 0;
  bool _more = true;
  bool get canLoadMore => _more && _offset <= maxOffset;

  /// 首屏：comments + hotComments + total。
  Future<NeteaseCommentPage> loadFirst({CancelToken? cancelToken}) async {
    final j = await _api.getComments(
      threadId: threadId, offset: 0, limit: pageSize, cancelToken: cancelToken,
    );
    final page = NeteaseCommentPage.fromJson(j);
    items
      ..clear()
      ..addAll(page.comments);
    _offset = page.comments.length;
    _more = page.hasMore;
    return page;
  }

  /// 下一页：只用 offset 递增，不要用「末条 id 连续」判断完整性。
  Future<List<NeteaseComment>> loadMore({CancelToken? cancelToken}) async {
    if (!canLoadMore) return const [];
    final j = await _api.getComments(
      threadId: threadId, offset: _offset, limit: pageSize, cancelToken: cancelToken,
    );
    final page = NeteaseCommentPage.fromJson(j);
    items.addAll(page.comments);
    _offset += page.comments.length;
    _more = page.hasMore && page.comments.isNotEmpty;
    return page.comments;
  }
}
```

### 6.5 发评论的守卫

```dart
Future<void> submitComment(NeteasePlatform platform, String songId, String text) async {
  if (!platform.isLoggedIn) {
    // 实测匿名发评论恒 code:301 且无文案，不要发出去制造一次失败请求。
    throw StateError('请先登录网易云音乐后再评论');
  }
  final res = await platform.api.addComment(
    threadId: 'R_SO_4_$songId',
    content: text,
  );
  final code = (res['code'] as num?)?.toInt();
  if (code != 200) {
    // 301 = 未登录；-460 = 请求过于频繁（未实测，按平台惯例映射）。
    throw StateError('评论失败，code=${code}');
  }
}
```

---

## 7 待验证清单（本轮没有条件做的）

1. 带真实 `MUSIC_U` 发评论的成功路径、返回体、新评论是否出现在列表首页（列表按热度+时间混合排序，新评论未必在首屏）。
2. `-460`（频率限制）阈值：需要登录态 + 连续发送，风险高于本轮授权范围，未做。
3. 登录后 `ipLocation.location` 是否返回真实属地、`liked` 是否随本人点赞翻转。
4. 楼中楼回复列表接口（要登录态，可能只在 eapi 域可用）。
5. `NeteaseCrypto` 的真实运行验证（把加密请求打到线上并断言 `code:200`）。

---

## 8 复现方式

```bash
cd tool/probe/netease
node probe.mjs 186016   # 端点矩阵 + weapi/eapi + 发评论 301 + 限流
node probe2.mjs         # limit/offset/结构/回复/其他线程/20 连发
node probe3.mjs         # offset 边界、专辑/MV/歌手线程、floor 试探
node probe4.mjs         # 边界精确值、稳定性、weapi padding 对比、eapi 发评论
node probe5.mjs         # 冷门歌曲（空态）
node probe6.mjs         # 列表收尾语义（more=false）
node probe7.mjs         # 明文精简版 vs v1 的响应形状对比
node probe8.mjs         # body/query/JSON 参数位置决定性对照 + weapi/eapi 复测 + hotflowdetail
node probe9.mjs         # add 接口参数位置六组矩阵
```

原始响应与汇总都在 `tool/probe/netease/out/`（`summary.json` ~ `summary4.json`）。

---

## 附录 A：关键证据（截断）

**A1 明文 POST 首页（`/api/v1/resource/comments/R_SO_4_186016`，匿名）**

```
HTTP 200  text/plain;charset=UTF-8  51,689 B  221 ms
{
  "isMusician": false, "userId": -1, "topComments": [], "moreHot": true,
  "hotComments": [ 15 条 … ],
  "commentBanner": null, "code": 200,
  "comments": [ 20 条 … ],
  "total": 1969866, "more": true
}
comments[0] = { "commentId": 5283361886, "content": "晴天",
                "likedCount": 11930, "time": 1618057027143,
                "user": { "nickname": "用户I", "userId": 10000003,
                          "avatarUrl": "http://p2.music.126.net/-ox--E65JqQdRDTJpPAUvg==/109951173706803131.jpg" },
                "ipLocation": { "ip": null, "location": "", "userId": null } }
hotComments[0] = { "commentId": 4956438, "likedCount": 823208,
                   "content": "高一听的，那时候遇到了孩儿他妈，然后就这么幸福下来了" }
```

**A2 `/api/v2` 不存在**

```
GET /api/v2/resource/comments/R_SO_4_186016?offset=0&limit=20&total=true
HTTP 200  31 B  {"code":404,"message":"接口未找到！"}   // 字段名是 message，不是 msg
```

**A3 参数位置（A/B/C 三组，同一 offset=20）**

```
仅 query              → 20 条，首条 3159514782，24,945 B   ✅
form body + 正确 CT   → 20 条，首条 3159514782，24,945 B   (被解析)
form body 缺 CT       → 10 条，首条 5283361886，38,513 B   ❌ 被丢弃(= 首页 + 15 热评)
JSON body             → 10 条，首条 5283361886，38,513 B   ❌ 被丢弃
query + body 冲突     → 取 query 那页
```

**A4 发评论 301（明文 / weapi / eapi 三路一致）**

```
POST /api/v1/resource/comments/add?threadId=R_SO_4_186016&content=probe-test&csrf_token=0123456789abcdef
HTTP 200  83 B
{"code":301,"message":null,"debugInfo":null,"data":null,"failData":null,"msg":null}
```

**A5 分页硬上限**

```
offset=1000&limit=20   → n=20  more=true
offset=1000&limit=100  → n=100 more=true
offset=1015&limit=20   → n=0   more=false
offset=5000&limit=20   → n=0   more=false
```

**A6 weapi 的 RSA 必须无填充**

```
encSecKey = modPow(reverse(secret), e=65537, n)   → {"code":200,"comments":[……3]}
encSecKey = PKCS1v1.5(reverse(secret))            → 响应体 0 字节
params=x（乱传）                                   → 200 + content-length: 0
```

**A7 20 连发（只读，无延迟）**

```
i=0..19  status=200  code=200  ms=53..129   // 无 -460、无 429
```

---

## 附录 B：本轮产出物清单

| 路径 | 内容 |
|---|---|
| `docs/research/2026-11-18-comments-netease.md` | 本报告 |
| `tool/probe/netease/probe.mjs` ~ `probe9.mjs` | 9 个探针（weapi/eapi 独立实现、分页、边界、参数位置矩阵、限流） |
| `tool/probe/netease/out/*.json` | 原始响应与 4 份汇总（summary.json ~ summary4.json） |

**未改动**：`lib/`、`test/`、`pubspec.yaml`、`android/`、`windows/`、`CHANGELOG.md`、`PROJECT.md`、`AGENTS.md`。
