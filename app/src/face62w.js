'use strict';
/* ===== 0362: face matching at the punch, the part inside other pages: the engine (site/app/face, about 8 MB, loaded only for someone who
   consented), the comparison after a punch, the bell. The punch is sent first and never waits for it. Screens: face62.js; logic: face62pure.js. ===== */
const FACE_VER = '1.7.15', FACE_MODEL = 'face-api 1.7.15', FACE_NOTICE = '2026-12';
let faceP = null, faceIdle = null, faceBusy = 0;
const faceBase = () => new URL((/\/demo\/(index\.html)?$/.test(location.pathname) ? '../app/' : '') + 'face/' + FACE_VER, location.href).href;
// fetched ahead (the service worker keeps them) while he looks at the punch card: on a slow line they take a minute
let faceAhead = false;
function facePrefetch() {
  if (faceAhead || (navigator.connection && navigator.connection.saveData)) return; faceAhead = true;
  ['face-api.js', ...['tiny_face_detector_model', 'face_landmark_68_tiny_model', 'face_recognition_model'].flatMap(m => [m + '-weights_manifest.json', m + '.bin'])].forEach(f => fetch(faceBase() + '/' + f).catch(() => {}));
}
function faceEngine() {
  if (faceP) return faceP;
  const base = faceBase();
  faceP = new Promise((ok, no) => { if (window.faceapi) return ok(); const sc = document.createElement('script'); sc.src = base + '/face-api.js'; sc.onload = ok; sc.onerror = () => { sc.remove(); no(new Error('face')); }; document.head.appendChild(sc); })
    .then(async () => { const n = window.faceapi.nets; await window.faceapi.tf.ready();
      await Promise.all([n.tinyFaceDetector.loadFromUri(base), n.faceLandmark68TinyNet.loadFromUri(base), n.faceRecognitionNet.loadFromUri(base)]); return window.faceapi; })
    .catch(e => { faceP = null; throw e; });
  return faceP;
}
// the faces in a photo: width in pixels, confidence, 128 numbers. The models leave the memory a minute after the last reading
async function faceRead(photo) {
  clearTimeout(faceIdle); faceBusy++;
  try {
    const f = await faceEngine(), img = new Image(); img.src = photo; await img.decode();
    const r = await f.detectAllFaces(img, new f.TinyFaceDetectorOptions({ inputSize: 416, scoreThreshold: 0.5 })).withFaceLandmarks(true).withFaceDescriptors();
    return { width: img.naturalWidth, faces: r.map(x => ({ w: x.detection.box.width, score: x.detection.score, tpl: Array.from(x.descriptor) })) };
  } finally { faceBusy--; if (!faceBusy) faceIdle = setTimeout(() => { if (faceBusy || !faceP) return; faceP = null; try { const n = window.faceapi.nets; [n.tinyFaceDetector, n.faceLandmark68TinyNet, n.faceRecognitionNet].forEach(x => x.dispose(false)); } catch (e) { /* loaded again next time */ } }, 60000); }
}
// my own state, asked when the punch button is drawn (the camera must open straight from the tap)
let FACE_ME = { cid: null, d: null };
async function faceMine() { const c = S.cid, d = await db.rpc('face_mine', { p_company: c }).catch(() => null); FACE_ME = { cid: c, d }; return d; }
const faceUse = () => !!(FACE_ME.d && FACE_ME.cid === S.cid && FACE_ME.d.avail && FACE_ME.d.state === 'ok');
async function facePrep(page) {
  if (!S.emp || !S.cid) return;
  const d = await faceMine(), b = $('#clk', page); if (!d || !b || $('#facelnk', page)) return;
  if (faceUse()) facePrefetch();
  const l = d.avail ? 'مطابقة الوجه' : d.photo || d.free ? 'البصمة بلا صورة' : ''; if (!l) return;
  b.insertAdjacentHTML('afterend', `<a class="small" id="facelnk" href="#/myface">${esc(tr(l))}</a>`);
}
async function facePunch(photo) {
  const c = S.cid, put = r => db.rpc('face_result_put', { p_company: c, p_result: r.result, p_band: r.band || null, p_why: r.why || null, p_model: FACE_MODEL }).catch(() => {});   // no answer: the server's own «unchecked» stays
  if (!photo) return put({ result: 'unchecked', why: 'no_photo' });
  let tm;
  try {
    const t = await db.rpc('face_template_mine', { p_company: c }); if (!t) return;
    if (t.model !== FACE_MODEL) return put({ result: 'unchecked', why: 'model' });
    const x = await Promise.race([faceRead(photo), new Promise((_, no) => { tm = setTimeout(() => no(new Error('slow')), 90000); })]);
    return put(FACE62.judge(x.faces, t.tpl));
  } catch (e) { return put({ result: 'unchecked', why: e && e.message === 'slow' ? 'slow' : 'model' }); }
  finally { clearTimeout(tm); }
}
async function faceNotifs(add, safe) {
  if (!S.cid || !S.session || typeof attOn !== 'function' || !attOn()) return;
  const a = await safe(db.rpc('face_alerts', { p_company: S.cid })); if (!a) return;
  if (a.pending) add(a.pending + ' ' + tr('صور تسجيل وجه بانتظار التأكيد'), '#/attfaces', { hot: 1 });
  if (a.review) add(a.review + ' ' + tr('بصمات تحتاج نظرة على الوجه'), '#/attfaces', { hot: 1 });
  if (a.asks) add(a.asks + ' ' + tr('موظفون اختاروا البصمة بلا صورة، حدد لهم الطريقة'), '#/facecfg?t=people', { hot: 1 });
}
