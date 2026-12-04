//! Browsers, for `MediaKeysConfig::browsers`: when one played last, the keys go to macOS,
//! which hands them to the page through the browser's own media controls (the web's Media
//! Session), so YouTube and the like work without Turbo scripting the browser.
//!
//! Browsers don't announce playback the way Spotify and Music do, so each key press asks
//! Core Audio whether a browser (or its helper process) is playing sound: public API, no
//! permission, about 3 ms. Core Audio's change listeners for a process's playing state
//! never fire for other apps' processes (seen on macOS 26), so this asks rather than
//! listens.

use std::thread;

use crate::launcher::audio;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub(crate) struct Browser {
    /// The app's bundle id. Its helpers' ids start with it (`com.google.Chrome.helper`).
    pub bundle_id: &'static str,
    /// Other processes that play its sound and don't share its prefix.
    helpers: &'static [&'static str],
}

pub(crate) const BROWSERS: &[Browser] = &[
    Browser {
        bundle_id: "com.apple.Safari",
        // WebKit plays a page's sound from its GPU process.
        helpers: &["com.apple.WebKit.GPU"],
    },
    Browser {
        bundle_id: "com.google.Chrome",
        helpers: &[],
    },
    Browser {
        bundle_id: "company.thebrowser.Browser",
        helpers: &[],
    },
    Browser {
        bundle_id: "company.thebrowser.dia",
        helpers: &[],
    },
    Browser {
        bundle_id: "com.brave.Browser",
        helpers: &[],
    },
    Browser {
        bundle_id: "com.microsoft.edgemac",
        helpers: &[],
    },
    Browser {
        bundle_id: "com.vivaldi.Vivaldi",
        helpers: &[],
    },
    Browser {
        bundle_id: "com.operasoftware.Opera",
        helpers: &[],
    },
    Browser {
        bundle_id: "org.chromium.Chromium",
        helpers: &[],
    },
    Browser {
        bundle_id: "org.mozilla.firefox",
        // Firefox plays a page's sound from its content processes.
        helpers: &["org.mozilla.plugincontainer"],
    },
];

/// The browser with this app bundle id.
pub(crate) fn browser(bundle_id: &str) -> Option<&'static Browser> {
    BROWSERS.iter().find(|b| b.bundle_id == bundle_id)
}

/// The browser a sound-playing process belongs to: the app itself, a helper whose id
/// extends the app's (case aside: Arc's helpers are lower case), or a known helper.
fn owner(process_bundle_id: &str) -> Option<&'static Browser> {
    let id = process_bundle_id.to_ascii_lowercase();
    BROWSERS.iter().find(|browser| {
        let app = browser.bundle_id.to_ascii_lowercase();
        let extends = id
            .strip_prefix(&app)
            .is_some_and(|rest| rest.is_empty() || rest.starts_with('.'));
        extends || browser.helpers.iter().any(|h| h.eq_ignore_ascii_case(&id))
    })
}

/// The browser playing sound right now, if any.
pub(crate) fn playing() -> Option<&'static Browser> {
    audio::processes()
        .into_iter()
        .find_map(|(id, bundle_id)| owner(&bundle_id).filter(|_| audio::is_playing(id)))
}

/// Brings Core Audio up in this process off the key path: the first query takes a few
/// hundred milliseconds, too long to hold a key press.
pub(crate) fn warm_up() {
    let _ = thread::Builder::new()
        .name("turbo-media-browsers".into())
        .spawn(|| drop(audio::processes()));
}

#[cfg(test)]
mod tests {
    use super::*;

    fn owner_id(process: &str) -> Option<&'static str> {
        owner(process).map(|b| b.bundle_id)
    }

    #[test]
    fn helpers_belong_to_their_browser() {
        assert_eq!(owner_id("com.google.Chrome"), Some("com.google.Chrome"));
        assert_eq!(
            owner_id("com.google.Chrome.helper"),
            Some("com.google.Chrome")
        );
        assert_eq!(
            owner_id("company.thebrowser.browser.helper"),
            Some("company.thebrowser.Browser")
        );
        assert_eq!(owner_id("com.apple.WebKit.GPU"), Some("com.apple.Safari"));
        assert_eq!(
            owner_id("org.mozilla.plugincontainer"),
            Some("org.mozilla.firefox")
        );
    }

    #[test]
    fn other_apps_and_lookalikes_are_not_browsers() {
        assert_eq!(owner_id("com.spotify.client"), None);
        assert_eq!(owner_id("com.anthropic.claudefordesktop.helper"), None);
        // A prefix only counts at a dot.
        assert_eq!(owner_id("com.google.Chromecast"), None);
    }

    /// Play something in a browser first.
    #[test]
    #[ignore]
    fn sees_a_browser_playing() {
        warm_up();
        for _ in 0..3 {
            let started = std::time::Instant::now();
            let browser = playing().map(|b| b.bundle_id);
            println!("{browser:?} in {:?}", started.elapsed());
        }
    }
}
