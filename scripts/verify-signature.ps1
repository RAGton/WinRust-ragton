# Verifica a assinatura Authenticode de um artefato (o que o Windows confia).
#   verify-signature.ps1 -Path <arquivo> [-Publisher <texto>] [-TrustRoot <thumbprints>] [-RequireTimestamp]
#
# Saida: 0 = assinatura integra e confiavel; 1 = ausente, adulterada ou de outro signatario;
#         2 = erro de uso/leitura.
#
# Duas coisas sao separadas aqui:
# - integridade: o digest do arquivo precisa bater com a assinatura (TRUST_E_BAD_DIGEST quando o
#   arquivo foi mexido depois de assinado). Isso vale sempre, com ou sem -TrustRoot.
# - confianca: a cadeia do certificado ate uma raiz que a maquina confia. Sem -TrustRoot so passa
#   quando o Windows diz que a assinatura e confiavel. Com -TrustRoot (thumbprints de raizes
#   aceitas) a cadeia e aceita por pin; o pin e na raiz de verdade da cadeia, nao no certificado
#   do signatario nem numa CA intermediaria, e so vale quando a cadeia chegou inteira na raiz
#   (sem PartialChain). Mesmo assim um arquivo adulterado continua falhando.
param(
  [Parameter(Mandatory)][string]$Path,
  [string]$Publisher,
  [string]$TrustRoot,
  [switch]$RequireTimestamp
)
$ErrorActionPreference = "Stop"

if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { Write-Host "verify-signature: arquivo ausente: $Path" -ForegroundColor Red; exit 2 }

# WinVerifyTrust: o mesmo caminho do Windows quando ele abre o painel de assinaturas.
# A estrutura correta e WINTRUST_DATA (que aponta para WINTRUST_FILE_INFO); depois da verificacao
# o estado do provedor e fechado com WTD_STATEACTION_CLOSE antes de liberar a memoria.
if (-not ("WinRust.WinTrust" -as [type])) {
  Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;

namespace WinRust {
public static class WinTrust {
  [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
  public struct WINTRUST_FILE_INFO {
    public uint cbStruct;
    public IntPtr pcwszFilePath;
    public IntPtr hFile;
    public IntPtr pgKnownSubject;
  }

  [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
  public struct WINTRUST_DATA {
    public uint cbStruct;
    public IntPtr pPolicyCallbackData;
    public IntPtr pSIPClientData;
    public uint dwUIChoice;
    public uint fdwRevocationChecks;
    public uint dwUnionChoice;
    public IntPtr pFile;
    public uint dwStateAction;
    public IntPtr hWVTStateData;
    public IntPtr pwszURLReference;
    public uint dwProvFlags;
    public uint dwUIContext;
    public IntPtr pSignatureSettings;
  }

  const uint WTD_UI_NONE = 2;
  const uint WTD_REVOKE_NONE = 0;
  const uint WTD_CHOICE_FILE = 1;
  const uint WTD_STATEACTION_VERIFY = 1;
  const uint WTD_STATEACTION_CLOSE = 2;
  const uint WTD_SAFER_FLAG = 0x00000100;

  [DllImport("wintrust.dll", CharSet = CharSet.Unicode, SetLastError = true, ExactSpelling = true)]
  static extern uint WinVerifyTrust(IntPtr hwnd, [MarshalAs(UnmanagedType.LPStruct)] Guid action, IntPtr data);

  public static uint Verify(string file) {
    IntPtr pPath = Marshal.StringToHGlobalUni(file);
    IntPtr pFile = Marshal.AllocHGlobal(Marshal.SizeOf(typeof(WINTRUST_FILE_INFO)));
    var fi = new WINTRUST_FILE_INFO { cbStruct = (uint)Marshal.SizeOf(typeof(WINTRUST_FILE_INFO)), pcwszFilePath = pPath };
    Marshal.StructureToPtr(fi, pFile, false);
    IntPtr pData = Marshal.AllocHGlobal(Marshal.SizeOf(typeof(WINTRUST_DATA)));
    var data = new WINTRUST_DATA {
      cbStruct = (uint)Marshal.SizeOf(typeof(WINTRUST_DATA)),
      dwUIChoice = WTD_UI_NONE,
      fdwRevocationChecks = WTD_REVOKE_NONE,
      dwUnionChoice = WTD_CHOICE_FILE,
      pFile = pFile,
      dwStateAction = WTD_STATEACTION_VERIFY,
      dwProvFlags = WTD_SAFER_FLAG,
      dwUIContext = 0
    };
    Marshal.StructureToPtr(data, pData, false);
    Guid action = new Guid("00AAC56B-CD44-11d0-8CC2-00C04FC295EE");
    uint status;
    try {
      status = WinVerifyTrust(IntPtr.Zero, action, pData);
    } finally {
      // fecha o estado que o provedor de seguranca deixou aberto, sem perder o que ele escreveu
      IntPtr actionField = IntPtr.Add(pData, (int)Marshal.OffsetOf(typeof(WINTRUST_DATA), "dwStateAction"));
      Marshal.WriteInt32(actionField, unchecked((int)WTD_STATEACTION_CLOSE));
      WinVerifyTrust(IntPtr.Zero, action, pData);
      Marshal.FreeHGlobal(pData);
      Marshal.FreeHGlobal(pFile);
      Marshal.FreeHGlobal(pPath);
    }
    return status;
  }
}
}
'@
}

try { $status = [WinRust.WinTrust]::Verify((Resolve-Path -LiteralPath $Path).Path) }
catch { Write-Host ("verify-signature: nao foi possivel verificar: " + $_.Exception.Message) -ForegroundColor Red; exit 2 }

try { $sig = Get-AuthenticodeSignature -LiteralPath $Path }
catch { Write-Host ("verify-signature: nao foi possivel ler a assinatura: " + $_.Exception.Message) -ForegroundColor Red; exit 2 }

"arquivo: $Path"
"digest: 0x{0:X8}" -f $status
"status: $($sig.Status)"
"signer: $($sig.SignerCertificate.Subject)"
"thumbprint: $($sig.SignerCertificate.Thumbprint)"
"emissor: $($sig.SignerCertificate.Issuer)"
"validade: $($sig.SignerCertificate.NotAfter)"
"timestamp: $($sig.TimeStamperCertificate.Subject)"

if (-not $sig.SignerCertificate) { Write-Host "verify-signature: sem assinatura" -ForegroundColor Red; exit 1 }

# integridade: o digest do arquivo tem de bater com a assinatura, sempre
# 0x80096010: o digest nao bate (o arquivo foi mexido depois de assinado)
$BAD_DIGEST = 0x80096010
# 0x800B0100: nao ha assinatura nenhuma
$NO_SIGNATURE = 0x800B0100
if ($status -eq $BAD_DIGEST) { Write-Host "verify-signature: arquivo alterado depois de assinado (digest nao bate)" -ForegroundColor Red; exit 1 }
if ($status -eq $NO_SIGNATURE) { Write-Host "verify-signature: sem assinatura" -ForegroundColor Red; exit 1 }
if ($sig.Status -eq "HashMismatch") { Write-Host "verify-signature: arquivo alterado depois de assinado (hash nao bate)" -ForegroundColor Red; exit 1 }

# cadeia: a raiz de verdade (o ultimo elemento) e o que -TrustRoot compara
$chain = New-Object System.Security.Cryptography.X509Certificates.X509Chain
$chain.ChainPolicy.RevocationMode = [System.Security.Cryptography.X509Certificates.X509RevocationMode]::NoCheck
$chain.ChainPolicy.VerificationFlags = [System.Security.Cryptography.X509Certificates.X509VerificationFlags]::AllowUnknownCertificateAuthority
$null = $chain.Build($sig.SignerCertificate)
$elements = @($chain.ChainElements)
# a raiz de verdade so conta quando a cadeia chegou inteira nela: um elemento com PartialChain
# significa que o motor de cadeia parou no meio, e o ultimo elemento nao e a raiz
$chainComplete = $true
foreach ($e in $elements) {
  foreach ($s in $e.ChainElementStatus) {
    if ($s.Status.ToString() -eq "PartialChain") { $chainComplete = $false }
  }
}
$rootThumbprint = ""
if ($elements.Count -gt 0 -and $chainComplete) {
  $last = $elements[$elements.Count - 1].Certificate
  # uma raiz e auto-assinada; um ultimo elemento que nao e auto-assinado e uma CA intermediaria
  if ($last.Subject -eq $last.Issuer) { $rootThumbprint = $last.Thumbprint.ToUpper() }
}
"cadeia: $($elements.Count) elemento(s), completa: $(if ($chainComplete) { "sim" } else { "nao" }), raiz $rootThumbprint"
foreach ($e in $elements) { "  - $($e.Certificate.Subject) [$($e.Certificate.Thumbprint)]" }
$chainStatus = @($chain.ChainStatus | ForEach-Object { $_.Status.ToString() })
if ($chainStatus.Count -gt 0) { "cadeia: $($chainStatus -join ', ')" }

# confianca: o Windows confia na assinatura (status 0) ou a raiz esta pinada
$trusted = ($status -eq 0)
$viaPin = $false
if (-not $trusted) {
  $roots = @($TrustRoot -split "," | ForEach-Object { $_.Trim().ToUpper() } | Where-Object { $_ })
  if ($roots.Count -gt 0 -and $rootThumbprint -and ($roots -contains $rootThumbprint)) {
    # o pin cobre so a confianca da raiz: um certificado expirado ou revogado continua barrando
    $blocking = @($chainStatus | Where-Object { $_ -ne "UntrustedRoot" -and $_ -ne "RevocationStatusUnknown" -and $_ -ne "OfflineRevocation" })
    if ($blocking.Count -eq 0) {
      $trusted = $true
      $viaPin = $true
      "confianca: raiz pinada ($rootThumbprint)"
    }
    else {
      "confianca: raiz pinada, mas a cadeia tem problema: $($blocking -join ', ')"
    }
  }
}
if (-not $trusted) { Write-Host ("verify-signature: assinatura nao confiavel (digest 0x{0:X8}, status {1})" -f $status, $sig.Status) -ForegroundColor Red; exit 1 }

if ($Publisher) {
  if ($sig.SignerCertificate.Subject.IndexOf($Publisher, [System.StringComparison]::OrdinalIgnoreCase) -lt 0) {
    Write-Host "verify-signature: signatario inesperado: $($sig.SignerCertificate.Subject)" -ForegroundColor Red
    exit 1
  }
}

if ($RequireTimestamp -and -not $sig.TimeStamperCertificate) {
  Write-Host "verify-signature: sem timestamp" -ForegroundColor Red
  exit 1
}

"verify-signature: OK"
exit 0