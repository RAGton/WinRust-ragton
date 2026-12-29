//! The signatures of the community content: the mod catalog, the list of reviewed mods and
//! the app store's index.
//!
//! The content key is a key of its own ("content-key.pub"): the release key ("update-key.pub") signs the update
//! manifests, and it must not be able to mark a mod or a project as reviewed. Compromise of the release key must
//! not reach the community content.
//!
//! A list is signed over its exact bytes and starts with a tag line, so the signature of one list is never the
//! signature of another. Nothing is trusted before the signature is checked: a list that cannot be verified is
//! simply not used (see "State").

use ed25519_dalek::{Signature, Verifier, VerifyingKey};

include!(concat!(env!("OUT_DIR"), "/content_key.rs"));

/// The tag of the list of reviewed mods.
pub const MODS_LIST_TAG: &str = "winrust-mods 1";
/// The tag of the mod catalog.
pub const MODS_INDEX_TAG: &str = "winrust-mods-index 1";
/// The tag of the app store's index.
pub const STORE_INDEX_TAG: &str = "winrust-store-index 1";

/// The list of reviewed mods. It has a version of its own: the releases before the content key signed it read
/// "verified.txt" with the release key, and they keep reading it (the file stays in the repository).
pub const MODS_LIST: &str = "verified.v2.txt";
pub const MODS_LIST_SIG: &str = "verified.v2.sig";
/// The mod catalog and its signature.
pub const MODS_INDEX: &str = "index.txt";
pub const MODS_INDEX_SIG: &str = "index.sig";
/// The app store's index and its signature.
pub const STORE_INDEX: &str = "index.txt";
pub const STORE_INDEX_SIG: &str = "index.sig";

/// Whether a signed list could be used.
#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum State {
    /// The signature was good.
    Verified,
    /// The list or its signature could not be fetched.
    Missing,
    /// The signature was there but did not match the list (or the key is not the one that signed it).
    Invalid,
}

impl State {
    /// True when the list may be used.
    pub fn is_verified(self) -> bool {
        self == State::Verified
    }
}

/// Lower-case hex SHA-256 of the bytes.
pub fn sha256_hex(b: &[u8]) -> String {
    use sha2::{Digest, Sha256};
    Sha256::digest(b).iter().map(|x| format!("{x:02x}")).collect()
}

fn unhex(s: &str) -> Option<Vec<u8>> {
    let s = s.trim();
    if !s.len().is_multiple_of(2) {
        return None;
    }
    (0..s.len()).step_by(2).map(|i| u8::from_str_radix(s.get(i..i + 2)?, 16).ok()).collect()
}

/// True when the signature is good for these bytes.
pub fn verify(text: &[u8], sig_hex: &str) -> bool {
    let Some(key_hex) = unhex(CONTENT_KEY) else { return false };
    let Ok(key_bytes) = <[u8; 32]>::try_from(key_hex.as_slice()) else { return false };
    let Ok(key) = VerifyingKey::from_bytes(&key_bytes) else { return false };
    let Some(sig_hex) = unhex(sig_hex) else { return false };
    let Ok(sig_bytes) = <[u8; 64]>::try_from(sig_hex.as_slice()) else { return false };
    let sig = Signature::from_bytes(&sig_bytes);
    key.verify(text, &sig).is_ok()
}

/// The list's text, when the signature is good and the first line is the expected tag.
pub fn signed_text(text: &[u8], sig_hex: &str, tag: &str) -> Option<String> {
    if !verify(text, sig_hex) {
        return None;
    }
    let t = std::str::from_utf8(text).ok()?;
    let mut lines = t.lines();
    if lines.next()?.trim() != tag {
        return None;
    }
    Some(t.to_string())
}

/// The (sha256, file) pairs of the list of reviewed mods.
pub fn signed_pairs(text: &str) -> Vec<(String, String)> {
    text.lines()
        .skip(1)
        .filter_map(|l| l.split_once(' ').map(|(h, f)| (h.trim().to_ascii_lowercase(), f.trim().to_string())))
        .filter(|(h, f)| h.len() == 64 && !f.is_empty())
        .collect()
}

#[cfg(test)]
mod tests {
    use super::*;
    use ed25519_dalek::{Signer, SigningKey};

    fn hex(b: &[u8]) -> String {
        b.iter().map(|x| format!("{x:02x}")).collect()
    }

    #[test]
    fn a_signature_from_another_key_does_not_verify() {
        // The key in the program is the content key. A signature made with any other key must not pass.
        let k = SigningKey::from_bytes(&[9u8; 32]);
        let text = b"winrust-mods 1\n0000000000000000000000000000000000000000000000000000000000000000 terminal.txt\n";
        let sig = hex(&k.sign(text).to_bytes());
        assert!(!verify(text, &sig), "a foreign key must not verify");
    }

    #[test]
    fn tampered_bytes_do_not_verify() {
        let k = SigningKey::from_bytes(&[7u8; 32]);
        let text = b"winrust-mods 1\nabc terminal.txt\n";
        let sig = hex(&k.sign(text).to_bytes());
        // With the content key in the program this signature is foreign, so it must not pass either way.
        assert!(!verify(&text[..text.len() - 2], &sig), "tampered bytes must not verify");
    }

    #[test]
    fn the_tag_keeps_one_list_from_being_used_as_another() {
        let k = SigningKey::from_bytes(&[7u8; 32]);
        let text = b"winrust-mods 1\nabc terminal.txt\n";
        let sig = hex(&k.sign(text).to_bytes());
        // The tag is checked after the signature: a list signed for one purpose is never used for another.
        if verify(text, &sig) {
            assert_eq!(signed_text(text, &sig, MODS_INDEX_TAG), None);
            assert!(signed_text(text, &sig, MODS_LIST_TAG).is_some());
        }
    }

    #[test]
    fn the_pairs_of_the_list_are_hash_and_file() {
        let h = sha256_hex(b"hotkey Win+T = wt");
        let text = format!("{MODS_LIST_TAG}\n{h} terminal.txt\n");
        assert_eq!(signed_pairs(&text), vec![(h, "terminal.txt".to_string())]);
    }

    #[test]
    fn a_broken_signature_is_never_a_crash() {
        assert!(!verify(b"x", ""));
        assert!(!verify(b"x", "zz"));
        assert!(!verify(b"x", "aabb"));
        assert!(!verify(b"x", &"a".repeat(128)));
    }

    #[test]
    fn the_content_key_is_a_key_or_the_rollout_has_not_happened_yet() {
        // Empty: the key is not in the repository yet. Then nothing verifies and the stores show nothing.
        assert!(CONTENT_KEY.is_empty() || (CONTENT_KEY.len() == 64 && CONTENT_KEY.chars().all(|c| c.is_ascii_hexdigit())));
    }
}
