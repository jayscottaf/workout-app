import React from "react";
import { AbsoluteFill, Html5Audio, Img, interpolate, spring, staticFile, useCurrentFrame, useVideoConfig } from "remotion";
import { C, FONT, r3 } from "./theme";

// "Help me build it" feedback short: text-led, music only, so Jason can later record his own voice over it.
const clamp = { extrapolateLeft: "clamp", extrapolateRight: "clamp" } as const;

type Line = { from: number; to: number; kicker?: string; text: string; size: number; top: number };
const LINES: Line[] = [
  { from: 0, to: 66, kicker: "Build in public", text: "I'm building\na workout app.", size: 92, top: 150 },
  { from: 66, to: 138, kicker: "It plans your next set", text: "And it knows\nyour gym.", size: 92, top: 150 },
  { from: 138, to: 246, kicker: "Before it launches", text: "What does your\nworkout app\nget wrong?", size: 116, top: 620 },
  { from: 246, to: 330, text: "Tell me in\nthe comments.", size: 116, top: 680 },
  { from: 330, to: 420, kicker: "Your idea, in the app", text: "The best ones get\nbuilt before launch.", size: 92, top: 700 },
];
export const FOUNDER_LEN = 560;
const OUT_AT = 420;
const PHONE_TO = 138;

const Text: React.FC<{ l: Line; first: boolean }> = ({ l, first }) => {
  const frame = useCurrentFrame();
  const { fps } = useVideoConfig();
  const f = frame - l.from;
  const len = l.to - l.from;
  if (f < 0 || f > len) return null;
  const s = first ? 1 : r3(spring({ frame: f, fps, config: { damping: 200 }, durationInFrames: 12 }));
  const op = Math.min(first ? 1 : interpolate(f, [0, 8], [0, 1], clamp), interpolate(f, [len - 7, len], [1, 0], clamp));
  return (
    <div style={{ position: "absolute", top: l.top, left: 40, width: 1000, textAlign: "center", opacity: op, transform: `translateY(${(1 - s) * 30}px)` }}>
      {l.kicker ? <div style={{ color: C.volt, fontSize: 38, fontWeight: 800, letterSpacing: 4, textTransform: "uppercase", marginBottom: 18 }}>{l.kicker}</div> : null}
      <div style={{ color: C.text, fontSize: l.size, fontWeight: 900, lineHeight: 1.05, whiteSpace: "pre-line" }}>{l.text}</div>
    </div>
  );
};

const PW = 540;
const BEZEL = 15;
const SW = PW - 2 * BEZEL;
const SH = Math.round((SW * 1800) / 828);

const MiniPhone: React.FC = () => {
  const frame = useCurrentFrame();
  const leave = interpolate(frame, [PHONE_TO - 10, PHONE_TO + 4], [0, 1], { ...clamp, easing: (t) => t * t });
  const swap = interpolate(frame, [63, 70], [0, 1], clamp);
  return (
    <div
      style={{
        position: "absolute", left: (1080 - PW) / 2, top: 520, width: PW, height: SH + 2 * BEZEL,
        transform: `translateY(${leave * 900}px)`, opacity: 1 - leave,
        borderRadius: PW * 0.15, background: "#000", padding: BEZEL, boxSizing: "border-box",
        boxShadow: `0 0 0 3px ${C.line}, 0 40px 120px rgba(200,240,74,0.18), 0 30px 80px rgba(0,0,0,0.7)`,
      }}
    >
      <div style={{ width: SW, height: SH, borderRadius: PW * 0.15 - BEZEL, overflow: "hidden", position: "relative" }}>
        <AbsoluteFill><Img src={staticFile("shots/m01-today.jpg")} style={{ width: SW, height: SH }} /></AbsoluteFill>
        <AbsoluteFill style={{ opacity: swap }}><Img src={staticFile("shots/m15-swap.jpg")} style={{ width: SW, height: SH }} /></AbsoluteFill>
      </div>
    </div>
  );
};

const Outro: React.FC = () => {
  const frame = useCurrentFrame();
  const { fps } = useVideoConfig();
  const f = frame - OUT_AT;
  if (f < 0) return null;
  const icon = r3(spring({ frame: f - 4, fps, config: { damping: 14 } }));
  const l1 = r3(spring({ frame: f - 12, fps, config: { damping: 200 } }));
  const l2 = r3(spring({ frame: f - 34, fps, config: { damping: 200 } }));
  const l3 = r3(spring({ frame: f - 56, fps, config: { damping: 200 } }));
  return (
    <AbsoluteFill style={{ alignItems: "center", justifyContent: "center" }}>
      <div style={{ textAlign: "center", width: 960, position: "relative", marginTop: -80 }}>
        <Img src={staticFile("icon.png")} style={{ width: 220, height: 220, borderRadius: 50, transform: `scale(${icon})`, boxShadow: "0 30px 90px rgba(200,240,74,0.25)" }} />
        <div style={{ color: C.text, fontSize: 100, fontWeight: 900, marginTop: 44, opacity: l1 }}>Next Up</div>
        <div style={{ color: C.volt, fontSize: 64, fontWeight: 900, marginTop: 36, opacity: l2 }}>Help build it.</div>
        <div style={{ color: C.text, fontSize: 44, fontWeight: 700, marginTop: 46, opacity: l3 }}>Founding testers get in first</div>
        <div style={{ color: C.muted, fontSize: 40, fontWeight: 600, marginTop: 16, opacity: l3 }}>nextuplog.vercel.app</div>
      </div>
    </AbsoluteFill>
  );
};

export const Founder: React.FC = () => {
  const music = (f: number) => interpolate(f, [0, 6, FOUNDER_LEN - 18, FOUNDER_LEN], [0, 0.5, 0.5, 0], clamp);
  return (
    <AbsoluteFill style={{ background: C.bg, fontFamily: FONT }}>
      <AbsoluteFill style={{ background: `radial-gradient(900px 900px at 50% 55%, ${C.voltDim} 0%, ${C.bg} 70%)` }} />
      {LINES.map((l, i) => <Text key={i} l={l} first={i === 0} />)}
      <MiniPhone />
      <Outro />
      <Html5Audio src={staticFile("audio/music.mp3")} trimBefore={6 * 30} volume={music} />
    </AbsoluteFill>
  );
};
