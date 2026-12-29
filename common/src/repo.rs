//! The repository this build belongs to.
//!
//! One place names the fork: the releases it publishes, the developer pre-release and the
//! community content it serves. A build that trusts another repository's content is a build
//! that installs another project's binaries, so every endpoint comes from here.

/// `owner/name` of the repository that publishes the releases and the content.
pub const REPO: &str = "RAGton/WinRust-ragton";

/// The signed releases of `REPO` (`{RELEASES_BASE}/latest/download/manifest.txt` is the manifest).
pub const RELEASES_BASE: &str = "https://github.com/RAGton/WinRust-ragton/releases";

/// The rolling developer pre-release of `REPO`.
pub const DEV_RELEASE_BASE: &str = "https://github.com/RAGton/WinRust-ragton/releases/download/dev";

/// The path prefix of the developer pre-release assets (the anonymous download allowlist).
pub const DEV_RELEASE_PATH: &str = "/RAGton/WinRust-ragton/releases/download/dev/";

/// The prefix of a commit page of `REPO`.
pub const COMMIT_URL_PREFIX: &str = "https://github.com/RAGton/WinRust-ragton/commit/";

/// The prefix of an Actions run page of `REPO`.
pub const RUN_URL_PREFIX: &str = "https://github.com/RAGton/WinRust-ragton/actions/runs/";

/// The mod catalog of `REPO` (`mods/` on `main`).
pub const MODS_STORE: &str = "https://raw.githubusercontent.com/RAGton/WinRust-ragton/main/mods/";

/// How the mods work (the README of `mods/`).
pub const MODS_HOWTO: &str = "https://github.com/RAGton/WinRust-ragton/blob/main/mods/README.md";

/// The app store index of `REPO` (`store/` on `main`).
pub const STORE_APPS: &str = "https://raw.githubusercontent.com/RAGton/WinRust-ragton/main/store/";

/// The remote deny list of the app store.
pub const STORE_DENY_LIST: &str = "https://raw.githubusercontent.com/RAGton/WinRust-ragton/main/store/deny.txt";

#[cfg(test)]
mod tests {
    use crate::dev_updates::{DEV_RELEASE_BASE, OFFICIAL_REPO, is_allowed_dev_release_url};
    use crate::install::RELEASE_BASE;
    use crate::mods::{DENY_LIST, HOWTO, STORE, STORE_APPS};

    /// The repository this fork publishes from.
    const FORK: &str = "RAGton/WinRust-ragton";
    /// The upstream repository this fork was made from: never a trusted source here.
    const UPSTREAM: &str = "HuhDept/WinRust";

    #[test]
    fn every_update_endpoint_points_at_the_fork() {
        assert_eq!(OFFICIAL_REPO, FORK);
        assert_eq!(RELEASE_BASE, format!("https://github.com/{FORK}/releases"));
        assert_eq!(DEV_RELEASE_BASE, format!("https://github.com/{FORK}/releases/download/dev"));
        assert_eq!(STORE, format!("https://raw.githubusercontent.com/{FORK}/main/mods/"));
        assert_eq!(HOWTO, format!("https://github.com/{FORK}/blob/main/mods/README.md"));
        assert_eq!(STORE_APPS, format!("https://raw.githubusercontent.com/{FORK}/main/store/"));
        assert_eq!(DENY_LIST, format!("https://raw.githubusercontent.com/{FORK}/main/store/deny.txt"));
    }

    #[test]
    fn no_endpoint_points_at_the_upstream_repository() {
        for url in [RELEASE_BASE, DEV_RELEASE_BASE, STORE, HOWTO, STORE_APPS, DENY_LIST] {
            assert!(!url.contains(UPSTREAM), "{url}");
        }
    }

    #[test]
    fn the_developer_allowlist_serves_the_fork_only() {
        assert!(is_allowed_dev_release_url(&format!("https://github.com/{FORK}/releases/download/dev/WinRust-x64.exe")));
        assert!(!is_allowed_dev_release_url(&format!("https://github.com/{UPSTREAM}/releases/download/dev/WinRust-x64.exe")));
    }
}
