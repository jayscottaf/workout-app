import { FeatureProps } from "./Feature";

export type Scene = FeatureProps & { frames: number };

// About 5 seconds a beat. Shot names are the screenshot files in public/shots.
export const SCENES: Scene[] = [
  { kicker: "Your split, on rotation", title: "Next up: today's workout", sub: "Open the app. It already knows which day is up.", shots: ["m01-today"], frames: 165 },
  { kicker: "Every muscle covered", title: "See what you're hitting", sub: "Tap a muscle to see exactly which parts you're working.", shots: ["m04-muscle-tag"], frames: 165 },
  { kicker: "Logging, made easy", title: "Last time's numbers, ready", sub: "One tap logs the set. It tells you when to go up.", shots: ["m10-logging", "m14-after-two-sets"], frames: 165 },
  { kicker: "Rest timer", title: "Rest starts on its own", sub: "Set your rest once per exercise. It remembers.", shots: ["m12-rest", "m13-set-rest-menu"], frames: 165 },
  { kicker: "Machine taken?", title: "Swap it, or do it later", sub: "One tap shows the best matches your gym has.", shots: ["m15-swap"], frames: 150 },
  { kicker: "380+ exercises", title: "Find it in seconds", sub: "Search by name, muscle or machine. It knows what your gym has.", shots: ["m16-library"], frames: 150 },
  { kicker: "Built for your gym", title: "Every gym, its own gear", sub: "Tick what each gym has. Smith bar weights and odd weight stacks too.", shots: ["m40-gyms", "m41-gym-detail"], frames: 165 },
  { kicker: "Workout summary", title: "What it meant, in plain words", sub: "Did you beat last time? What goes up next?", shots: ["m20-summary"], frames: 165 },
  { kicker: "Progress", title: "Watch yourself get stronger", sub: "Strength charts, weekly streaks and gentle nudges. Never nagging.", shots: ["m30-progress", "m31-progress-more"], frames: 180 },
];
