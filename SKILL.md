---
name: windows-icon-refresh
description: 刷新 Windows 资源管理器中的旧图标。
---

# 刷新 Windows 图标

在用户的 Windows 会话中运行 PowerShell。以下命令以技能目录为工作目录，将示例路径替换为资源管理器中实际显示的文件路径。

## 核对图标

```powershell
$script = '.\scripts\Refresh-ExplorerIcon.ps1'
$file = 'D:\Apps\Viewer.exe'
& $script -LiteralPath $file -Size 24 -Preview
```

脚本直接提取 EXE、DLL 或 ICO 的图标。对 LNK，优先读取快捷方式指定的图标路径和索引，默认使用目标程序。用 `-IconIndex` 指定索引或负数资源 ID。

查看 `PreviewPath` 指向的临时 PNG。小图标可能单独绘制，按实际显示尺寸选择 `-Size`。有预期 ICO 时，在相同环境和尺寸下比较 `IconSHA256`。若提取出的仍是旧图标，先检查构建产物、图标索引和快捷方式配置。

## 刷新缓存

仅更新指定文件时运行以下命令。按 F5 或发送单文件通知后，资源管理器仍可能复用缓存。

```powershell
& $script -LiteralPath $file -Refresh File
```

若文件内图标正确、资源管理器仍显示旧图标，可刷新当前用户的图标和缩略图缓存。其他图标可能短暂重绘。用户已授权此范围时可直接执行，否则先说明影响并取得同意。

```powershell
& $script -LiteralPath $file -Refresh System
```

系统刷新通过 [SHChangeNotify](https://learn.microsoft.com/zh-cn/windows/win32/api/shlobj_core/nf-shlobj_core-shchangenotify) 发送 `SHCNE_ASSOCCHANGED`，再对目标文件发送 `SHCNE_UPDATEITEM`。两种刷新均支持 `-WhatIf` 预演。

`Notified` 仅表示已发送通知。以原窗口的实际显示或用户反馈为准。若仍异常，保留现有窗口、文件关联和缓存文件，区分资源管理器、任务栏固定项和程序窗口各自的图标来源。
