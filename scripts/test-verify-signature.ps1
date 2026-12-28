# Self-check de verify-signature.ps1.
#
# Monta uma cadeia de teste real (raiz CA -> CA intermediaria -> certificado de assinatura),
# assina um PE com o certificado folha e confere os caminhos que importam:
#   - arquivo sem assinatura                    -> 1
#   - assinado, raiz da cadeia pinada            -> 0
#   - assinado, sem pin de raiz                  -> 1
#   - pin do certificado signatario              -> 1
#   - pin da CA intermediaria                    -> 1
#   - pin da intermediaria sem a raiz na cadeia  -> 1 (a cadeia nao chega numa raiz)
#   - arquivo alterado depois de assinado        -> 1 (mesmo com a raiz pinada)
#   - sem timestamp, com -RequireTimestamp        -> 1
#   - signatario diferente, com -Publisher        -> 1
#   - signatario esperado, com -Publisher         -> 0
#   - arquivo inexistente                        -> 2
#
#   test-verify-signature.ps1
$ErrorActionPreference = "Stop"
$verify = Join-Path $PSScriptRoot "verify-signature.ps1"
if (-not (Test-Path -LiteralPath $verify)) { throw "verify-signature.ps1 ausente" }

# o verificador chama exit, entao precisa de um processo proprio
$shell = (Get-Process -Id $PID).Path

function Invoke-Verify {
  param([string]$Target, [string[]]$Extra)
  $argv = @("-NoProfile", "-ExecutionPolicy", "Bypass", "-File", $verify, "-Path", $Target)
  if ($Extra) { $argv += $Extra }
  $out = & $shell @argv 2>&1
  return @{ code = $LASTEXITCODE; out = ($out | Out-String) }
}

function Expect-Code {
  param($Result, [int]$Want, [string]$What)
  if ($Result.code -ne $Want) { throw "$What (exit $($Result.code))" }
}

$tmp = Join-Path $env:TEMP ("winrust-sign-test-" + [guid]::NewGuid().ToString("N"))
New-Item -ItemType Directory -Path $tmp | Out-Null
$probe = Join-Path $tmp "probe.dll"
$root = $null
$middle = $null
$leaf = $null

function New-SignedCopy {
  param([string]$Source, [string]$Name)
  $copy = Join-Path $tmp $Name
  Copy-Item -LiteralPath $Source -Destination $copy -Force
  Set-AuthenticodeSignature -LiteralPath $copy -Certificate $leaf | Out-Null
  return $copy
}

try {
  # um PE de verdade, sem assinatura (Add-Type nao assina o que compila)
  Add-Type -TypeDefinition "public class WinRustSignProbe { public static int V() { return 1; } }" -OutputAssembly $probe -OutputType Library

  # 1) arquivo sem assinatura
  Expect-Code (Invoke-Verify -Target $probe) 1 "um arquivo sem assinatura tem de falhar"

  # a cadeia de teste: raiz CA -> CA intermediaria -> certificado de assinatura
  $root = New-SelfSignedCertificate -Subject "CN=WinRust Probe Root" -Type Custom -KeyUsage CertSign,CRLSign -CertStoreLocation "Cert:\CurrentUser\My" -NotAfter (Get-Date).AddDays(30) -TextExtension @("2.5.29.19={critical}{text}ca=1")
  $middle = New-SelfSignedCertificate -Subject "CN=WinRust Probe Intermediate" -Type Custom -KeyUsage CertSign,CRLSign -CertStoreLocation "Cert:\CurrentUser\My" -Signer $root -NotAfter (Get-Date).AddDays(30) -TextExtension @("2.5.29.19={critical}{text}ca=1")
  $leaf = New-SelfSignedCertificate -Subject "CN=WinRust Probe Signer, O=WinRust" -Type CodeSigningCert -CertStoreLocation "Cert:\CurrentUser\My" -Signer $middle -NotAfter (Get-Date).AddDays(30)

  $signed = New-SignedCopy -Source $probe -Name "signed.dll"

  # 2) assinado com a raiz da cadeia pinada: passa
  Expect-Code (Invoke-Verify -Target $signed -Extra @("-TrustRoot", $root.Thumbprint)) 0 "a assinatura com a raiz pinada tinha de passar"

  # 3) sem pin de raiz o Windows nao confia nessa cadeia: falha
  Expect-Code (Invoke-Verify -Target $signed) 1 "sem a raiz pinada a assinatura tem de falhar"

  # 4) pin do certificado signatario nao e pin de raiz: tem de falhar
  Expect-Code (Invoke-Verify -Target $signed -Extra @("-TrustRoot", $leaf.Thumbprint)) 1 "pinar o signatario em vez da raiz tem de falhar"

  # 5) pin da CA intermediaria tambem nao e pin de raiz: tem de falhar
  Expect-Code (Invoke-Verify -Target $signed -Extra @("-TrustRoot", $middle.Thumbprint)) 1 "pinar a intermediaria em vez da raiz tem de falhar"

  # 6) arquivo alterado depois de assinado: falha mesmo com a raiz pinada
  $tampered = New-SignedCopy -Source $probe -Name "tampered.dll"
  $bytes = [IO.File]::ReadAllBytes($tampered)
  $bytes[0x40] = [byte](($bytes[0x40] + 1) % 256)
  [IO.File]::WriteAllBytes($tampered, $bytes)
  Expect-Code (Invoke-Verify -Target $tampered -Extra @("-TrustRoot", $root.Thumbprint)) 1 "um arquivo alterado tem de falhar"

  # 7) sem timestamp, com -RequireTimestamp: falha
  Expect-Code (Invoke-Verify -Target $signed -Extra @("-TrustRoot", $root.Thumbprint, "-RequireTimestamp")) 1 "sem timestamp a assinatura tem de falhar"

  # 8) signatario diferente, com -Publisher: falha
  Expect-Code (Invoke-Verify -Target $signed -Extra @("-TrustRoot", $root.Thumbprint, "-Publisher", "CN=Outro Signer")) 1 "um signatario diferente tem de falhar"

  # 9) signatario esperado, com -Publisher: passa
  Expect-Code (Invoke-Verify -Target $signed -Extra @("-TrustRoot", $root.Thumbprint, "-Publisher", "WinRust Probe Signer")) 0 "o signatario esperado tinha de passar"

  # 10) arquivo inexistente: erro de uso
  Expect-Code (Invoke-Verify -Target (Join-Path $tmp "nao-existe.exe")) 2 "um arquivo ausente tem de dar erro de uso"

  # 11) o verificador diz qual e a raiz da cadeia: e a raiz de verdade, nao o signatario
  $r = Invoke-Verify -Target $signed -Extra @("-TrustRoot", $root.Thumbprint)
  Expect-Code $r 0 "a raiz pinada tem de passar"
  if ($r.out -notmatch "completa: sim") { throw "a cadeia completa tem de ser apontada como completa: $($r.out)" }
  if ($r.out -notmatch $root.Thumbprint.ToUpper()) { throw "a raiz da cadeia nao foi apontada: $($r.out)" }

  Write-Host "test-verify-signature: OK"
}
finally {
  if ($root) { Remove-Item -LiteralPath ("Cert:\CurrentUser\My\" + $root.Thumbprint) -Force -ErrorAction SilentlyContinue }
  if ($middle) { Remove-Item -LiteralPath ("Cert:\CurrentUser\My\" + $middle.Thumbprint) -Force -ErrorAction SilentlyContinue }
  if ($leaf) { Remove-Item -LiteralPath ("Cert:\CurrentUser\My\" + $leaf.Thumbprint) -Force -ErrorAction SilentlyContinue }
  Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue
}