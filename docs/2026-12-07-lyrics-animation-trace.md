# 歌词动画"设置了没效果"的排查记录 + 闪退修复（2026-12-07）

## 0. 结论摘要

1. **闪退**：`0xc0000005`（读 0x4800000000）发生在 **flutter_windows.dll** 内，由上一轮为排查动画而加的
   **跨引擎诊断事件 + 启动自检** 触发。两者已全部移除；移除后连续运行 65 秒无崩溃、无新转储。
   保留下来的只有**纯文件写入**的轨迹（不与 Flutter 引擎交互）。
2. **动画链路本身是通的**（实测证据见下），"再改一遍 reduce_motion 默认值"这条路已经走完。

## 1. 闪退证据

`%LOCALAPPDATA%\CrashDumps\mconnect.exe.*.dmp`（12:53，两份）解析结果：

```
EXC 0xc0000005 at 0x7ffe7ecfc16a
params ['0x0', '0x4800000000']       # 读一个无效指针
FAULT MODULE: flutter_windows.dll off 0x3c16a
```

同一时刻 `lyrics-native-trace.log` 里正好是自检的样例行（"第一行：夜色渐浓"…），
说明崩溃发生在自检/事件回传期间。

**处置**：

| 改动 | 理由 |
|---|---|
| 删除 `Emit("lineTransition", …)`（浮窗与任务栏） | 唯一新增的**原生 → Flutter 引擎**调用 |
| 删除 `lyrics_self_test.dart` 与 `main.dart` 启动钩子 | 启动阶段创建窗口并高频推帧，是崩溃窗口期最可疑的执行体 |
| 保留 `lyrics_trace.{h,cpp}` | 只写文件、不碰引擎；marker 不存在时纯 no-op |

验证：新构建启动后 20 秒 / 65 秒两次检查均存活，`CrashDumps` 无新条目。

## 2. 动画：已排除的环节（实测）

用真实 Hive 设置（flipY / 420ms / overshoot / slideFromBottom / reduceMotion=false）驱动真实通道：

```
[floating.configure] transition=flipY duration=420 easing=overshoot window=slideFromBottom reduceMotion=false
[floating.frame] text_changed active=true transition=flipY duration=420 reduceMotion=false prev_utf8='第一行：夜色渐浓'
```

`active=true` ⇒ `LineAnimator::Start()` 的三道闸门全部通过，
"设置没送到 / 序列化漏键 / id 表不匹配 / reduce_motion 又变回 true" 全部排除。

## 3. 下一步（只差真实播放的一次抓取）

`lyrics-native-trace.on` 存在时，正常播放会写 `lyrics-native-trace.log`。判读：

- 有 `floating.frame … active=true` → 过渡已起，问题在观感/渲染；
- 有 `active=false` → 看同一行 `transition/duration/reduceMotion` 哪项是 0/none/true；
- 完全没有 `floating.frame` → 真实播放路径没把帧推到窗口（看是否 `enabled=false` 走了 `_hideAll`）。

## 4. 顺带确认的产品层事实

- 用户机器上 `floating_lyrics_settings.enabled = false`（悬浮窗当前是关的）；
- `taskbar_lyrics_settings` 从未落盘（任务栏设置没被保存过）；
- 行动画/窗口动画**按表面分开存**，而表面切换器在页面顶部、滚下去看不见 —— 两个分组标题已加「· 悬浮窗 / · 任务栏」后缀。
