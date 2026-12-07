// v2 cut: 3 core hooks, voiceover-timed scenes. Boxes are fractions of the 828x1800 screenshot.
export type Box = { x0: number; y0: number; x1: number; y1: number; at: number };
export type Tap = { x: number; y: number; at: number };
export type Scene2 = {
  id: string;
  kicker: string;
  title: string;
  frames: number;
  vo: string;
  voAt: number; // frame within the scene the line starts
  shots: { name: string; at: number }[];
  boxes: Box[];
  taps: Tap[];
};

export const V2: Scene2[] = [
  {
    id: "today", kicker: "Open the app", title: "Next workout, ready", frames: 138, vo: "vo1", voAt: 12,
    shots: [{ name: "m01-today", at: 0 }],
    boxes: [{ x0: 0.045, y0: 0.157, x1: 0.955, y1: 0.505, at: 16 }],
    taps: [{ x: 0.38, y: 0.448, at: 118 }],
  },
  {
    id: "logging", kicker: "Every set", title: "Last time, right there", frames: 159, vo: "vo2", voAt: 9,
    shots: [{ name: "m10-logging", at: 0 }],
    boxes: [{ x0: 0.045, y0: 0.497, x1: 0.955, y1: 0.73, at: 14 }],
    taps: [{ x: 0.5, y: 0.678, at: 140 }],
  },
  {
    id: "bump", kicker: "Hit the top of the range", title: "The weight goes up", frames: 171, vo: "vo3", voAt: 9,
    shots: [{ name: "m14-after-two-sets", at: 0 }],
    boxes: [
      { x0: 0.045, y0: 0.416, x1: 0.955, y1: 0.558, at: 10 },
      { x0: 0.045, y0: 0.562, x1: 0.955, y1: 0.798, at: 62 },
    ],
    taps: [],
  },
  {
    id: "rest", kicker: "Log a set", title: "Rest starts itself", frames: 183, vo: "vo4", voAt: 9,
    shots: [{ name: "m12-rest", at: 0 }, { name: "m13-set-rest-menu", at: 92 }],
    boxes: [
      { x0: 0.02, y0: 0.852, x1: 0.98, y1: 0.958, at: 12 },
      { x0: 0.352, y0: 0.366, x1: 0.982, y1: 0.87, at: 98 },
    ],
    taps: [{ x: 0.8, y: 0.898, at: 86 }],
  },
  {
    id: "swap", kicker: "Machine taken?", title: "Swap in one tap", frames: 132, vo: "vo5", voAt: 9,
    shots: [{ name: "m15-swap", at: 0 }],
    boxes: [{ x0: 0.045, y0: 0.386, x1: 0.955, y1: 0.467, at: 40 }],
    taps: [{ x: 0.55, y: 0.427, at: 112 }],
  },
  {
    id: "summary", kicker: "Workout done", title: "Plain-English summary", frames: 177, vo: "vo6", voAt: 9,
    shots: [{ name: "m20-summary", at: 0 }],
    boxes: [{ x0: 0.045, y0: 0.328, x1: 0.955, y1: 0.461, at: 14 }],
    taps: [],
  },
  {
    id: "progress", kicker: "Week after week", title: "Watch strength climb", frames: 135, vo: "vo7", voAt: 9,
    shots: [{ name: "m30-progress", at: 0 }],
    boxes: [{ x0: 0.045, y0: 0.14, x1: 0.955, y1: 0.478, at: 14 }],
    taps: [],
  },
];
export const OUTRO2 = 150;
export const OUTRO_VO_AT = 12;
export const v2Length = () => V2.reduce((a, s) => a + s.frames, 0) + OUTRO2;
export const sceneStart = (i: number) => V2.slice(0, i).reduce((a, s) => a + s.frames, 0);
