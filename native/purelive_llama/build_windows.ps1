param(
  [string]$LlamaSrc = $env:LLAMA_SRC,
  [string]$WorkDir = $(if ($env:LLAMA_WORK_DIR) { $env:LLAMA_WORK_DIR } else { Join-Path ([System.IO.Path]::GetTempPath()) "purelive_llama_win_build" }),
  [string]$RepoRoot = (Resolve-Path (Join-Path $PSScriptRoot "..\..")).Path,
  [switch]$ForceRebuild
)
$ErrorActionPreference = "Stop"
$managedMarker = ".purelive_llama_managed_build"

function Get-CanonicalPath([string]$Path) {
  if ([string]::IsNullOrWhiteSpace($Path)) { throw "Expected a non-empty directory path." }
  $full = [IO.Path]::GetFullPath($ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Path))
  $root = [IO.Path]::GetPathRoot($full)
  if ($full.TrimEnd('\') -eq $root.TrimEnd('\')) { return $root }
  return $full.TrimEnd('\')
}

function Assert-SafeManagedDir([string]$Path, [string[]]$ProtectedPaths = @(), [switch]$RequireMarker) {
  if ([string]::IsNullOrWhiteSpace($Path) -or $Path -eq [IO.Path]::GetPathRoot($Path)) {
    throw "Refusing empty or root directory '$Path'."
  }
  foreach ($special in @($env:TEMP, [IO.Path]::GetTempPath(), $env:USERPROFILE)) {
    if ($special -and $Path -eq (Get-CanonicalPath $special)) {
      throw "Refusing protected directory '$Path'."
    }
  }
  foreach ($other in @($RepoRoot) + $ProtectedPaths) {
    $prefix = $other.TrimEnd('\') + '\'
    if ($Path -eq $other -or $Path.StartsWith($prefix, [StringComparison]::OrdinalIgnoreCase) -or
        $other.StartsWith("$Path\", [StringComparison]::OrdinalIgnoreCase)) {
      throw "Managed directory '$Path' overlaps '$other'."
    }
  }
  # GetFullPath normalizes dot segments but does not resolve junctions.
  for ($dir = $Path; $dir; $dir = [IO.Path]::GetDirectoryName($dir)) {
    if (Test-Path -LiteralPath $dir) {
      $item = Get-Item -LiteralPath $dir -Force
      if (-not $item.PSIsContainer -or ($item.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
        throw "Expected a directory without reparse points at '$dir'."
      }
    }
  }
  if ($RequireMarker -and (Test-Path -LiteralPath $Path)) {
    $file = Join-Path $Path $managedMarker
    if (Test-Path -LiteralPath $file -PathType Leaf) {
      if ((Get-Item -LiteralPath $file -Force).Attributes -band [IO.FileAttributes]::ReparsePoint) {
        throw "Refusing linked marker '$file'."
      }
      return
    }
    if (Get-ChildItem -LiteralPath $Path -Force | Select-Object -First 1) {
      throw "Refusing non-empty directory '$Path' without a regular $managedMarker file."
    }
  }
}

# Stage llama.cpp source + purelive_llama wrapper on local NTFS for fast MSVC compilation
$RepoRoot = Get-CanonicalPath $RepoRoot
$WorkDir = Get-CanonicalPath $WorkDir
Assert-SafeManagedDir $WorkDir
$srcStage = Get-CanonicalPath (Join-Path $WorkDir "llama_src")
$buildDir = Get-CanonicalPath (Join-Path $WorkDir "build")
$wrapDir = Get-CanonicalPath (Join-Path $WorkDir "wrapper")

if (-not $LlamaSrc) { $LlamaSrc = $srcStage }
$LlamaSrc = Get-CanonicalPath $LlamaSrc
if (-not (Test-Path -LiteralPath (Join-Path $LlamaSrc "CMakeLists.txt") -PathType Leaf)) {
  throw "Missing llama.cpp sources at $LlamaSrc. Pass -LlamaSrc or set LLAMA_SRC."
}

# Validate all targets before replacing any existing source or cache.
Assert-SafeManagedDir $buildDir -ProtectedPaths $LlamaSrc, $srcStage -RequireMarker
Assert-SafeManagedDir $wrapDir
if ($LlamaSrc -ne $srcStage) {
  Assert-SafeManagedDir $srcStage -ProtectedPaths $LlamaSrc -RequireMarker
} else {
  Assert-SafeManagedDir $srcStage
}
New-Item -ItemType Directory -Force -Path $WorkDir, $wrapDir | Out-Null

# The default stage may be the only source copy. Only replace it from a separate tree.
if ($LlamaSrc -ne $srcStage) {
  Write-Output "[purelive_llama-win] Copying llama.cpp sources to local NTFS ($srcStage)..."
  if (Test-Path -LiteralPath $srcStage) {
    Assert-SafeManagedDir $srcStage -ProtectedPaths $LlamaSrc -RequireMarker
    Remove-Item -LiteralPath $srcStage -Recurse -Force
  }
  New-Item -ItemType Directory -Path $srcStage | Out-Null
  Set-Content -LiteralPath (Join-Path $srcStage $managedMarker) -Value "purelive_llama" -Encoding ASCII
  robocopy $LlamaSrc $srcStage /E /XD .git build build-cuda build-cpu $managedMarker `
    /XF $managedMarker /NFL /NDL /NJH /NJS /NC /NS | Out-Null
  if ($LASTEXITCODE -ge 8) { throw "Robocopy failed with exit code $LASTEXITCODE" }
}

Copy-Item (Join-Path $RepoRoot "native\purelive_llama\purelive_llama.h") (Join-Path $wrapDir "purelive_llama.h") -Force
Copy-Item (Join-Path $RepoRoot "native\purelive_llama\purelive_llama.cpp") (Join-Path $wrapDir "purelive_llama.cpp") -Force

$cmakeLists = @"
cmake_minimum_required(VERSION 3.18)
project(purelive_llama LANGUAGES C CXX)
set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(BUILD_SHARED_LIBS OFF CACHE BOOL "" FORCE)
set(LLAMA_BUILD_COMMON OFF CACHE BOOL "" FORCE)
set(LLAMA_BUILD_TESTS OFF CACHE BOOL "" FORCE)
set(LLAMA_BUILD_TOOLS OFF CACHE BOOL "" FORCE)
set(LLAMA_BUILD_EXAMPLES OFF CACHE BOOL "" FORCE)
set(LLAMA_BUILD_SERVER OFF CACHE BOOL "" FORCE)
set(GGML_OPENMP OFF CACHE BOOL "" FORCE)
set(GGML_VULKAN OFF CACHE BOOL "" FORCE)
set(GGML_CUDA OFF CACHE BOOL "" FORCE)
set(GGML_NATIVE OFF CACHE BOOL "" FORCE)
set(GGML_AVX2 ON CACHE BOOL "" FORCE)
set(GGML_FMA ON CACHE BOOL "" FORCE)
set(GGML_F16C ON CACHE BOOL "" FORCE)
set(GGML_CPU_ALL_VARIANTS OFF CACHE BOOL "" FORCE)

add_subdirectory("$($srcStage.Replace('\', '/'))" llama_sub)
add_library(purelive_llama SHARED purelive_llama.cpp)
target_include_directories(purelive_llama PRIVATE
  "$($srcStage.Replace('\', '/'))/include"
  "$($srcStage.Replace('\', '/'))/ggml/include"
  "${CMAKE_CURRENT_SOURCE_DIR}"
)
target_link_libraries(purelive_llama PRIVATE llama ggml ggml-cpu ggml-base)
if(MSVC)
  target_compile_options(purelive_llama PRIVATE /utf-8 /O2 /EHsc)
endif()
"@
$cmakeFile = Join-Path $wrapDir "CMakeLists.txt"
Set-Content -LiteralPath $cmakeFile -Value $cmakeLists -Encoding UTF8

if (Test-Path -LiteralPath (Join-Path $LlamaSrc ".git")) {
  $revision = & git -C $LlamaSrc rev-parse HEAD
  if ($LASTEXITCODE -ne 0) { throw "Failed to read llama.cpp revision" }
} else {
  $revision = (Get-FileHash -LiteralPath (Join-Path $LlamaSrc "CMakeLists.txt") -Algorithm SHA256).Hash +
              (Get-FileHash -LiteralPath (Join-Path $LlamaSrc "ggml\CMakeLists.txt") -Algorithm SHA256).Hash
}
$cmakeVersion = (& cmake --version)[0]
if ($LASTEXITCODE -ne 0) { throw "Failed to read CMake version" }
$wrapperHash = (Get-FileHash -LiteralPath $cmakeFile -Algorithm SHA256).Hash
$fingerprint = "$revision|$cmakeVersion|$wrapperHash"
$stamp = Join-Path $buildDir ".build_fingerprint"
$cached = if (Test-Path -LiteralPath $stamp) { Get-Content -LiteralPath $stamp -Raw }
if (($ForceRebuild -or "$cached".Trim() -ne $fingerprint) -and (Test-Path -LiteralPath $buildDir)) {
  Assert-SafeManagedDir $buildDir -ProtectedPaths $LlamaSrc, $srcStage -RequireMarker
  Remove-Item -LiteralPath $buildDir -Recurse -Force
}
if (-not (Test-Path -LiteralPath $buildDir)) {
  New-Item -ItemType Directory -Path $buildDir | Out-Null
  Set-Content -LiteralPath (Join-Path $buildDir $managedMarker) -Value "purelive_llama" -Encoding ASCII
}

Write-Output "[purelive_llama-win] Configuring CMake (Visual Studio 18 x64)..."
& cmake -S $wrapDir -B $buildDir -A x64
if ($LASTEXITCODE -ne 0) { throw "CMake configure failed" }

Write-Output "[purelive_llama-win] Building purelive_llama.dll (Release)..."
& cmake --build $buildDir --config Release --target purelive_llama --parallel
if ($LASTEXITCODE -ne 0) { throw "CMake build failed" }

$dll = Join-Path $buildDir "Release\purelive_llama.dll"
if (-not (Test-Path $dll)) { throw "DLL not found at $dll" }
Set-Content -LiteralPath $stamp -Value $fingerprint -Encoding UTF8
$outDir = Join-Path $RepoRoot "native\purelive_llama\build"
New-Item -ItemType Directory -Force -Path $outDir | Out-Null
Copy-Item $dll (Join-Path $outDir "purelive_llama.dll") -Force
Copy-Item $dll (Join-Path $WorkDir "purelive_llama.dll") -Force
Get-Item (Join-Path $outDir "purelive_llama.dll") | Format-List FullName, Length, LastWriteTime
Write-Output "[purelive_llama-win] SUCCESS"
