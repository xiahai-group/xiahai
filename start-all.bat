@echo off
rem 匣海（XIAHAI）一键启动 Windows 入口：可双击运行，内部调用同目录 start-all.ps1
rem 路径按本文件所在位置动态推导（%~dp0），整仓可移动到任意路径/机器。
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0start-all.ps1" %*
if errorlevel 1 pause