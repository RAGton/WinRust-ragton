# Content signing

The community content of WinRust is the mod catalog, the list of reviewed mods and the app store's index. Each of
them says what may be shown or installed, so each of them is signed and read only when the signature is good.

## Two keys, two purposes

| Key | File | Signs | Private half |
|---|---|---|---|
| Release key | `update-key.pub` | the update manifests (`manifest.txt`) | `%USERPROFILE%\.winrust\update-signing.key` |
| Content key | `content-key.pub` | the mod catalog, the list of reviewed mods, the app store's index | `%USERPROFILE%\.winrust\content-signing.key` |

The keys are separate on purpose: the release key is baked into every installed copy and travels with every release,
while the content key only says "a moderator looked at this mod" and "this project is approved". Compromise of the
release key must not be able to mark a mod or a project as reviewed.

The public half is in the repository (`content-key.pub`); the private half never is. A clone without the file (or
a build from before the rollout) gets an empty key: every signature then fails and the stores show nothing (fail
closed, never open).

## The rollout (once, by the owner)

```powershell
# 1. the key pair: the public half goes into the repository, the private half stays offline
$env:WINRUST_SIGNING_KEY = "$env:USERPROFILE\.winrust\content-signing.key"
.\target\release\winrust-sign.exe keygen content-key.pub

# 2. sign the three lists
powershell -ExecutionPolicy Bypass -File scripts\sign-content.ps1

# 3. commit content-key.pub and the three signatures together
#    mods\verified.v2.sig, mods\index.sig, store\index.sig
```

The public key and the three signatures are part of this change, so the stores work as before and a list whose
signature does not verify is never shown. What the owner still has to do is keep the private half offline and back
it up: it is what marks a mod as checked and what approves a project in the store.

Both scripts sign with `winrust-sign sign-env`, which compares the private key with the committed `content-key.pub`
and refuses to sign when they do not match: a key that does not match fails here, not with a signature that nobody
can verify.

The signature is over the exact bytes GitHub serves, so the signed lists keep LF line ends (`.gitattributes`: `mods/** -text` and
`store/** -text`). `scripts\sign-content.ps1` refuses a file with CRLF line ends instead of signing bytes that will
never match.

## The transition

The releases before the content key read `mods/verified.txt` with the release key. That file stays in the repository
for them; the new builds read `mods/verified.v2.txt`, signed with the content key. When the old releases are out of
support, `mods/verified.txt` and `mods/verified.sig` can go.

## Reviewing a mod

```powershell
powershell -ExecutionPolicy Bypass -File scripts\sign-mods.ps1 name.rhai
```

It writes the file's SHA-256 into `mods/verified.v2.txt` and signs the list. WinRust shows "Checked by a moderator"
only for a mod whose downloaded bytes match the signed hash: a file changed after the review loses the mark and is
refused.

## What the code does

- `common/src/signed.rs` — the verification: the signature over the exact bytes, the tag line, and the state
  (`Verified`, `Missing`, `Invalid`).
- `common/src/mods.rs` — `catalog()`, `store_apps_catalog()` and `verified_mods()`: each one returns the state
  next to the list, and an unverified list comes back empty.
- `plugins/rust-search/src/bin/rs-launcher/mods.rs` — the store: an unverified catalog is not shown (the window says
  there is no connection and offers a retry), and an unverified list of reviewed mods leaves every mod unchecked with
  the reason said out loud in the install box.
