#ifndef RUNNER_UTILS_H_
#define RUNNER_UTILS_H_

#include <windows.h>

#include <string>
#include <vector>

void CreateAndAttachConsole();

std::string Utf8FromUtf16(const wchar_t* utf16_string);

std::vector<std::string> GetCommandLineArguments();

// Flutter 的 Windows 无障碍桥有个会让进程直接崩掉的缺陷：任何 UI Automation
// 客户端查询窗口时，引擎会构建 AX 树，并在
//   AccessibilityBridge::CreateRemoveReparentedNodesUpdate() -> ui::AXNode::id
// 里解引用失效节点（0xc0000005 / 0xc000041d，读 0x4800000000）。
//
// 默认关闭这条通路：顶层窗口和它里面那个 Flutter 视图窗口都会拦掉 UIA 的根
// 对象请求。想恢复读屏就设 MCONNECT_ENABLE_A11Y=1（等引擎修好再默认放开）。
bool AccessibilityBridgeAllowed();

// 给引擎创建的那个子窗口（Flutter 视图）挂上 WM_GETOBJECT 拦截。
// 顶层窗口的守卫在 FlutterWindow::MessageHandler 里，但 UIA 客户端枚举时会直接
// 问到子窗口——只挡顶层挡不住（17:5x 那次 0xc000041d 就是走子窗口进来的）。
void SuppressFlutterViewAccessibility(HWND view);

#endif  // RUNNER_UTILS_H_
