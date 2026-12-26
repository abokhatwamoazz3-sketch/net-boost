@echo off
rem Starts net-boost. Windows asks for administrator rights.
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0netboost.ps1"
