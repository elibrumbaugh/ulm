//! Appearance selection, including the Windows light-theme registry value.

/// How the shell chooses Ulm Studio Bone or Charcoal.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Appearance {
    /// Ulm Studio (Bone).
    Bone,
    /// Ulm Studio (Charcoal).
    Charcoal,
    /// Follow `AppsUseLightTheme`.
    Auto,
    /// A user-supplied `.wsz` or `ulm-skin`.
    Custom,
}

impl Appearance {
    /// Menu and settings label.
    pub fn label(self) -> &'static str {
        match self {
            Appearance::Bone => "Ulm Studio (Bone)",
            Appearance::Charcoal => "Ulm Studio (Charcoal)",
            Appearance::Auto => "Auto (Match Windows)",
            Appearance::Custom => "Custom",
        }
    }
}

/// `HKCU\\...\\Personalize\\AppsUseLightTheme`: 1 is light, 0 is dark.
pub fn appearance_from_apps_use_light_theme(value: u32) -> Appearance {
    if value == 0 {
        Appearance::Charcoal
    } else {
        Appearance::Bone
    }
}

/// `WM_SETTINGCHANGE` strings that mean the app theme may have changed.
pub fn is_theme_setting(lparam: &str) -> bool {
    let name = lparam.trim();
    name.eq_ignore_ascii_case("ImmersiveColorSet")
        || name.eq_ignore_ascii_case("WindowsThemeElement")
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn registry_value_selects_bone_or_charcoal() {
        assert_eq!(appearance_from_apps_use_light_theme(1), Appearance::Bone);
        assert_eq!(
            appearance_from_apps_use_light_theme(0),
            Appearance::Charcoal
        );
        assert!(is_theme_setting("ImmersiveColorSet"));
        assert!(!is_theme_setting("Policy"));
    }
}
