//! Le visiteur : il suit la visite guidée, ou marche où il veut. Le site, le navigateur et iOS ont le
//! même ; chacun ne fait que traduire son clavier, sa souris ou ses doigts en [`Moves`].

use std::ops::Deref;

use arteon_core::plan::Door;

use crate::{BODY, EYE, Focus, Pose, Scene, Screen, heading, push_out};

/// Comment le visiteur se déplace.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub enum Mode {
    /// La caméra fait la visite toute seule.
    #[default]
    Guided,
    /// Le visiteur marche où il veut (clavier, souris, joysticks tactiles).
    Free,
}

/// Ce que demande le visiteur depuis la dernière image.
#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub struct Moves {
    pub mode: Mode,
    /// La visite guidée s'arrête où elle est.
    pub paused: bool,
    /// Combien d'œuvres plus loin (ou en arrière) dans la visite guidée.
    pub jump: i32,
    /// Aller devant une œuvre.
    pub go_to: Option<Focus>,
    /// La visite guidée reste devant l'œuvre où elle s'arrête, tant que c'est vrai (on la commente).
    pub wait: bool,
    /// Aller à un point du plan (x, z), en visite libre.
    pub teleport: Option<(f32, f32)>,
    /// Marcher, de -1 à 1 : en avant et vers la droite.
    pub forward: f32,
    pub strafe: f32,
    pub run: bool,
    /// Tourner la tête vers la droite et vers le bas, en radians.
    pub turn: f32,
    pub tilt: f32,
}

/// Où en est le visiteur : `t` est le temps de la visite guidée, en secondes ; en visite libre
/// comptent sa place, son cap et son inclinaison, en radians.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Visitor {
    pub t: f32,
    pub x: f32,
    pub z: f32,
    pub yaw: f32,
    pub pitch: f32,
    pub mode: Mode,
}

impl Visitor {
    /// À l'entrée du musée, prêt pour la visite guidée.
    pub fn new<T: Clone, D: Clone + Deref<Target = [Door]>>(scene: &Scene<T, D>) -> Visitor {
        let mut v = Visitor { t: 0.0, x: 0.0, z: 0.0, yaw: 0.0, pitch: 0.0, mode: Mode::Guided };
        v.stand(scene.tour_pose(0.0, Screen::PLAN));
        v
    }

    /// Se tenir où se tient la visite guidée, et regarder comme elle.
    fn stand(&mut self, pose: Pose) {
        (self.x, self.z) = (pose.eye[0], pose.eye[2]);
        (self.yaw, self.pitch) = heading(pose.eye, pose.look);
    }

    /// Une image de plus, `dt` secondes après la précédente : ce que voit le visiteur.
    pub fn advance<T: Clone, D: Clone + Deref<Target = [Door]>>(&mut self, scene: &Scene<T, D>, asked: Moves, dt: f32, screen: Screen) -> Pose {
        // Passer d'un mode à l'autre : la visite libre part de là où était la caméra ; la visite
        // guidée reprend à l'œuvre suivante.
        if asked.mode != self.mode {
            if asked.mode == Mode::Guided {
                self.t = scene.jump_time(self.t, 1);
            }
            self.mode = asked.mode;
        }
        if let Some(focus) = asked.go_to {
            if let Some(t) = scene.time_of(focus) {
                self.t = t;
            }
            if self.mode == Mode::Free {
                self.stand(scene.tour_pose(self.t, screen));
            }
        }
        if let Some((x, z)) = asked.teleport
            && self.mode == Mode::Free
        {
            (self.x, self.z) = push_out(&scene.walls, x, z, BODY);
        }
        if self.mode == Mode::Guided {
            if asked.jump != 0 {
                self.t = scene.jump_time(self.t, asked.jump);
            } else if !asked.paused && !(asked.wait && scene.leaves(self.t, dt)) {
                self.t += dt;
            }
            let pose = scene.tour_pose(self.t, screen);
            self.stand(pose);
            return pose;
        }
        self.yaw -= asked.turn;
        self.pitch = (self.pitch - asked.tilt).clamp(-0.6, 0.6);
        let speed = if asked.run { 3.2 } else { 1.6 };
        let (fx, fz) = (self.yaw.sin(), self.yaw.cos());
        let (rx, rz) = (-fz, fx);
        let step = (asked.forward * fx + asked.strafe * rx, asked.forward * fz + asked.strafe * rz);
        let to = (self.x + step.0 * speed * dt, self.z + step.1 * speed * dt);
        (self.x, self.z) = scene.step((self.x, self.z), to);
        let eye = [self.x, EYE, self.z];
        let look = [self.x + fx * self.pitch.cos(), EYE + self.pitch.sin(), self.z + fz * self.pitch.cos()];
        Pose { eye, look, focus: scene.focus_in_view(eye, self.yaw) }
    }
}
