#ifndef RUNNER_LYRICS_TRACE_H_
#define RUNNER_LYRICS_TRACE_H_

#include <string>

namespace lyrics {

/// 只在 %LOCALAPPDATA%\\com.mconnect\\mconnect\\lyrics-native-trace.on 存在时
/// 追加一行到 lyrics-native-trace.log。纯文件 IO，不接触 Flutter 引擎。
void TraceLine(const char* tag, const std::string& line);

}  // namespace lyrics

#endif  // RUNNER_LYRICS_TRACE_H_
