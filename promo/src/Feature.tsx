import React from "react";
import { AbsoluteFill, interpolate, spring, useCurrentFrame, useVideoConfig } from "remotion";
import { Phone } from "./Phone";
import { C, FONT, r3 } from "./theme";

export type FeatureProps = {
  kicker: string;
  title: string;
  sub: string;
  shots: string[];
  holdFrames?: number;
  zoom?: { x: number; y: number; scale: number; from: number };
};

export const Feature: React.FC<FeatureProps> = ({ kicker, title, sub, shots, holdFrames, zoom }) => {
  const frame = useCurrentFrame();
  const { fps, durationInFrames } = useVideoConfig();
  const inText = r3(spring({ frame, fps, config: { damping: 200 } }));
  const inPhone = r3(spring({ frame: frame - 4, fps, config: { damping: 18, mass: 0.9 } }));
  const drift = interpolate(frame, [0, durationInFrames], [0, -20]);
  return (
    <AbsoluteFill style={{ background: C.bg, fontFamily: FONT, alignItems: "center" }}>
      <AbsoluteFill
        style={{
          background: `radial-gradient(900px 700px at 50% 78%, ${C.voltDim} 0%, ${C.bg} 70%)`,
        }}
      />
      <div
        style={{
          position: "absolute",
          top: 150,
          width: 920,
          textAlign: "center",
          opacity: inText,
          transform: `translateY(${(1 - inText) * 40}px)`,
        }}
      >
        <div style={{ color: C.volt, fontSize: 34, fontWeight: 800, letterSpacing: 4, textTransform: "uppercase" }}>
          {kicker}
        </div>
        <div style={{ color: C.text, fontSize: 76, fontWeight: 900, lineHeight: 1.05, marginTop: 18 }}>{title}</div>
        <div style={{ color: C.muted, fontSize: 38, fontWeight: 500, lineHeight: 1.3, marginTop: 22 }}>{sub}</div>
      </div>
      <div
        style={{
          position: "absolute",
          top: 600 + drift,
          transform: `translateY(${(1 - inPhone) * 600}px)`,
        }}
      >
        <Phone shots={shots} width={560} holdFrames={holdFrames ?? Math.floor(durationInFrames / shots.length)} zoom={zoom} />
      </div>
    </AbsoluteFill>
  );
};
