import React from "react";
import { linearTiming, TransitionSeries } from "@remotion/transitions";
import { fade } from "@remotion/transitions/fade";
import { slide } from "@remotion/transitions/slide";
import { Feature, FeatureProps } from "./Feature";
import { HealthWatch, Intro, Outro } from "./Title";
import { SCENES } from "./scenes";

const T = 12; // transition frames

export const INTRO = 120;
export const HEALTH = 165;
export const OUTRO = 135;

export const promoLength = () =>
  INTRO + SCENES.reduce((a, s) => a + s.frames, 0) + HEALTH + OUTRO - T * (SCENES.length + 2);

export const Promo: React.FC = () => {
  const items: React.ReactNode[] = [];
  items.push(
    <TransitionSeries.Sequence key="intro" name="Intro" durationInFrames={INTRO}>
      <Intro />
    </TransitionSeries.Sequence>,
  );
  SCENES.forEach((s, i) => {
    items.push(
      <TransitionSeries.Transition
        key={`t${i}`}
        presentation={i % 2 === 0 ? fade() : slide({ direction: "from-right" })}
        timing={linearTiming({ durationInFrames: T })}
      />,
    );
    const { frames, ...props } = s;
    items.push(
      <TransitionSeries.Sequence key={s.title} name={s.kicker} durationInFrames={frames}>
        <Feature {...(props as FeatureProps)} />
      </TransitionSeries.Sequence>,
    );
  });
  items.push(
    <TransitionSeries.Transition key="th" presentation={fade()} timing={linearTiming({ durationInFrames: T })} />,
    <TransitionSeries.Sequence key="health" name="Health & Watch" durationInFrames={HEALTH}>
      <HealthWatch />
    </TransitionSeries.Sequence>,
    <TransitionSeries.Transition key="to" presentation={fade()} timing={linearTiming({ durationInFrames: T })} />,
    <TransitionSeries.Sequence key="outro" name="Outro" durationInFrames={OUTRO}>
      <Outro />
    </TransitionSeries.Sequence>,
  );
  return <TransitionSeries>{items}</TransitionSeries>;
};
