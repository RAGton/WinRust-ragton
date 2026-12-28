//! The layout the tiler arranges the windows in.

#[derive(Clone, Copy, PartialEq, Eq, Debug, Default)]
pub(crate) enum Mode {
    /// The first window takes one side; the rest is halved again and again, cut across the longer side.
    #[default]
    Dwindle,
    /// One big window, the rest stacked beside it (below it on a portrait screen).
    Master,
    /// Equal cells, as many columns as fit nearly square.
    Grid,
    /// One column per window, each the full height of the screen.
    Columns,
    /// Every window in the same place: one at a time.
    Monocle,
}

impl Mode {
    /// The name it is kept under in the settings file.
    pub(crate) fn name(self) -> &'static str {
        match self {
            Mode::Dwindle => "dwindle",
            Mode::Master => "master",
            Mode::Grid => "grid",
            Mode::Columns => "columns",
            Mode::Monocle => "monocle",
        }
    }

    /// The mode with that name, if there is one.
    pub(crate) fn from_name(name: &str) -> Option<Self> {
        Some(match name {
            "dwindle" => Mode::Dwindle,
            "master" => Mode::Master,
            "grid" => Mode::Grid,
            "columns" => Mode::Columns,
            "monocle" => Mode::Monocle,
            _ => return None,
        })
    }

    /// The next one in the cycle the layout key walks through.
    pub(crate) fn next(self) -> Self {
        match self {
            Mode::Dwindle => Mode::Master,
            Mode::Master => Mode::Grid,
            Mode::Grid => Mode::Columns,
            Mode::Columns => Mode::Monocle,
            Mode::Monocle => Mode::Dwindle,
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    const ALL: [Mode; 5] = [Mode::Dwindle, Mode::Master, Mode::Grid, Mode::Columns, Mode::Monocle];

    #[test]
    fn every_mode_has_its_own_name() {
        assert_eq!(Mode::Dwindle.name(), "dwindle");
        assert_eq!(Mode::Master.name(), "master");
        assert_eq!(Mode::Grid.name(), "grid");
        assert_eq!(Mode::Columns.name(), "columns");
        assert_eq!(Mode::Monocle.name(), "monocle");
    }

    #[test]
    fn the_name_finds_the_mode_again() {
        for mode in ALL {
            assert_eq!(Mode::from_name(mode.name()), Some(mode), "{}", mode.name());
        }
        assert_eq!(Mode::from_name("nonsense"), None);
    }

    #[test]
    fn the_cycle_goes_through_every_mode_and_back() {
        let mut mode = Mode::Dwindle;
        let mut seen = vec![mode];
        for _ in 0..4 {
            mode = mode.next();
            seen.push(mode);
        }
        assert_eq!(seen, ALL);
        assert_eq!(mode.next(), Mode::Dwindle);
    }
}
