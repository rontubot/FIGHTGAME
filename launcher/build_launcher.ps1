$ErrorActionPreference = "Stop"
$csc = "C:\Windows\Microsoft.NET\Framework64\v4.0.30319\csc.exe"
if (-not (Test-Path $csc)) {
    throw "No se encontró csc.exe en $csc"
}

$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$src = Join-Path $scriptDir "Launcher.cs"
$outExe = Join-Path $scriptDir "TheLastManStanding_Launcher.exe"
$logoClean = Join-Path $scriptDir "logo_clean.png"
$logoFallback = Join-Path $scriptDir "logo.jpg"
$backdrop = Join-Path $scriptDir "backdrop.jpg"
$ico = Join-Path $scriptDir "app_icon.ico"

$argsList = @(
    "/nologo",
    "/target:winexe",
    "/optimize+",
    "/platform:anycpu",
    "/out:$outExe",
    "/r:System.dll",
    "/r:System.Core.dll",
    "/r:System.Drawing.dll",
    "/r:System.Windows.Forms.dll",
    "/r:System.Web.Extensions.dll",
    "/r:System.IO.Compression.dll",
    "/r:System.IO.Compression.FileSystem.dll"
)

if (Test-Path $logoClean) {
    $argsList += "/resource:$logoClean,logo_clean.png"
}
if (Test-Path $logoFallback) {
    $argsList += "/resource:$logoFallback,logo.jpg"
}
if (Test-Path $backdrop) {
    $argsList += "/resource:$backdrop,backdrop.jpg"
}
if (Test-Path $ico) {
    $argsList += "/win32icon:$ico"
}
$argsList += $src

& $csc @argsList
if ($LASTEXITCODE -ne 0) {
    throw "Error compilando el launcher (exit $LASTEXITCODE)"
}

$fi = Get-Item $outExe
Write-Output ("LAUNCHER_BUILT=" + $fi.FullName + " SIZE_KB=" + [math]::Round($fi.Length / 1024.0, 1))
