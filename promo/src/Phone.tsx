import React from "react";
import { AbsoluteFill, Img, interpolate, staticFile, useCurrentFrame } from "remotion";
import { C } from "./theme";

// A simple iPhone-style frame around one or more real screenshots that cross-fade.
export const Phone: React.FC<{
  shots: string[];
  width: number;
  holdFrames: number; // frames each shot is on screen
  zoom?: { x: number; y: number; scale: number; from: number }; // zoom into a point (0..1) from frame `from`
}> = ({ shots, width, holdFrames, zoom }) => {
  const frame = useCurrentFrame();
  const height = width * 2.174;
  const radius = width * 0.15;
  const bezel = width * 0.028;
  const z = zoom
    ? interpolate(frame, [zoom.from, zoom.from + 25], [1, zoom.scale], {
        extrapolateLeft: "clamp",
        extrapolateRight: "clamp",
        easing: (t) => 1 - Math.pow(1 - t, 3),
      })
    : 1;
  return (
    <div
      style={{
        width,
        height,
        borderRadius: radius,
        background: "#000",
        padding: bezel,
        boxShadow: `0 0 0 3px ${C.line}, 0 40px 120px rgba(200,240,74,0.18), 0 30px 80px rgba(0,0,0,0.7)`,
        position: "relative",
      }}
    >
      <div
        style={{
          width: "100%",
          height: "100%",
          borderRadius: radius - bezel,
          overflow: "hidden",
          position: "relative",
          background: C.bg,
        }}
      >
        {shots.map((s, i) => {
          const start = i * holdFrames;
          const opacity =
            i === 0
              ? 1
              : interpolate(frame, [start - 3, start + 3], [0, 1], {
                  extrapolateLeft: "clamp",
                  extrapolateRight: "clamp",
                });
          return (
            <AbsoluteFill key={s} style={{ opacity }}>
              <Img
                src={staticFile(`shots/${s}.jpg`)}
                style={{
                  width: "100%",
                  height: "100%",
                  objectFit: "cover",
                  objectPosition: "top",
                  transform: `scale(${z})`,
                  transformOrigin: zoom ? `${zoom.x * 100}% ${zoom.y * 100}%` : "center",
                }}
              />
            </AbsoluteFill>
          );
        })}
      </div>
    </div>
  );
};
