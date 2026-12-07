# Next Up promo video (Remotion)

One-minute vertical (1080x1920) promo built from real simulator screenshots.

- Screenshots come from `NextUpUITests/MarketingShotsTests.swift` via the "Marketing shots" workflow
  (prints them as JPEG text in the job log). They live in `public/shots/`.
- Scenes and captions: `src/scenes.ts`. Intro, Watch/Health and end card: `src/Title.tsx`.
- Preview: `npm i && npx remotion studio`. Render: `npx remotion render Promo out/promo.mp4`.

## v2 (41 s, voiceover + music)

Composition `Promo2` (src/Promo2.tsx, scene timings and highlight boxes in src/v2.ts).
Voiceover (ElevenLabs, voice "Easton") and music (ElevenLabs Music, instrumental) are in public/audio.

    npx remotion render Promo2 out/v2.mp4
    ffmpeg -i out/v2.mp4 -c:v libx264 -crf 21 -pix_fmt yuv420p -af "volume=3dB,alimiter=limit=0.82" -c:a aac -b:a 160k -movflags +faststart out/next-up.mp4
