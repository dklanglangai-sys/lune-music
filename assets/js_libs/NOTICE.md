# Bundled JavaScript libraries

These minified libraries are loaded into each MusicFree QuickJS runtime so that
real-world plugins can `require()` the modules they depend on.

| File | Package | Version | License | Source |
| --- | --- | --- | --- | --- |
| `cheerio.min.js` | cheerio | 1.0.0-rc.12 | MIT | npm `cheerio`, bundled to an IIFE with esbuild |
| `crypto-js.min.js` | crypto-js | 4.2.0 | MIT | cdnjs |
| `he.min.js` | he | 1.2.0 | MIT | cdnjs |
| `big-integer.min.js` | big-integer | 1.6.52 | MIT | jsDelivr |
| `dayjs.min.js` | dayjs | 1.11.13 | MIT | cdnjs |
| `qs.min.js` | qs | 6.13.1 | BSD-3-Clause | cdnjs |

`axios` is not bundled: it is implemented as a host-backed shim in
`lib/services/js_bootstrap.dart` so requests go through the app's HTTP client.
`fetch`, `Buffer`, `URL`, `URLSearchParams`, `TextEncoder`/`TextDecoder`,
`atob`/`btoa` and timers are also provided by the runtime bootstrap.
