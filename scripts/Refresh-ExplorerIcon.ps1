[CmdletBinding(DefaultParameterSetName = 'Inspect', SupportsShouldProcess)]
param(
    [Parameter(Mandatory, Position = 0)]
    [string] $LiteralPath,

    [Parameter(ParameterSetName = 'Inspect')]
    [ValidateRange(1, 256)]
    [int] $Size = 64,

    [Parameter(ParameterSetName = 'Inspect')]
    [int] $IconIndex = 0,

    [Parameter(ParameterSetName = 'Inspect')]
    [switch] $Preview,

    [Parameter(Mandatory, ParameterSetName = 'Refresh')]
    [ValidateSet('File', 'System')]
    [string] $Refresh
)

$ErrorActionPreference = 'Stop'
if ([Environment]::OSVersion.Platform -ne 'Win32NT') {
    throw 'This script requires Windows.'
}

$file = Get-Item -LiteralPath $LiteralPath -Force
if ($file -isnot [IO.FileInfo]) {
    throw 'Specify a file on disk.'
}

if (-not ('WindowsIconRefresh.Shell' -as [type])) {
    Add-Type -Namespace WindowsIconRefresh -Name Shell -MemberDefinition @'
[DllImport("shell32.dll", ExactSpelling = true)]
public static extern void SHChangeNotify(int eventId, uint flags, IntPtr item1, IntPtr item2);

[DllImport("shell32.dll", ExactSpelling = true, CharSet = CharSet.Unicode)]
public static extern int SHDefExtractIconW(string path, int index, uint flags, out IntPtr large, IntPtr small, uint size);

[DllImport("user32.dll", ExactSpelling = true)]
public static extern bool DestroyIcon(IntPtr icon);
'@
}

if ($PSCmdlet.ParameterSetName -eq 'Refresh') {
    if ($file.FullName.Length -ge 260) {
        throw 'SHCNF_PATHW requires a path shorter than MAX_PATH.'
    }
    $action = if ($Refresh -eq 'System') {
        'Refresh the Windows icon and thumbnail caches, then notify Explorer about this file'
    } else {
        'Notify Explorer about this file'
    }
    if (-not $PSCmdlet.ShouldProcess($file.FullName, $action)) { return }

    $SHCNE_ASSOCCHANGED = 0x08000000
    $SHCNE_UPDATEITEM = 0x00002000
    $SHCNF_IDLIST = 0x0000
    $SHCNF_PATHW = 0x0005
    $SHCNF_FLUSH = 0x1000
    $path = [Runtime.InteropServices.Marshal]::StringToCoTaskMemUni($file.FullName)
    try {
        if ($Refresh -eq 'System') {
            [WindowsIconRefresh.Shell]::SHChangeNotify($SHCNE_ASSOCCHANGED, ($SHCNF_FLUSH -bor $SHCNF_IDLIST), [IntPtr]::Zero, [IntPtr]::Zero)
        }
        [WindowsIconRefresh.Shell]::SHChangeNotify($SHCNE_UPDATEITEM, ($SHCNF_FLUSH -bor $SHCNF_PATHW), $path, [IntPtr]::Zero)
    } finally {
        [Runtime.InteropServices.Marshal]::FreeCoTaskMem($path)
    }
    [pscustomobject]@{ Path = $file.FullName; Notified = $Refresh }
    return
}

$source = $file.FullName
if ($file.Extension -eq '.lnk') {
    $shortcut = (New-Object -ComObject WScript.Shell).CreateShortcut($file.FullName)
    $source = $shortcut.TargetPath
    if ($shortcut.IconLocation -match '^(.+),\s*(-?\d+)\s*$') {
        $source = [Environment]::ExpandEnvironmentVariables($Matches[1].Trim().Trim('"'))
        if (-not $PSBoundParameters.ContainsKey('IconIndex')) {
            $IconIndex = [int] $Matches[2]
        }
    }
    if ($source -notmatch '^[A-Za-z]:[\\/]') {
        throw 'Inspect the shortcut icon source manually. It is not a local absolute path.'
    }
    $source = (Get-Item -LiteralPath $source -Force).FullName
}

Add-Type -AssemblyName System.Drawing
$handle = [IntPtr]::Zero
$icon = $bitmap = $previewPath = $null
$stream = [IO.MemoryStream]::new()
$sha256 = [Security.Cryptography.SHA256]::Create()
try {
    $result = [WindowsIconRefresh.Shell]::SHDefExtractIconW($source, $IconIndex, 0, [ref] $handle, [IntPtr]::Zero, $Size)
    if ($result -ne 0 -or $handle -eq [IntPtr]::Zero) {
        throw "Cannot extract icon $IconIndex from $source (HRESULT $result). Check the file and icon index."
    }
    $icon = [Drawing.Icon]::FromHandle($handle)
    $bitmap = $icon.ToBitmap()
    $bitmap.Save($stream, [Drawing.Imaging.ImageFormat]::Png)
    $stream.Position = 0
    $hash = [BitConverter]::ToString($sha256.ComputeHash($stream)).Replace('-', '')
    if ($Preview -and $PSCmdlet.ShouldProcess($source, 'Save a temporary PNG preview')) {
        $previewPath = Join-Path ([IO.Path]::GetTempPath()) "icon-$([guid]::NewGuid()).png"
        [IO.File]::WriteAllBytes($previewPath, $stream.ToArray())
    }
    [pscustomobject]@{
        Path = $file.FullName
        IconPath = $source
        IconIndex = $IconIndex
        Size = $bitmap.Width
        IconSHA256 = $hash
        PreviewPath = $previewPath
    }
} finally {
    $sha256.Dispose()
    $stream.Dispose()
    if ($bitmap) { $bitmap.Dispose() }
    if ($icon) { $icon.Dispose() }
    if ($handle -ne [IntPtr]::Zero) { [void] [WindowsIconRefresh.Shell]::DestroyIcon($handle) }
}
