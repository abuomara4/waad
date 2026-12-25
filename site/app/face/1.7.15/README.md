# Face matching at the punch (on the employee's device)

Served with Waad and loaded only by an employee who consented to face matching (`app/src/face62w.js` → `faceEngine`). The photo is read
in the browser; nothing here contacts another host. Files are unmodified copies of `@vladmandic/face-api` 1.7.15 (npm).

- `face-api.js` — MIT (LICENSE-face-api-MIT.txt); it contains TensorFlow.js, Apache-2.0 (LICENSE-tensorflow-js-Apache-2.0.txt)
- `tiny_face_detector_model` — finds the face (the package says: trained on a custom set of about 14,000 images)
- `face_landmark_68_tiny_model` — finds its points (about 35,000 images)
- `face_recognition_model` — 128 numbers per face; the package says the weights were trained by Davis King (dlib)

The weights come from https://github.com/justadudewhohacks/face-api.js-models through the same MIT package. The package does not state
the terms of the photo sets they were trained on: see docs/map/hr.md, 0362.
A new version goes into a new folder (the service worker keeps these files by their address).
