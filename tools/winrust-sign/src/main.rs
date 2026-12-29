//! Signs WinRust release manifests for the auto-updater (src/update).
//!   winrust-sign keygen <public key out>   new key pair; the private key goes to %USERPROFILE%\.winrust\update-signing.key
//!   winrust-sign sign <file> <signature out>
//! The private key never goes into the repository. Lose it and installed copies can no longer be updated automatically
//! (they would need a new installer with a new public key): keep a backup somewhere offline.
use ed25519_dalek::{Signature, Signer, SigningKey, Verifier, VerifyingKey};
use std::{env, fs, path::PathBuf, process::exit};

fn key_path() -> PathBuf {
    env::var_os("WINRUST_SIGNING_KEY").map(PathBuf::from).unwrap_or_else(|| PathBuf::from(env::var_os("USERPROFILE").unwrap_or_default()).join(r".winrust\update-signing.key"))
}

fn hex(b: &[u8]) -> String {
    b.iter().map(|x| format!("{x:02x}")).collect()
}

fn fail(m: &str) -> ! {
    eprintln!("winrust-sign: {m}");
    exit(1)
}

fn load_from_hex(raw: &str) -> Result<SigningKey, String> {
    let s = raw.trim();
    if s.len() != 64 {
        return Err("the key must be 64 hex characters".into());
    }
    let b: Vec<u8> = (0..64).step_by(2).filter_map(|i| s.get(i..i + 2).and_then(|h| u8::from_str_radix(h, 16).ok())).collect();
    let arr: [u8; 32] = b.try_into().map_err(|_| "the key file is damaged".to_string())?;
    Ok(SigningKey::from_bytes(&arr))
}

fn sign_with_expected_pub(raw_key: &str, data: &[u8], expected_pub: &str) -> Result<String, String> {
    let key = load_from_hex(raw_key)?;
    let want_pub = expected_pub.trim().to_ascii_lowercase();
    let got_pub = hex(key.verifying_key().as_bytes());
    if want_pub.len() != 64 || got_pub != want_pub {
        return Err("signing key does not match the committed public key".into());
    }
    Ok(hex(&key.sign(data).to_bytes()) + "\n")
}

/// Verifies an ed25519 signature over `data` against a hex public key.
/// Returns the reason when the signature does not hold.
fn verify_bytes(data: &[u8], sig_hex: &str, pub_hex: &str) -> Result<(), String> {
    let want_pub = pub_hex.trim().to_ascii_lowercase();
    let key_bytes: [u8; 32] = unhex(&want_pub)
        .and_then(|k| <[u8; 32]>::try_from(k).ok())
        .ok_or("the public key is not 64 hex characters")?;
    let key = VerifyingKey::from_bytes(&key_bytes).map_err(|_| "the public key is not a valid ed25519 key")?;
    let sig_bytes: [u8; 64] = unhex(sig_hex)
        .and_then(|s| <[u8; 64]>::try_from(s).ok())
        .ok_or("the signature is not 128 hex characters")?;
    key.verify(data, &Signature::from_bytes(&sig_bytes)).map_err(|_| "the signature does not match the public key".to_string())
}

fn unhex(s: &str) -> Option<Vec<u8>> {
    let s = s.trim();
    if !s.len().is_multiple_of(2) {
        return None;
    }
    (0..s.len()).step_by(2).map(|i| u8::from_str_radix(s.get(i..i + 2)?, 16).ok()).collect()
}

fn load() -> SigningKey {
    let p = key_path();
    let s = fs::read_to_string(&p).unwrap_or_else(|e| fail(&format!("{}: {e}", p.display())));
    load_from_hex(&s).unwrap_or_else(|e| fail(&e))
}

fn main() {
    let a: Vec<String> = env::args().skip(1).collect();
    match a.iter().map(String::as_str).collect::<Vec<_>>().as_slice() {
        ["keygen", out] => {
            let p = key_path();
            if p.exists() {
                fail(&format!("{} already exists: refusing to replace a key that installed copies trust", p.display()));
            }
            let mut seed = [0u8; 32];
            getrandom::getrandom(&mut seed).unwrap_or_else(|e| fail(&e.to_string()));
            let k = SigningKey::from_bytes(&seed);
            fs::create_dir_all(p.parent().unwrap()).unwrap_or_else(|e| fail(&e.to_string()));
            fs::write(&p, hex(&seed)).unwrap_or_else(|e| fail(&e.to_string()));
            fs::write(out, hex(k.verifying_key().as_bytes()) + "\n").unwrap_or_else(|e| fail(&e.to_string()));
            println!("private key: {} (back it up offline)\npublic key: {out}", p.display());
        }
        ["sign", file, out] => {
            let data = fs::read(file).unwrap_or_else(|e| fail(&format!("{file}: {e}")));
            fs::write(out, hex(&load().sign(&data).to_bytes()) + "\n").unwrap_or_else(|e| fail(&e.to_string()));
        }
        ["verify", file, sig, pub_file] => {
            let data = fs::read(file).unwrap_or_else(|e| fail(&format!("{file}: {e}")));
            let sig = fs::read_to_string(sig).unwrap_or_else(|e| fail(&format!("{sig}: {e}")));
            let pub_hex = fs::read_to_string(pub_file).unwrap_or_else(|e| fail(&format!("{pub_file}: {e}")));
            verify_bytes(&data, &sig, &pub_hex).unwrap_or_else(|e| fail(&e));
            println!("signature ok: {file}");
        }
        ["sign-env", var, file, out, pub_file] => {
            let raw = env::var(var).unwrap_or_else(|_| fail(&format!("environment variable {var} is not set")));
            let want_pub = fs::read_to_string(pub_file).unwrap_or_else(|e| fail(&format!("{pub_file}: {e}")));
            let data = fs::read(file).unwrap_or_else(|e| fail(&format!("{file}: {e}")));
            let sig = sign_with_expected_pub(&raw, &data, &want_pub).unwrap_or_else(|e| fail(&e));
            fs::write(out, sig).unwrap_or_else(|e| fail(&e.to_string()));
        }
        _ => fail("usage: winrust-sign keygen <public key out> | sign <file> <signature out> | sign-env <env var> <file> <signature out> <public key file> | verify <file> <signature> <public key file>"),
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use ed25519_dalek::{Signature, Verifier};

    #[test]
    fn sign_env_verifies_matching_public_key_and_rejects_mismatch_or_bad_hex() {
        let sk = SigningKey::from_bytes(&[7u8; 32]);
        let sk_hex = hex(&[7u8; 32]);
        let pk_hex = hex(sk.verifying_key().as_bytes());
        let other_pk = hex(SigningKey::from_bytes(&[9u8; 32]).verifying_key().as_bytes());

        let sig_hex = sign_with_expected_pub(&sk_hex, b"manifest-body", &pk_hex).unwrap();
        let sig_bytes: [u8; 64] = (0..64).map(|i| u8::from_str_radix(&sig_hex[i * 2..i * 2 + 2], 16).unwrap()).collect::<Vec<_>>().try_into().unwrap();
        assert!(sk.verifying_key().verify(b"manifest-body", &Signature::from_bytes(&sig_bytes)).is_ok());

        assert!(sign_with_expected_pub(&sk_hex, b"manifest-body", &other_pk).is_err());
        assert!(sign_with_expected_pub(&sk_hex, b"manifest-body", "").is_err());
        assert!(sign_with_expected_pub("not-hex", b"manifest-body", &pk_hex).is_err());
    }

    #[test]
    fn verify_accepts_a_good_signature_and_refuses_a_tampered_body_or_another_key() {
        let sk = SigningKey::from_bytes(&[7u8; 32]);
        let pk_hex = hex(sk.verifying_key().as_bytes());
        let body = b"winrust-manifest 1\nversion v1.0.0\n";
        let sig_hex = hex(&sk.sign(body).to_bytes());

        assert!(verify_bytes(body, &sig_hex, &pk_hex).is_ok(), "a good signature must verify");
        assert!(verify_bytes(b"winrust-manifest 1\nversion v1.0.1\n", &sig_hex, &pk_hex).is_err(), "a changed body must not verify");
        let other = hex(SigningKey::from_bytes(&[9u8; 32]).verifying_key().as_bytes());
        assert!(verify_bytes(body, &sig_hex, &other).is_err(), "a foreign key must not verify");
        assert!(verify_bytes(body, "zz", &pk_hex).is_err(), "a broken signature must not verify");
        assert!(verify_bytes(body, &sig_hex, "").is_err(), "an empty public key must not verify");
    }
}
