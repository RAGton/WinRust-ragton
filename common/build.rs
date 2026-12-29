//! The content key: the public half of the key that signs the community content (the mod
//! catalog, the list of reviewed mods, the app store's index). It lives in the repository root, next to
//! "update-key.pub" (the release key, which signs the update manifests).
//!
//! A clone without the key (before the rollout) gets an empty one: every signature then fails and the stores show
//! nothing. Fail closed, never open. See docs\content-signing.md.
use std::{env, fs, path::Path};

fn main() {
    let out_dir = env::var("OUT_DIR").unwrap();
    let out = Path::new(&out_dir);
    let root = Path::new(env!("CARGO_MANIFEST_DIR")).parent().unwrap().to_path_buf();
    let key = root.join("content-key.pub");
    println!("cargo:rerun-if-changed={}", key.display());
    let text = fs::read_to_string(&key).unwrap_or_default();
    let text = text.trim();
    fs::write(out.join("content_key.rs"), format!("pub const CONTENT_KEY: &str = {text:?};\n")).unwrap();
}
