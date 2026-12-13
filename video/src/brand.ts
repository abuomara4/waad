import {loadFont as loadKufi} from '@remotion/google-fonts/NotoKufiArabic';
import {loadFont as loadPlex} from '@remotion/google-fonts/IBMPlexSansArabic';
import {loadFont as loadJakarta} from '@remotion/google-fonts/PlusJakartaSans';
import {loadFont as loadInter} from '@remotion/google-fonts/Inter';
import {loadFont as loadNastaliq} from '@remotion/google-fonts/NotoNastaliqUrdu';
import {loadFont as loadDeva} from '@remotion/google-fonts/NotoSansDevanagari';
import {loadFont as loadBeng} from '@remotion/google-fonts/NotoSansBengali';
import {loadFont as loadSC} from '@remotion/google-fonts/NotoSansSC';
import type {Lang} from './copy';

// Waad Brand Identity Guidelines 2026: navy, gold, tech blue, sage; headings Noto Kufi Arabic / Plus Jakarta Sans, body IBM Plex Sans Arabic / Inter
export const NAVY = '#142039';
export const NAVY_DEEP = '#0B1426';
export const GOLD = '#C9B27B';
export const BLUE = '#217FE1';
export const SAGE = '#81988C';

const {fontFamily: KUFI} = loadKufi('normal', {weights: ['600', '700'], subsets: ['arabic', 'latin']});
const {fontFamily: PLEX} = loadPlex('normal', {weights: ['400', '500', '600'], subsets: ['arabic', 'latin']});
const {fontFamily: JAKARTA} = loadJakarta('normal', {weights: ['600', '700', '800'], subsets: ['latin']});
const {fontFamily: INTER} = loadInter('normal', {weights: ['400', '500', '600'], subsets: ['latin']});
// the workers' languages (2026-12-13): Urdu in Nastaliq, Hindi in Devanagari, Bengali, Simplified Chinese; Filipino uses the Latin fonts
const {fontFamily: NASTALIQ} = loadNastaliq('normal', {weights: ['400', '700'], subsets: ['arabic', 'latin']});
const {fontFamily: DEVA} = loadDeva('normal', {weights: ['400', '500', '600', '700'], subsets: ['devanagari', 'latin']});
const {fontFamily: BENG} = loadBeng('normal', {weights: ['400', '500', '600', '700'], subsets: ['bengali', 'latin']});
const {fontFamily: SC} = loadSC('normal', {weights: ['400', '500', '700'], subsets: ['chinese-simplified', 'latin']});

const HEAD: Record<Lang, string> = {ar: KUFI, ur: NASTALIQ, en: JAKARTA, tl: JAKARTA, hi: DEVA, bn: BENG, zh: SC};
const BODY: Record<Lang, string> = {ar: PLEX, ur: NASTALIQ, en: INTER, tl: INTER, hi: DEVA, bn: BENG, zh: SC};
export const head = (l: Lang) => HEAD[l];
export const body = (l: Lang) => BODY[l];
// right to left: Arabic and Urdu
export const rtl = (l: Lang) => l === 'ar' || l === 'ur';
export const dir = (l: Lang) => (rtl(l) ? 'rtl' : 'ltr');
// Latin letters (letter spacing and the slightly smaller headline size of the English design)
export const latin = (l: Lang) => l === 'en' || l === 'tl';
// the extra line height of a script: Arabic and Urdu Nastaliq need room above and below
export const lh = (l: Lang, base: number) => (l === 'ur' ? base * 1.5 : l === 'ar' ? base * 1.25 : base);
