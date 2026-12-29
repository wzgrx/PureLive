$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $true
Set-Location $PSScriptRoot
$env:GOOS = 'windows'
$env:GOARCH = 'amd64'
$env:CGO_ENABLED = '1'
if (-not (Get-Command gcc -ErrorAction SilentlyContinue)) {
    foreach ($candidate in @(
        'C:\msys64\mingw64\bin',
        'C:\msys64\ucrt64\bin',
        'C:\ProgramData\mingw64\mingw64\bin',
        'C:\mingw64\bin'
    )) {
        if (Test-Path (Join-Path $candidate 'gcc.exe')) {
            $env:PATH = "$candidate;$env:PATH"
            break
        }
    }
}
New-Item -ItemType Directory -Force build | Out-Null
$sbVer = (Select-String -Path go.mod -Pattern '^\s*github\.com/sagernet/sing-box\s+v(\S+)' | Select-Object -First 1).Matches.Groups[1].Value
go build -buildmode=c-shared -tags with_quic,with_utls,with_clash_api,with_wireguard,with_gvisor `
  -ldflags "-s -w -buildid= -X github.com/sagernet/sing-box/constant.Version=$sbVer" -o build/purelive_singbox.dll .
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
Get-Item build/purelive_singbox.dll | Select-Object Name, Length, LastWriteTime
