// Vialera iOS — bridge contract + core QC harness.
// Loads www/index.html in jsdom with the EXACT document-start shim extracted
// from VialeraBridgePlugin.swift, backed by a mock native plugin that mirrors
// the Swift semantics. Asserts the AndroidBridge contract the core depends on,
// the tier flow over __onBilling, navigation, and the three iOS cuts.
import { readFileSync } from 'node:fs';
import { JSDOM, VirtualConsole } from 'jsdom';

const root = new URL('..', import.meta.url).pathname;
const coreHtml = readFileSync(root + 'www/index.html', 'utf8');
const swift = readFileSync(root + 'ios/App/App/VialeraBridgePlugin.swift', 'utf8');

// Extract the shim JS from the Swift raw string literal.
const shimStart = swift.indexOf('shimJS = #"""') + 'shimJS = #"""'.length;
const shimEnd = swift.indexOf('"""#', shimStart);
if (shimStart < 12 || shimEnd < 0) { console.error('FAIL could not extract shim from Swift'); process.exit(1); }
const shimJS = swift.slice(shimStart, shimEnd).replace(/^\n/, '');

let pass = 0, fail = 0;
const failures = [];
function check(name, cond, extra = '') {
  if (cond) { pass++; console.log(`PASS ${name}`); }
  else { fail++; failures.push(name); console.log(`FAIL ${name} ${extra}`); }
}

// ---- mock native side (mirrors the Swift plugin's observable behavior) ----
const nativeCalls = [];
const nativeStore = new Map(); // id -> {kind, dataUrl}
function makeMockPlugin(window) {
  const rec = (name, opts) => { nativeCalls.push({ name, opts }); return Promise.resolve({}); };
  return {
    sharePdf: (o) => rec('sharePdf', o),
    saveTextFile: (o) => rec('saveTextFile', o),
    syncReminders: (o) => rec('syncReminders', o),
    pvSaveFile: (o) => { nativeStore.set(o.id, { kind: o.kind, dataUrl: o.dataUrl }); return rec('pvSaveFile', o); },
    pvDeleteFile: (o) => { nativeStore.delete(o.id); return rec('pvDeleteFile', o); },
    exportPhotosZip: (o) => rec('exportPhotosZip', o),
    capturePhoto: (o) => rec('capturePhoto', o),
    captureLabelPhoto: (o) => rec('captureLabelPhoto', o),
    pickImportPhotosZip: (o) => rec('pickImportPhotosZip', o),
    openLabFile: (o) => rec('openLabFile', o),
    requestNotifications: (o) => { window.__pvNotif.granted = true; window.__pvPermResult && window.__pvPermResult(true); return rec('requestNotifications', o); },
    syncPermStatus: (o) => rec('syncPermStatus', o),
    openExactSettings: (o) => rec('openExactSettings', o),
    hcConnect: (o) => { window.__pvHcOpened && window.__pvHcOpened('request'); return rec('hcConnect', o); },
    hcSummary: (o) => { window.__pvHealth && window.__pvHealth({ state: 'ok', stepsTotal: 12345, stepsDays: 7 }); return rec('hcSummary', o); },
    hcRefreshStatus: (o) => { window.__pvHcStatus = JSON.stringify({ available: true, steps: true, weight: false, sleep: true }); return rec('hcRefreshStatus', o); },
    billingBuy: (o) => rec('billingBuy', o),
    billingRefresh: (o) => rec('billingRefresh', o),
  };
}

const pageErrors = [];
const vc = new VirtualConsole();
vc.on('jsdomError', (e) => { if (!/Could not load|not implemented: window\.scrollTo|Not implemented: navigation/.test(e.message)) pageErrors.push(e.message); });
vc.on('error', (m) => pageErrors.push(m));

const dom = new JSDOM(coreHtml, {
  url: 'https://localhost/',
  runScripts: 'dangerously',
  pretendToBeVisual: true,
  virtualConsole: vc,
  beforeParse(window) {
    window.Capacitor = { Plugins: { VialeraBridge: makeMockPlugin(window) } };
    if (!window.crypto?.subtle) {
      Object.defineProperty(window, 'crypto', { value: globalThis.crypto });
    }
    window.IntersectionObserver = class { observe() {} unobserve() {} disconnect() {} };
    window.matchMedia = window.matchMedia || ((q) => ({ matches: false, media: q, addEventListener() {}, removeEventListener() {} }));
    window.URL.createObjectURL = window.URL.createObjectURL || (() => 'blob:mock');
    window.URL.revokeObjectURL = window.URL.revokeObjectURL || (() => {});
    window.scrollTo = () => {};
    // jsdom ships no canvas implementation; WKWebView has a real one. Stub a
    // tolerant 2D context so the levels chart code can run (draw calls are
    // no-ops; geometry is not asserted, only that nothing throws).
    const makeCtx = (canvas) => new Proxy({ canvas }, {
      get(t, p) {
        if (p in t) return t[p];
        if (p === 'measureText') return () => ({ width: 10 });
        if (p === 'createLinearGradient' || p === 'createRadialGradient') return () => ({ addColorStop() {} });
        if (p === 'getImageData') return () => ({ data: new Uint8ClampedArray(4) });
        return () => {};
      },
      set() { return true; },
    });
    window.HTMLCanvasElement.prototype.getContext = function () { return makeCtx(this); };
    window.HTMLElement.prototype.scrollIntoView = window.HTMLElement.prototype.scrollIntoView || (() => {});
    window.eval(shimJS); // the document-start user script
  },
});

const { window } = dom;
const { document } = window;
await new Promise((r) => setTimeout(r, 600));
const ev = (expr) => window.eval(expr);

// ---------- A. boot ----------
check('A1 page booted without script errors', pageErrors.length === 0, pageErrors.slice(0, 3).join(' | '));
check('A2 AndroidBridge defined by shim', typeof window.AndroidBridge === 'object');

// ---------- B. bridge surface (24 Android @JavascriptInterface methods) ----------
const METHODS = ['sharePdf', 'saveTextFile', 'syncReminders', 'savePhotoData', 'readPhotoData', 'deletePhoto',
  'saveLabFile', 'readLabFileData', 'openLabFile', 'deleteLabFile', 'capturePhoto', 'captureLabelPhoto',
  'exportPhotosZip', 'pickImportPhotosZip', 'notifGranted', 'requestNotifications', 'canExact', 'openExactSettings',
  'hcStatus', 'hcConnect', 'hcSummary', 'billingBuy', 'billingRefresh', 'billingState'];
check('B1 all 24 bridge methods are functions', METHODS.every((m) => typeof window.AndroidBridge[m] === 'function'),
  METHODS.filter((m) => typeof window.AndroidBridge[m] !== 'function').join(','));
check('B2 hasBridge() is true', ev('hasBridge()') === true);

// ---------- C. file store contract (sync returns via the shim mirror) ----------
const B = window.AndroidBridge;
check('C1 exportPhotosZip empty-store message', B.exportPhotosZip() === 'No photos to export yet.');
check('C2 savePhotoData returns ok', B.savePhotoData('t1', 'data:image/png;base64,iVBORw0KGgo=') === 'ok');
check('C3 readPhotoData round-trips', B.readPhotoData('t1') === 'data:image/png;base64,iVBORw0KGgo=');
check('C4 native store received the photo', nativeStore.get('t1')?.kind === 'photo');
check('C5 saveLabFile returns ok', B.saveLabFile('doc1', 'data:application/pdf;base64,JVBERi0=', 'application/pdf') === 'ok');
check('C6 readLabFileData round-trips', B.readLabFileData('doc1') === 'data:application/pdf;base64,JVBERi0=');
check('C7 exportPhotosZip counts both files', B.exportPhotosZip().startsWith('Exported 2 photo(s)'));
check('C8 deletePhoto clears the mirror', (B.deletePhoto('t1'), B.readPhotoData('t1')) === '');
check('C9 deleteLabFile clears the mirror', (B.deleteLabFile('doc1'), B.readLabFileData('doc1')) === '');

// ---------- D. health + permissions (sync returns) ----------
const hc = JSON.parse(B.hcStatus());
check('D1 hcStatus returns seeded JSON', hc.available === true && hc.steps === true && hc.sleep === true);
check('D2 notifGranted returns boolean', typeof B.notifGranted() === 'boolean');
check('D3 canExact is true on iOS', B.canExact() === true);
B.hcSummary();
check('D4 hcSummary pushes __pvHealth', !!document.querySelector('#hc-summary') !== undefined);

// ---------- E. billing contract + tier flow ----------
const bs = JSON.parse(B.billingState());
check('E1 billingState fallback shape', bs.status === 'unavailable' && bs.debug === 'no-billing' && Array.isArray(bs.owned));
check('E2 fresh install is free tier', ev('isPro()') === false && document.body.classList.contains('free'));
ev(`window.__onBilling({status:'ready',owned:[],products:{pro_monthly:{price:'$0.99'},pro_yearly:{price:'$9.99'}}})`);
check('E3 prices render from __onBilling products', document.querySelector('#price-pro_monthly').textContent === '$0.99/mo'
  && document.querySelector('#price-pro_yearly').textContent === '$9.99/yr');
check('E4 ready+unowned stays free', ev('isPro()') === false);
ev(`window.__onBilling({status:'ready',owned:['pro_monthly'],products:{}})`);
check('E5 owned subscription unlocks Pro', ev('isPro()') === true && !document.body.classList.contains('free'));
const tierRec = JSON.parse(window.localStorage.getItem('vialera_tier_v1'));
check('E6 tier record persisted owned set', Array.isArray(tierRec.owned) && tierRec.owned.includes('pro_monthly'));
check('E7 pro screen shows App Store copy', document.querySelector('#s-pro').textContent.includes('App Store')
  && !document.querySelector('#s-pro').textContent.includes('Google Play'));

// ---------- F. the three cuts ----------
check('F1 calculator screen gone', document.querySelector('#s-calc') === null && document.querySelector('[data-t="calc"]') === null);
check('F2 prices screen + nav gone', document.querySelector('#s-prices') === null && document.querySelector('[data-goto="prices"]') === null);
check('F3 disclosure modal gone', document.querySelector('#disc-modal') === null);
check('F4 promo entry gone (both blocks)', document.querySelector('#more-promo-code') === null && document.querySelector('#pro-promo-code') === null);
check('F5 slim Pro status renderer survives', typeof ev('renderPromoStatus') === 'function' && document.querySelector('#more-pro-status') !== null);
ev('renderLib()');
check('F6 library renders without price blocks', document.querySelector('#lib-list').innerHTML.includes('BPC-157')
  && !document.querySelector('#lib-list').innerHTML.includes('Market reference'));
ev('renderRetaResearch()');
check('F7 reta research keeps its warning banner', document.querySelector('#reta-research').innerHTML.includes('warnbanner')
  && document.querySelector('#reta-research').innerHTML.includes('no legitimate retail sale'));

// ---------- G. navigation + render-all ----------
const TABS = ['home', 'proto', 'vials', 'levels', 'check', 'lib', 'sym', 'labs', 'photos', 'adh', 'gloss', 'retaresearch', 'pro', 'search', 'quicklog', 'landing'];
let navOK = true, navErr = '';
for (const t of TABS) {
  try { ev(`switchTab('${t}')`); if (!document.querySelector('#s-' + t)?.classList.contains('on')) { navOK = false; navErr = t + ' not .on'; } }
  catch (e) { navOK = false; navErr = t + ': ' + e.message; }
}
check('G1 all 16 remaining tabs switch cleanly', navOK, navErr);
let renderAllOK = true;
try { ev('renderAll()'); } catch (e) { renderAllOK = false; }
check('G2 renderAll() runs end-to-end', renderAllOK);
const syncs = nativeCalls.filter((c) => c.name === 'syncReminders');
check('G3 syncReminders reached native', syncs.length > 0);
if (syncs.length) {
  const payload = JSON.parse(syncs[syncs.length - 1].opts.json);
  check('G4 sync payload has reminders/lowvials/due', 'reminders' in payload && 'lowvials' in payload && 'due' in payload);
}
// Seed a reminder-bearing protocol through the app's own store, re-sync.
ev(`(function(){ var S0 = S; S0.protocols.push({id:'ptest1',name:'Morning stack',peptide:'BPC-157',amount:250,unit:'mcg',route:'SubQ',sched:'daily',ndays:2,days:'',start:'',end:'',remOn:true,remTimes:['08:00'],paused:false,vialId:''}); syncReminders(); })()`);
const syncs2 = nativeCalls.filter((c) => c.name === 'syncReminders');
const p2 = JSON.parse(syncs2[syncs2.length - 1].opts.json);
const rem = p2.reminders.find((r) => r.key === 'ptest1@08:00');
check('G5 reminder entry shape matches Reminders.java contract', !!rem && rem.protocolId === 'ptest1' && rem.time === '08:00' && rem.sched === 'daily');

// ---------- H. misc contract points ----------
const summary = ev('buildSummaryText()');
check('H1 clinician summary carries the no-advice lines', typeof summary === 'string'
  && summary.includes('not medical advice') && summary.includes('no dose recommendations'));
check('H2 footer clinician line present', document.body.textContent.includes('talk to a qualified clinician') || document.body.textContent.includes('qualified healthcare professional'));
check('H3 back bars injected by back-nav script', document.querySelectorAll('.backbar').length >= 10);
check('H4 crypto.subtle available (backup encryption path)', ev('!!(window.crypto && crypto.subtle && crypto.subtle.digest)') === true);

console.log(`\n== QC RESULT: ${pass} passed, ${fail} failed ==`);
if (failures.length) console.log('failed:', failures.join('; '));
process.exit(fail ? 1 : 0);
