# Dot-source this script from a Swift-enabled x64 Developer PowerShell.
param(
    [string]$VcpkgRoot = $env:VCPKG_ROOT,
    [switch]$Install
)
if (-not $VcpkgRoot) { $VcpkgRoot = $env:VCPKG_INSTALLATION_ROOT }
if (-not $VcpkgRoot) { throw 'Set VCPKG_ROOT to your vcpkg checkout.' }
if ($Install) {
    & (Join-Path $VcpkgRoot 'vcpkg.exe') install libxml2:x64-windows --classic
    if ($LASTEXITCODE -ne 0) { throw 'vcpkg failed to install libxml2.' }
}
$XmlPrefix = Join-Path $VcpkgRoot 'installed\x64-windows'
foreach ($file in 'include\libxml2\libxml\parser.h', 'lib\libxml2.lib', 'bin\libxml2.dll') {
    if (-not (Test-Path -LiteralPath (Join-Path $XmlPrefix $file))) {
        throw "Missing $file under $XmlPrefix. Run this script with -Install."
    }
}
$env:INCLUDE = "$XmlPrefix\include\libxml2;$XmlPrefix\include;$env:INCLUDE"
$env:LIB = "$XmlPrefix\lib;$env:LIB"
$env:PATH = "$XmlPrefix\bin;$env:PATH"

# Swift's Clang importer does not reliably inherit MSVC's INCLUDE paths.
$XmlSwiftPMArgs = @(
    '-Xcc', "-I$XmlPrefix\include\libxml2",
    '-Xcc', "-I$XmlPrefix\include",
    '-Xlinker', "/LIBPATH:$XmlPrefix\lib"
)
