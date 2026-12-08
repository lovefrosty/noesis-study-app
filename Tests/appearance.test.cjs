const {test} = require('node:test');
const assert = require('node:assert/strict');
const {readFileSync} = require('node:fs');
const path = require('node:path');

function luminance(hex) {
  const channels = hex.match(/[a-f0-9]{2}/gi).map(pair => parseInt(pair,16) / 255);
  const linear = channels.map(value => value <= 0.04045 ? value/12.92 : ((value+0.055)/1.055)**2.4);
  return linear[0]*0.2126 + linear[1]*0.7152 + linear[2]*0.0722;
}

function checkPair(foreground, background, minimum) {
  const [dark, light] = [luminance(foreground),luminance(background)].sort((a,b)=>a-b);
  const ratio = (light+0.05)/(dark+0.05);
  assert(ratio>=minimum, foreground+' on '+background+' measures '+ratio.toFixed(2)+':1');
}

test('shell text and lesson control borders meet their contrast thresholds',()=>{
  const native = readFileSync(path.join(__dirname,'../App/StudyAppearance.swift'),'utf8');
  const colors = Object.fromEntries([...native.matchAll(/static let (\w+) = UIColor\(hex: "(#[A-F0-9]{6})"\)/g)]
    .map(match=>[match[1],match[2]]));
  checkPair(colors.silver,colors.royal,4.5);
  checkPair(colors.silver,colors.raised,4.5);
  checkPair(colors.snow,colors.royal,4.5);
  checkPair(colors.deep,colors.silver,4.5);
  checkPair(colors.edge,colors.raised,3);
  const css = readFileSync(path.join(__dirname,'../App/StudyUI/Demos/player.css'),'utf8').toLowerCase();
  for(const role of ['royal','silver','edge','raised'])assert(css.includes(colors[role].toLowerCase()),role);
});
