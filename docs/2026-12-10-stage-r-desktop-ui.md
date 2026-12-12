# 阶段 R · 前端视觉与交互重构（2026-12-10）

> 范围：只改展示与交互层。`lib/platform/**`、`lib/core/network/**`、`lib/core/database/**`、
> `lib/features/*/{data,domain}/**` 未改动；provider 公开签名未改动；未新增依赖。

## R.0 起点基线（改动前实测）

| 项 | 值 | 命令 |
|---|---|---|
| 静态分析 | `No issues found!` | `flutter analyze --no-pub` |
| 测试 | 2114 passed / 11 skipped | `flutter test --no-pub -j 1` |
| 规模 | 289 dart / 99,643 行 / 33 路由 / 209 测试文件 | — |

## R.1 本轮修复的根因

### R.1.1 桌面端「播放条与面板」三处状态错误

| 现象 | 根因 | 证据 |
|---|---|---|
| 面板进度条拖动卡死 | `onChanged` 直接调用 `notifier.seek()`：每个指针像素一次原生 seek + 一次 `_schedulePlaybackMemorySave`，同时 provider 的 position 每帧把滑块拉回 | `desktop_now_playing_panel.dart`（改前 269-283） |
| 面板播放键永远 ▶ | 只 watch 了 quality/position/duration，从未 watch `isPlaying` | 同上（改前 311-327） |
| 播放页松手闪回 | `setState(_seeking=false)` 在 `await seek` 之前 | `player_desktop_page.dart`（改前 225-239） |

修法统一为「本地拖拽态 + 一次 seek + 落地后再清标记」，与播放条早已修好的实现同构。

### R.1.2 桌面端交互缺失

- **单击被双击拖累**：行与媒体卡同时绑定 `onTap` 与 `onDoubleTap`，Flutter 必须等 `kDoubleTapTimeout`
  （300 ms）才能确定单击，双击还会把回调触发两次（同一首重新 playPlaylist → 回到 0 秒）。
  仓库自己的测试注释已记录过这一点（`test/desktop_song_table_test.dart`）。
- **「播放队列」在窄窗点了没反应**：只写 `desktopPanelTabProvider`，而该面板在 < 1120 时根本不挂载。
- **侧栏无法折叠**：`desktopSidebarCollapsedProvider` 有读取方、无写入方。
- **播放全部无视筛选**：`library_desktop_page` 的守卫用 `likes.filteredSongs`，入参却传 `songs`。

### R.1.3 桌面端无窗口级导航

外壳只有 侧栏 / 内容板 / 播放条，没有后退、当前页标题与全局搜索入口；部分页面因此各自重复标题块，
且 >1464 px 时标题贴左 32 px、内容居中（两条左基准线）。

### R.1.4 移动端两个真实缺陷

- **底部遮挡**：`MiuixBottomLayout.playerBottomInset` 用 `bottomMargin(36)`，而同文件的
  `navBottomInset()` 已含 `viewPadding.bottom`。3 键导航（inset≈48）下胶囊顶边在 126 dp、
  播放器底边在 96 dp，重叠 30 dp，且播放器后画 → 压住胶囊。
- **历史页分组头丢失**：`itemBuilder` 是惰性、乱序调用的，闭包变量 `lastDateLabel` 只记住
  "上一次构建"的那一行，向上滚回后「今天/昨天」不再插入。

### R.1.5 发现页网格裁切

固定高度 220/300/360 dp 装 3 行（360 dp 宽屏实需约 429 dp）：第三行永远被裁，且 GridView
自带滚动成为页面里的第二个纵向滚动体，那一带"滑不动"。

## R.2 改动清单（按文件）

### 新增

| 文件 | 作用 |
|---|---|
| `lib/core/desktop/desktop_command_bar.dart` | 窗口命令栏（后退 / 标题 / 搜索 pill / 设置） |
| `lib/core/desktop/desktop_shortcuts.dart` | 全局快捷键（空格、Ctrl←→、Ctrl F/K、Ctrl B、Esc），输入框聚焦时不劫持 |
| `lib/core/desktop/desktop_song_table_skeleton.dart` | 复用真实行高的骨架屏 |

### 重写 / 结构性修改

| 文件 | 改动 |
|---|---|
| `desktop_shell.dart` | 插入命令栏；面板改为 `AnimatedSize` 开合；包 `DesktopShortcutScope` |
| `desktop_sidebar.dart` | 分组（浏览/歌单/资料库）；歌单树（读 `myPlaylistsProvider`，含骨架与空错态）；可折叠；队列入口按宽度分流；品牌区可点 |
| `desktop_player_bar.dart` | 三段式布局；进度条共享实现；新增「正在播放」按钮；封面 hover 提示 |
| `desktop_now_playing_panel.dart` | 拖拽态、`isPlaying` 图标、页签 `AnimatedSwitcher` |
| `desktop_song_table.dart` | 行高/封面/操作列度量；单击即播；key 去 index；右键菜单；多选与批量条 |
| `desktop_page_scaffold.dart` | 标题栏与内容共用 `maxWidth` 约束 |
| `desktop_theme.dart` | `focusColor` / `highlightColor` |
| `miuix_bottom_layout.dart` | `playerBottomInset` 含底部安全区 |
| `history_page.dart` | 预计算日期标签 |
| `discovery_screen.dart` | 网格随页面滚动（`shrinkWrap` + 非滚动物理） |
| `download_button.dart` | 48 dp 命中区（各状态一致） |
| `playlist_detail_page.dart` / `queue_page.dart` | 拖拽把手 48 dp |
| `download_page.dart` / `search_screen.dart` / `likes_page.dart` / `settings_page.dart` | 图标按钮补 tooltip |
| `app_zh.arb` / `app_en.arb`（+ 生成物） | 新增 15 个 key（桌面菜单、批量条、下载动作、搜索/收藏），并删除 1 个孤儿 key |

## R.3 门禁

| 项 | 结果 |
|---|---|
| `flutter analyze --no-pub` | **No issues found!** |
| `flutter test --no-pub -j 1` | **2114 passed / 11 skipped / 0 failed** |
| i18n 预算 | 基线 1496/121，实测未上涨（新增文案全部走 ARB） |
| l10n 校验 | 两端 key 集合一致、无孤儿、生成物未落后 |

> 说明：本轮新增的断言（命令栏、快捷键、多选、右键菜单等）尚未单独落成测试文件，
> 现有 2114 个用例覆盖了被改动的每个组件的既有契约（播放条 seek、面板、表格懒加载、
> 侧栏 1024×600 不溢出、媒体卡 hover、i18n 预算）。下一批必须先补 R.4 的用例，
> 再做视觉统一（否则改坏了没有护栏）。

## R.4 下一步（未做）

1. 补齐本轮新组件的测试：`command_bar`、`desktop_shortcuts`、`song_table_multiselect`、
   `song_table_context_menu`、`panel_seek_once`、`sidebar_playlist_tree`。
2. 移动端视觉统一：`AppRadius` / `AppText` 槽 / `SongRow` / `SongCover` / `SectionHeader` /
   `DetailHeader`；miuix 主题槽补齐（`iconTheme`/`iconButtonTheme`/`splashFactory`/`popupMenuTheme` 等）。
3. 桌面端剩余项：下载页 200 行虚拟化、推荐页复用 `DesktopSongTable`、本地音乐复用 `DesktopSongRow`。
4. 原生 Mica / 自绘标题栏（需改 `windows/runner`，单独批准）。

---

## R.5 第二阶段（并行四路，2026-12-10）

四个写入者按**互不重叠的文件集**并行，lead 负责共享令牌、集成与门禁。

| 通道 | 文件集 | 结果 |
|---|---|---|
| mobile-pages-a | likes / history / recommendations / new_songs / scene_songs / ranked_song_tile | 6 页迁移；new_songs 三态统一；长按菜单补齐 |
| mobile-pages-b | album / artist / playlist_detail / platform_playlists / queue / search / local_music / toplists | 8 页迁移；两页补下拉刷新；搜索框圆角交还主题 |
| miuix-theme | miuix_theme / app_background（仅参数）/ floating_glass_nav_bar | 假覆写删除 + 9 槽补齐 + 玻璃调参 + 大字修正 |
| desktop-remaining | downloads_desktop / recommendations_desktop / local_music_desktop / desktop_song_table（仅加参） | 懒加载、表格复用、行复用 |

lead 直接完成：`AppRadius` / `AppText` / `SongCover` / `ArtistAvatar` / `SectionHeader`（含 leading 槽）/
`PlatformBadge` / `InlineNotice`（重试按规则 1 用 ElevatedButton）、音乐库页与发现页迁移、
设置页标题接 token、搜索骨架屏行高与 reduce-motion、ARB 新增 8 个 key。

### 合并时解决的跨通道问题

1. **重试控件的契约冲突**：`InlineNotice` 最初用 `TextButton`，与规则 1（重试永远是 ElevatedButton）相悖，
   也让榜单页无法复用。改为 `ElevatedButton` 后榜单页的 `_PlatformError` 直接换成共享组件
   （原有测试断言的「QQ音乐榜单加载失败」文案保留，未改用户可见措辞）。
2. **`SectionHeader` 缺少 leading 槽**：场景页为了保留场景图标曾要自己画标题行；补 `leading` 后回归共享组件。
3. **i18n 文件数红线**：共享组件里的 `'重试' / '关闭提示'` 让「含中文文件数」从 121 涨到 122；改为 ARB 后回到 121。
4. **瞬时编译错误**：并行写入期间 analyze 会看到别人半成品的 unused import / 未定义符号；以最终全树结果为准。

### 门禁（最终）

| 项 | 结果 |
|---|---|
| `flutter analyze --no-pub` | **No issues found!** |
| `flutter test --no-pub -j 1` | **2151 passed / 11 skipped / 0 failed** |
| i18n | 1472 / 基线 1496（净减 24），文件数 121 |
| 红→绿 | 四路各自对新增断言做了「还原旧实现 → 断言失败 → 复原」验证 |

### 仍开放

1. **桌面端**：音量/静音 UI（需要 `PlayerState` 新字段）；原生 Mica / 自绘标题栏（要改 `windows/runner`）。
2. **下载页 section 视觉**：懒加载后区块标题在卡片里、行在卡片外（二者不可兼得）。
3. **移动端**：`SongRow` 尚未抽成单一组件（14 页共用同一套 token，而不是同一个 widget）。
4. **>2.0 倍字号**：胶囊高度 clamp 在 2.0，标签继续放大会有 1 px 级溢出（改前既有取舍）。

---

## R.6 第三阶段（音量 / 原生 Mica / 共享 SongRow）

用户明确要求把此前列为"需批准"的三项一次性做完，之后不再询问。

### 1. 音量与静音（首次改动 `PlayerState`）

| 项 | 内容 |
|---|---|
| 状态 | `volume`（0..1，默认 1.0）、`isMuted`；ctor/copyWith/==/hashCode 同步 |
| 命令 | `setVolume` / `toggleMute`，不进 `_AudioMutex`，失败只记诊断 |
| 语义 | **包络 × 用户音量**（静音为 0），换算集中在 `_safeSetVolume` 一处 |
| 修掉的缺陷 | 音量看门狗拿 `controller.volume` 和 1.0 比较 → 用户 0.5 或静音时每 5 s 被拉回满音量（滑条回弹 / 静音失效的根因） |
| 持久化 | Hive `settings` 的 `player_volume` / `player_muted`；box 未打开时不写不抛 |
| 入口 | 桌面播放条（宽 hover / 窄弹窗）、右侧面板、沉浸页、移动全屏页 AppBar |
| 测试 | `player_volume_test`（15）+ `volume_control_test`（12），红→绿已验证 |

超出原允许清单的两处必要改动：`playback_fade_controller.dart`、`playback_health_monitor.dart`
（均为 `player_provider.dart` 的 part 文件，合计 16 行，只改换算点与看门狗期望值）。

### 2. Windows 原生 Mica

| 项 | 内容 |
|---|---|
| runner | `setBackdrop(mode, dark)`：属性 38（Mica=2/Acrylic=3/MicaAlt=4/关=1）+ 属性 20（沉浸式深色）；成功后才 `DwmExtendFrameIntoClientArea(-1)` |
| Dart | `applyDesktopBackdrop` 按 (dark, mode) 缓存、并发共享 in-flight、失败静默、写诊断与 `desktopBackdropActive` |
| 背景 | 生效时降低 ambient 自身遮罩；未生效时数值与改前逐像素一致（单测钉住） |
| 验证 | `flutter build windows --debug` **通过**（含新 C++，二进制内可见符号） |
| 未证 | 真机"肉眼可见"取决于引擎子窗口 alpha；本环境无 GUI 回归手段 |
| 明确未做 | 自绘标题栏 / `WM_NCCALCSIZE`（会破坏窗口按钮、Snap 布局与最大化动画，无法回归） |

### 3. 共享 `SongRow`

- 组件：`lib/core/widgets/song_row.dart`（序号 / 封面 / 标题 / 副标题 / 平台角标 / 区间附加行 /
  尾部动作 / 多选 / 当前曲高亮 / `leadingBadge` / `leadingCover`）。
- 迁移 14 页；队列的「正在播放」标记回到封面旁。
- 同步更新了 5 处按旧结构（`ListTile`）写的测试断言，均写明理由，断言强度未降
  （顺序、唯一高亮、标题存在性照旧）。
- 单测：`test/song_row_test.dart`（4）。

### 门禁

| 项 | 结果 |
|---|---|
| `flutter analyze --no-pub` | No issues found! |
| `flutter test --no-pub -j 1` | **2195 passed / 11 skipped / 0 failed** |
| i18n | 1472 / 基线 1496，含中文文件数 121 |
| Windows | `flutter build windows --debug` 通过 |

### 剩余（都需要真机/人工确认，或超出本轮授权）

1. **Mica 可见性**：Win11 22H2+ 真机看深浅主题、最大化/还原/Snap 半屏、托盘切主题各一次。
   若"只是变灰变暗"，回退是两行开关（去掉 extend 调用 / 把 visible 判定退回 applied）。
2. **移动端手感**：搜索结果行高 +16 dp、封面 48→44；歌单详情拖拽把手移到行尾；榜单行多一行专辑名。
3. **>2.0 倍字号**：胶囊高度 clamp 在 2.0，标签继续放大会有 1 px 级溢出（历史取舍）。

---

## R.7 双风格重构执行（2026-12-11 起）

### 备份（可回退）
- git tag `pre-redesign-2026-12-11`（c0b2887）
- `backup/mconnect-repo-2026-12-11.bundle`（完整历史，已验证）
- `backup/mconnect-source-2026-12-11-pre-redesign.tar.gz`（40 MB / 950 文件）

### 已完成批次

| 批次 | 内容 |
|---|---|
| R0 | 入口清单测试（33 路由/4 底栏/播放页 6 动作/桌面 10 入口）；转场契约（不淡入、reduceMotion 不位移） |
| R1 | `DesignStyle{flat, glass}` + 旧 `UiStyle` 别名 + 旧键迁移 + 按平台分存；`DesignTokens` ThemeExtension（flat 值=改动前）；两端设置「界面风格」+ 预览卡（96×64、200ms 交叉淡化、不占玻璃预算） |
| R2-a | 12 个 `App*` 组件（Surface/Button/Chip/Badge/Menu/Dialog/Sheet/SearchField/Slider/Switch/Skeleton/EmptyState/Notice），视觉 44 / 命中 48 |
| R2-b | `GlassSurface`：预算 2、无 shader/减少动画/扁平自动降级、RepaintBoundary；导航胶囊（不自带 blur，避免双层）、迷你胶囊、播放页门控 |
| R4-a | `MotionScheme`：flat 240/180ms、glass 320/220ms + 0.98 settle；路由接入；首页 tab 切换按风格取时长与深度 |

### 期间修掉的真实缺陷
1. `GlassSurface` 在 `initState` 读 InheritedWidget → 每次挂载都抛断言（已移到 didChangeDependencies）。
2. 导航胶囊叠加两层 backdrop（`GlassTabBar` 自身已有一层）→ 胶囊不占预算，首页总量仍为 2。
3. 扁平风格一度完全吞掉用户自定义背景 → 改为「模糊壁纸副本 + 88% surface 遮罩」，只去掉 shader。

### 剩余
- R2-c/d：播放页/队列/弹层、桌面外壳、8 个内容页接入（进行中）。
- R3：外壳重构收尾（桌面命令面板、密度、面板停靠）。
- R5/R6：Android 预测返回/单手/触觉；Windows 右键全覆盖/多选/拖放/窗口记忆。
- R7：矩阵测试、对比度、真机目视与发版。

---

## R.8 双风格重构收尾（v1.7.2）

### 完成批次
| 批次 | 内容 |
|---|---|
| R3 | Ctrl+K 命令面板（15 条命令，↑↓/Enter/Esc）、三档界面密度、面板宽度拖拽与记忆、桌面设置密度卡 |
| R5 | 触觉反馈（播放/切歌/喜欢/tab）、重按当前 tab 回顶（搜索/发现）、预测返回属性、下滑关闭不拦截 |
| R6 | 队列/本地音乐/下载行右键菜单；队列 Ctrl/Shift 多选 + 批量移除 |
| R7 | 矩阵测试（2 风格 × 8 页）、命令面板、密度、WCAG 对比度；修复命令面板 Esc（skip 用例转绿） |

### 期间修复
1. `desktop_density_test` 在 widget test 里初始化 Hive → 真实 I/O 落在 fake clock 上，**挂死 10 分钟**而不是失败。改为只内存 notifier + 纯 `test` 做持久化；notifier 在 box 未打开时跳过写入。
2. 命令面板 Esc 无效（焦点在 TextField，route 级 dismiss 收不到）→ 在 `CallbackShortcuts` 里显式绑定 Esc。
3. `AppScrollbar` 增加可选 `controller`（搜索页需要与 tab 回顶共用同一个 controller；默认行为不变）。

### 已知边界
- 页面级玻璃只做半透明 + 描边，**不采样背景**；真实 backdrop 预算由外壳（导航胶囊/迷你播放器/播放页）持有（矩阵测试有正控证明预算生效）。
- 长按菜单的触感尚未接（入口在共享 `showSongActionsMenu`，下一轮一行补）。
- 队列批量移除沿用 `removeFromQueue` 的既有语义（同名歌曲全部移除）。
- 矩阵测试覆盖 320/360/800×600 等宽度；未做像素级 golden。

### 产物
`dist/1.7.2/`：Setup exe、便携 zip、arm64/armeabi-v7a/x86_64 APK、Android 合集 zip、SHA256SUMS.txt。
