@echo off
REM 构建「自动提权 + 自带可写临时目录」的安装包。
REM
REM 流程: ISCC 出 Inno 安装器 -> 拷成 payload.exe -> rc 把 payload 和
REM       requireAdministrator 清单一起编进 launcher -> 输出最终 Setup.exe。
setlocal
cd /d "%~dp0"
set "ISCC=%LOCALAPPDATA%\Programs\Inno Setup 6\ISCC.exe"
set "RC=C:\Program Files (x86)\Windows Kits\10\bin\10.0.26100.0\x64\rc.exe"
set "VCVARS=F:\VSstudio\VC\Auxiliary\Build\vcvars64.bat"
set "OUT=%~dp0..\build\windows\x64\Mconnect-Setup-1.7.0.exe"

"%ISCC%" mconnect.iss
if errorlevel 1 goto fail

copy /y "..\build\windows\x64\Mconnect-Setup-1.7.0.exe" "launcher\payload.exe" >nul
if errorlevel 1 goto fail

pushd launcher
call "%VCVARS%" >nul
"%RC%" /nologo /fo launcher.res launcher.rc
if errorlevel 1 goto fail_rc
cl /nologo /O2 /EHsc /utf-8 /DUNICODE /D_UNICODE launcher.cpp launcher.res /Fe:"%OUT%" /link /SUBSYSTEM:WINDOWS,6.0 user32.lib
if errorlevel 1 goto fail_rc
popd

echo Built: %OUT%
exit /b 0

:fail_rc
popd
:fail
echo BUILD FAILED
exit /b 1
