# 市面音乐软件功能调研 → Mconnect 可借鉴清单

- 调研时间：2026-11-18
- 调研人：lead（Team 调研，配合 3 份平台接口实测报告 + 1 份代码库审计报告）
- 性质：**只读调研**，本轮不改任何代码
- 参照物：国际流媒体（Spotify / Apple Music / YouTube Music）、国内流媒体（网易云 / QQ音乐 / 酷狗 / 汽水音乐）、本地播放器（Poweramp / 椒盐音乐 Salt Player / MusicBee）、跨平台聚合器（Crates）

---

## 0. 先说结论

Mconnect 的功能密度已经**高于同规模个人项目**：三平台搜索/播放/歌词/登录/推荐/排行/歌单/收藏/下载、逐字歌词、歌词分享卡、歌词翻译、均衡器（Android AudioEffect + Windows media_kit filter 双端真实现）、睡眠定时、倍速、跳过静音、A-B 循环、悬浮歌词窗口、Android Auto browse tree、离线缓存、听歌统计、规则型智能歌单、scrobble、本地曲库、备份。

所以这份清单**不堆砌"别人有我们也要有"**。下面每一项都先核对了本仓库现状（带 grep 证据），只列真正缺的、且与本项目"多平台聚合 + 本地库 + 双端"定位契合的。

真正值得做的三个方向（按收益/成本排序）：

1. **评论区**（本次专项，见 3 份实测报告）——网易云评论区是中文音乐生态里用户粘性最强的东西，Mconnect 已经有了歌曲 id 和登录态，接入成本最低。
2. **无限电台 / 场景电台**（私人FM、心情场景）——Mconnect 目前只有"每日推荐 + 排行榜"这种**静态列表**，没有"给我一直放下去"的连续消费路径。这是留存差距最大的一环。
3. **播放队列的"续播智能化"**（相似歌曲补队、本曲结束后自动接同风格）——技术上就是电台的轻量版，但可以直接挂在现有播放队列上，不用新页面。

---

## 1. 参照物各自强在哪

| 产品 | 最值得抄的一点 | 为什么对 Mconnect 成立 |
|---|---|---|
| **网易云音乐** | 评论区文化（热评、回复、点赞、神评置顶） | 中文用户听歌＝看评论，且我们已有登录 Cookie 与歌曲 id |
| **汽水音乐** | "歌找人"：45 种听歌场景（图书馆、通勤、深夜 EMO、洗澡、摸鱼…），打开即播，不用选歌 | 我们的发现页是"选一张卡片点进去"，缺"直接开始听"的入口 |
| **Spotify** | Jam（最多 32 人实时同步听）/ AI DJ（可对话点歌）/ Prompted Playlists（用一句话描述生成歌单）/ Daylist | 智能歌单我们已有规则引擎，可扩展成"自然语言→规则"；Jam 需要服务端，成本高 |
| **Apple Music** | AutoMix（智能无缝过渡，跨曲自动对拍淡入淡出）/ 歌词翻译与音译 / Sing（人声电平可调） | AutoMix 我们只有单曲结束时的淡出，没有曲间交叉；歌词翻译已有 |
| **YouTube Music** | 歌词分享（选一句歌词生成自定义图片）/ 实时歌词翻译 | 我们已有 `lyrics_share_card.dart`，这块**不落后** |
| **Poweramp** | 本地库的深度可配置：文件夹层级浏览、每文件夹独立设置、标签编辑器、ReplayGain | 我们有本地曲库但没有标签编辑/增益归一化 |
| **椒盐音乐（Salt Player）** | 车机联动（CarWith / 流体云 / 灵动光环）、USB 独占输出绕过系统混音 | 我们有 Android Auto browse tree，但没有"独占输出/USB DAC"这类发烧向选项 |
| **Crates（跨平台聚合）** | 跨平台歌单 + 本地文件混排 + 自动补全封面/BPM/调性 + 移动端同步本地文件 | 我们是同类产品，它的"跨平台歌单"我们已有，但"自动分析 BPM/Key"我们没有 |

---

## 2. 逐项清单（含本仓库现状核对）

### 2.1 高价值、低成本（建议做）

| # | 功能 | 出处 | Mconnect 现状（证据） | 成本 | 备注 |
|---|---|---|---|---|---|
| A1 | **歌曲评论区**（读 + 发） | 网易云/QQ/酷狗 | **完全没有**：`grep -rn 'comment' lib/` 零命中 | 低（三平台接口已实测，见 comments-*.md） | 见专门报告 |
| A2 | **无限电台 / 相似歌曲续播** | 网易云私人FM、Spotify Radio、汽水场景电台 | **无**：`netease_endpoints.dart` 只有 `/api/radio/like` 和 `personalized/newsong`，没有 FM/radio/相似歌曲端点；`discovery/` 只有 recommendations + playlist_recommendations 两个 provider | 中 | 播放队列末尾自动补 10 首，是留存杠杆最大的一处 |
| A3 | **场景/心情入口**（通勤、深夜、专注、跑步） | 汽水音乐 45 场景 | **无** | 低（本质是"预设搜索/预设歌单"的组合） | 不需要新后端，用现有搜索 + 平台歌单标签拼装 |
| A4 | **曲间交叉淡入淡出（真 crossfade）** | Apple Music AutoMix、Poweramp crossfade | **只有单曲收尾淡出**：`playback_fade_controller.dart:351` 注释明确"用户设置的 fadeDuration 只用于暂停/退出/睡眠定时那种结束播放" | 中高 | 需要双 player 实例并行，且要同时兼容 just_audio 与 media_kit 两条链路；**建议先只做 Android 端** |
| A5 | **ReplayGain / 音量归一化** | Poweramp、MusicBee | **无**：`grep -rn 'replaygain\|loudness'` 只有 Android LoudnessEnhancer（那是 EQ 配套的增益，不是归一化） | 低（Android LoudnessEnhancer 已在用，扩成"按曲目响度补偿"即可） | 本地曲库场景收益明显 |
| A6 | **听歌识曲（录音指纹）** | Shazam、网易云/QQ 的识曲 | **无**：`grep -rn 'shazam\|recogni'` 全仓库无相关实现 | 高 | 需要对外部识曲服务签名；可作为远期项 |

### 2.2 中等价值（看定位再决定）

| # | 功能 | 出处 | 现状 | 判断 |
|---|---|---|---|---|
| B1 | 一起听 / Jam（多人同步） | Spotify Jam（32人）、网易云一起听（3–20人 DJ 模式） | 无 | 需要自建信令服务 + 时间轴对齐，个人项目成本过高。**建议不做**，除非以后有服务端 |
| B2 | AI DJ / 自然语言生成歌单 | Spotify AI DJ、Prompted Playlists | 已有规则型智能歌单（`smart_playlists/domain/smart_playlist_generator.dart` + `smart_playlist_rule.dart`） | 可低成本升级：把"一句话"映射成现有 rule 结构，是**性价比最高的 AI 落点**（不需要真调 LLM 也能用关键词规则） |
| B3 | 卡拉 OK / 人声电平 | Apple Music Sing | 无（`grep karaoke` 零命中） | 依赖音源分离，不做 |
| B4 | 年度报告 / Wrapped | Spotify Wrapped、Apple Replay | 已有听歌统计（`features/stats/` 有 repository/domain/presentation 三层 + 桌面版页面） | 差的是"年度回顾"这个**包装形态**（生成可分享长图）。属于已有数据的再呈现，成本低、传播性强 |
| B5 | 歌词音译（罗马音/拼音） | Apple Music Multilingual Lyrics | 有翻译（`LyricsDisplayMode.translationOnly`、`lyrics_line.dart` 的 `hasTranslation`），无音译 | 音译要逐语言处理，收益窄 |
| B6 | BPM / 调性分析 | Crates（自动算 BPM/key） | 无 | 本地库 DJ/跑步场景有用；纯 Dart 实现较重，可先用平台返回的 bpm 字段（部分平台有） |

### 2.3 已有、不要再立项（核对过证据，避免重复投入）

| 功能 | 证据 |
|---|---|
| 歌词分享卡片（720×960 固定尺寸截图 PNG） | `lib/lyrics/widgets/lyrics_share_card.dart`、`lib/lyrics/lyrics_share.dart` |
| 歌词翻译显示（双语 / 仅译文，保留逐字时间轴） | `lib/lyrics/lyrics_display_settings.dart` 的 `translationOnly` 分支 |
| 均衡器（真实 DSP） | Android：`player_audio_controller.dart` 用系统 Equalizer + LoudnessEnhancer；Windows：`media_kit_windows_audio_controller.dart` 用 `setAudioFilter` |
| 睡眠定时、倍速、跳过静音、A-B 循环 | `sleep_timer_provider.dart`、`PlaybackSpeedCapable`、`SkipSilenceCapable` |
| 悬浮歌词（含 Windows 原生窗口） | `lib/features/floating_lyrics/` + `windows/` 自研窗口 |
| 车机 | `lib/core/android_auto/audio_browse_tree.dart` |
| 离线缓存 / 下载管理 / 备份 / scrobble | `features/offline_cache`、`features/download`、`features/backup`、`features/scrobble` |

---

## 3. 三个重点方向的具体落法

### 3.1 评论区（本次专项，详见）
- 接法：`MusicPlatform` 抽象层加 `Future<CommentPage> getComments(songId, offset)` / `Future<void> postComment(songId, text)`，三平台各实现，UI 放在播放页的一个 tab 或底部 sheet。
- 关键决策点（实测报告里已给结论）：匿名能否读、id 用哪个、发评论是否需要登录 Cookie。

### 3.2 无限电台（最推荐的新功能）
- 最小可用版：播放队列走到末尾时，用当前歌的**主艺术家 + 平台相似歌曲接口**拉 10 首，去重（`Song.dedupeKey` 已有跨平台去重键）后追加。
- 不用新页面：队列底部加一个"继续播放相似歌曲"开关即可。
- 依赖：三平台各自的"相似歌曲/推荐"端点（网易云 `/api/v1/discovery/simiSong`、QQ `music.similar`、酷狗对应接口）——**需要实测**，本轮未实测。

### 3.3 场景入口（低成本高感知）
- 复用现有 `SearchScreen` + 平台歌单：把"深夜 EMO/通勤/专注"映射成 {关键词集合 + 平台歌单 id}，点进去就是一个预置播放列表。
- 无新后端，纯前端组合，1 天内可出原型。

---

## 4. 明确不建议做（成本/收益不划算）

| 功能 | 原因 |
|---|---|
| 一起听 / 多人同步 | 必须自建信令与时间轴同步服务，个人项目维护不起 |
| 卡拉 OK 人声分离 | 依赖音源分离模型，包体与算力代价大 |
| 听歌识曲 | 需要第三方指纹服务与签名，且不是本项目核心场景 |
| 完整标签编辑器 | 与"聚合播放器"定位偏离，Poweramp/MusicBee 已做到极致 |

---

## 5. 参考来源

- 汽水音乐场景化推荐与"歌找人"模式：<https://www.21jingji.com/article/20260221/herald/d501935246eed7a341712b14e74723ea.html>、<https://baike.baidu.com/item/汽水音乐/59478773>
- Spotify Jam（群组实时收听）：<https://newsroom.spotify.com/tag/group-listening/>
- Spotify AI DJ 支持语音/文字指令、Prompted Playlists：<https://indianexpress.com/article/technology/tech-news-technology/you-can-now-talk-to-spotifys-ai-dj-and-tell-it-what-you-want-to-hear-10004026/>、<https://androidphoria.com/novedades/spotify-estrena-prompted-playlists-toma-el-control-del-algoritmo>
- Apple Music AutoMix / 多语言歌词 / Sing：<https://in.mashable.com/tech/101035/apple-musics-new-update-adds-automix-multilingual-lyrics-and-replay-stats>、<https://www.apple.com/vn/newsroom/2022/12/apple-introduces-apple-music-sing/>
- YouTube Music 歌词分享（生成自定义歌词图）：<https://dataconomy.com/2025/04/22/youtube-music-adds-long-requested-lyrics-feature/>
- Crates（跨平台歌单 + 本地文件 + 自动 BPM/Key）：<https://musictech.com/news/music/crates-playlist-app/>
- 椒盐音乐 Salt Player（车机联动、USB 独占）：<https://saltplayer.com/>
- Poweramp / Echo 等第三方播放器横评：<https://www.androidcentral.com/accessories/audio/i-tried-music-streaming-app-alternatives>
- 网易云一起听同步原理与匹配规则：<https://post.smzdm.com/p/az8k7nqn/>
