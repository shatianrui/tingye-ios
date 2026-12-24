#!/usr/bin/env node
/* Node-only local checks for release metadata, localization, smoke selection and ignores. */
const assert = require('assert');
const fs = require('fs');
const {execFileSync} = require('child_process');
const path = require('path');
const root = path.resolve(__dirname, '..');
const read = p => fs.readFileSync(path.join(root, p), 'utf8');
const catalog = JSON.parse(read('Tingye/Resources/Localizable.xcstrings'));
for (const key of ['搜索', '书内搜索', '听书中', '摘记', '查看本书摘记', '充电中', '全书 %@', '本章 %@']) {
  const localizations = catalog.strings[key]?.localizations;
  assert(localizations, `missing localization key: ${key}`);
  for (const language of ['en', 'ja', 'zh-Hans', 'zh-Hant']) {
    assert(localizations[language]?.stringUnit?.value, `${key}/${language} is untranslated`);
  }
}
const ci = read('scripts/ci_run_simulator_tests.sh');
const smoke = ci.match(/smoke\)([\s\S]*?)\n\s*;;/)[1];
for (const name of [
  'testPagedReaderChromeDoesNotReflowOrMoveReadingPosition',
  'testOriginalReaderChromeDoesNotResizeOrMoveItsColumn',
  'testPDFReaderChromeDoesNotResizeScaleOrMoveItsPage',
  'testReaderKeepsActionSlotsAndChapterNavigationDoesNotSeekAudio',
  'testMiniPlayerOnlyExpandsAndTogglesAndEndNeedsConfirmation',
]) assert(smoke.includes(name), `smoke omits ${name}`);
assert(read('.github/workflows/testflight-internal.yml').includes('--ui-profile full'), 'release candidate must run full UI tests');
const theme = read('Tingye/Theme.swift');
const luminance = hex => [0,2,4].map(i => parseInt(hex.slice(i,i+2),16)/255).map(c => c <= .04045 ? c/12.92 : ((c+.055)/1.055)**2.4).reduce((v,c,i) => v+c*[.2126,.7152,.0722][i],0);
const contrast = (a,b) => { const [lo,hi]=[luminance(a),luminance(b)].sort((x,y)=>x-y); return (hi+.05)/(lo+.05); };
for (const name of ['terracotta','moss','press','night','paperEdit','distantPeaks','soundField','swissGrid']) {
  const start = theme.indexOf('private static let '+name+' = Self(');
  const block = start < 0 ? null : theme.slice(start, theme.indexOf('\n\n', start));
  assert(block, 'missing palette '+name);
  const colors={};
  for (const m of block.matchAll(/(\w+): pair\(0x([0-9A-Fa-f]{6}), 0x([0-9A-Fa-f]{6})\)/g)) colors[m[1]]=[m[2],m[3]];
  for (const m of block.matchAll(/(\w+): Color\(UIColor\(hex: 0x([0-9A-Fa-f]{6})\)\)/g)) colors[m[1]]=[m[2],m[2]];
  const modes = ['night','soundField'].includes(name) ? [0] : [0,1];
  for (const mode of modes) for (const bg of ['bg','surface','surface2']) assert(contrast(colors.ink3[mode],colors[bg][mode]) >= 3, name+' controlTrack contrast');
}
const report = read('scripts/report-bundle-sizes.py');
assert(report.includes('ipaBytes') && report.includes('compressedBytes') && report.includes('appThinningReports'));
const ignored = execFileSync('git', ['check-ignore', '-v', 'signing/local.p12', 'AuthKey_TEST.p8', 'local.mobileprovision', 'local.keychain-db'], {cwd: root, encoding: 'utf8'});
for (const name of ['local.p12', 'AuthKey_TEST.p8', 'local.mobileprovision', 'local.keychain-db']) assert(ignored.includes(name), `${name} is not ignored`);
assert.throws(() => execFileSync('git', ['check-ignore', 'Tingye/Tingye.entitlements'], {cwd: root, stdio: 'ignore'}), 'source entitlements must remain trackable');
console.log('release hygiene checks passed (catalog, smoke/full selection, size report, signing ignores)');
