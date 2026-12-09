# 闪退根因与修复：Flutter 引擎的无障碍桥（2026-12-07）

> 结论：崩溃**不是**我们自己的代码，也不是之前的歌词诊断代码，而是 **Flutter Windows 引擎的无障碍（UI Automation）桥**在构建 AX 树时解引用了失效节点。窗口只要被任何 UIA 客户端查询（点击、悬停、读屏、某些系统工具）就会触发。已在 `FlutterWindow::MessageHandler` 里对 UIA 根对象请求直接回应“没有对象”，从根上阻止 AX 桥被创建。

## 一、证据链

### 1. 崩溃转储（%LOCALAPPDATA%\CrashDumps）

```
EXC 0xc0000005  params ['0x0', '0x4800000000']    # 读一个 0x48<<32 的无效指针
FAULT MODULE: flutter_windows.dll +0x3c16a
```

多次崩溃（12:53 / 17:24 / 17:25 / 17:30 / 17:31 / 17:44 / 17:51）**偏移完全一致**。

### 2. 用 llvm-symbolizer + 引擎自带的 flutter_windows.dll.pdb 符号化

```
ui::AXNode::id
  flutter/third_party/accessibility/ax/ax_node.h:110
flutter::AccessibilityBridge::CreateRemoveReparentedNodesUpdate(void)
  flutter/shell/platform/common/accessibility_bridge.cc:229
```

### 3. 确定性复现（红）

用 PowerShell 走真正的 UIA 客户端协议枚举窗口：

```powershell
$root = [System.Windows.Automation.AutomationElement]::FromHandle($p.MainWindowHandle)
$root.FindAll([System.Windows.Automation.TreeScope]::Descendants, $trueCondition)
```

结果：`alive=False`，CrashDumps 立刻 +2，偏移仍是 `flutter_windows.dll+0x3c16a`。
这也解释了体感：**一点窗口就闪退** —— 点击会让系统/工具对该窗口发起 UIA 查询。

## 二、修复

`windows/runner/flutter_window.cpp` 在消息分发最前面拦截 `WM_GETOBJECT`：

```cpp
if (message == WM_GETOBJECT && !AccessibilityBridgeAllowed()) {
  const LONG object_id = static_cast<LONG>(lparam);
  constexpr LONG kUiaRootObjectId = -25;
  if (object_id == OBJID_CLIENT || object_id == kUiaRootObjectId) {
    return 0;   // 告诉 UIA：本窗口没有客户端对象
  }
}
```

- 引擎因此永远不会创建 AX 桥，缺陷路径不会被走到；
- `OBJID_WINDOW` 等标准窗口无障碍仍然交给 `DefWindowProc`；
- 想恢复读屏：设环境变量 `MCONNECT_ENABLE_A11Y=1`（等引擎修好再默认放开）。

## 三、验证（绿）

同一条脚本：启动 → UIA 枚举 → 连续 3 次移动/缩放 → 真实鼠标点击窗口中心 → 再等 8 秒：

```
uia root=Mconnect / child=ControlType.Pane / descendants=1
alive=True newDumps=0
```

## 四、为什么之前几轮没找到

- 崩溃点全程在引擎内部（`flutter_windows.dll`），我们自己的栈帧只在最外层；
- 引擎偏移需要 PDB 符号化才有意义，之前只看到 `flutter_windows.dll+0x3c16a`；
- 触发条件是“有 UIA 客户端查询窗口”，早先的自动化只做了 `MoveWindow`/`PostMessage`，不走真正的 UIA 协议，因此复现不出来；换成 `AutomationElement::FromHandle` 后一次必崩。
## 五、补记（18:20）：只挡顶层窗口不够，0xc000041d 是走视图子窗口进来的

第一次守卫只拦了顶层窗口的 `WM_GETOBJECT`，用户 18:12 仍然崩，转储异常码变成
`0xc000041d`（STATUS_FATAL_USER_CALLBACK_EXCEPTION，即**窗口回调里抛出的异常**），
偏移还是 `flutter_windows.dll+0x3c16a`。说明 UIA 的查询是问到**引擎的视图窗口/回调**上。

补法：`Win32Window::SetChildContent()` 里给引擎创建的子窗口再挂一层
`GWLP_WNDPROC` 守卫（`SuppressFlutterViewAccessibility`，实现在 `utils.cpp`），
同样对 `OBJID_CLIENT`(-4) 与 UIA 根对象(-25) 回 0，其余消息原样转给原窗口过程。

验证（8 轮，每轮：UIA 枚举 → 缩到 640x360 → 放大到 1280x720 → 真实鼠标点击窗口中心）：

```
fails=0/8  newDumps=0
```

## 六、关于“点一下窗口就自己从 360p 放大到 720p”

这是**窗口状态恢复**在第一次激活时把上次保存的尺寸/位置应用上（`window_state_store`），
不是 DPI 虚拟化（manifest 已经是 PerMonitorV2）。崩溃修掉之后它只会“变大一次”，不会再杀进程；
若你希望它不要跳，我可以把恢复时机提前到首帧之前，或干脆关掉“记住窗口位置”。
