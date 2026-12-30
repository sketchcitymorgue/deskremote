@echo off
title DeskRemote - add my games
net session >nul 2>&1
if errorlevel 1 (
  echo Windows will ask for permission, because Sunshine's list is protected.
  powershell -NoProfile -Command "Start-Process -Verb RunAs -FilePath '%~f0'"
  exit /b
)
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0add-games.ps1"
pause
