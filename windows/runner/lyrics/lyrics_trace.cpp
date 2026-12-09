#include "lyrics_trace.h"

#include <windows.h>

#include <cstdio>
#include <mutex>
#include <string>

namespace lyrics {
namespace {

// 只写文件、绝不调用引擎：用来观察"原生到底收到了什么、有没有起过渡"。
bool TraceEnabled() {
  static const bool enabled = [] {
    char buffer[MAX_PATH] = {};
    const DWORD length = GetEnvironmentVariableA("LOCALAPPDATA", buffer, MAX_PATH);
    if (length == 0 || length >= MAX_PATH) return false;
    const std::string path = std::string(buffer) +
                             "\\com.mconnect\\mconnect"
                             "\\lyrics-native-trace.on";
    return GetFileAttributesA(path.c_str()) != INVALID_FILE_ATTRIBUTES;
  }();
  return enabled;
}

std::string TracePath() {
  char buffer[MAX_PATH] = {};
  const DWORD length = GetEnvironmentVariableA("LOCALAPPDATA", buffer, MAX_PATH);
  if (length == 0 || length >= MAX_PATH) return std::string();
  return std::string(buffer) + "\\com.mconnect\\mconnect\\lyrics-native-trace.log";
}

}  // namespace

namespace {

// 渲染循环里插磁盘 IO 会直接吃掉帧时间：这里做每秒限流，
// 超出的行只记数量，下次窗口开始时补一条 [trace] dropped=N。
constexpr int kMaxLinesPerSecond = 120;
std::mutex g_mutex;
unsigned long long g_window_start = 0;
int g_lines = 0;
int g_dropped = 0;

bool AllowLine(unsigned long long now, int* dropped_to_report) {
  std::lock_guard<std::mutex> lock(g_mutex);
  if (now - g_window_start >= 1000) {
    *dropped_to_report = g_dropped;
    g_window_start = now;
    g_lines = 0;
    g_dropped = 0;
  }
  if (g_lines >= kMaxLinesPerSecond) {
    ++g_dropped;
    return false;
  }
  ++g_lines;
  return true;
}

}  // namespace

void TraceLine(const char* tag, const std::string& line) {
  if (!TraceEnabled()) return;
  int dropped = 0;
  if (!AllowLine(GetTickCount64(), &dropped)) {
    return;
  }
  if (dropped > 0) {
    const std::string path = TracePath();
    FILE* file = nullptr;
    if (!path.empty() && fopen_s(&file, path.c_str(), "a") == 0 &&
        file != nullptr) {
      std::fprintf(file, "[trace] dropped=%d\n", dropped);
      std::fclose(file);
    }
  }
  const std::string path = TracePath();
  if (path.empty()) return;
  FILE* file = nullptr;
  if (fopen_s(&file, path.c_str(), "a") != 0 || file == nullptr) return;
  std::fprintf(file, "[%s] %s\n", tag, line.c_str());
  std::fclose(file);
}

}  // namespace lyrics
