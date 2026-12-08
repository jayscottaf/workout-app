import React from "react";
import { AbsoluteFill, Img, interpolate, spring, staticFile, useCurrentFrame, useVideoConfig } from "remotion";
import { C, FONT, r3 } from "./theme";

export const Intro: React.FC = () => {
  const frame = useCurrentFrame();
  const { fps } = useVideoConfig();
  const icon = r3(spring({ frame, fps, config: { damping: 12 } }));
  const l1 = r3(spring({ frame: frame - 18, fps, config: { damping: 200 } }));
  const l2 = r3(spring({ frame: frame - 40, fps, config: { damping: 200 } }));
  const l3 = r3(spring({ frame: frame - 70, fps, config: { damping: 200 } }));
  return (
    <AbsoluteFill style={{ background: C.bg, fontFamily: FONT, alignItems: "center", justifyContent: "center" }}>
      <AbsoluteFill style={{ background: `radial-gradient(800px 800px at 50% 45%, ${C.voltDim} 0%, ${C.bg} 70%)` }} />
      <div style={{ textAlign: "center", width: 940, position: "relative" }}>
        <Img
          src={staticFile("icon.png")}
          style={{ width: 260, height: 260, borderRadius: 58, transform: `scale(${icon})`, boxShadow: "0 30px 90px rgba(200,240,74,0.25)" }}
        />
        <div style={{ color: C.text, fontSize: 92, fontWeight: 900, marginTop: 60, opacity: l1, transform: `translateY(${(1 - l1) * 30}px)` }}>
          Walk in.
        </div>
        <div style={{ color: C.text, fontSize: 92, fontWeight: 900, opacity: l2, transform: `translateY(${(1 - l2) * 30}px)` }}>
          Know what's <span style={{ color: C.volt }}>next.</span>
        </div>
        <div style={{ color: C.muted, fontSize: 40, fontWeight: 500, marginTop: 40, opacity: l3 }}>
          The workout log that plans your next set for you.
        </div>
      </div>
    </AbsoluteFill>
  );
};

const Badge: React.FC<{ label: string; delay: number }> = ({ label, delay }) => {
  const frame = useCurrentFrame();
  const { fps } = useVideoConfig();
  const s = r3(spring({ frame: frame - delay, fps, config: { damping: 200 } }));
  return (
    <div
      style={{
        border: `2px solid ${C.line}`,
        background: C.surface,
        color: C.text,
        borderRadius: 999,
        padding: "18px 34px",
        fontSize: 36,
        fontWeight: 700,
        opacity: s,
        transform: `scale(${0.8 + 0.2 * s})`,
      }}
    >
      {label}
    </div>
  );
};

// Apple Health + Watch beat: a simple illustrated watch face, not a screenshot.
export const HealthWatch: React.FC = () => {
  const frame = useCurrentFrame();
  const { fps } = useVideoConfig();
  const t = r3(spring({ frame, fps, config: { damping: 200 } }));
  const w = r3(spring({ frame: frame - 8, fps, config: { damping: 16 } }));
  const bpm = Math.round(interpolate(frame, [0, 150], [112, 131], { extrapolateRight: "clamp" }));
  return (
    <AbsoluteFill style={{ background: C.bg, fontFamily: FONT, alignItems: "center" }}>
      <AbsoluteFill style={{ background: `radial-gradient(800px 700px at 50% 62%, ${C.voltDim} 0%, ${C.bg} 70%)` }} />
      <div style={{ position: "absolute", top: 150, width: 920, textAlign: "center", opacity: t, transform: `translateY(${(1 - t) * 40}px)` }}>
        <div style={{ color: C.volt, fontSize: 34, fontWeight: 800, letterSpacing: 4 }}>APPLE WATCH + HEALTH</div>
        <div style={{ color: C.text, fontSize: 76, fontWeight: 900, lineHeight: 1.05, marginTop: 18 }}>Log sets from your wrist</div>
        <div style={{ color: C.muted, fontSize: 38, fontWeight: 500, lineHeight: 1.3, marginTop: 22 }}>
          Workouts save to Apple Health. Your runs and rides count toward the week.
        </div>
      </div>
      <div style={{ position: "absolute", top: 760, transform: `scale(${w})` }}>
        <div style={{ width: 90, height: 110, background: "#1b1f1d", margin: "0 auto", borderRadius: "24px 24px 0 0" }} />
        <div
          style={{
            width: 440,
            height: 530,
            borderRadius: 130,
            background: "#000",
            border: `14px solid #2c3330`,
            padding: 46,
            boxSizing: "border-box",
            color: C.text,
            position: "relative",
          }}
        >
          <div style={{ position: "absolute", right: -32, top: 150, width: 22, height: 80, borderRadius: 8, background: "#3a423e" }} />
          <div style={{ color: C.volt, fontSize: 30, fontWeight: 800 }}>Next Up</div>
          <div style={{ fontSize: 40, fontWeight: 800, marginTop: 10 }}>Bench press</div>
          <div style={{ fontSize: 72, fontWeight: 900, marginTop: 6 }}>
            135<span style={{ fontSize: 34, color: C.muted }}> lb × 8</span>
          </div>
          <div style={{ display: "flex", gap: 30, marginTop: 8, fontSize: 30, color: C.muted }}>
            <span><span style={{ color: "#ff5a5f" }}>♥</span> {bpm} BPM</span>
          </div>
          <div style={{ marginTop: 22, background: C.volt, color: C.bg, borderRadius: 999, textAlign: "center", fontSize: 34, fontWeight: 900, padding: "16px 0" }}>
            Log set
          </div>
        </div>
        <div style={{ width: 90, height: 110, background: "#1b1f1d", margin: "0 auto", borderRadius: "0 0 24px 24px" }} />
      </div>
      <div style={{ position: "absolute", bottom: 170, display: "flex", gap: 24 }}>
        <Badge label="♥ Apple Health" delay={30} />
        <Badge label="Apple Watch" delay={40} />
      </div>
    </AbsoluteFill>
  );
};

export const Outro: React.FC = () => {
  const frame = useCurrentFrame();
  const { fps } = useVideoConfig();
  const icon = r3(spring({ frame, fps, config: { damping: 14 } }));
  const l1 = r3(spring({ frame: frame - 12, fps, config: { damping: 200 } }));
  const l2 = r3(spring({ frame: frame - 30, fps, config: { damping: 200 } }));
  return (
    <AbsoluteFill style={{ background: C.bg, fontFamily: FONT, alignItems: "center", justifyContent: "center" }}>
      <AbsoluteFill style={{ background: `radial-gradient(800px 800px at 50% 45%, ${C.voltDim} 0%, ${C.bg} 70%)` }} />
      <div style={{ textAlign: "center", width: 940, position: "relative" }}>
        <Img src={staticFile("icon.png")} style={{ width: 240, height: 240, borderRadius: 54, transform: `scale(${icon})` }} />
        <div style={{ color: C.text, fontSize: 96, fontWeight: 900, marginTop: 50, opacity: l1 }}>Next Up</div>
        <div style={{ color: C.muted, fontSize: 44, fontWeight: 600, opacity: l1 }}>Workout Log</div>
        <div style={{ color: C.volt, fontSize: 54, fontWeight: 900, marginTop: 70, opacity: l2 }}>Less thinking. More lifting.</div>
        <div style={{ color: C.muted, fontSize: 36, fontWeight: 500, marginTop: 26, opacity: l2 }}>For iPhone and Apple Watch</div>
      </div>
    </AbsoluteFill>
  );
};
