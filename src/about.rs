//! What the About panel says (src/screen.rs, `Screen::about`): the words the
//! app's author chose, the version, the licence, and where to read more.
//! Links open in the browser when tapped (an ACTION_VIEW intent): the app
//! itself makes no network connection and has no network permission.

/// The author's words, exactly as given (the user's own wording - not to be
/// polished: a test below holds it to the letter).
pub const TEXT: &str = "axross-amp-android is a fork of the bigger axross multi network suite...find more on https://github.com/c0decave/axross btw. the amp is also available for your favorite OS :-)";

pub const LICENCE: &str = "Licence: Apache-2.0 (the app and the axross-amp library); \
the third parties' licences are in the app (assets/licenses).";

pub const NO_NETWORK: &str = "The app has no network permission: these links open in your browser.";

pub struct Link {
    pub label: &'static str,
    pub url: &'static str,
}

pub const LINKS: &[Link] = &[
    Link {
        label: "axross, the multi network suite",
        url: "https://github.com/c0decave/axross",
    },
    Link {
        label: "This app's source code",
        url: "https://github.com/c0decave/axross-amp-android",
    },
    Link {
        label: "amp for your favorite OS",
        url: "https://github.com/c0decave/axross-amp/releases",
    },
    Link {
        label: "F-Droid repository: c0decave.github.io/fdroid/repo",
        url: "https://c0decave.github.io/fdroid/",
    },
];

/// The version as Android knows it: the name (Cargo.toml's) and the code
/// (major * 10000 + minor * 100 + patch, as android/app/build.gradle.kts
/// makes it).
pub fn version_code(version: &str) -> u32 {
    let mut parts = version
        .split(['-', '+'])
        .next()
        .unwrap_or("")
        .split('.')
        .map(|p| p.parse::<u32>().unwrap_or(0));
    let major = parts.next().unwrap_or(0);
    let minor = parts.next().unwrap_or(0);
    let patch = parts.next().unwrap_or(0);
    major * 10000 + minor * 100 + patch
}

pub fn version_line(debug: bool) -> String {
    let version = env!("CARGO_PKG_VERSION");
    format!(
        "Version {version}{} (versionCode {})",
        if debug { "-debug" } else { "" },
        version_code(version)
    )
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_version_code_is_the_gradle_files() {
        assert_eq!(version_code("0.1.0"), 100);
        assert_eq!(version_code("0.1.2"), 102);
        assert_eq!(version_code("1.2.3"), 10203);
        assert_eq!(version_code("0.1.2-rc1"), 102);
        // (and the one android/gradle.properties writes out)
        let properties = include_str!("../android/gradle.properties");
        let declared: u32 = properties
            .lines()
            .find_map(|l| l.strip_prefix("amp.versionCode="))
            .expect("amp.versionCode in android/gradle.properties")
            .trim()
            .parse()
            .unwrap();
        assert_eq!(declared, version_code(env!("CARGO_PKG_VERSION")));
    }

    #[test]
    fn the_text_is_the_authors_word_for_word() {
        assert_eq!(
            TEXT,
            concat!(
                "axross-amp-android is a fork of the bigger axross multi network suite...",
                "find more on https://github.com/c0decave/axross btw. ",
                "the amp is also available for your favorite OS :-)"
            )
        );
        assert!(LICENCE.contains("Apache-2.0"));
    }

    #[test]
    fn every_link_is_https_to_the_projects_own_pages() {
        // (the first: the page the text names, and the one the smoke test taps)
        assert_eq!(LINKS[0].url, "https://github.com/c0decave/axross");
        for link in LINKS {
            assert!(
                link.url.starts_with("https://github.com/c0decave/")
                    || link.url.starts_with("https://c0decave.github.io/"),
                "{}",
                link.url
            );
        }
        assert!(version_line(false).contains(env!("CARGO_PKG_VERSION")));
        assert!(version_line(true).contains("-debug"));
    }
}
