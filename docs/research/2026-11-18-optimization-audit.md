# Mconnect 代码库优化点全量审计（只读）

> 文档路径：`docs/research/2026-11-18-optimization-audit.md`
> 负责人：audit-optimizer（task-1）　撰写日期：**2026-11-18**
> 仓库：`<repo>`　HEAD = `e830359`（最后一次提交 2026-11-15）

## 0. 调研档案（先说清口径，免得后面被误读）

| 项 | 值 |
|---|---|
| 调研方式 | **纯只读静态审计**（读代码 + grep + lcov 统计）。本轮**没有**运行 App，没有跑 `flutter build` / `flutter pub get` / `flutter analyze` / `flutter test`，没有改动 `lib/`、`test/`、`pubspec.yaml`、`android/`、`windows/`、`CHANGELOG.md`、`PROJECT.md`、`AGENTS.md` |
| 运行时环境 | 本机 Windows，MSYS bash（`win_bash` 持久 shell，`<repo>/...`）+ `C:/Python314/python.exe`；**无 GUI 运行时数据**（没有真实帧耗时、没有启动耗时秒表） |
| 覆盖数据来源 | 仓库内已有的 `coverage/lcov.info`，生成时间 **2026-11-15 16:35**（不是本日重跑）。口径 = lcov 可执行行（LF/DA），**不含**注释与空行 |
| 覆盖率分母 | 262 个文件被插桩，34,439 可执行行，命中 21,808 行 → **全仓 63.32%** |
| 规模 | `lib/` 271 个 `.dart`，**93,505 行**；`test/` 180 个文件 |
| 工具异常说明 | 并发场景下 `ops_bash` 会有执行器失败；本报告所有命令均通过 `win_bash` 跑通。脚本落在 `tool/probe/audit/`（`lcov_summary.py`、`catch_scan.py`、`silent_catch_platform.py`） |

先给一句总判断：**这个代码库不是"待优化"状态，而是"已经被优化过多轮"的状态。** `main.dart` 的并行启动、`platform_http.dart` 的幂等重试、`player_provider` 的 A-2 硬化、94 处 `select`、drift 的 4 个显式索引、`CapsuleProgressInterpolation` 的插值——这些在同类项目里通常正是审计报告的"主要发现"，而在这里它们已经是既成事实（代码注释里写明了上一轮踩的坑）。所以本报告只写**仍然真实存在**的问题，凡是"看起来能优化但已被有意解决"的都进第 4 节「不建议动」。

---

## 1. 结论摘要（按 收益/成本 排序）

**P0 = 0 项。** 本轮没有找到"会崩/会丢数据/会卡死"的现存缺陷；上一轮已把这类问题清空（`docs/mconnect-improvement-plan.md` 阶段 R 及 v1.5-W0 记录在案）。

| # | 优先级 | 问题一句话 | 证据 | 收益 | 成本 | 风险 |
|---|---|---|---|---|---|---|
| 1 | **P1** | Windows 桌面端 8 个页面/组件在 `test/` 里**零引用**，lcov 覆盖 0.0%–1.0% | 见 §2.1 | 桌面端是 v1.6 起的一等目标，却几乎没有回归网 | 中（要新建 5–8 个 widget 测试） | 低 |
| 2 | **P1** | 桌面播放栏双击"打开播放页"会**堆叠** `/player`（`/player` 上再按一次 = 再压一层），移动端 mini player 早已有守卫 | 见 §2.2 | 修掉"桌面端点返回没反应"这类用户可感知的疑 bug | 低（抽一个共享 helper，改 4 处调用） | 低 |
| 3 | **P1** | 43 处错误 toast **没有重试入口**，全仓只有 `app.dart:107` 带 `SnackBarAction` | 见 §2.3 | 播放/下载/写入失败后用户不必再摸索一遍原操作 | 低（`showErrorSnackBar` 已支持 `action` 参数） | 低 |
| 4 | **P1** | **没有全局网络状态感知**：`connectivity_plus` 只接在下载链路，断网时搜索/首页/播放只弹一次性 toast，恢复网络后不会自动补 | 见 §2.4 | 移动端弱网/地铁场景体感提升明显 | 中（新增 `networkStatusProvider` + 3 个消费点） | 中（要防重连风暴，见 §2.4 改法） |
| 5 | **P2** | `just_audio_windows` 在 Windows 构建里**被注册但从不使用**（容易让人以为有两条播放链路在打架） | 见 §2.5 | 少一个原生插件加载 + 消掉"双引擎"误解 | 低（删 1 行依赖 + `flutter pub get`） | 中（先确认无隐性依赖） |
| 6 | **P2** | `_parseCookieMap` 两份实现**语义不一致**：QQ 剔除 `Path/Domain/Expires/...`，网易不剔除 | 见 §2.6 | 防"用户粘贴带属性段的 Cookie → 被永久写进请求头" | 低（抽 `core/network/cookie_utils.dart`，取 QQ 语义） | 低 |
| 7 | **P2** | 网易登录 2 处 `error: e.toString()`，绕过全仓 42 处都在用的 `apiExceptionOf` | 见 §2.7 | 登录失败文案统一、可区分"网络" vs "账号" | 低（2 行） | 低 |
| 8 | **P2** | 启动链仍有 3 个可并行的串行点（`installBundledCaBundle` 与 Hive、`WidgetBridge.initialize`、`BackgroundAudioInitializer` 都在 `runApp` 前 `await`） | 见 §2.8 | 冷启动首帧提前（数量级：百 ms 级，未实测） | 中 | 中（顺序敏感，注释写明"diagnostics 先于 Hive 会挂"，必须保留次序约束） |
| 9 | **P2** | 歌词页 250 ms 轮询去读一个**每秒才变**的 position（3/4 的 tick 是空转） | 见 §2.9 | 一次无风险的小清理 | 极低 | 低 |
| 10 | **P2** | `settings_page.dart` 1759 行、单文件塞 3 个 `ListView`；lcov 71.6% 但改一处设置要滚 1700 行 | 见 §2.10 | 可维护性 | 中（纯移动拆 section） | 中（`i18n_budget_test`/`settings_a11y_test` 会锁行为） |

---

## 2. 逐条详述

### 2.1 【P1】Windows 桌面端 UI 是测试盲区（0.0%–1.0% 覆盖）

**证据 A（覆盖率，lcov 2026-11-15）**

| 文件 | 可执行行 | 命中 | 覆盖率 |
|---|---|---|---|
| `lib/core/desktop/desktop_player_bar.dart` | 191 | 0 | **0.0%** |
| `lib/core/desktop/desktop_song_table.dart` | 320 | 3 | **0.9%** |
| `lib/features/search/presentation/desktop/search_desktop_page.dart` | 316 | 1 | **0.3%** |
| `lib/features/download/presentation/desktop/downloads_desktop_page.dart` | 297 | 1 | **0.3%** |
| `lib/features/library/presentation/desktop/library_desktop_page.dart` | 279 | 1 | **0.4%** |
| `lib/features/local_music/presentation/desktop/local_music_desktop_page.dart` | 261 | 1 | **0.4%** |
| `lib/features/player/presentation/desktop/player_desktop_page.dart` | 286 | 2 | **0.7%** |
| `lib/core/desktop/desktop_now_playing_panel.dart` | 208 | 2 | **1.0%** |
| `lib/features/smart_playlists/presentation/desktop/smart_playlists_desktop_page.dart` | 160 | 1 | **0.6%** |

**证据 B（grep：`test/` 里根本没有引用这些类）**

```
PlayerDesktopPage       tests: (空)
DesktopPlayerBar        tests: (空)
DesktopSongTable        tests: (空)
SearchDesktopPage       tests: (空)
DownloadsDesktopPage    tests: (空)
LibraryDesktopPage      tests: (空)
LocalMusicDesktopPage   tests: (空)
DesktopNowPlayingPanel  tests: (空)
SettingsDesktopPage     tests: test/settings_desktop_page_test.dart   <- 唯一有测试的桌面页
```

对比移动端：`search_screen_test.dart`、`download_page_test.dart`、`local_music_page_test.dart`、`library_*`、`player_provider_test.dart` 都在。说明"移动端有测试、桌面端没有"不是历史随机结果，而是**桌面端从 v1.6 加进来时没有补测**。

**为什么是问题**：v1.6/v1.6.1 的桌面端改动（黑屏定尺、紧凑侧边栏、页面转场）都是"必须实测才发现"的视觉问题；这些文件 0–1% 覆盖意味着任何重构（哪怕只是把 `Column` 换顺序）都没有回归网。`AGENTS.md` §4 那条"路由/背景/底栏改动必须红→绿验证"的教训，在桌面端目前**连能红的测试都不存在**。

**具体改法（diff 级）**
1. 先建 3 个最小冒烟测试（不必覆盖全部，先让文件"被 pump 过"）：
   - `test/desktop_player_bar_smoke_test.dart`：`pumpWidget(ProviderScope(overrides:[playerProvider.overrideWith(...)], child: const MaterialApp(home: Scaffold(bottomNavigationBar: DesktopPlayerBar()))))`，断言 song==null 时不渲染、有 song 时显示歌名与时長。
   - `test/desktop_song_table_test.dart`：100 条假数据 → 断言首行存在、滚动 300px 后第 30 行存在（验证 `ListView.builder` 真的是懒的）。
   - `test/player_desktop_page_test.dart`：只验"打开队列按钮 → push('/queue')"这一条（配合 §2.2 的守卫）。
2. 可选 meta 测试：扫描 `lib/**/desktop/*.dart`，要求每个文件至少被一个测试 import —— 防止下次再加桌面页又漏。

**收益**：桌面端 9 个文件从"零回归"变成"至少能发现崩溃/空数据/懒加载退化"。
**风险**：低。唯一坑是桌面页大量依赖 `DesktopShellPolicy`/`PlatformUtils.isWindows` 的平台判断，测试里需要 override（参考 `test/desktop_window_source_test.dart` 的做法）。

---

### 2.2 【P1】桌面播放栏缺"防重复 push"，会堆叠 `/player`

**证据**：移动端 mini player 有一段写得很清楚的守卫（`lib/features/player/presentation/widgets/mini_player_bar.dart:45-77`）：

```dart
// context.push only moves the router on the next frame, so without this a
// burst of taps stacked N full-screen players ... the "phone froze and had to
// be restarted" report.
if (_pushInFlight) return;
if (GoRouterState.of(context).uri.path == playerRoutePath) return;
```

而桌面端同一个动作是**裸 push**，共 4 处：

```
lib/core/desktop/desktop_player_bar.dart:219         context.push('/player');   // 窄窗口时"歌词"按钮
lib/core/desktop/desktop_player_bar.dart:247-249     void _openPlayer(BuildContext context) { context.push('/player'); }
lib/core/desktop/desktop_player_bar.dart:406         context.push('/player');
lib/core/desktop/desktop_now_playing_panel.dart:335  context.push('/player');
```

**为什么是问题**：桌面端 `/player` 是压在 `DesktopShell` 之上的整页路由。连点两次 → 路由栈 `/ -> /player -> /player`；用户按返回什么都没变（还是 /player），第二次按才回到壳层。移动端踩过的"点两下要按两次返回"在桌面端**原样复现**，只是没人报（桌面端用户少、且不容易连点）。`desktop_player_bar.dart:248` 的 `_openPlayer` 连 `GoRouterState` 判断都没有，从 `/player` 内部再点也照压。

**具体改法**
1. 新建 `lib/core/router/player_route.dart`（或放进现有 router 旁边的 helper）：
```dart
void pushPlayerOnce(BuildContext context) {
  final here = GoRouterState.of(context).uri;
  if (here.path == playerRoutePath) return;                  // 已在播放页
  context.push(Uri(path: playerRoutePath,
      queryParameters: {'from': here.toString()}).toString());
}
```
   （"in-flight" 标志在无 State 的按钮回调里不好放；桌面端双击间隔 > 1 帧的概率低，先做**路径判断**即可覆盖绝大多数场景。要彻底就把 4 处改成一个小 `StatefulWidget` 包装。）
2. 把 4 处 `context.push('/player')` 换成 `pushPlayerOnce(context)`；`mini_player_bar.dart` 也改用它（保留它自己的 `_pushInFlight`）。
3. 红→绿：先写 `test/open_player_route_test.dart`，在 `/player` 下点按钮断言 `router.routerDelegate.currentConfiguration.uri.path` 不新增一层（改前应当失败）。

**收益**：桌面端"返回键无效"的疑 bug 消失；顺带统一 4 处导航语义。
**风险**：低。注意 `GoRouterState.of(context)` 在 shell 之外的 widget 里可能拿不到（会在测试里立刻暴露）。

---

### 2.3 【P1】43 处错误提示没有"重试"按钮

**证据**：`lib/core/utils/snackbar_helper.dart:19-23` 已经**为 action 留好了口子**：

```dart
void showErrorSnackBar(BuildContext context, String message,
    {Duration? duration, SnackBarAction? action}) { ... }
```

全仓 `showErrorSnackBar(` 调用 **43 处**，但 `SnackBarAction` 真正被使用的只有 **1 处**——会话过期提示（`lib/app.dart:107`）。

典型无恢复路径的调用点：
```
lib/features/player/presentation/widgets/mini_player_bar.dart:94    showErrorSnackBar(context, error);   // 播放失败：只有一句话
lib/features/player/presentation/screens/player_screen.dart:168      showErrorSnackBar(context, error);
lib/features/player/presentation/desktop/player_desktop_page.dart:54 showErrorSnackBar(context, error);
lib/features/search/presentation/screens/search_screen.dart:858      showErrorSnackBar(context, '收藏失败');
```

**为什么是问题**：播放失败在 `player_provider` 里**有自动失败链**（降档 → 跳曲），但"降档+跳曲都失败"这一档会退化成一条 toast；用户此刻**没有任何按钮**能重试当前歌曲，只能自己去队列里找回来再点一次。页面级 `AsyncStateView(onRetry:)` 已经做对了（`toplists_page.dart:106`、`listening_stats_page.dart:39`、`search_screen.dart:394`），**动作级没跟上**。

**具体改法**（不要 43 处全上，会吵；只点 3 个高价值处）
1. `mini_player_bar.dart:94` → `action: SnackBarAction(label: '重试', onPressed: () => ref.read(playerProvider.notifier).<重播当前曲目>())`（方法名以 notifier 现有 API 为准）。
2. 下载失败对应 UI → 重试该任务。
3. `player_screen.dart:722`（加歌单失败）→ 重试写入。
4. 在 `snackbar_helper.dart` 的 doc 上补一句约定："动作级失败必须带 action，页面级失败用 AsyncStateView.onRetry"。

**收益**：减少"点了没反应"的困惑，把已有的自动恢复能力**暴露**给用户。
**风险**：低。注意 `maybeOf(context)` 在长生命周期回调里 context 可能已失效（helper 已用 `maybeOf` 兜住）。

---

### 2.4 【P1】没有全局网络状态/断网恢复

**证据**：`connectivity_plus` 只出现在下载链路：

```
lib/features/download/presentation/providers/download_provider.dart:5     import 'package:connectivity_plus/connectivity_plus.dart';
lib/features/download/presentation/providers/download_provider.dart:817   Connectivity().onConnectivityChanged
lib/features/download/data/download_scheduler.dart:4                      import 'package:connectivity_plus/...'
```

搜索/首页/榜单/播放**没有任何一处**订阅网络变化。它们的失败处理是"抛 `ApiException` → 页面 `AsyncStateView` 显示错误 + 重试按钮"（这部分是好的），但：
- 断网瞬间正在播的歌会走 `_failureChainSkips` 的**跳曲**链路（`player_provider.dart`，最多连跳 `_maxFailureChainSkips` 首），用户看到的是"自己跳到别的歌去了"而不是"网络断了"；
- 网络恢复后页面**不会自动重取**（`toplistsCache` 之类缓存仍显示旧数据），必须手动下拉/点重试。

**为什么是问题**：这是移动端最常见的真实场景（地铁、电梯、切 WiFi/4G）。当前实现把"网络断"与"平台抽风"混为一谈。

**具体改法（diff 级）**
1. 新增 `lib/core/network/connectivity_provider.dart`：
```dart
final networkStatusProvider = StreamProvider<bool>((ref) async* {
  final c = Connectivity();
  yield _online(await c.checkConnectivity());
  yield* c.onConnectivityChanged
      .map(_online)
      .distinct();          // 关键：distinct，避免重复触发重连风暴
});
```
2. `app.dart` shell 层 `ref.listen(networkStatusProvider)`：转 false → 一次性 `showInfoSnackBar('网络已断开，正在使用已缓存内容')`；转 true → 只 invalidate**白名单**里的 provider（榜单/推荐），不要全量。
3. `player_provider` 失败链加前置判断：离线时**不跳曲**，直接 `error = '网络已断开'`（需要注入 `bool Function() isOnline`，与现有 `_isOfflineModeEnabled` 同一注入风格）。

**收益**：断网体感从"莫名其妙跳歌"变成"明确告知 + 恢复即补"。
**风险**：**中**。必须 `distinct` + 至少 1 s 防抖，否则 Android 在 WiFi/4G 切换时会连续吐事件，把首页 Provider 打成请求风暴——这正是 `download_provider.dart:812-825` 那段"只在有积压时才订阅"的注释在防的东西，照抄它的思路。

---

### 2.5 【P2】`just_audio_windows` 在 Windows 上是死重量

**证据**
- 依赖：`pubspec.yaml:41` `just_audio_windows: ^0.2.3`
- 插件确实被注册：`windows/flutter/generated_plugin_registrant.cc:12,26-27`（`JustAudioWindowsPluginRegisterWithRegistrar`）、`windows/flutter/generated_plugins.cmake:9`
- 但 Windows 的播放器工厂**只用 media_kit**：`player_provider.dart:60-71`
```dart
PlayerAudioController defaultPlayerAudioControllerFactory() {
  if (PlatformUtils.isAndroid) return AudioServicePlayerController.instance;
  if (PlatformUtils.isWindows) return MediaKitWindowsAudioController();
  return JustAudioController();          // <- 只在"非 Android 非 Windows"命中
}
```
- `lib/` 里没有任何 `just_audio_windows` 的 import（`grep -rn 'just_audio_windows' lib test` 只命中 pubspec）。

**为什么是问题**：不是性能炸弹（插件初始化是惰性的），但两个实际成本：① Windows 产物里多一个从未用到的原生插件 DLL + 注册回调；② **误导**——这正是审计任务里"Windows media_kit 与 Android just_audio 两条链路是否重复初始化"这个疑问的来源：实际不重复，但代码长相让人以为重复。

**具体改法（两档）**
- 保守档（推荐先做）：在 `pubspec.yaml:41` 上方加注释说明"Windows 播放固定走 media_kit；本依赖仅注册不参与播放"，并在 `player_provider.dart:68` 加一行同义注释。
- 激进档：从 pubspec 删 `just_audio_windows` → `flutter pub get` → `flutter build windows --release` → 真机验证播放与 SMTC。**必须**先确认没有任何路径在 Windows 上构造 `JustAudioController`（当前理论安全）。

**收益**：产物减重（未实测）+ 消歧义。**风险**：激进档中。

---

### 2.6 【P2】`_parseCookieMap` 两份实现，语义不一致

**证据**

`lib/platform/qq/qq_api.dart:72-94`（**剔除**属性段）：
```dart
if (const {'path','domain','expires','max-age','secure','httponly','samesite'}
    .contains(lowerName)) { continue; }
```

`lib/platform/netease/netease_api.dart:81-92`（**不剔除**）：
```dart
if (eqIndex > 0) {
  map[trimmed.substring(0, eqIndex)] = trimmed.substring(eqIndex + 1);   // Path=/ 也会进 map
}
```

**为什么是问题**：`NeteaseApi.setCookie()` 会走这份实现（`netease_api.dart:75-78`）。用户从浏览器/第三方工具粘贴一段**带属性段**的 Cookie（形如 `MUSIC_U=xxx; Path=/; Domain=.music.163.com; Expires=Wed, 21 Oct 2026 07:28:00 GMT`）时，`Path`/`Domain`/`Expires` 会被当成 cookie 键值**永久写进请求头**（`:78` 重新拼 `k=v; k=v`），而 `Expires` 的值带逗号与空格，后续 `_extractCookie` 的正则也会被污染。QQ 那边已经踩过并修了（`qq_api.dart:774-800` 的长注释 + `_mergeSetCookies`），网易这条路没跟上。

**具体改法**：抽 `lib/core/network/cookie_utils.dart`，把 QQ 的剔除逻辑做成唯一实现：
```dart
Map<String, String> parseCookieHeader(String raw) { ... }   // 复制 qq_api.dart:72-94
String buildCookieHeader(Map<String, String> m) { ... }
```
两处 `_parseCookieMap` 删除改 import；`qq_api.dart:801` 的 `mergeSetCookiesForTest` 保持不动（测试已锁）。

**收益**：修掉"用户粘新 Cookie 反而坏掉"的隐患，顺手消 20 行重复。
**风险**：低。改前 grep 一遍 9 个 `_parseCookieMap` 调用点，确认没人依赖"map 里有 Path"。

---

### 2.7 【P2】网易登录失败把 `DioException.toString()` 直接给用户

**证据**（`lib/platform/netease/netease_platform.dart`）
```dart
139:  return LoginResult(success: false, error: e.toString());   // sendPhoneCode
158:  return LoginResult(success: false, error: e.toString());   // loginByPhone
```
而同一文件里 11 处 `on Object catch (e)` 都走 `apiExceptionOf(e)`（如 `:752/:766/:773`），全仓 `apiExceptionOf` 用了 **42 次**。

**为什么是问题**：`PlatformErrorInterceptor` 已把 `DioException` 翻译成 `ApiException`（`core/network/platform_http.dart:153-196`，含中文文案）。`e.toString()` 拿到的是 `DioException [connection error]: ...` 这种带包装前缀的串，既丢 typed code，也可能把 URI 带到 UI。

**具体改法**（各 1 行）
```dart
} on Object catch (e) {
  return LoginResult(success: false, error: apiExceptionOf(e).message);
}
```
**收益**：登录失败文案与全站一致。**风险**：低（`login_*_test.dart` 若断言旧串需同步改，属预期内更新）。

---

### 2.8 【P2】启动链还有 3 个串行点（`runApp` 之前 await 了什么）

**证据**（`lib/main.dart`，行号为实测 `cat -n`）
```
107  await installBundledCaBundle();                      // (1) 磁盘/资源 + SecurityContext
112  PaintingBinding.instance.imageCache.maximumSizeBytes = ...
124  await _openSettingsBox();                             // (2) Hive.init + openBox
125  await Future.wait([_prewarmGlassWidgets(), diagnostics.initialize()]);   // (3) 已并行（注释写了理由）
142  diagnostics.startUiHeartbeat();
146  await BackgroundAudioInitializer.initialize(diagnostics: diagnostics);   // (4) 仅 Android
157  final onZoneError = installCrashHandling(...)
182  PlatformRegistry.register(NeteasePlatform());         // (5) 三个适配器全部 eager 构造（含 3 个 Dio + 随机 cookie）
183  PlatformRegistry.register(QqPlatform());
184  PlatformRegistry.register(KugouPlatform());
195  await WidgetBridge.initialize(...);                   // (6) 平台通道往返
200  _appStarted = true; runApp(...)
```

**为什么是问题**：(1) 与 (2) 完全无关却串行；(4)(6) 都在首帧前做**平台通道往返**（`audio_service` 的 MediaSession 绑定、`home_widget` 初始化），而两者都不是"第一帧必须知道"的东西。`main.dart:117-123` 的注释已经明确写了 (3) 为什么能并行、为什么 Hive 必须先于 diagnostics——说明作者清楚顺序约束，只是 (1)(2) 和 (4)(6) 还没收。

**具体改法**
1. `107` 与 `124` 并行：`await Future.wait([installBundledCaBundle(), _openSettingsBox()]);`（前者只碰 `SecurityContext`，不碰 Hive）。
2. `146`/`195` 移到 `runApp` 之后：
```dart
runApp(...);
unawaited(BackgroundAudioInitializer.initialize(diagnostics: diagnostics));
unawaited(WidgetBridge.initialize(onError: ...));
```
   代价：首帧后极短时间内点播放/小部件回调可能未就绪——靠 `PlayerNotifier` 已有的 `_audioOperationTimeout` 与 `WidgetBridge` 的"失败也不影响启动"语义兜底（`main.dart:186-198`）。

**收益**：首帧提前（未实测，量级 100–300 ms）。**风险**：**中**——顺序敏感区，需 Windows + Android 各冷启动 5 次验证"播放按钮第一下有效""小部件不空白"。**不建议进 v1.6.x 补丁版，留给 v1.7 首包。**

---

### 2.9 【P2】歌词页 250 ms 轮询一个每秒才变的量

**证据**
- `player_provider.dart:650-655`：position 只在"整秒变化"时写进 state
```dart
final sec = pos.inSeconds;
if (sec != _lastPositionSecond) { _lastPositionSecond = sec; _setState(state.copyWith(position: pos)); ... }
```
- `lyrics_display.dart:70-85`：每 250 ms 轮询 `ref.read(playerProvider)`，**4 次里 3 次 `next == _position` 直接空转**
```dart
_positionTimer = Timer.periodic(const Duration(milliseconds: 250), (_) {
  final player = ref.read(playerProvider);
  if (next != _position) { setState(() => _position = next); }
```

**为什么是问题**：不大（空转 = 一次 `ref.read` + 一次比较），但它是"每秒变的值配 4 Hz 轮询"的错配，且这个 timer 还兼着 ticker 起停判断。

**具体改法**：改成 `ref.listen(playerProvider.select((s) => s.position), ...)`，ticker 起停挂到 `isPlaying` 的 listen 上；或最小改动 `250ms -> 500ms`。
**收益**：每屏每秒少 3 次空转。**风险**：低（`lyrics_progress_test.dart`/`lyrics_display_test.dart` 可能锁了 250 ms，要一起看）。

---

### 2.10 【P2】超长文件与"该不该拆"

实测 `find lib -name '*.dart' -exec wc -l {} +`（>1000 行）：

| 文件 | 行数 | 判断 |
|---|---|---|
| `lib/core/database/app_database.g.dart` | 9667 | 生成物，**不动** |
| `lib/features/player/presentation/providers/player_provider.dart` | 2267 | **已是 facade + 4 个 `part`**（health/fade/memory/notification，见 `:44-47` 与 `:600-612` 的 `_s` 解释），**不动** |
| `lib/core/database/app_database.dart` | 2247 | DAO + DDL + 迁移同处；schema 已 v4 冻结，改动风险最高，**不动** |
| `lib/features/settings/presentation/pages/settings_page.dart` | **1759** | 3 个 `ListView`（`:93/:126/:563`）内联十几段 section；**唯一"可拆且值得拆"** |
| `lib/platform/kugou/kugou_platform.dart` | 1677 | 见下 |
| `lib/platform/qq/qq_platform.dart` | 1673 | 见下 |
| `lib/l10n/app_localizations.dart` | 1652 | 生成物 |
| `lib/platform/qq/qq_api.dart` | 1441 | 见下 |
| `lib/features/download/presentation/providers/download_provider.dart` | 1189 | 队列/调度/断点混在一个 Notifier，**中期候选** |
| `lib/platform/netease/netease_platform.dart` | 1178 | 见下 |
| `lib/platform/kugou/kugou_api.dart` | 1164 | 见下 |

**为什么"三平台适配器不要为拆而拆"**：它们各自实现同一个 `MusicPlatform` 接口的 30+ 方法，拆开后每个方法都要跨文件追上下文；真正该做的是**把重复的横切逻辑抽出来**（Cookie 见 §2.6；错误翻译已在 `platform_http.dart`；`_asMap` 这类小工具还有 20 处调用可抽到 `core/network/json_utils.dart`）。这是"抽公共"而不是"拆文件"。

`settings_page.dart` 改法：把 `:93`（账号）、`:126`（播放/外观）、`:563`（诊断）分别移到 `lib/features/settings/presentation/widgets/sections/*_section.dart`，页面只做 `ListView(children: [AccountsSection(), ...])`。**必须**保 `test/settings_page_test.dart` 与 `test/i18n_budget_test.dart` 的断言不动（按文本查找，纯移动不会红）。

---

## 3. 五个维度逐条体检（含"这块没问题"）

### 3.1 性能

| 检查项 | 结论 | 证据 |
|---|---|---|
| Riverpod 重建范围 | **良好**。`ref.watch` 203、`ref.read` 294、`select` **94**；整 provider 全量 `watch(playerProvider)` 只有 2 处（`playback_options_sheet.dart:36`、`queue_page.dart:29`，都需要整份队列，合理） | grep 计数 |
| `MediaQuery.of` 滥用 | **没问题**，全仓仅 1 处 | `grep -rn 'MediaQuery.of(context)' lib \| wc -l` = 1 |
| 列表懒加载 | **基本没问题**。`ListView.builder` 29 处；21 处 `ListView(` 全是设置/统计这类**定长**页面（`settings_page.dart:93/126/563`、`backup_page.dart:35`…）；`GridView.builder` 2 处（`library_desktop_page.dart:299`、`discovery_screen.dart:253`）；`desktop_song_table.dart:645` 也是 `ListView.builder` | grep 计数 |
| `itemExtent` | **0 处，且不建议加**：全部列表是变高条目（歌名/副标题/徽标），强加会截断文字。只有 `desktop_song_table` 这种固定行高表格适合 `prototypeItem` | `grep -rn 'itemExtent' lib` = 0 |
| 图片缓存 | **良好**：`CachedNetworkImage` 18 处，`cacheWidth/memCacheWidth/maxWidthDiskCache` **28 处**（多数站点同时给磁盘与内存尺寸）；`Image.network` 仅 3 处 | grep 计数 |
| 启动耗时 | 见 §2.8（3 个可并行点） | `main.dart:107-208` |
| Dio 连接池/超时/重试 | **没问题**：`createPlatformDio` 统一 connect/receive/send 15 s + `maxRetries=2` + 1 s/2 s 退避，且**只对 GET/HEAD 重试**（`IdempotentRetryGuard`）；三适配器全部走它（`netease_api.dart:16`、`qq_api.dart:24`、`kugou_api.dart:33`） | `platform_http.dart:75-146` |
| drift 索引 | **没问题，且是刻意设计**：4 组 `@TableIndex`（`listening_history.listened_at`、`play_events(song_id,platform)`、`play_events.started_at`、`scrobble_queue(status)`/`(service,event_id)`）；`TrackRatings` 注释明确"故意不建索引（rating 只有 5 个值，低选择性）"；`LocalTracks.path` 索引在 v4 **被有意删除**（path 已是主键，SQLite 自带隐式唯一索引） | `app_database.dart:49,202-203,363-364,112-125,312-340` |
| 歌词解析/滚动每帧重算 | **没问题**：逐字高亮用 `ValueNotifier<int>` 只重绘当前行 + `Ticker`；进度条用 `CapsuleProgressInterpolation` 单调时钟插值，暂停即停 ticker | `lyrics_display.dart:36-38,70-112`；`mini_player_bar.dart:358-420` |
| Windows media_kit 与 Android just_audio 是否重复初始化 | **不重复**：工厂按平台三分支（`player_provider.dart:60-71`）；`BackgroundAudioInitializer` 第一行 `if (!PlatformUtils.isAndroid) return;`（`background_audio_initializer.dart:9`） | 同左；死重量见 §2.5 |
| 首页被单个平台拖死 | **已解决**：`recommendations_provider.dart:106` 虽用 `Future.wait`，但每平台独立 `timeout(12s)` 且失败进 `errorsByPlatform`，部分成功照常渲染 | `recommendations_provider.dart:106-175` |

### 3.2 操作逻辑 / 交互

| 检查项 | 结论 |
|---|---|
| go_router 导航栈 | `push` 59 / `go` 14 / `pop` 4；**唯一真问题是 §2.2 的桌面 `/player` 无守卫**。tab 切换用 `context.go('/?tab=...')`（`app_router.dart:662`）而非 push，所以底栏不堆栈——对了 |
| 搜索到播放的步数 | 结果行**单击即播**，1 步；`search_screen.dart` / `search_desktop_page.dart` 两条实现一致。**没问题** |
| 播放队列可达性 | `/queue` 从播放页（`player_screen.dart:293`）与桌面播放页（`player_desktop_page.dart:90,629,654`）可达；桌面宽屏还有常驻面板。**没问题** |
| 错误提示的恢复路径 | 页面级**有**（`AsyncStateView(onRetry:)`）；动作级**没有**（§2.3） |
| 离线/网络切换 | 见 §2.4（只有下载链路感知网络）。**离线模式**（用户手动开）是完整的：`offlineMode` 注入 `player_provider`（`:2215-2221`），解析直链优先本地文件（`:956`） |
| 设置项分组 | 三个分区 = 账号 / 播放与外观 / 诊断，分组合理；问题是**文件太长**（§2.10） |

### 3.3 健壮性

| 检查项 | 结论 |
|---|---|
| 三平台异常吞掉 | 全仓 `catch` 413 处；`lib/platform/` 下 94 处是"≤6 行、不 rethrow"的短 catch。**抽检 4 处**（`netease_platform.dart:117`、`qq_platform.dart:596`、`kugou_platform.dart:399`、`netease_platform.dart:174`）全部有明确降级语义与注释。**这块基本健康**；要改的只有 §2.7 两处 `e.toString()` |
| 超时缺失 | **没有**：Dio 三方向 15 s；`recommendations` 12 s；`player_provider` 有 `_audioOperationTimeout/_audioDisposeTimeout/_qualitySwitchTimeout/_mutexWaitTimeout` 一整套；启动期 `_prewarmGlassWidgets`/`diagnostics.initialize` 都带 `.timeout(...)` |
| Cookie 过期处理 | **良好**：`PlatformErrorInterceptor` 把 401/403 翻成 `LoginExpiredException` 并**集中上报** `SessionExpiryReporter`（`platform_http.dart:20-37,181-185`）；UI 侧唯一 `SnackBarAction`（`app.dart:107`）恰好就在这里。已知限制写在 `platform_http.dart:64-69`（200 + body 业务码未识别），是**有意留的 scope** |
| 并发请求去重 | 有：请求代际（`_playRequestId/_qualityRequestId`、搜索聚合 generation）、`CancelToken`（`RequestCancelledException` 与网络错误分开，`platform_http.dart:223-228`）、`PlaybackErrorDeduper`（`player_provider.dart:175`） |
| 离线缓存失效策略 | `SourceMatchCaches.expiresAt`（签名直链短 TTL，过期即弃）+ 播放失败时 `_invalidateCrossSource` 主动作废（`player_provider.dart:390-395` 注释）。**做得比多数项目细** |

### 3.4 代码结构

| 检查项 | 结论 |
|---|---|
| 重复代码：三平台 api | 可抽两块：① Cookie 解析（§2.6，两份**语义已分叉**）；② JSON 小工具（`_asMap` 20 处调用）。其余（签名算法、加密、cookie 组装）三家协议本就不同，**不该抽** |
| 超长文件 | 见 §2.10 |
| 死代码 | 未做全量符号级分析（成本高；`flutter analyze` 的 `unused_element` 已覆盖私有符号，公开符号需 `dart_code_metrics`，本轮不引入）。已知"墓碑"：`api_client.dart` 在 `platform_http.dart:46` 注释里被标为 tombstone —— 若文件还在，确认零 import 后可删 |

### 3.5 测试

| 指标 | 值 |
|---|---|
| 测试文件数 | 180 |
| 全仓行覆盖 | **63.32%**（21,808 / 34,439，lcov 2026-11-15） |
| 播放核心 | `player_provider.dart` **82.5%**（813/986）—— 主力链路覆盖不错 |
| 播放器抽象 | `player_audio_controller.dart` **42.7%**（61/143）—— `JustAudioController` 分支基本没测（只在非 Android/Windows 兜底用，可接受） |
| Windows 播放 | `media_kit_windows_audio_controller.dart` **58.3%**（126/216） |
| 三平台解析 | netease_api 57.6% / qq_api 70.7% / kugou_api 56.8%；netease_platform 51.6% / qq_platform 69.7% / kugou_platform 77.9% |
| 路由 | `app_router.dart` **52.2%**（118/226） |
| **最大盲区** | **桌面端 UI 0.0%–1.0%，且 8 个类在 `test/` 里零引用**（§2.1） |

**结论**：这不是"没测试"的项目，而是"**移动端 + 播放核心覆盖良好，Windows 桌面 UI 与三平台登录/写入分支空白**"的项目。补测试优先级按"改动概率 × 出错代价"排：桌面端 UI > 三平台写操作（收藏/建歌单）> `JustAudioController`。

---

## 4. 【不建议动】清单（看起来能优化，实际有坑）

| # | 看起来能优化 | 为什么不建议动 |
|---|---|---|
| 1 | 把 `PlayerState.position` 改成"每帧更新"让歌词/进度条更顺 | 现方案**已解决且更优**：`CapsuleProgressInterpolation`（单调时钟插值，`mini_player_bar.dart:358-420`）+ `ValueNotifier<int>` + `Ticker`（`lyrics_display.dart:36-38`）。改成每帧写 state 会让**每个 watcher 每秒重建 60 次**（现在只有 select 了 position 的 2 个 widget 每秒 1 次）。这是本项目踩过的坑，注释原话："the defect this replaces is invisible to a frame-pumping test" |
| 2 | 把 203 处 `watch` 也全改成 `select` | 203 处里绝大多数 watch 的是**整页需要的数据**（一部歌单、一个设置对象）；再切细会把"改一个字段要改 3 个 provider 签名"的成本摊到全网。94/203 已是合理平衡点 |
| 3 | 给 `ListView` 加 `itemExtent` | 全仓 0 处是对的：所有条目变高，强加会截断文字/垂直错位。只有 `desktop_song_table` 适合 `prototypeItem` |
| 4 | 给 drift 加更多索引 | `TrackRatings`/`LocalTracks` 的"不建索引"是**有论证的决定**（`app_database.dart:112-125,312-340`）。且 `schemaVersion = 4` 时索引声明必须**三处同步**（注解 + `_v3IndexStatements` + 升级分支 DROP），注释 `app_database.dart:2183-2230` 明确写了"只改注解会让新装与升级的库结构分叉"——隐性成本极高 |
| 5 | 把 `Future.wait` 换成"先到先渲染"流式 | 推荐页已做 **per-platform 12 s timeout + 部分成功渲染**（`recommendations_provider.dart:106-150`）；再改流式会破坏"三平台一次性对齐排序"的产品语义，收益极小 |
| 6 | 给 `showErrorSnackBar` 加"后台默默重试 N 次" | 会与 `player_provider` 失败链（降档 → 跳曲 → 最多 `_maxFailureChainSkips` 首）**双重重试**，把错误变成"无限重试机器"——`player_provider.dart:418-427` 的注释正是在防这个。正确做法是**显式按钮**（§2.3） |
| 7 | 拆 `qq_platform`/`kugou_platform`/`netease_platform` | 三者实现同一接口的 30+ 方法，拆开后每方法都要跨文件追上下文；该抽的是 Cookie（§2.6）与 JSON 工具，不是文件 |
| 8 | 拆 `player_provider.dart`（2267 行） | **已经拆过**：facade + 4 个 `part`（`:44-47`）。再拆会让 `part` 间私有状态共享（`_s` getter 专为此存在，`:600-612`）变成跨文件耦合 |
| 9 | 动 `/player`、`/queue` 路由或 `AppRouteShell`/`DesktopShell`/背景层 | `AGENTS.md` §4：改路由/背景/底部布局相关文件，除全量测试外**必须红→绿验证**（先还原旧结构确认新断言会失败）；`docs/mconnect-improvement-plan.md` 阶段 M/O/Q 记着"反复吃过亏"。本报告只建议在**入口加守卫**（§2.2），不动 shell 结构 |
| 10 | 删 `api_client.dart`（tombstone） | 只在确认零 import 后再删；`platform_http.dart:46` 称其为 tombstone，但若仍有测试引用其导出符号，删了会红。先 `grep -rn "api_client" lib test` |
| 11 | 给 `Songs.platform` 加索引 | 主键是 `{id, platform}`，绝大多数查询是"按 id+platform 取一首"或"取全部喜欢"；加单列索引需 schema v5 + 三处同步（同 #4），且**无慢查询证据**支撑，不做 |

---

## 5. 附录：命令与脚本

脚本（只读，均在 `tool/probe/audit/`）：
- `lcov_summary.py` — 解析 `coverage/lcov.info`，输出全仓覆盖率、未覆盖行数 top-N、关键链路聚合
- `catch_scan.py` — 全仓 catch 块扫描（是否 rethrow / 有无日志 / 有无 UI 反馈）
- `silent_catch_platform.py` — `lib/platform/` 下"≤6 行且不 rethrow 不记日志"短 catch 清单

关键命令（`win_bash`，cwd = 仓库根）：
```bash
find lib -name '*.dart' -exec wc -l {} + | sort -rn | head -40   # 93505 行 / 271 文件
find test -name '*.dart' | wc -l                                 # 180

grep -rn 'ref\.watch(' lib --include='*.dart' | wc -l             # 203
grep -rn '\.select(' lib --include='*.dart' | wc -l               # 94
grep -rn 'watch(playerProvider)' lib --include='*.dart'          # 2

grep -rn 'ListView\.builder' lib | wc -l                          # 29
grep -rn 'itemExtent' lib | wc -l                                # 0
grep -rn 'cacheWidth\|memCacheWidth\|maxWidthDiskCache' lib | wc -l  # 28

grep -rn '_parseCookieMap' lib/platform --include='*.dart'       # qq:72 / netease:81 两份
grep -rn 'apiExceptionOf' lib --include='*.dart' | wc -l         # 42
grep -rn 'e\.toString()' lib/platform --include='*.dart'          # netease:139,158

grep -rn 'showErrorSnackBar(' lib | wc -l                        # 43
grep -rn 'SnackBarAction' lib --include='*.dart'                 # 仅 app.dart:107 真正使用
grep -rn 'context\.push(' lib | wc -l                              # 59

# 测试盲区：8 个桌面类在 test/ 里零引用
for w in PlayerDesktopPage DesktopPlayerBar DesktopSongTable SearchDesktopPage \
         DownloadsDesktopPage LibraryDesktopPage LocalMusicDesktopPage DesktopNowPlayingPanel; do
  echo "$w -> $(grep -rl "$w" test --include='*.dart')"
done

C:/Python314/python.exe tool/probe/audit/lcov_summary.py
```

### 已知未做（诚实声明）
1. **没有实测**启动耗时 / 帧耗时：本轮只读、未启动 App，§2.8 的"100–300 ms"是量级估计。
2. **没做全量死代码分析**（缺 `dart_code_metrics`，也不允许 `pub get`）。
3. **lcov 是 2026-11-15 的**，非本日重跑；HEAD `e830359` 与该时间吻合，漂移风险低。
4. 覆盖率只反映"测试跑到哪些行"，不反映断言质量——桌面那几个 0.x% 的文件可能被某个测试**加载**过（顶层常量执行）却从未 `pump`，所以另外用 grep 确认了"类名在 test/ 里零引用"。
