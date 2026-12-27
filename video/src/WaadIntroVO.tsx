import React from 'react';
import {AbsoluteFill, Sequence, staticFile} from 'remotion';
import {Audio} from '@remotion/media';
import {TransitionSeries, linearTiming, springTiming} from '@remotion/transitions';
import {fade} from '@remotion/transitions/fade';
import {slide} from '@remotion/transitions/slide';
import {COPY, type Lang} from './copy';
import {LightSweep} from './parts';
import {rtl} from './brand';
import {CtaScene, FeatureScene, HookScene, IntroScene} from './Scenes';
import {CUT, FULL, OFFICES, OFFICES_LEN, SHIFT, START} from './voTimes';
import {VO_XL} from './voXl';

// the introduction to Waad with a narration timed to its scenes: the logo reveal, the promise, eight sections, then the offer.
// Arabic: the owner's recording in one take (voTimes.ts). The other six languages (2026-12-13): one neural-voice file per sentence
// (video/tts.py → public/vo-<lang>/<n>.wav and voXl.ts), laid end to end with a short pause, each scene timed to its sentence.
export const FPS_VO = 30;
const INTRO = 300, T_FADE = 15, T_CUT = 16, LEAD = 10, GAP = 0.45;
// the eight sections the narration speaks about, in its order (the tour shows nine; legal and governance have no sentence)
const VO_SHOTS = ['dash', 'payroll', 'compliance', 'invoice', 'reports', 'items', 'service', 'offices'];
const LAST = VO_SHOTS.length + 1;   // the offer's sentence

export const voTiming = (lang: Lang) => {
  let starts: number[], full: number;
  if (lang === 'ar' || !VO_XL[lang]) { starts = [...START]; full = FULL; }
  else {
    const d = VO_XL[lang]; starts = []; let t = 0;
    d.forEach(s => { starts.push(t); t += s + GAP; }); full = t - GAP;
  }
  const A = INTRO - T_FADE + LEAD;
  const at = (k: number) => A + Math.round(starts[k] * FPS_VO) - LEAD;   // where the scene of sentence k (0 = promise … LAST = offer) starts
  const MID = starts.slice(0, LAST).map((_, k) => at(k + 1) - at(k) + T_CUT);
  const CTA = Math.round((full - starts[LAST]) * FPS_VO) + LEAD + 60;
  const SCENES = [INTRO, MID[0], ...MID.slice(1), CTA];
  const TRANS = [T_FADE, ...new Array(SCENES.length - 2).fill(T_CUT)];
  const STARTS = SCENES.map((_, i) => SCENES.slice(0, i).reduce((a, b) => a + b, 0) - TRANS.slice(0, i).reduce((a, b) => a + b, 0));
  const TOTAL = SCENES.reduce((a, b) => a + b, 0) - TRANS.reduce((a, b) => a + b, 0);
  return {A, starts, full, HOOK: MID[0], FEATS: MID.slice(1), CTA, STARTS, TOTAL};
};
export const totalVo = (lang: Lang) => voTiming(lang).TOTAL;

const Sfx: React.FC<{at: number; src: string; volume?: number}> = ({at, src, volume = 0.5}) => (
  <Sequence from={Math.max(0, at)} durationInFrames={60} layout="none">
    <Audio src={staticFile(`sfx/${src}.wav`)} volume={volume} />
  </Sequence>
);

export const WaadIntroVO: React.FC<{lang?: Lang}> = ({lang = 'ar'}) => {
  const c = COPY[lang];
  const t = voTiming(lang);
  const xl = lang !== 'ar' && !!VO_XL[lang];
  const feats = VO_SHOTS.map(s => c.features.find(f => f.shot === s)!).filter(Boolean);
  const next = slide({direction: rtl(lang) ? 'from-left' : 'from-right'});
  const cut = springTiming({config: {damping: 200}, durationInFrames: T_CUT});
  return (
    <AbsoluteFill style={{backgroundColor: '#0B1426'}}>
      <TransitionSeries>
        <TransitionSeries.Sequence name="Intro" durationInFrames={INTRO}><IntroScene muted={xl} /></TransitionSeries.Sequence>
        <TransitionSeries.Transition presentation={fade()} timing={linearTiming({durationInFrames: T_FADE})} />
        <TransitionSeries.Sequence name="Hook" durationInFrames={t.HOOK}><HookScene lang={lang} /></TransitionSeries.Sequence>
        {feats.map((f, i) => (
          <React.Fragment key={f.shot}>
            <TransitionSeries.Transition presentation={next} timing={cut} />
            <TransitionSeries.Sequence name={f.shot} durationInFrames={t.FEATS[i]}><FeatureScene lang={lang} f={f} i={i} /></TransitionSeries.Sequence>
          </React.Fragment>
        ))}
        <TransitionSeries.Transition presentation={fade()} timing={cut} />
        <TransitionSeries.Sequence name="CTA" durationInFrames={t.CTA}><CtaScene lang={lang} /></TransitionSeries.Sequence>
      </TransitionSeries>

      {t.STARTS.slice(2).map((s, i) => (
        <Sequence key={`l${i}`} from={s - 4} durationInFrames={T_CUT + 14} name="light"><LightSweep reverse={rtl(lang)} /></Sequence>
      ))}

      {lang === 'ar' || !VO_XL[lang] ? (
        // the owner's narration: one continuous recording
        <>
          <Sequence name="narration" from={t.A} durationInFrames={Math.round(CUT * FPS_VO)} layout="none">
            <Audio src={staticFile('vo5/full.wav')} volume={1} />
          </Sequence>
          <Sequence name="narration offices" from={t.A + Math.round(OFFICES * FPS_VO)} durationInFrames={Math.ceil(OFFICES_LEN * FPS_VO) + 6} layout="none">
            <Audio src={staticFile('vo6/offices.wav')} volume={0.82} />
          </Sequence>
          <Sequence name="narration offer" from={t.A + Math.round((CUT + SHIFT) * FPS_VO)} durationInFrames={Math.ceil((55.84 - CUT) * FPS_VO) + 6} layout="none">
            <Audio src={staticFile('vo5/full.wav')} trimBefore={Math.round(CUT * FPS_VO)} volume={1} />
          </Sequence>
        </>
      ) : (
        VO_XL[lang].map((d, k) => (
          <Sequence key={`v${k}`} name={`narration ${k}`} from={t.A + Math.round(t.starts[k] * FPS_VO)} durationInFrames={Math.ceil(d * FPS_VO) + 6} layout="none">
            <Audio src={staticFile(`vo-${lang}/${k}.wav`)} volume={1} />
          </Sequence>
        ))
      )}

      {xl && (
        // the brand intro's line in this language, over a soft whoosh in place of the Arabic clip's sound
        <Sequence name="intro line" from={4} durationInFrames={INTRO} layout="none">
          <Audio src={staticFile(`vo-${lang}/intro.wav`)} volume={1} />
        </Sequence>
      )}
      {xl && <Sfx at={0} src="whoosh" volume={0.3} />}

      {/* sound design kept low under the voice */}
      <Sfx at={t.STARTS[1] - 6} src="whoosh" volume={0.25} />
      {t.STARTS.slice(2).map((s, i) => <Sfx key={`w${i}`} at={s - T_CUT} src="whoosh" volume={0.22} />)}
      <Sfx at={t.STARTS[t.STARTS.length - 1] + 12} src="ding" volume={0.35} />
    </AbsoluteFill>
  );
};
