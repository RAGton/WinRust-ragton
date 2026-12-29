# Code signing

**Status:** releases of this fork are **not code-signed with Authenticode**, so Windows SmartScreen may warn
about them and antivirus software may flag the binaries. This fork has no SignPath credentials, so the
Authenticode layer is optional here; the layer the auto-updater checks (the signed release manifest) is
mandatory. Upstream intends to apply to the SignPath Foundation. If accepted, this applies to signed releases:

> Free code signing provided by [SignPath.io](https://about.signpath.io/), certificate by [SignPath Foundation](https://signpath.org/)

## What a signed release is

Two independent layers. The manifest layer is mandatory in every release; the Authenticode layer is optional
in this fork (see *Status* above) but present in upstream releases:

| Layer | Signs | What it proves | What it does not prove |
|---|---|---|---|
| Authenticode (SignPath) | every `.exe` | the binary was built by this project and was not changed after signing | nothing about the update manifest |
| Release manifest (ed25519, `tools/winrust-sign`) | `manifest.txt` | the exact file list and hashes of the release | nothing about the Windows publisher |

The Windows publisher comes from the Authenticode layer. The auto-updater trusts the manifest layer
and ignores Authenticode entirely (`src/update/manifest.rs`, `src/update/mod.rs`).

## The trust chain, step by step

1. The build runs in GitHub Actions on a GitHub-hosted runner (`.github/workflows/release-signed.yml`).
2. The unsigned installer is uploaded as a workflow artifact.
3. SignPath checks the origin of that artifact (its connector verifies the build really came from a
   GitHub Actions job, with the origin metadata provided by GitHub and not by the build script).
4. A named approver (see *Team* below) approves the signing request in SignPath.
5. SignPath signs the binary with its certificate and hands the signed bytes back to the workflow.
6. `scripts/verify-signature.ps1` verifies the result. A failure stops the job: nothing signed is
   published without passing the check.
7. `scripts/make-release-manifest.ps1` writes `manifest.txt` from the **final** bytes (the hash of an
   unsigned binary does not match a signed one, so the manifest has to be generated after signing) and
   signs it with the ed25519 key.
8. Only then is the release created and published (not a draft): the auto-updater reads
`{base}/latest/download/manifest.txt`, and `/releases/latest` ignores drafts.

## Checking a release yourself

```powershell
# o que o Windows ve
Get-AuthenticodeSignature .\WinRust.exe | Format-List Status, SignerCertificate, TimeStamperCertificate

# o verificador do projeto: integridade (o digest bate?) e confianca (a cadeia e confiavel?)
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\verify-signature.ps1 -Path .\WinRust.exe

# com a raiz pinada, quando a maquina ainda nao confia na cadeia
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\verify-signature.ps1 -Path .\WinRust.exe -TrustRoot <thumbprint-da-raiz>
```

`verify-signature.ps1` separates two things that are often confused:

- **integrity**: the digest of the file matches the signature (`TRUST_E_BAD_DIGEST` when the file was
  changed after it was signed). This always has to hold, pinned root or not.
- **trust**: the chain reaches a root the machine trusts. Without `-TrustRoot` only a signature Windows
  itself calls trustworthy passes; with `-TrustRoot` the chain is accepted by pinning the root of the
  chain (not the signer certificate). A tampered file still fails either way.

Exit codes: `0` signed and trustworthy, `1` missing, tampered or from another signer, `2` usage error.

## Setting up SignPath (one time, by a maintainer)

1. Apply at [signpath.org](https://signpath.org/) for the free open source certificate.
2. In SignPath, create the organization and the project, add the predefined **GitHub.com** trusted
   build system and link it to the project, and install the [SignPath GitHub App](https://github.com/apps/signpath)
   on the repository.
3. Create a signing policy (`release-signing`) and an artifact configuration that signs the installer:
   `scripts/signpath/artifact-configuration.xml` (`<zip-file>` root, one `<pe-file>` entry for
   `WinRust.exe` with `<authenticode-sign/>`).
4. Create an API token with submitter permission and add it as the repository secret
   `SIGNPATH_API_TOKEN`.
5. Add the repository variables `SIGNPATH_ORGANIZATION_ID`, `SIGNPATH_PROJECT_SLUG`,
   `SIGNPATH_SIGNING_POLICY_SLUG` and `SIGNPATH_ARTIFACT_CONFIGURATION_SLUG`.
   `SIGNPATH_ROOT_THUMBPRINT` and `SIGNPATH_PUBLISHER` are optional: they pin the root of the chain
   and the expected signer for `verify-signature.ps1`.
6. Push a `v*` tag. The approver gets a request in SignPath; after the approval the workflow
   continues on its own.

Until these exist, the workflow still builds and verifies, but the gate at the end refuses to publish a
release **without a signed manifest**: the manifest is what the auto-updater checks, and a release the
auto-updater refuses is worse than no release at all. The gate has no override. The Authenticode step is
skipped when SignPath is not configured, and the release is published without it (antivirus and SmartScreen
may flag the binary).

## The manifest key

The manifest is signed with ed25519. The public half is committed (`update-key.pub`) and embedded in
the installer (`src/update/mod.rs`), so the installer only accepts manifests signed by the matching
private key. The private half never enters the repository: it lives in
`%USERPROFILE%\.winrust\update-signing.key` on the machine of the person who cuts the release.

`tools/winrust-sign sign-env` refuses any private key that does not match `update-key.pub`, so a
wrong key fails loudly instead of producing manifests nobody can verify.

For a fork there are two honest options:

- keep the upstream key: the fork follows upstream releases and cannot sign its own manifest
  (the private key is not in the fork);
- own the key: generate a new pair, replace `update-key.pub` and keep the private half private. The
  installer then trusts only the fork's own releases, which is what a fork that publishes its own
  releases wants.

**This fork owns its key.** `update-key.pub` is the public half of a pair whose private half lives only in
`%USERPROFILE%\.winrust\update-signing.key` on the release machine; the CI receives it as the
`WINRUST_MANIFEST_SIGNING_KEY` secret. The Developer Channel has its own separate key
(`dev-update-key.pub`, private half in `%USERPROFILE%\.winrust\dev-update-signing.key`, secret
`WINRUST_DEV_SIGNING_KEY` in the `dev-channel` environment). The community content has a third key
(`content-key.pub`, see `docs/content-signing.md`). The three keys are never interchangeable.

## Why signing matters

Unsigned Windows binaries built by CI can be flagged by antivirus software, and Windows SmartScreen
warns about unknown publishers. A code signing certificate is the fix: it gives the binary a
publisher that the system can check. Obfuscating or packing the binaries to get past a heuristic is
not, and neither is asking users to disable their antivirus.

When a signed binary is still flagged, that is a false positive: report it to the vendor with the
signature details (`Get-AuthenticodeSignature`), and keep the hash of the file so the report can be
matched with the build.

## Team

| Role | Who |
|---|---|
| Committers (write access) | [Lemxy](https://github.com/Lemxy), [Gh0st2222](https://github.com/Gh0st2222), [theguy000](https://github.com/theguy000), [ValkyrieOS](https://github.com/ValkyrieOS) |
| Reviewers (changes from non-committers) | the committers above |
| Approvers (each signing request) | [Lemxy](https://github.com/Lemxy) |

## Privacy

WinRust has no telemetry, analytics or accounts. It connects to the network only as follows:

| When | Where | What for |
|---|---|---|
| The installer window opens, or you check for updates | GitHub (this repository's releases) | to see whether a newer version exists |
| At boot and daily, once a component is installed | GitHub (this repository's releases) | automatic updates. Turn off with `WinRust.exe autoupdate off` |
| Windows reports that there is no internet, while the WinRust bar runs | TCP connection to `1.1.1.1` or `8.8.8.8`, port 443, no data sent | to check the network icon against reality |
| You open the mod store or install a mod | GitHub (`raw.githubusercontent.com`) | the mod list and mod files |
| You use the app store | GitHub for the app list and block list; the download address given in the app's manifest | to show and install community apps |
| You switch on Rusty lyrics and Spotify plays a song | [LRCLIB](https://lrclib.net) (`lrclib.net`) | the song's artist, title and length, to get its lyrics. Off until you switch it on |
| A mod that you installed asks for data | only the hosts named in the mod's `net:` permission | whatever the mod does |
| You set an upload address for screenshots | that address only | to upload your screenshot. Nothing is sent without it |
| You turn on the weekly `winget upgrade` | the sources configured in winget | to update your apps |

As with any web request, the servers above see your IP address. Their own privacy policies apply, for
example [GitHub's](https://docs.github.com/en/site-policy/privacy-policies/github-general-privacy-statement).

Community `.txt` mods run arbitrary commands and can use the network in any way. Read a mod before you
install it.

## System changes and removal

What each component changes in Windows is listed in the [README](README.md#what-gets-installed).
Components can be removed in the installer or with `WinRust.exe uninstall <name>`. The exception is
**purge**, which removes bundled Windows apps and cannot be undone.
