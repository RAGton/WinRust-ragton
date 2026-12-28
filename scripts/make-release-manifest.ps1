# Gera o manifesto de release que o auto-updater confere (src/update/manifest.rs).
#   make-release-manifest.ps1 -Exe <binario> -OutDir <dir> -Version <v> [-Signer <winrust-sign.exe>] [-PublicKey <chave.pub>]
#
# O manifesto carrega o sha256 do binario, entao a ordem importa: ele tem de ser gerado DEPOIS
# da assinatura Authenticode, porque assinar muda os bytes. Um manifesto gerado antes da
# assinatura tem o hash do binario sem assinatura e o auto-updater recusa o pacote.
#
# Com -Signer o manifesto tambem e assinado em ed25519 (winrust-sign sign-env), que so funciona
# se a chave privada corresponder a chave publica em -PublicKey: uma chave errada falha alto.
param(
  [Parameter(Mandatory)][string]$Exe,
  [Parameter(Mandatory)][string]$OutDir,
  [Parameter(Mandatory)][string]$Version,
  [string]$Signer,
  [string]$PublicKey,
  [string]$KeyEnvVar = "WINRUST_SIGNING_KEY"
)
$ErrorActionPreference = "Stop"

if (-not (Test-Path -LiteralPath $Exe -PathType Leaf)) { Write-Host "make-release-manifest: binario ausente: $Exe" -ForegroundColor Red; exit 1 }

New-Item -ItemType Directory -Path $OutDir -Force | Out-Null
$name = Split-Path -Leaf $Exe
if (-not $name.EndsWith(".exe")) { Write-Host "make-release-manifest: o manifesto so aceita nomes .exe: $name" -ForegroundColor Red; exit 1 }

# o formato e lido em src/update/manifest.rs: cabecalho, versao e uma linha por arquivo
$hash = (Get-FileHash -LiteralPath $Exe -Algorithm SHA256).Hash.ToLower()
$lines = @("winrust-manifest 1", "version $Version", "$hash $name")
$manifest = Join-Path $OutDir "manifest.txt"
[IO.File]::WriteAllText($manifest, ($lines -join "`n") + "`n", (New-Object Text.UTF8Encoding $false))
"manifest: $manifest"
"hash: $hash $name"

if ($Signer) {
  if (-not $PublicKey) { Write-Host "make-release-manifest: falta a chave publica (-PublicKey)" -ForegroundColor Red; exit 1 }
  if (-not (Test-Path -LiteralPath $PublicKey -PathType Leaf)) { Write-Host "make-release-manifest: chave publica ausente: $PublicKey" -ForegroundColor Red; exit 1 }
  $sig = Join-Path $OutDir "manifest.sig"
  & $Signer "sign-env" $KeyEnvVar $manifest $sig $PublicKey | Out-Null
  if ($LASTEXITCODE -ne 0) { Write-Host "make-release-manifest: a assinatura do manifesto falhou (exit $LASTEXITCODE)" -ForegroundColor Red; exit 1 }
  "assinatura: $sig"
}
else {
  Write-Host "make-release-manifest: sem -Signer: o manifesto NAO foi assinado (o auto-updater vai recusar o pacote)" -ForegroundColor Yellow
}
exit 0