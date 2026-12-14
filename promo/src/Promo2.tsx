import React from "react";
import {
  AbsoluteFill, Html5Audio, Img, Sequence, interpolate, spring, staticFile, useCurrentFrame, useVideoConfig,
} from "remotion";
import { C, FONT, r3 } from "./theme";
import { Box, OUTRO2, OUTRO_VO_AT, V2, sceneStart, v2Length } from "./v2";

const PW = 620; // phone width
const BEZEL = 17;
const SW = PW - 2 * BEZEL; // screen width
const SH = Math.round((SW * 1800) / 828); // screen height, same aspect as the screenshots (no crop)
const PH = SH + 2 * BEZEL;
const PTOP = 520;
const clamp = { extrapolateLeft: "clamp", extrapolateRight: "clamp" } as const;

// Headline: fades in over 8 frames, fully gone 5 frames before the scene ends.
const Headline: React.FC<{ kicker: string; title: string; frames: number }> = ({ kicker, title, frames }) => {
  const f = useCurrentFrame();
  const { fps } = useVideoConfig();
  const s = r3(spring({ frame: f, fps, config: { damping: 200 }, durationInFrames: 12 }));
  const out = interpolate(f, [frames - 13, frames - 5], [1, 0], clamp);
  const op = Math.min(interpolate(f, [0, 8], [0, 1], clamp), out);
  return (
    <div style={{ position: "absolute", top: 150, width: 960, left: 60, textAlign: "center", opacity: op, transform: `translateY(${(1 - s) * 30}px)` }}>
      <div style={{ color: C.volt, fontSize: 34, fontWeight: 800, letterSpacing: 4, textTransform: "uppercase" }}>{kicker}</div>
      <div style={{ color: C.text, fontSize: 84, fontWeight: 900, lineHeight: 1.04, marginTop: 16 }}>{title}</div>
    </div>
  );
};

const Highlight: React.FC<{ b: Box; until: number; f: number }> = ({ b, until, f }) => {
  const inn = interpolate(f, [b.at, b.at + 8], [0, 1], clamp);
  const out = interpolate(f, [until - 6, until], [1, 0], clamp);
  const op = Math.min(inn, out);
  if (op <= 0) return null;
  const pad = 6;
  const sc = interpolate(f, [b.at, b.at + 10], [1.06, 1], { ...clamp, easing: (t) => 1 - Math.pow(1 - t, 3) });
  return (
    <div
      style={{
        position: "absolute",
        left: b.x0 * SW - pad,
        top: b.y0 * SH - pad,
        width: (b.x1 - b.x0) * SW + 2 * pad,
        height: (b.y1 - b.y0) * SH + 2 * pad,
        borderRadius: 26,
        border: `5px solid ${C.volt}`,
        boxShadow: `0 0 0 3000px rgba(0,0,0,${0.42 * op}), 0 0 36px rgba(200,240,74,0.55)`,
        opacity: op,
        transform: `scale(${sc})`,
      }}
    />
  );
};

const TapRipple: React.FC<{ x: number; y: number; at: number; f: number }> = ({ x, y, at, f }) => {
  const t = f - at;
  if (t < 0 || t > 16) return null;
  const r = interpolate(t, [0, 16], [20, 90]);
  const op = interpolate(t, [0, 16], [0.85, 0]);
  return (
    <>
      <div style={{ position: "absolute", left: x * SW - r, top: y * SH - r, width: 2 * r, height: 2 * r, borderRadius: "50%", border: `4px solid #fff`, opacity: op }} />
      <div style={{ position: "absolute", left: x * SW - 26, top: y * SH - 26, width: 52, height: 52, borderRadius: "50%", background: "rgba(255,255,255,0.55)", opacity: interpolate(t, [0, 10], [1, 0], clamp) }} />
    </>
  );
};

const PhoneLayer: React.FC = () => {
  const frame = useCurrentFrame();
  const { fps } = useVideoConfig();
  const total = v2Length();
  const outroStart = total - OUTRO2;
  const enter = r3(spring({ frame, fps, config: { damping: 18, mass: 0.9 } }));
  const leave = interpolate(frame, [outroStart - 2, outroStart + 14], [0, 1], { ...clamp, easing: (t) => t * t });
  // which scene and local frame
  let i = V2.length - 1;
  for (let k = 0; k < V2.length; k++) if (frame < sceneStart(k) + V2[k].frames) { i = k; break; }
  const s = V2[i];
  const lf = frame - sceneStart(i);
  // all shots in order, with global start frames
  const shots = V2.flatMap((sc, k) => sc.shots.map((sh) => ({ name: sh.name, start: sceneStart(k) + sh.at })));
  const boxes = s.boxes.map((b, j) => ({ b, until: j + 1 < s.boxes.length ? s.boxes[j + 1].at : s.frames - 3 }));
  return (
    <div
      style={{
        position: "absolute", left: (1080 - PW) / 2, top: PTOP, width: PW, height: PH,
        transform: `translateY(${(1 - enter) * 700 + leave * 900}px)`,
        opacity: 1 - leave,
        borderRadius: PW * 0.15, background: "#000", padding: BEZEL, boxSizing: "border-box",
        boxShadow: `0 0 0 3px ${C.line}, 0 40px 120px rgba(200,240,74,0.18), 0 30px 80px rgba(0,0,0,0.7)`,
      }}
    >
      <div style={{ width: SW, height: SH, borderRadius: PW * 0.15 - BEZEL, overflow: "hidden", position: "relative", background: C.bg }}>
        {shots.map((sh, k) => {
          const next = shots[k + 1];
          const op = k === 0 ? 1 : interpolate(frame, [sh.start - 3, sh.start + 3], [0, 1], clamp);
          const gone = next ? frame > next.start + 4 : false;
          if (frame < sh.start - 4 || gone) return null;
          return (
            <AbsoluteFill key={sh.name} style={{ opacity: op }}>
              <Img src={staticFile(`shots/${sh.name}.jpg`)} style={{ width: SW, height: SH, display: "block" }} />
            </AbsoluteFill>
          );
        })}
        {boxes.map(({ b, until }, j) => <Highlight key={j} b={b} until={until} f={lf} />)}
        {s.taps.map((t, j) => <TapRipple key={j} {...t} f={lf} />)}
      </div>
    </div>
  );
};

const Outro2: React.FC = () => {
  const frame = useCurrentFrame();
  const { fps } = useVideoConfig();
  const icon = r3(spring({ frame: frame - 6, fps, config: { damping: 14 } }));
  const l1 = r3(spring({ frame: frame - 14, fps, config: { damping: 200 } }));
  const l2 = r3(spring({ frame: frame - 40, fps, config: { damping: 200 } }));
  return (
    <AbsoluteFill style={{ alignItems: "center", justifyContent: "center", fontFamily: FONT }}>
      <div style={{ textAlign: "center", width: 940, position: "relative" }}>
        <Img src={staticFile("icon.png")} style={{ width: 240, height: 240, borderRadius: 54, transform: `scale(${icon})`, boxShadow: "0 30px 90px rgba(200,240,74,0.25)" }} />
        <div style={{ color: C.text, fontSize: 100, fontWeight: 900, marginTop: 50, opacity: l1 }}>Next Up</div>
        <div style={{ color: C.muted, fontSize: 44, fontWeight: 600, opacity: l1 }}>Workout Log</div>
        <div style={{ color: C.volt, fontSize: 58, fontWeight: 900, marginTop: 70, opacity: l2 }}>Less thinking. More lifting.</div>
        <div style={{ color: C.muted, fontSize: 36, fontWeight: 500, marginTop: 26, opacity: l2 }}>For iPhone and Apple Watch</div>
      </div>
    </AbsoluteFill>
  );
};

export const Promo2: React.FC = () => {
  const total = v2Length();
  const outroStart = total - OUTRO2;
  const musicVol = (f: number) =>
    interpolate(f, [0, 10, 14, outroStart + OUTRO_VO_AT + 99, outroStart + OUTRO_VO_AT + 106, total - 18, total], [0, 0.32, 0.18, 0.18, 0.34, 0.34, 0], clamp);
  return (
    <AbsoluteFill style={{ background: C.bg, fontFamily: FONT }}>
      <AbsoluteFill style={{ background: `radial-gradient(900px 800px at 50% 70%, ${C.voltDim} 0%, ${C.bg} 70%)` }} />
      {V2.map((s, i) => (
        <Sequence key={s.id} from={sceneStart(i)} durationInFrames={s.frames} name={s.id}>
          <Headline kicker={s.kicker} title={s.title} frames={s.frames} />
        </Sequence>
      ))}
      <PhoneLayer />
      <Sequence from={outroStart} durationInFrames={OUTRO2} name="outro">
        <Outro2 />
      </Sequence>
      {/* audio */}
      <Html5Audio src={staticFile("audio/music.mp3")} volume={musicVol} />
      {V2.map((s, i) => (
        <Sequence key={`vo-${s.id}`} from={sceneStart(i) + s.voAt} name={`vo ${s.id}`}>
          <Html5Audio src={staticFile(`audio/${s.vo}.mp3`)} volume={1} />
        </Sequence>
      ))}
      <Sequence from={outroStart + OUTRO_VO_AT} name="vo outro">
        <Html5Audio src={staticFile("audio/vo8.mp3")} />
      </Sequence>
      {V2.flatMap((s, i) =>
        s.taps.map((t, j) => (
          <Sequence key={`c-${s.id}-${j}`} from={sceneStart(i) + t.at} durationInFrames={6} name="click">
            <Html5Audio src={staticFile("audio/click.wav")} volume={0.5} />
          </Sequence>
        )),
      )}
    </AbsoluteFill>
  );
};
