'use strict';
/* ===== 0362: the plain logic of face matching at the punch, without the page (node test: app/tests/face62_test.js).
   A template is 128 numbers; two photos are compared by the distance between them. 0.6 is the library's own default limit for «the same
   person» (face-api FaceMatcher, distanceThreshold = 0.6). Waad calls 0.5 to 0.6 «unclear», so a person looks. Not measured in the field. ===== */
const FACE62 = (() => {
  const LIMIT = 0.6, SURE = 0.5;
  const tplOk = t => (Array.isArray(t) || t instanceof Float32Array) && t.length === 128 && Array.from(t).every(x => typeof x === 'number' && Number.isFinite(x) && Math.abs(x) <= 2) && Array.from(t).some(x => x !== 0);
  const dist = (a, b) => tplOk(a) && tplOk(b) ? Math.sqrt(Array.from(a).reduce((s, x, i) => s + (x - b[i]) ** 2, 0)) : NaN;
  // the faces that count: someone small in the background is not a second person at the phone
  const near = fs => { const w = Math.max(0, ...fs.map(f => f.w)); return fs.filter(f => f.w >= w * 0.5).sort((a, b) => b.w - a.w); };
  // faces found in the punch photo [{ w, tpl }] against the template → what the server accepts (face_result_put)
  const judge = (fs, tpl) => {
    const n = near(fs || []);
    if (!n.length) return { result: 'unclear', band: null, why: 'no_face' };
    if (n.length > 1) return { result: 'unclear', band: null, why: 'many_faces' };
    const d = dist(n[0].tpl, tpl);
    if (!Number.isFinite(d)) return { result: 'unchecked', band: null, why: 'model' };
    return d < 0.4 ? { result: 'match', band: '0-0.4', why: null } : d < SURE ? { result: 'match', band: '0.4-0.5', why: null } : d < LIMIT ? { result: 'unclear', band: '0.5-0.6', why: null } : { result: 'different', band: '0.6+', why: null };
  };
  // is a photo good enough to enrol: one face, big enough in the picture, found with confidence; null = yes
  const enrolErr = (fs, width) => { const n = near(fs || []); return !n.length ? 'no_face' : n.length > 1 ? 'many_faces' : n[0].w < Math.max(70, width * 0.2) ? 'small' : n[0].score < 0.6 || !tplOk(n[0].tpl) ? 'weak' : null; };
  return { LIMIT, SURE, tplOk, dist, near, judge, enrolErr };
})();
if (typeof module !== 'undefined') module.exports = FACE62;
