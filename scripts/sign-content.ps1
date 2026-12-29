# Signs the community content lists with the content key (content-key.pub): the list of reviewed mods, the
# mod catalog and the app store's index. The release key (update-key.pub) signs the update manifests and must not be
# able to mark a mod or a project as reviewed: the two keys are separate.
#
#   scripts\sign-content.ps1
#
# The private key lives in %USERPROFILE%\.winrust\content-signing.key and never enters the repository. Create it once:
#   $env:WINRUST_SIGNING_KEY = "$env:USERPROFILE\.winrust\content-signing.key"
#   .\target\release\winrust-sign.exe keygen content-key.pub
# Commit the public key and the three signatures together, or the stores show nothing (fail closed).
param()
$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent
$key = if ($env:WINRUST_SIGNING_KEY) { $env:WINRUST_SIGNING_KEY } else { Join-Path $env:USERPROFILE '.winrust\content-signing.key' }
if (-not (Test-Path $key)) { throw "content signing key not found: $key (see docs\content-signing.md)" }
$env:WINRUST_SIGNING_KEY = $key
$sign = Join-Path $root 'target\release\winrust-sign.exe'
if (-not (Test-Path $sign)) {
    cargo build --release -p winrust-sign --manifest-path (Join-Path $root 'Cargo.toml')
    if ($LASTEXITCODE) { throw 'winrust-sign build failed' }
}
$lists = @(
    @{ list = 'mods\verified.v2.txt'; sig = 'mods\verified.v2.sig' },
    @{ list = 'mods\index.txt'; sig = 'mods\index.sig' },
    @{ list = 'store\index.txt'; sig = 'store\index.sig' }
)
foreach ($l in $lists) {
    $p = Join-Path $root $l.list
    if (-not (Test-Path $p)) { throw "$($l.list) is missing" }
    # The signature is over the exact bytes GitHub serves: CRLF line ends would change them.
    if ([IO.File]::ReadAllText($p).Contains("`r")) { throw "$($l.list) has CRLF line ends: the signed bytes would not match" }
    # sign-env reads the key itself, not its path: the key goes into a variable of its own and is dropped
    # right after the signature is written.
    # sign-env checks the private key against the committed public key: a key that does not match fails here,
    # not with a signature nobody can verify.
    $env:WINRUST_CONTENT_KEY = [IO.File]::ReadAllText($key).Trim()
    & $sign sign-env WINRUST_CONTENT_KEY $p (Join-Path $root $l.sig) (Join-Path $root 'content-key.pub')
    Remove-Item Env:WINRUST_CONTENT_KEY
    if ($LASTEXITCODE) { throw "signing $($l.list) failed" }
    "signed: $($l.list) -> $($l.sig)"
}
"Commit content-key.pub and the three signatures together."
