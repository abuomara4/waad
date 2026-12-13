import React from 'react';
import {Composition, Folder} from 'remotion';
import {FPS, TOTAL, WaadTour} from './WaadTour';
import {FPS_VO, totalVo, WaadIntroVO} from './WaadIntroVO';
import type {Lang} from './copy';
const INTRO_LANGS: Lang[] = ['ar', 'en', 'ur', 'hi', 'tl', 'bn', 'zh'];
const cap = (l: string) => l[0].toUpperCase() + l.slice(1);
import {Tutorial, TUT_FPS, tutFrames, type TutData} from './Tutorial';
import payroll from '../public/tut/payroll.json';

// the tutorial library: one composition per screen, recorded by video/tutorials/record.py
const TUTS: [string, TutData][] = [['payroll', payroll as TutData]];

// the website's tour, one per language: wide (computers), tablet / iPad (4:3) and tall (phones)
export const RemotionRoot: React.FC = () => (
  <>
  <Folder name="Website">
    <Composition id="TourWideAr" component={WaadTour} durationInFrames={TOTAL} fps={FPS} width={1920} height={1080} defaultProps={{lang: 'ar' as const}} />
    <Composition id="TourTallAr" component={WaadTour} durationInFrames={TOTAL} fps={FPS} width={1080} height={1920} defaultProps={{lang: 'ar' as const}} />
    <Composition id="TourTabAr" component={WaadTour} durationInFrames={TOTAL} fps={FPS} width={1440} height={1080} defaultProps={{lang: 'ar' as const}} />
    <Composition id="TourWideEn" component={WaadTour} durationInFrames={TOTAL} fps={FPS} width={1920} height={1080} defaultProps={{lang: 'en' as const}} />
    <Composition id="TourTallEn" component={WaadTour} durationInFrames={TOTAL} fps={FPS} width={1080} height={1920} defaultProps={{lang: 'en' as const}} />
    <Composition id="TourTabEn" component={WaadTour} durationInFrames={TOTAL} fps={FPS} width={1440} height={1080} defaultProps={{lang: 'en' as const}} />
  </Folder>
  <Folder name="Intro">
    {/* the narrated introduction in the seven languages of the website (wide for computers, tall for phones) */}
    {INTRO_LANGS.map(l => (
      <React.Fragment key={l}>
        <Composition id={`IntroVoWide${cap(l)}`} component={WaadIntroVO} durationInFrames={totalVo(l)} fps={FPS_VO} width={1920} height={1080} defaultProps={{lang: l}} />
        <Composition id={`IntroVoTall${cap(l)}`} component={WaadIntroVO} durationInFrames={totalVo(l)} fps={FPS_VO} width={1080} height={1920} defaultProps={{lang: l}} />
      </React.Fragment>
    ))}
  </Folder>
  <Folder name="Tutorials">
    {TUTS.map(([k, d]) => <Composition key={k} id={`Tut-${k}`} component={Tutorial} durationInFrames={tutFrames(d)} fps={TUT_FPS} width={1920} height={1080} defaultProps={{d}} />)}
  </Folder>
  </>
);
