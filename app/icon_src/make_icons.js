// WordCross 앱 아이콘 원본 (12/08, Figma "앱 아이콘 2차" 1안: 로그인 로고의 십자 다섯 칸 + 삼색이).
//
// node make_icons.js  → 이 폴더에 SVG 4개를 만든다. PNG 는 render_icons.ps1 (Edge 로 1024px 렌더 → 크기별 축소).
//   icon_legacy.svg        둥근 사각형 아이콘 (안드로이드 7 이하, 모서리 투명)
//   icon_full.svg          꽉 찬 정사각형 (iOS·스토어용. 모서리는 기기가 깎는다)
//   icon_foreground.svg    안드로이드 적응형 아이콘 앞면 (108dp 캔버스, 가운데 지름 66dp 안전 영역 안에 그림)
//   icon_notification.svg  알림 작은 아이콘 (흰색 실루엣, 24dp)
//
// 1안에서 바꾼 점: 동그랗게 깎는 기기(픽셀 등)에서 고양이가 잘리지 않게, 고양이를 십자의 왼쪽 아래 빈 칸에 붙였다.
const fs = require('fs');
const path = require('path');
const OUT = __dirname;

// 앱 v3 색 (app/lib/app/v3_theme.dart)
const C = {
  cocoa: '#7A5236', cream: '#FFF5E3', butter: '#FFD872', paper: '#FFFCF6', peach: '#F49D5E',
  patch: '#8B5A3C', blush: '#F7A9A0',
};

const svg = (w, h, body) => `<svg xmlns="http://www.w3.org/2000/svg" width="${w}" height="${h}" viewBox="0 0 ${w} ${h}">${body}</svg>`;

// 로고와 같은 칸: 흰 칸, 코코아 테두리, 아래로 살짝 그림자
function tile(cx, cy, s, ch, fill = C.paper, sw = 3.5) {
  const x = cx - s / 2, y = cy - s / 2, r = s * 0.24;
  const size = s * 0.5;
  return `<rect x="${x}" y="${y + s * 0.07}" width="${s}" height="${s}" rx="${r}" fill="${C.cocoa}" opacity="0.28"/>` +
    `<rect x="${x}" y="${y}" width="${s}" height="${s}" rx="${r}" fill="${fill}" stroke="${C.cocoa}" stroke-width="${sw}"/>` +
    (ch ? `<text x="${cx}" y="${(cy + size * 0.36).toFixed(1)}" text-anchor="middle" font-family="Fredoka" font-weight="600" font-size="${size.toFixed(1)}" fill="${C.cocoa}">${ch}</text>` : '');
}

// 로고의 앉은 삼색이 (k = 크기 배율, (x, y) = 발 가운데)
function sittingCat(x, y, k) {
  const S = 3.5;
  return `<g transform="translate(${x} ${y}) scale(${k})">` +
    `<path d="M22 -10 Q40 -14 34 -32" fill="none" stroke="${C.cocoa}" stroke-width="${S}" stroke-linecap="round"/>` +
    `<path d="M-22 0 Q-26 -34 0 -38 Q26 -34 22 0 Z" fill="${C.paper}" stroke="${C.cocoa}" stroke-width="${S}" stroke-linejoin="round"/>` +
    `<path d="M6 -30 Q22 -30 21 -10 Q10 -8 4 -16 Z" fill="${C.patch}"/>` +
    `<path d="M-22 0 Q-26 -34 0 -38 Q26 -34 22 0 Z" fill="none" stroke="${C.cocoa}" stroke-width="${S}" stroke-linejoin="round"/>` +
    `<path d="M-10 0 L-10 -10 M10 0 L10 -10" stroke="${C.cocoa}" stroke-width="2.5" stroke-linecap="round"/>` +
    `<path d="M-24 -56 L-24 -80 L-8 -66 Z" fill="${C.paper}" stroke="${C.cocoa}" stroke-width="${S}" stroke-linejoin="round"/>` +
    `<path d="M24 -56 L24 -80 L8 -66 Z" fill="${C.paper}" stroke="${C.cocoa}" stroke-width="${S}" stroke-linejoin="round"/>` +
    `<path d="M-21 -72 L-21 -64 L-14 -67 Z" fill="${C.blush}"/><path d="M21 -72 L21 -64 L14 -67 Z" fill="${C.blush}"/>` +
    `<ellipse cx="0" cy="-54" rx="27" ry="22" fill="${C.paper}" stroke="${C.cocoa}" stroke-width="${S}"/>` +
    `<path d="M-26 -58 Q-24 -74 -8 -74 Q-6 -62 -14 -54 Q-22 -52 -26 -58 Z" fill="${C.peach}"/>` +
    `<ellipse cx="0" cy="-54" rx="27" ry="22" fill="none" stroke="${C.cocoa}" stroke-width="${S}"/>` +
    `<circle cx="-10" cy="-53" r="2.6" fill="${C.cocoa}"/><circle cx="10" cy="-53" r="2.6" fill="${C.cocoa}"/>` +
    `<path d="M-4 -46 Q-2 -43 0 -46 Q2 -43 4 -46" fill="none" stroke="${C.cocoa}" stroke-width="2" stroke-linecap="round"/>` +
    `<ellipse cx="-17" cy="-46" rx="5" ry="3" fill="${C.blush}" opacity="0.8"/><ellipse cx="17" cy="-46" rx="5" ry="3" fill="${C.blush}" opacity="0.8"/>` +
    `</g>`;
}

// 십자 다섯 칸: R 을 가운데, 로고에서 R 과 붙은 O·D(가로) C·O(세로)
function cross5(cx, cy, s, g) {
  const d = s + g;
  return tile(cx, cy - d, s, 'C') + tile(cx - d, cy, s, 'O') + tile(cx + d, cy, s, 'D') + tile(cx, cy + d, s, 'O') +
    tile(cx, cy, s, 'R', C.butter);
}

// 그림 (192 단위): 십자 가운데 (112, 78), 고양이는 십자 왼쪽 아래 빈 칸
const content = () => cross5(112, 78, 38, 5) + sittingCat(68, 160, 0.8);

// 그림 전체의 가운데 (가로 46~174, 세로 16~162). 가운데에서 가장 먼 점은 고양이 왼쪽 아래(약 95 단위)
const CX = 110, CY = 89, FAR = 95;

// 안드로이드 7 이하: 둥근 사각형
fs.writeFileSync(path.join(OUT, 'icon_legacy.svg'), svg(192, 192,
  `<rect width="192" height="192" rx="44" fill="${C.cream}"/><g transform="translate(${96 - CX} ${96 - CY})">${content()}</g>`));

// iOS·스토어: 꽉 찬 정사각형
fs.writeFileSync(path.join(OUT, 'icon_full.svg'), svg(192, 192,
  `<rect width="192" height="192" fill="${C.cream}"/><g transform="translate(${96 - CX} ${96 - CY})">${content()}</g>`));

// 적응형 앞면 (108dp): 가장 먼 점이 안전 영역 반지름 33dp 안에 들게
const k = 33 / FAR;
fs.writeFileSync(path.join(OUT, 'icon_foreground.svg'), svg(108, 108,
  `<g transform="translate(54 54) scale(${k.toFixed(4)}) translate(${-CX} ${-CY})">${content()}</g>`));

// 알림 아이콘 (24dp, 흰색만): 십자 다섯 칸, 가운데 칸은 R 모양으로 비움
const s = 7, d = 7.8, c = 12;
const sq = (x, y, extra = '') => `<rect x="${(x - s / 2).toFixed(1)}" y="${(y - s / 2).toFixed(1)}" width="${s}" height="${s}" rx="1.8" fill="#FFFFFF"${extra}/>`;
fs.writeFileSync(path.join(OUT, 'icon_notification.svg'), svg(24, 24,
  `<defs><mask id="r"><rect width="24" height="24" fill="#FFFFFF"/>` +
  `<text x="12" y="14.6" text-anchor="middle" font-family="Fredoka" font-weight="700" font-size="7" fill="#000000">R</text></mask></defs>` +
  sq(c, c - d) + sq(c - d, c) + sq(c + d, c) + sq(c, c + d) + sq(c, c, ' mask="url(#r)"')));

console.log('ok');
