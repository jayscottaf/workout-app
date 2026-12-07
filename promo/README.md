# Next Up promo video (Remotion)

One-minute vertical (1080x1920) promo built from real simulator screenshots.

- Screenshots come from `NextUpUITests/MarketingShotsTests.swift` via the "Marketing shots" workflow
  (prints them as JPEG text in the job log). They live in `public/shots/`.
- Scenes and captions: `src/scenes.ts`. Intro, Watch/Health and end card: `src/Title.tsx`.
- Preview: `npm i && npx remotion studio`. Render: `npx remotion render Promo out/promo.mp4`.
