# Self-check de make-release-manifest.ps1: o manifesto que o auto-updater confere.
#
# O manifesto carrega o sha256 do binario, entao ele tem de ser gerado DEPOIS da assinatura
# Authenticode (assinar muda os bytes). Aqui: conteudo exato do manifesto, hash conferido,
# assinatura do manifesto pelo winrust-sign e falha quando o signer falha.
#
#   test-make-release-manifest.ps1
$ErrorActionPreference = "Stop"
$script = Join-Path $PSScriptRoot "make-release-manifest.ps1"
if (-not (Test-Path -LiteralPath $script)) { throw "make-release-manifest.ps1 ausente" }

# o script chama exit, entao precisa de um processo proprio
$shell = (Get-Process -Id $PID).Path

function Run-Script {
  param([string[]]$Extra)
  $argv = @("-NoProfile", "-ExecutionPolicy", "Bypass", "-File", $script) + $Extra
  & $shell @argv | Out-Null
  return $LASTEXITCODE
}

$tmp = Join-Path $env:TEMP ("winrust-manifest-test-" + [guid]::NewGuid().ToString("N"))
New-Item -ItemType Directory -Path $tmp | Out-Null
$exe = Join-Path $tmp "WinRust.exe"
[IO.File]::WriteAllBytes($exe, [byte[]](0..63))
$out = Join-Path $tmp "out"

try {
  # 1) o manifesto tem o formato que o auto-updater le
  $code = Run-Script -Extra @("-Exe", $exe, "-OutDir", $out, "-Version", "v1.2.3")
  if ($code -ne 0) { throw "o manifesto tinha de ser gerado (exit $code)" }
  $manifest = Join-Path $out "manifest.txt"
  if (-not (Test-Path -LiteralPath $manifest)) { throw "manifest.txt ausente" }
  $bytes = [IO.File]::ReadAllBytes($manifest)
  if ($bytes[0] -eq 0xEF) { throw "o manifesto nao pode ter BOM" }
  $text = [Text.Encoding]::UTF8.GetString($bytes)
  $sha = (Get-FileHash -LiteralPath $exe -Algorithm SHA256).Hash.ToLower()
  $want = "winrust-manifest 1`nversion v1.2.3`n$sha WinRust.exe`n"
  if ($text -ne $want) { throw "manifesto diferente do esperado:`n$text" }

  # 2) binario ausente: erro
  $code = Run-Script -Extra @("-Exe", (Join-Path $tmp "nao-existe.exe"), "-OutDir", $out, "-Version", "v1.2.3")
  if ($code -eq 0) { throw "um binario ausente tem de dar erro" }

  # 3) com signer: o manifesto e assinado e o signer recebe os argumentos certos
  $argsFile = Join-Path $tmp "stub-args.txt"
  $stub = Join-Path $tmp "stub.cmd"
  # o signer de mentira: registra os argumentos e escreve o arquivo de assinatura (o %4)
  Set-Content -LiteralPath $stub -Value @("@echo off", "echo %*>`"$argsFile`"", "> `"%~4`" echo stub-signature", "exit /b 0") -Encoding Ascii
  $env:WINRUST_TEST_STUB_ARGS = $argsFile
  $pub = Join-Path $tmp "update-key.pub"
  Set-Content -LiteralPath $pub -Value ("0" * 64) -Encoding Ascii
  $out2 = Join-Path $tmp "out2"
  $code = Run-Script -Extra @("-Exe", $exe, "-OutDir", $out2, "-Version", "v1.2.3", "-Signer", $stub, "-PublicKey", $pub)
  if ($code -ne 0) { throw "a assinatura do manifesto tinha de funcionar (exit $code)" }
  if (-not (Test-Path -LiteralPath (Join-Path $out2 "manifest.sig"))) { throw "manifest.sig ausente" }
  $recorded = (Get-Content -LiteralPath $argsFile -Raw).Trim()
  if ($recorded -notmatch "^sign-env WINRUST_SIGNING_KEY ") { throw "o signer nao recebeu sign-env: $recorded" }
  if ($recorded -notmatch "manifest\.txt .*manifest\.sig ") { throw "o signer nao recebeu os caminhos certos: $recorded" }

  # 4) signer que falha: o script tem de falhar em vez de publicar um manifesto sem assinatura
  $bad = Join-Path $tmp "bad.cmd"
  Set-Content -LiteralPath $bad -Value @("@echo off", "exit /b 3") -Encoding Ascii
  $out3 = Join-Path $tmp "out3"
  $code = Run-Script -Extra @("-Exe", $exe, "-OutDir", $out3, "-Version", "v1.2.3", "-Signer", $bad, "-PublicKey", $pub)
  if ($code -eq 0) { throw "um signer que falha tem de fazer o script falhar" }

  Write-Host "test-make-release-manifest: OK"
}
finally {
  Remove-Item -LiteralPath $env:WINRUST_TEST_STUB_ARGS -ErrorAction SilentlyContinue
  Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue
}