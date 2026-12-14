// Social shorts, batch 1. Times are seconds from the start of the voiceover (ElevenLabs word timings).
// Boxes are fractions of the 828x1800 screenshot, like v2.ts.
export type SBox = { x0: number; y0: number; x1: number; y1: number };
export type Beat = { t: number; kicker: string; title: string; shot: string; box?: SBox };
export type Short = { id: string; vo: string; voSecs: number; musicFrom: number; beats: Beat[] };

export const FPS = 30;
export const LEAD = 8; // frames before the voiceover starts
export const TAIL = 14; // frames after it ends, before the outro
export const OUTRO = 126;
export const OUTRO_VO_AT = 10;

export const SHORTS: Short[] = [
  {
    id: "KnowsYourGym", vo: "s-gym", voSecs: 9.76, musicFrom: 0,
    beats: [
      { t: 0, kicker: "POV", title: "Your app knows\nyour gym", shot: "m40-gyms", box: { x0: 0.04, y0: 0.142, x1: 0.69, y1: 0.205 } },
      { t: 2.8, kicker: "Iron Works", title: "Its own list of machines", shot: "m41-gym-detail", box: { x0: 0.03, y0: 0.185, x1: 0.97, y1: 0.8 } },
      { t: 5.3, kicker: "Machine taken?", title: "Swaps only show\nwhat's there", shot: "m15-swap", box: { x0: 0.035, y0: 0.148, x1: 0.965, y1: 0.198 } },
      { t: 7.4, kicker: "Machine taken?", title: "Swaps only show\nwhat's there", shot: "m15-swap", box: { x0: 0.045, y0: 0.386, x1: 0.955, y1: 0.467 } },
    ],
  },
  {
    id: "WhenToAddWeight", vo: "s-overload", voSecs: 10.32, musicFrom: 14,
    beats: [
      { t: 0, kicker: "Gym hack", title: "When do you\nadd weight?", shot: "m10-logging" },
      { t: 1.6, kicker: "Step 1", title: "Pick a rep range:\n8 to 12", shot: "m10-logging", box: { x0: 0.035, y0: 0.214, x1: 0.965, y1: 0.292 } },
      { t: 4.45, kicker: "Step 2", title: "Hit 12 on every set", shot: "m14-after-two-sets", box: { x0: 0.035, y0: 0.416, x1: 0.965, y1: 0.556 } },
      { t: 6.5, kicker: "Step 3", title: "Next time, go up", shot: "m20-summary", box: { x0: 0.045, y0: 0.328, x1: 0.955, y1: 0.461 } },
    ],
  },
  {
    id: "HowLongToRest", vo: "s-rest", voSecs: 11.12, musicFrom: 28,
    beats: [
      { t: 0, kicker: "Gym hack", title: "How long should\nyou rest?", shot: "m12-rest" },
      { t: 2.5, kicker: "Big lifts", title: "About 2 minutes", shot: "m13-set-rest-menu", box: { x0: 0.355, y0: 0.668, x1: 0.98, y1: 0.717 } },
      { t: 6.4, kicker: "Smaller lifts", title: "A bit over 1 minute", shot: "m05-settings", box: { x0: 0.035, y0: 0.582, x1: 0.965, y1: 0.69 } },
      { t: 9.1, kicker: "Log a set", title: "The timer starts itself", shot: "m12-rest", box: { x0: 0.02, y0: 0.852, x1: 0.98, y1: 0.958 } },
    ],
  },
  {
    id: "PlainEnglish", vo: "s-summary", voSecs: 9.04, musicFrom: 40,
    beats: [
      { t: 0, kicker: "Not another spreadsheet", title: "Your workout,\nin plain English", shot: "m20-summary" },
      { t: 2.65, kicker: "Workout done", title: "It tells you\nwhat it means", shot: "m20-summary", box: { x0: 0.045, y0: 0.328, x1: 0.955, y1: 0.461 } },
      { t: 6.5, kicker: "Next visit", title: "It knows what's next", shot: "m23-today-after", box: { x0: 0.035, y0: 0.157, x1: 0.965, y1: 0.503 } },
    ],
  },
];

export const voFrames = (s: Short) => Math.ceil(s.voSecs * FPS);
export const bodyFrames = (s: Short) => LEAD + voFrames(s) + TAIL;
export const shortLength = (s: Short) => bodyFrames(s) + OUTRO;
export const beatStart = (b: Beat) => (b.t === 0 ? 0 : LEAD + Math.round(b.t * FPS));
