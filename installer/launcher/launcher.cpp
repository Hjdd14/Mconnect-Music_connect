// Mconnect Setup Launcher
//
// 为什么需要这一层：
//   Inno 的 Setup.exe 在**启动阶段**就要在 %TEMP% 下建 is-XXXX.tmp，这一步早于任何
//   脚本逻辑。有些机器上这个目录对安装器不可写（Error 5: 拒绝访问），而 Inno 6 的
//   Setup.exe 清单又是 asInvoker（靠运行时 runas 自我提权），于是出现"既不弹 UAC、
//   也装不上"的死局。
//
// 这个启动器做三件事：
//   1) 清单声明 requireAdministrator —— 双击即弹 UAC，自动申请管理员权限；
//   2) 把内嵌的安装器释放到 %ProgramData%\Mconnect\setup（管理员一定可写）；
//   3) 用该目录作为 TMP/TEMP 启动安装器，结束后清理。
#include <windows.h>

#include <string>

namespace {

constexpr int kPayloadResourceId = 101;

std::wstring Join(const std::wstring& a, const std::wstring& b) {
  if (a.empty()) return b;
  std::wstring out = a;
  if (out.back() != L'\\') out.push_back(L'\\');
  out += b;
  return out;
}

bool EnsureDirectory(const std::wstring& path) {
  if (CreateDirectoryW(path.c_str(), nullptr) != FALSE) return true;
  return GetLastError() == ERROR_ALREADY_EXISTS;
}

std::wstring ModulePath() {
  wchar_t buffer[MAX_PATH * 2] = {};
  const DWORD length = GetModuleFileNameW(nullptr, buffer, MAX_PATH * 2);
  return std::wstring(buffer, length);
}

std::wstring ModuleDir() {
  std::wstring path = ModulePath();
  const std::size_t slash = path.find_last_of(L"\\/");
  return slash == std::wstring::npos ? std::wstring() : path.substr(0, slash);
}

std::wstring ProgramDataDir() {
  wchar_t buffer[MAX_PATH] = {};
  const DWORD length = GetEnvironmentVariableW(L"ProgramData", buffer, MAX_PATH);
  if (length == 0 || length >= MAX_PATH) return std::wstring();
  return buffer;
}

bool ExtractPayload(const std::wstring& target) {
  HMODULE module = GetModuleHandleW(nullptr);
  HRSRC resource =
      FindResourceW(module, MAKEINTRESOURCEW(kPayloadResourceId), RT_RCDATA);
  if (resource == nullptr) return false;
  HGLOBAL loaded = LoadResource(module, resource);
  if (loaded == nullptr) return false;
  const void* data = LockResource(loaded);
  const DWORD size = SizeofResource(module, resource);
  if (data == nullptr || size == 0) return false;

  HANDLE file = CreateFileW(target.c_str(), GENERIC_WRITE, 0, nullptr,
                            CREATE_ALWAYS, FILE_ATTRIBUTE_NORMAL, nullptr);
  if (file == INVALID_HANDLE_VALUE) return false;
  DWORD written = 0;
  const bool ok = WriteFile(file, data, size, &written, nullptr) != FALSE &&
                  written == size;
  CloseHandle(file);
  return ok;
}

std::wstring CommandLineArguments() {
  // 跳过 argv[0]，把用户附加的参数原样透传给安装器。
  const wchar_t* command = GetCommandLineW();
  if (command == nullptr) return std::wstring();
  if (*command == L'"') {
    ++command;
    while (*command != L'\0' && *command != L'"') ++command;
    if (*command == L'"') ++command;
  } else {
    while (*command != L'\0' && *command != L' ' && *command != L'\t') {
      ++command;
    }
  }
  while (*command == L' ' || *command == L'\t') ++command;
  return command;
}

void Fail(const wchar_t* message) {
  MessageBoxW(nullptr, message, L"Mconnect 安装程序", MB_ICONERROR | MB_OK);
}

}  // namespace

int WINAPI wWinMain(HINSTANCE, HINSTANCE, PWSTR, int) {
  std::wstring base = ProgramDataDir();
  if (base.empty()) base = ModuleDir();
  const std::wstring work_dir = Join(Join(base, L"Mconnect"), L"setup");
  if (!EnsureDirectory(Join(base, L"Mconnect")) || !EnsureDirectory(work_dir)) {
    Fail(L"无法创建安装临时目录。\n\n请确认当前账号有管理员权限，"
         L"或手动以管理员身份运行本程序。");
    return 1;
  }

  const std::wstring payload = Join(work_dir, L"Mconnect-Setup.payload.exe");
  if (!ExtractPayload(payload)) {
    Fail(L"无法释放内嵌的安装程序（文件可能损坏）。\n\n请重新下载安装包。");
    return 1;
  }

  // 让安装器只看到这个可写目录，彻底绕开 %TEMP% 的权限问题。
  SetEnvironmentVariableW(L"TMP", work_dir.c_str());
  SetEnvironmentVariableW(L"TEMP", work_dir.c_str());

  std::wstring command = L"\"" + payload + L"\"";
  const std::wstring extra = CommandLineArguments();
  if (!extra.empty()) {
    command += L" ";
    command += extra;
  }

  STARTUPINFOW startup = {};
  startup.cb = sizeof(startup);
  PROCESS_INFORMATION process = {};
  std::wstring mutable_command = command;
  const BOOL started = CreateProcessW(
      payload.c_str(), mutable_command.empty() ? nullptr : &mutable_command[0],
      nullptr, nullptr, FALSE, 0,
      nullptr, work_dir.c_str(), &startup, &process);
  if (started == FALSE) {
    Fail(L"无法启动安装程序。\n\n请确认当前账号有管理员权限。");
    return 1;
  }

  WaitForSingleObject(process.hProcess, INFINITE);
  DWORD exit_code = 1;
  GetExitCodeProcess(process.hProcess, &exit_code);
  CloseHandle(process.hThread);
  CloseHandle(process.hProcess);

  // 尽力清理：安装器可能还有子进程在收尾，删不掉就留给下次覆盖。
  DeleteFileW(payload.c_str());
  RemoveDirectoryW(work_dir.c_str());
  return static_cast<int>(exit_code);
}
