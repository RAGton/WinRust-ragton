//! The layouts that need no split: a grid of equal cells, one column per window, or all of them in one place.

use super::layout::{inset, Rect};

/// `n` cells as square as the room allows: as many columns as rows, and no more than are needed.
pub(crate) fn grid(area: Rect, n: usize, gap: i32) -> Vec<Rect> {
    if n == 0 {
        return Vec::new();
    }
    let cols = (n as f64).sqrt().ceil() as usize;
    let rows = n.div_ceil(cols);
    let [l, t, r, b] = inset(area, gap);
    // the rows share the height; the last row, when it is short, takes the width its cells have left
    let room_h = b - t - (rows as i32 - 1) * gap;
    let cell_h = room_h / rows as i32;
    let spare_h = room_h % rows as i32;
    let mut out = Vec::with_capacity(n);
    let mut y = t;
    for row in 0..rows {
        let count = cols.min(n - row * cols);
        let room_w = r - l - (count as i32 - 1) * gap;
        let cell_w = room_w / count as i32;
        let spare_w = room_w % count as i32;
        let h = cell_h + if (row as i32) < spare_h { 1 } else { 0 };
        let mut x = l;
        for col in 0..count {
            let w = cell_w + if (col as i32) < spare_w { 1 } else { 0 };
            out.push([x, y, x + w, y + h]);
            x += w + gap;
        }
        y += h + gap;
    }
    out
}

/// One column per window, each the full height of the room.
pub(crate) fn columns(area: Rect, n: usize, gap: i32) -> Vec<Rect> {
    if n == 0 {
        return Vec::new();
    }
    let [l, t, r, b] = inset(area, gap);
    let room = r - l - (n as i32 - 1) * gap;
    let cell_w = room / n as i32;
    let spare = room % n as i32;
    let mut out = Vec::with_capacity(n);
    let mut x = l;
    for i in 0..n {
        let w = cell_w + if (i as i32) < spare { 1 } else { 0 };
        out.push([x, t, x + w, b]);
        x += w + gap;
    }
    out
}

/// Every window in the same place: only the one in front is seen.
pub(crate) fn monocle(area: Rect, n: usize, gap: i32) -> Vec<Rect> {
    vec![inset(area, gap); n]
}

#[cfg(test)]
mod tests {
    use super::*;

    const SCREEN: Rect = [0, 0, 1920, 1080];

    fn overlap(a: Rect, b: Rect) -> bool {
        a[0] < b[2] && b[0] < a[2] && a[1] < b[3] && b[1] < a[3]
    }

    #[test]
    fn the_grid_fills_the_room_without_overlap() {
        for n in 1..13 {
            let v = grid(SCREEN, n, 0);
            assert_eq!(v.len(), n, "{n}");
            for (i, &a) in v.iter().enumerate() {
                assert!(a[0] >= SCREEN[0] && a[1] >= SCREEN[1] && a[2] <= SCREEN[2] && a[3] <= SCREEN[3], "{n} {a:?}");
                assert!(v[i + 1..].iter().all(|&b| !overlap(a, b)), "{n} {v:?}");
            }
        }
    }

    #[test]
    fn the_grid_is_as_square_as_it_can_be() {
        let v = grid(SCREEN, 4, 0);
        assert_eq!(v.len(), 4);
        assert_eq!(v[0], [0, 0, 960, 540]);
        assert_eq!(v[3], [960, 540, 1920, 1080]);
        // four windows make two rows of two, not a row of four
        assert_eq!(v[0][2] - v[0][0], v[1][2] - v[1][0]);
        assert_eq!(v[0][3] - v[0][1], v[2][3] - v[2][1]);
    }

    #[test]
    fn the_gap_is_kept_between_the_cells_and_at_the_edges() {
        let v = grid(SCREEN, 4, 10);
        assert_eq!(v[0], [10, 10, 955, 535]);
        assert_eq!(v[1][0] - v[0][2], 10);
        assert_eq!(v[2][1] - v[0][3], 10);
    }

    #[test]
    fn the_last_row_of_the_grid_is_wider_when_it_is_short() {
        // five windows: two rows, the lower one with two windows
        let v = grid(SCREEN, 5, 0);
        assert_eq!(v.len(), 5);
        assert_eq!(v[3], [0, 540, 960, 1080]);
        assert_eq!(v[4], [960, 540, 1920, 1080]);
    }

    #[test]
    fn the_columns_are_the_full_height() {
        let v = columns(SCREEN, 3, 0);
        assert_eq!(v, [[0, 0, 640, 1080], [640, 0, 1280, 1080], [1280, 0, 1920, 1080]]);
    }

    #[test]
    fn the_columns_keep_the_gap() {
        let v = columns(SCREEN, 2, 10);
        assert_eq!(v, [[10, 10, 955, 1070], [965, 10, 1910, 1070]]);
    }

    #[test]
    fn the_monocle_gives_every_window_the_same_place() {
        let v = monocle(SCREEN, 3, 10);
        assert_eq!(v, [[10, 10, 1910, 1070], [10, 10, 1910, 1070], [10, 10, 1910, 1070]]);
    }

    #[test]
    fn no_windows_is_no_places() {
        assert!(grid(SCREEN, 0, 10).is_empty());
        assert!(columns(SCREEN, 0, 10).is_empty());
        assert!(monocle(SCREEN, 0, 10).is_empty());
    }
}
