import React from 'react';
import {AbsoluteFill, Easing, interpolate, Sequence, staticFile, useCurrentFrame} from 'remotion';
import {Video} from '@remotion/media';
import {Backdrop, Logo} from './parts';
import {body, GOLD, head, NAVY_DEEP} from './brand';

// one tutorial: a title card, then each part recorded from one account (a short card names whose account it is,
// and a badge stays on screen), each step with its caption, then the logo.
// Recordings and captions come from video/tutorials/record.py (public/tut/<key>-<n>.webm + <key>.json).
export type TutPart = {who: string; video: string; seconds: number; captions: [number, string][]};
export type TutData = {section: string; title: string; parts: TutPart[]};
export const TUT_FPS = 30, TITLE = 90, END = 75, WHO = 54;
const rec = (p: TutPart) => Math.ceil(p.seconds * TUT_FPS);
export const tutFrames = (d: TutData) => TITLE + d.parts.reduce((a, p) => a + WHO + rec(p), 0) + END;
const CL = {extrapolateLeft: 'clamp', extrapolateRight: 'clamp'} as const;
const EASE = Easing.bezier(0.16, 1, 0.3, 1);

const TitleCard: React.FC<{d: TutData}> = ({d}) => {
  const f = useCurrentFrame();
  return (
    <AbsoluteFill style={{background: NAVY_DEEP}}>
      <Backdrop glow={GOLD} />
      <AbsoluteFill style={{justifyContent: 'center', alignItems: 'center', gap: 26, direction: 'rtl', opacity: interpolate(f, [TITLE - 12, TITLE], [1, 0], CL)}}>
        <Logo w={220} />
        <div style={{fontFamily: body('ar'), fontWeight: 600, fontSize: 40, color: GOLD, opacity: interpolate(f, [6, 20], [0, 1], CL)}}>{d.section}</div>
        <div style={{fontFamily: head('ar'), fontWeight: 700, fontSize: 96, color: '#fff', translate: `0px ${interpolate(f, [8, 30], [24, 0], {...CL, easing: EASE})}px`, opacity: interpolate(f, [8, 24], [0, 1], CL)}}>{d.title}</div>
      </AbsoluteFill>
    </AbsoluteFill>
  );
};

// «من حساب …» between parts
const WhoCard: React.FC<{who: string}> = ({who}) => {
  const f = useCurrentFrame();
  return (
    <AbsoluteFill style={{background: NAVY_DEEP, justifyContent: 'center', alignItems: 'center', gap: 18, direction: 'rtl', opacity: interpolate(f, [0, 8, WHO - 8, WHO], [0, 1, 1, 0], CL)}}>
      <Backdrop glow={GOLD} />
      <div style={{fontFamily: body('ar'), fontWeight: 600, fontSize: 38, color: GOLD}}>من حساب</div>
      <div style={{fontFamily: head('ar'), fontWeight: 700, fontSize: 64, color: '#fff'}}>{who}</div>
    </AbsoluteFill>
  );
};

const Caption: React.FC<{text: string; len: number}> = ({text, len}) => {
  const f = useCurrentFrame();
  const o = interpolate(f, [0, 8, len - 6, len], [0, 1, 1, 0], CL);
  return (
    <div style={{position: 'absolute', left: 120, right: 120, bottom: 26, display: 'flex', justifyContent: 'center', opacity: o, translate: `0px ${interpolate(f, [0, 10], [14, 0], {...CL, easing: EASE})}px`}}>
      <div dir="rtl" style={{background: 'rgba(11,20,38,.92)', border: `2px solid ${GOLD}`, borderRadius: 16, padding: '16px 32px', fontFamily: body('ar'), fontWeight: 600, fontSize: 36, lineHeight: 1.5, color: '#fff', textAlign: 'center', boxShadow: '0 18px 40px -14px rgba(0,0,0,.6)'}}>
        {text}
      </div>
    </div>
  );
};

const Part: React.FC<{p: TutPart}> = ({p}) => {
  const n = rec(p);
  const caps = p.captions.map(([t, text], i) => {
    const from = Math.round(t * TUT_FPS), to = i + 1 < p.captions.length ? Math.round(p.captions[i + 1][0] * TUT_FPS) : n;
    return {from, len: Math.max(30, to - from), text};
  });
  return (
    <AbsoluteFill>
      <AbsoluteFill style={{padding: '86px 60px 200px', alignItems: 'center', justifyContent: 'center'}}>
        <div style={{position: 'relative', width: '100%', height: '100%', borderRadius: 14, overflow: 'hidden', boxShadow: '0 30px 70px -20px rgba(0,0,0,.7)', border: '1px solid rgba(255,255,255,.08)'}}>
          <Video src={staticFile(p.video)} muted style={{width: '100%', height: '100%', objectFit: 'contain', background: '#131b29'}} />
        </div>
      </AbsoluteFill>
      {/* whose account this part is recorded from */}
      <div dir="rtl" style={{position: 'absolute', top: 20, left: '50%', translate: '-50% 0px', whiteSpace: 'nowrap', background: GOLD, color: NAVY_DEEP, fontFamily: body('ar'), fontWeight: 700, fontSize: 26, padding: '8px 18px', borderRadius: 10, boxShadow: '0 10px 24px -10px rgba(0,0,0,.6)'}}>
        من حساب: {p.who}
      </div>
      {caps.map((c, i) => (
        <Sequence key={i} from={c.from} durationInFrames={c.len} name={`step ${i + 1}`} layout="none"><Caption text={c.text} len={c.len} /></Sequence>
      ))}
    </AbsoluteFill>
  );
};

export const Tutorial: React.FC<{d: TutData}> = ({d}) => {
  let at = TITLE;
  const seqs = d.parts.map((p, i) => {
    const s = {who: at, rec: at + WHO, n: rec(p), p, i};
    at += WHO + rec(p);
    return s;
  });
  return (
    <AbsoluteFill style={{background: NAVY_DEEP}}>
      <Sequence durationInFrames={TITLE} name="title"><TitleCard d={d} /></Sequence>
      {seqs.map((s) => (
        <React.Fragment key={s.i}>
          <Sequence from={s.who} durationInFrames={WHO} name={`account ${s.i + 1}`}><WhoCard who={s.p.who} /></Sequence>
          <Sequence from={s.rec} durationInFrames={s.n} name={`part ${s.i + 1}`}><Part p={s.p} /></Sequence>
        </React.Fragment>
      ))}
      <Sequence from={at} durationInFrames={END} name="end">
        <AbsoluteFill style={{justifyContent: 'center', alignItems: 'center'}}><Backdrop glow={GOLD} /><Logo w={360} /></AbsoluteFill>
      </Sequence>
    </AbsoluteFill>
  );
};
