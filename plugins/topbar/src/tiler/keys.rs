//! The tiler's keys: what the shortcut table sends, and what the tiler does with it.

use super::*;
use i18n::shortcuts::Action;

/// The tiler's actions: the keys the tiler listens for.
pub(crate) const ACTIONS: [Action; 17] = [
    Action::TilerToggle, Action::TilerLayout, Action::TilerFloat, Action::TilerFocusLeft, Action::TilerFocusRight,
    Action::TilerFocusUp, Action::TilerFocusDown, Action::TilerMoveLeft, Action::TilerMoveRight, Action::TilerMoveUp,
    Action::TilerMoveDown, Action::TilerGapMore, Action::TilerGapLess, Action::TilerPromote, Action::TilerWider,
    Action::TilerNarrower, Action::TilerMonocle,
];

/// `Command` by its number, as the keyboard hook posts it.
const COMMANDS: [Command; 17] = [
    Command::Toggle, Command::Layout, Command::Float, Command::FocusLeft, Command::FocusRight, Command::FocusUp,
    Command::FocusDown, Command::MoveLeft, Command::MoveRight, Command::MoveUp, Command::MoveDown, Command::GapMore,
    Command::GapLess, Command::Promote, Command::Wider, Command::Narrower, Command::Monocle,
];

/// The tiler's command for an action, if the action is one of the tiler's.
pub(crate) fn command_for(action: Action) -> Option<Command> {
    Some(match action {
        Action::TilerToggle => Command::Toggle,
        Action::TilerLayout => Command::Layout,
        Action::TilerFloat => Command::Float,
        Action::TilerFocusLeft => Command::FocusLeft,
        Action::TilerFocusRight => Command::FocusRight,
        Action::TilerFocusUp => Command::FocusUp,
        Action::TilerFocusDown => Command::FocusDown,
        Action::TilerMoveLeft => Command::MoveLeft,
        Action::TilerMoveRight => Command::MoveRight,
        Action::TilerMoveUp => Command::MoveUp,
        Action::TilerMoveDown => Command::MoveDown,
        Action::TilerGapMore => Command::GapMore,
        Action::TilerGapLess => Command::GapLess,
        Action::TilerPromote => Command::Promote,
        Action::TilerWider => Command::Wider,
        Action::TilerNarrower => Command::Narrower,
        Action::TilerMonocle => Command::Monocle,
        _ => return None,
    })
}

/// Does what the key asks for.
pub(crate) unsafe fn command(c: usize) {
    let Some(&c) = COMMANDS.get(c) else { return };
    let _aware = Aware::new();
    if !on() {
        if matches!(c, Command::Toggle) {
            ON.store(true, Relaxed);
            save();
            relay();
        }
        return;
    }
    match c {
        Command::Toggle => stop(),
        Command::Layout => adjust(|s| {
            let next = s.mode.next();
            if next == Mode::Monocle {
                s.last = s.mode;
            }
            s.mode = next;
        }),
        Command::Float => toggle_float(),
        Command::Monocle => adjust(|s| {
            if s.mode == Mode::Monocle {
                s.mode = s.last;
            } else {
                s.last = s.mode;
                s.mode = Mode::Monocle;
            }
        }),
        Command::FocusLeft => go(Dir::Left, false),
        Command::FocusRight => go(Dir::Right, false),
        Command::FocusUp => go(Dir::Up, false),
        Command::FocusDown => go(Dir::Down, false),
        Command::MoveLeft => go(Dir::Left, true),
        Command::MoveRight => go(Dir::Right, true),
        Command::MoveUp => go(Dir::Up, true),
        Command::MoveDown => go(Dir::Down, true),
        Command::GapMore => adjust(|s| s.gap = (s.gap + 4).min(64)),
        Command::GapLess => adjust(|s| s.gap = (s.gap - 4).max(0)),
        Command::Promote => promote(),
        Command::Wider => adjust(|s| s.ratio = (s.ratio + 5).min(RATIO.1)),
        Command::Narrower => adjust(|s| s.ratio = (s.ratio - 5).max(RATIO.0)),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_commands_keep_their_numbers() {
        for (i, c) in COMMANDS.iter().enumerate() {
            assert_eq!(*c as usize, i);
        }
    }
}
