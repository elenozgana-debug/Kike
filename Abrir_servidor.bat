@echo off
chcp 65001 >nul
title Servidor de combates Viciaos
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0Servidor\servidor.ps1"
