import React from "react";
import { AbsoluteFill, Html5Audio, Img, Sequence, interpolate, spring, staticFile, useCurrentFrame, useVideoConfig } from "remotion";
import { C, FONT, r3 } from "./theme";
import { Beat, OUTRO, OUTRO_VO_AT, SBox, Short, beatStart, bodyFrames, shortLength } from "./shorts";

const PW = 560;
const BEZEL = 15;
const SW = PW - 2 * BEZEL;
const SH = Math.round((SW * 1800) / 828); // same aspect as the screenshots: no crop
const PH = SH + 2 * BEZEL;
const PTOP = 500;
const clamp = { extrapolateLeft: "clamp", extrapolateRight: "clamp" } as const;

// Headline groups: consecutive beats with the same title share one headline.
type Group = { kicker: string; title: string; from: number; to: number };
const groups = (s: Short): Group[] => {
  const out: Group[] = [];
  const end = bodyFrames(s);
  s.beats.forEach((b, i) => {
    const from = beatStart(b);
    const to = i + 1 < s.beats.length ? beatStart(s.beats[i + 1]) : end;
    const last = out[out.length - 1];
    if (last && last.title === b.title && last.kicker === b.kicker) last.to = to;
    else out.push({ kicker: b.kicker, title: b.title, from, to });
  });
  return out;
};

const Headline: React.FC<{ g: Group; first: boolean; isLast: boolean }> = ({ g, first, isLast }) => {
  const frame = useCurrentFrame();
  const { fps } = useVideoConfig();
  const f = frame - g.from;
  const len = g.to - g.from;
  const s = first ? 1 : r3(spring({ frame: f, fps, config: { damping: 200 }, durationInFrames: 10 }));
  const inn = first ? 1 : interpolate(f, [0, 7], [0, 1], clamp);
  const out = isLast ? interpolate(f, [len - 2, len + 8], [1, 0], clamp) : interpolate(f, [len - 6, len], [1, 0], clamp);
  const op = Math.min(inn, out);
  if (op <= 0) return null;
  return (
    <div style={{ position: "absolute", top: 130, left: 50, width: 980, textAlign: "center", opacity: op, transform: `translateY(${(1 - s) * 26}px)` }}>
      <div style={{ color: C.volt, fontSize: 36, fontWeight: 800, letterSpacing: 4, textTransform: "uppercase" }}>{g.kicker}</div>
      <div style={{ color: C.text, fontSize: 82, fontWeight: 900, lineHeight: 1.04, marginTop: 14, whiteSpace: "pre-line" }}>{g.title}</div>
    </div>
  );
};

const Highlight: React.FC<{ b: SBox; at: number; until: number }> = ({ b, at, until }) => {
  const f = useCurrentFrame();
  const op = Math.min(interpolate(f, [at, at + 8], [0, 1], clamp), interpolate(f, [until - 5, until], [1, 0], clamp));
  if (op <= 0) return null;
  const pad = 6;
  const sc = interpolate(f, [at, at + 10], [1.06, 1], { ...clamp, easing: (t) => 1 - Math.pow(1 - t, 3) });
  return (
    <div
      style={{
        position: "absolute",
        left: b.x0 * SW - pad,
        top: b.y0 * SH - pad,
        width: (b.x1 - b.x0) * SW + 2 * pad,
        height: (b.y1 - b.y0) * SH + 2 * pad,
        borderRadius: 22,
        border: `5px solid ${C.volt}`,
        boxShadow: `0 0 0 3000px rgba(0,0,0,${0.45 * op}), 0 0 32px rgba(200,240,74,0.55)`,
        opacity: op,
        transform: `scale(${sc})`,
      }}
    />
  );
};

const PhoneLayer: React.FC<{ s: Short }> = ({ s }) => {
  const frame = useCurrentFrame();
  const end = bodyFrames(s);
  const leave = interpolate(frame, [end - 4, end + 12], [0, 1], { ...clamp, easing: (t) => t * t });
  // shot runs: a new run starts whenever the screenshot changes
  const runs: { shot: string; start: number }[] = [];
  s.beats.forEach((b: Beat) => {
    if (!runs.length || runs[runs.length - 1].shot !== b.shot) runs.push({ shot: b.shot, start: beatStart(b) });
  });
  return (
    <div
      style={{
        position: "absolute", left: (1080 - PW) / 2, top: PTOP, width: PW, height: PH,
        transform: `translateY(${leave * 900}px)`, opacity: 1 - leave,
        borderRadius: PW * 0.15, background: "#000", padding: BEZEL, boxSizing: "border-box",
        boxShadow: `0 0 0 3px ${C.line}, 0 40px 120px rgba(200,240,74,0.18), 0 30px 80px rgba(0,0,0,0.7)`,
      }}
    >
      <div style={{ width: SW, height: SH, borderRadius: PW * 0.15 - BEZEL, overflow: "hidden", position: "relative", background: C.bg }}>
        {runs.map((r, k) => {
          const next = runs[k + 1];
          if (frame < r.start - 4 || (next && frame > next.start + 5)) return null;
          const op = k === 0 ? 1 : interpolate(frame, [r.start - 3, r.start + 4], [0, 1], clamp);
          return (
            <AbsoluteFill key={`${r.shot}-${k}`} style={{ opacity: op }}>
              <Img src={staticFile(`shots/${r.shot}.jpg`)} style={{ width: SW, height: SH, display: "block" }} />
            </AbsoluteFill>
          );
        })}
        {s.beats.map((b, i) => {
          if (!b.box) return null;
          const at = beatStart(b) + 4;
          const until = i + 1 < s.beats.length ? beatStart(s.beats[i + 1]) : end;
          return <Highlight key={i} b={b.box} at={at} until={until} />;
        })}
      </div>
    </div>
  );
};

const Outro: React.FC = () => {
  const frame = useCurrentFrame();
  const { fps } = useVideoConfig();
  const icon = r3(spring({ frame: frame - 4, fps, config: { damping: 14 } }));
  const l1 = r3(spring({ frame: frame - 10, fps, config: { damping: 200 } }));
  const l2 = r3(spring({ frame: frame - 36, fps, config: { damping: 200 } }));
  const l3 = r3(spring({ frame: frame - 62, fps, config: { damping: 200 } }));
  return (
    <AbsoluteFill style={{ alignItems: "center", justifyContent: "center", fontFamily: FONT }}>
      <div style={{ textAlign: "center", width: 960, position: "relative", marginTop: -80 }}>
        <Img src={staticFile("icon.png")} style={{ width: 230, height: 230, borderRadius: 52, transform: `scale(${icon})`, boxShadow: "0 30px 90px rgba(200,240,74,0.25)" }} />
        <div style={{ color: C.text, fontSize: 100, fontWeight: 900, marginTop: 46, opacity: l1 }}>Next Up</div>
        <div style={{ color: C.volt, fontSize: 60, fontWeight: 900, lineHeight: 1.1, marginTop: 40, opacity: l2 }}>
          The workout log
          <br />
          that knows your gym.
        </div>
        <div style={{ color: C.muted, fontSize: 40, fontWeight: 600, marginTop: 50, opacity: l3 }}>nextuplog.vercel.app</div>
      </div>
    </AbsoluteFill>
  );
};

export const ShortVideo: React.FC<{ s: Short }> = ({ s }) => {
  const total = shortLength(s);
  const end = bodyFrames(s);
  const gs = groups(s);
  const music = (f: number) =>
    interpolate(f, [0, end + OUTRO_VO_AT + 92, end + OUTRO_VO_AT + 100, total - 10, total], [0.14, 0.14, 0.3, 0.3, 0], clamp);
  return (
    <AbsoluteFill style={{ background: C.bg, fontFamily: FONT }}>
      <AbsoluteFill style={{ background: `radial-gradient(900px 800px at 50% 70%, ${C.voltDim} 0%, ${C.bg} 70%)` }} />
      {gs.map((g, i) => (
        <Headline key={i} g={g} first={i === 0} isLast={i === gs.length - 1} />
      ))}
      <PhoneLayer s={s} />
      <Sequence from={end} durationInFrames={OUTRO} name="outro">
        <Outro />
      </Sequence>
      <Html5Audio src={staticFile("audio/music.mp3")} trimBefore={s.musicFrom * 30} volume={music} />
      <Sequence from={8} name="vo">
        <Html5Audio src={staticFile(`audio/shorts/${s.vo}.mp3`)} />
      </Sequence>
      <Sequence from={end + OUTRO_VO_AT} name="vo outro">
        <Html5Audio src={staticFile("audio/shorts/s-outro.mp3")} />
      </Sequence>
    </AbsoluteFill>
  );
};
