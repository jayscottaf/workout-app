import React from "react";
import { Composition } from "remotion";
import { Promo, promoLength, OUTRO } from "./Promo";
import { Outro } from "./Title";
import { Promo2 } from "./Promo2";
import { v2Length } from "./v2";

export const RemotionRoot: React.FC = () => (
  <>
    <Composition id="Promo2" component={Promo2} width={1080} height={1920} fps={30} durationInFrames={v2Length()} />
    <Composition id="Promo" component={Promo} width={1080} height={1920} fps={30} durationInFrames={promoLength()} />
    <Composition id="Outro" component={Outro} width={1080} height={1920} fps={30} durationInFrames={OUTRO} />
  </>
);
