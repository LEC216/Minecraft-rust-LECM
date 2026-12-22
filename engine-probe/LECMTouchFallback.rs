// LECM's hand-drawn pixel glyphs for Horizon's existing iOS touch targets.
// Art is offline and independent of fonts and resource packs.
use super::{Control, HudAtlas, HudBatch, Mode, PadState, TouchControls, rgba, ring};

const SIDE: usize = 9;
type Glyph = [u16; SIDE];

// Each row is read left-to-right, using the high bit of the nine-bit grid first.
const UP: Glyph = [
    0b000010000,
    0b000111000,
    0b001111100,
    0b011101110,
    0b111000111,
    0b000111000,
    0b000111000,
    0b000111000,
    0b000000000,
];
const JUMP: Glyph = [
    0b000010000,
    0b000111000,
    0b001111100,
    0b011101110,
    0b000111000,
    0b000111000,
    0b000000000,
    0b001010100,
    0b011111110,
];
const SWIM_UP: Glyph = [
    0b000010000,
    0b000111000,
    0b001111100,
    0b000111000,
    0b000111000,
    0b000000000,
    0b110001100,
    0b001110011,
    0b000000000,
];
const SWIM_DOWN: Glyph = [
    0b000111000,
    0b000111000,
    0b001111100,
    0b000111000,
    0b000010000,
    0b000000000,
    0b110001100,
    0b001110011,
    0b000000000,
];
const FLY_UP: Glyph = [
    0b000010000,
    0b000111000,
    0b001111100,
    0b000111000,
    0b100111001,
    0b110111011,
    0b011000110,
    0b001111100,
    0b000000000,
];
const SNEAK: Glyph = [
    0b001100000,
    0b001100000,
    0b000011100,
    0b000111110,
    0b001100110,
    0b001111100,
    0b000011000,
    0b000111000,
    0b000000000,
];
const DISMOUNT: Glyph = [
    0b111000000,
    0b101000100,
    0b101000010,
    0b101111110,
    0b101000010,
    0b101000100,
    0b111000000,
    0b000000000,
    0b000000000,
];
const SPRINT: Glyph = [
    0b000011000,
    0b000001100,
    0b111000110,
    0b000000011,
    0b111110110,
    0b000001100,
    0b111011000,
    0b000000000,
    0b000000000,
];
const PICKAXE: Glyph = [
    0b001111100,
    0b011001110,
    0b110000111,
    0b100001110,
    0b000011100,
    0b000111000,
    0b001110000,
    0b011100000,
    0b001000000,
];
const BLOCK: Glyph = [
    0b000111000,
    0b001000100,
    0b010000010,
    0b111000111,
    0b100111001,
    0b100010001,
    0b010010010,
    0b001010100,
    0b000111000,
];
const BACKPACK: Glyph = [
    0b000111000,
    0b001000100,
    0b011111110,
    0b011000110,
    0b010000010,
    0b010111010,
    0b010101010,
    0b011111110,
    0b000000000,
];
const PAUSE: Glyph = [
    0b000000000,
    0b001101100,
    0b001101100,
    0b001101100,
    0b001101100,
    0b001101100,
    0b001101100,
    0b001101100,
    0b000000000,
];
const GEAR: Glyph = [
    0b000111000,
    0b001101100,
    0b011000110,
    0b110010011,
    0b100101001,
    0b110010011,
    0b011000110,
    0b001101100,
    0b000111000,
];
const CHAT: Glyph = [
    0b011111110,
    0b110000011,
    0b100000001,
    0b101010101,
    0b100000001,
    0b110000011,
    0b011111110,
    0b001100000,
    0b001000000,
];
const DEBUG: Glyph = [
    0b010000010,
    0b001000100,
    0b000111000,
    0b011111110,
    0b000101000,
    0b111101111,
    0b000101000,
    0b011111110,
    0b000111000,
];
const VIEW: Glyph = [
    0b000000000,
    0b000111000,
    0b001000100,
    0b010010010,
    0b100111001,
    0b010010010,
    0b001000100,
    0b000111000,
    0b000000000,
];
const SWAP: Glyph = [
    0b001111100,
    0b000000110,
    0b000000011,
    0b000000110,
    0b000000000,
    0b011000000,
    0b110000000,
    0b011000000,
    0b001111100,
];
const SHIELD: Glyph = [
    0b001111100,
    0b011000110,
    0b010000010,
    0b010010010,
    0b010111010,
    0b010010010,
    0b001000100,
    0b000101000,
    0b000010000,
];

#[derive(Clone, Copy)]
enum Rotation {
    None,
    Right,
    Down,
    Left,
}

fn pixel(icon: &Glyph, col: usize, row: usize, rotation: Rotation) -> bool {
    let last = SIDE - 1;
    let (x, y) = match rotation {
        Rotation::None => (col, row),
        Rotation::Right => (row, last - col),
        Rotation::Down => (last - col, last - row),
        Rotation::Left => (last - row, col),
    };
    (icon[y] & (1 << (last - x))) != 0
}

fn button(
    batch: &mut HudBatch, atlas: &HudAtlas, [x, y, w, h]: [f32; 4],
    icon: &Glyph, rotation: Rotation, pressed: bool, alpha: u8,
) {
    if alpha == 0 || w <= 0.0 || h <= 0.0 { return; }
    let size = w.min(h);
    let edge = (size * 0.055).clamp(0.5, 1.2).min(size * 0.25);
    let outline = if pressed { rgba(255, 159, 91, alpha) } else { rgba(224, 211, 194, alpha) };
    let background = if pressed { rgba(102, 60, 39, alpha) } else { rgba(28, 23, 20, ((u16::from(alpha) * 3) / 4) as u8) };
    batch.fill(atlas, x, y, w, edge, outline);
    batch.fill(atlas, x, y + h - edge, w, edge, outline);
    batch.fill(atlas, x, y + edge, edge, h - 2.0 * edge, outline);
    batch.fill(atlas, x + w - edge, y + edge, edge, h - 2.0 * edge, outline);
    batch.fill(atlas, x + edge, y + edge, w - 2.0 * edge, h - 2.0 * edge, background);

    let span = size * 0.72;
    let step = span / SIDE as f32;
    let left = x + (w - span) / 2.0;
    let top = y + (h - span) / 2.0;
    let ink = if pressed { rgba(255, 181, 119, alpha) } else { rgba(255, 246, 228, alpha) };
    // Merge contiguous pixels to keep the HUD batch small.
    for row in 0..SIDE {
        let mut col = 0;
        while col < SIDE {
            if !pixel(icon, col, row, rotation) {
                col += 1;
                continue;
            }
            let start = col;
            while col < SIDE && pixel(icon, col, row, rotation) {
                col += 1;
            }
            batch.fill(atlas, left + start as f32 * step, top + row as f32 * step,
                       (col - start) as f32 * step, step, ink);
        }
    }
}

pub(super) fn draw(
    touch: &TouchControls, batch: &mut HudBatch, atlas: &HudAtlas, control: Control,
    bounds: [f32; 4], state: &PadState, held: bool, color: u32,
) {
    let [x, y, w, h] = bounds;
    let alpha = color.to_le_bytes()[3];
    if alpha == 0 || w <= 0.0 || h <= 0.0 { return; }

    let (icon, rotation) = match control {
        Control::Move => {
            if touch.settings.mode == Mode::Dpad {
                let cells = [
                    (1, 0, Rotation::None, state.left[1] > 0.2),
                    (0, 1, Rotation::Left, state.left[0] < -0.2),
                    (2, 1, Rotation::Right, state.left[0] > 0.2),
                    (1, 2, Rotation::Down, state.left[1] < -0.2),
                ];
                let size = h / 3.0;
                let inset = size * 0.045;
                for (col, row, direction, down) in cells {
                    button(batch, atlas, [
                        x + col as f32 * size + inset, y + row as f32 * size + inset,
                        size - inset * 2.0, size - inset * 2.0,
                    ], &UP, direction, down, alpha);
                }
            } else {
                // Retain the proven joystick position and travel from 0.0.12.
                let center = [x + w / 2.0, y + h / 2.0];
                let knob = [center[0] + w * 0.25 * state.left[0], center[1] - h * 0.25 * state.left[1]];
                ring(batch, atlas, center, h * 0.46, rgba(237, 223, 204, alpha));
                ring(batch, atlas, center, h * 0.41, rgba(50, 37, 30, alpha));
                let size = h * 0.19;
                batch.fill(atlas, knob[0] - size / 2.0, knob[1] - size / 2.0, size, size,
                           rgba(255, 161, 96, alpha));
            }
            return;
        }
        Control::Jump if touch.swimming => (&SWIM_UP, Rotation::None),
        Control::Jump if touch.vertical_movement => (&FLY_UP, Rotation::None),
        Control::Jump => (&JUMP, Rotation::None),
        Control::Sneak if touch.swimming => (&SWIM_DOWN, Rotation::None),
        Control::Sneak if touch.vertical_movement => (&FLY_UP, Rotation::Down),
        Control::Sneak if touch.mounted => (&DISMOUNT, Rotation::None),
        Control::Sneak => (&SNEAK, Rotation::None),
        Control::Sprint => (&SPRINT, Rotation::None),
        Control::Attack => (&PICKAXE, Rotation::None),
        Control::Use => (&BLOCK, Rotation::None),
        Control::Inventory => (&BACKPACK, Rotation::None),
        Control::Pause => (&PAUSE, Rotation::None),
        Control::Settings => (&GEAR, Rotation::None),
        Control::Chat => (&CHAT, Rotation::None),
        Control::Debug => (&DEBUG, Rotation::None),
        Control::Perspective => (&VIEW, Rotation::None),
        Control::Offhand => (&SWAP, Rotation::None),
        Control::Shield => (&SHIELD, Rotation::None),
    };
    let rect = touch.placement(control).rect(touch.aspect());
    let pressed = held || touch.fingers.values().any(|(_, point)| {
        super::layout::contains(rect, *point)
    });
    button(batch, atlas, bounds, icon, rotation, pressed, alpha);
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::gamepad::Button;

    #[test]
    fn every_control_draws_and_keeps_native_multitouch_actions() {
        let atlas = HudAtlas::boot();
        let mut batch = HudBatch::new([800, 450]);
        let mut touch = TouchControls::default();
        touch.viewport(800, 450);
        for control in Control::ALL {
            let before = batch.vertices.len();
            draw(&touch, &mut batch, &atlas, control, [5.0, 5.0, 25.0, 25.0],
                 &touch.state(), false, rgba(255, 255, 255, 180));
            assert!(batch.vertices.len() > before);
        }
        assert_eq!(touch.settings.mode, Mode::Crosshair);
        for (id, ctrl) in [Control::Move, Control::Jump, Control::Attack, Control::Use, Control::Pause, Control::Inventory].into_iter().enumerate() {
            let point = touch.placement(ctrl).center;
            touch.update(id as u64, point, true, false);
            if ctrl == Control::Move {
                touch.update(id as u64, [point[0], point[1] - 0.09], false, false);
            }
        }
        touch.update(8, [0.60, 0.40], true, false);
        assert!(touch.update(8, [0.65, 0.40], false, false)[0] > 0.0);
        let state = touch.state();
        assert!(state.left[1] > 0.0 && state.held(Button::South));
        assert!(state.held(Button::Start) && state.held(Button::North));
        assert!(state.triggers.iter().all(|t| *t == 1.0));
        touch.clear();
        let state = touch.state();
        assert_eq!(state.left, [0.0, 0.0]);
        assert_eq!(state.triggers, [0.0, 0.0]);
    }


    #[test]
    fn direction_icons_rotate_and_zero_opacity_draws_nothing() {
        assert!(pixel(&UP, 4, 0, Rotation::None));
        assert!(pixel(&UP, 8, 4, Rotation::Right));
        assert!(pixel(&UP, 4, 8, Rotation::Down));
        assert!(pixel(&UP, 0, 4, Rotation::Left));
        let atlas = HudAtlas::boot();
        let mut batch = HudBatch::new([800, 450]);
        let touch = TouchControls::default();
        draw(&touch, &mut batch, &atlas, Control::Jump, [0.0, 0.0, 25.0, 25.0],
             &touch.state(), false, rgba(255, 255, 255, 0));
        assert!(batch.vertices.is_empty());
    }
}
