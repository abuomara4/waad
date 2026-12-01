# pdf.js (Mozilla) — reads the text of PDF CVs on the device for «تحليل السير الذاتية» (app/src/cvats.js)

- Package: pdfjs-dist 4.10.38, legacy build (works on older browsers, incl. the iPhone app's iOS 15 minimum)
- Files: `legacy/build/pdf.min.mjs`, `legacy/build/pdf.worker.min.mjs` from https://cdn.jsdelivr.net/npm/pdfjs-dist@4.10.38/
- Licence: Apache-2.0 (LICENSE-Apache-2.0.txt)
- Loaded only when a PDF CV is analysed; nothing is sent anywhere. `app/pdf` is a symlink here for the dev server.
