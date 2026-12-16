param([switch]$Test)
$ErrorActionPreference = 'Stop'
Push-Location -LiteralPath $PSScriptRoot
try {
$compiler = Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
New-Item -ItemType Directory -Path '.\out' -Force | Out-Null
$opts = @('/nologo','/optimize+','/warnaserror+','/platform:x64','/codepage:65001','/win32manifest:app.manifest','/r:System.Windows.Forms.dll','/r:System.Drawing.dll')
& $compiler @opts /target:winexe /out:out\DQM4Launcher.exe Launcher.cs Picker.cs Strings.cs
if ($LASTEXITCODE) { throw 'Launcher build failed' }
if ($Test) {
    & $compiler @opts /target:exe /main:DqmLauncher.Tests /out:out\Tests.exe Launcher.cs Picker.cs Strings.cs Tests.cs
    if ($LASTEXITCODE) { throw 'Test build failed' }
    & .\out\Tests.exe
    if ($LASTEXITCODE) { throw 'Tests failed' }
}
} finally { Pop-Location }
