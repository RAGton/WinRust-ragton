# Moderator: marks store mods as checked after review. Usage: scripts\sign-mods.ps1 <file.txt|file.rhai>...
# Writes the file's SHA-256 into mods\verified.v2.txt and signs that list (mods\verified.v2.sig) with the content key
# (%USERPROFILE%\.winrust\content-signing.key, tools\winrust-sign). The content key is not the release key: the release
# key signs the update manifests and must not be able to mark a mod as reviewed.
# WinRust shows "Checked by a moderator" only for a mod whose downloaded bytes match the signed hash. A file changed
# later loses the mark until it is checked and signed again.
# The old list (mods\verified.txt, signed with the release key) stays for the releases before the content key: they
# read it and know nothing about the new one.
param([Parameter(Mandatory)][string[]]$Files)
$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent
$mods = Join-Path $root 'mods'
$list = Join-Path $mods 'verified.v2.txt'
$key = if ($env:WINRUST_SIGNING_KEY) { $env:WINRUST_SIGNING_KEY } else { Join-Path $env:USERPROFILE '.winrust\content-signing.key' }
if (-not (Test-Path $key)) { throw "content signing key not found: $key (see docs\content-signing.md)" }
$env:WINRUST_SIGNING_KEY = $key
cargo build --release -p winrust-sign --manifest-path (Join-Path $root 'Cargo.toml'); if ($LASTEXITCODE) { throw 'winrust-sign build failed' }
$map = @{}
if (Test-Path $list) {
    Get-Content $list -Encoding UTF8 | Select-Object -Skip 1 | ForEach-Object { $h, $f = $_ -split ' ', 2; if ($f) { $map[$f] = $h } }
}
$index = Get-Content (Join-Path $mods 'index.txt') -Encoding UTF8
foreach ($f in $Files) {
    $f = Split-Path $f -Leaf
    $p = Join-Path $mods $f
    if (-not (Test-Path $p)) { throw "$f is not in mods\" }
    if (-not ($index | Where-Object { ($_ -split '\|')[0].Trim() -eq $f })) { throw "$f is not listed in mods\index.txt" }
    if ([IO.File]::ReadAllText($p).Contains("`r")) { throw "$f has CRLF line ends: GitHub serves it with LF, the hash would not match" }
    $map[$f] = (Get-FileHash $p -Algorithm SHA256).Hash.ToLower()
    "checked: $f"
}
$lines = $map.Keys | Where-Object { Test-Path (Join-Path $mods $_) } | Sort-Object | ForEach-Object { "$($map[$_]) $_" }
[IO.File]::WriteAllText($list, "winrust-mods 1`n" + (($lines -join "`n") + "`n"), (New-Object Text.UTF8Encoding $false))
# sign-env reads the key itself, not its path: the key goes into a variable of its own and is dropped
# right after the signature is written.
# sign-env checks the private key against the committed public key: a key that does not match fails here,
# not with a signature nobody can verify.
$env:WINRUST_CONTENT_KEY = [IO.File]::ReadAllText($key).Trim()
& (Join-Path $root 'target\release\winrust-sign.exe') sign-env WINRUST_CONTENT_KEY $list (Join-Path $mods 'verified.v2.sig') (Join-Path $root 'content-key.pub')
Remove-Item Env:WINRUST_CONTENT_KEY
if ($LASTEXITCODE) { throw 'signing failed (no key?)' }
"signed: mods\verified.v2.txt, mods\verified.v2.sig. Commit both together with the mod."
