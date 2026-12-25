"""Builds Corps Picks artwork as SVG. Mike's originals are untouched in original/.
The new pieces follow his style: flat figures, a thick white outline, yard lines and a metal shield."""
import re, subprocess, sys, os
from fontTools.ttLib import TTFont
from fontTools.pens.svgPathPen import SVGPathPen
FONT = TTFont(sys.argv[1]); GS = FONT.getGlyphSet(); CMAP = FONT.getBestCmap()
BLUE, RED, WHITE = '#1b75bb', '#ee402f', '#f1f1f2'

def word(text, width, cx, base):
    x, parts = 0, []
    for ch in text:
        g = CMAP[ord(ch)]; pen = SVGPathPen(GS); GS[g].draw(pen)
        parts.append(f'<path transform="translate({x} 0)" d="{pen.getCommands()}"/>'); x += GS[g].width
    s = width / x
    return f'<g transform="translate({cx - width/2} {base}) scale({s} {-s})">{"".join(parts)}</g>', s

OUT = 'M500 14 L888 112 Q912 118 915 144 L962 560 Q965 590 948 616 Q800 850 526 982 Q500 994 474 982 Q200 850 52 616 Q35 590 38 560 L85 144 Q88 118 112 112 Z'
def inner(k): return f'transform="translate({500*(1-k)} {497*(1-k)}) scale({k})"'

def shield(defs, fill, art, gloss=True):
    return f'''<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1000 1000"><defs>
<linearGradient id="rim" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="#b9babd"/><stop offset=".5" stop-color="#8b8c90"/><stop offset="1" stop-color="#737478"/></linearGradient>
<clipPath id="in"><path d="{OUT}" {inner(.875)}/></clipPath>{defs}</defs>
<path d="{OUT}" fill="url(#rim)"/><path d="{OUT}" {inner(.905)} fill="#fff"/><path d="{OUT}" {inner(.875)} fill="{fill}"/>
<g clip-path="url(#in)">{art}{'<path d="M0 0 H1000 V250 L0 640 Z" fill="#fff" opacity=".2"/>' if gloss else ''}</g>'''

FIELD = '<linearGradient id="bg" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#63b16e"/><stop offset="1" stop-color="#3fb54a"/></linearGradient>'
YARDS = '<g fill="#fff" opacity=".45"><rect y="318" width="1000" height="22"/><rect y="640" width="1000" height="22"/>' + ''.join(
    f'<rect x="{x}" y="{y}" width="120" height="22"/>' for x in (250, 630) for y in (60, 124, 188, 252, 382, 446, 510, 574, 704, 768, 832)) + '</g>'

def outlined(shapes):  # thick white outline behind, then the flat shapes
    back = re.sub(r' (?!fill="none")(fill|stroke)="[^"]*"', '', shapes)
    back = re.sub(r'data-w="(\d+)"', lambda m: f'stroke-width="{int(m[1]) + 40}"', back)
    front = re.sub(r'data-w="(\d+)"', r'stroke-width="\1"', shapes)
    return f'<g fill="#fff" stroke="#fff" stroke-width="40" stroke-linejoin="round" stroke-linecap="round">{back}</g><g stroke-linejoin="round" stroke-linecap="round">{front}</g>'

ART = {}
METALS = {'gold': ('#ffe9a3', '#e6b52c', '#b8860f'), 'silver': ('#f4f5f7', '#b4b7bd', '#83868d'), 'bronze': ('#e8c3a0', '#b27a4c', '#82512c')}
for name, (a, b, c) in METALS.items():
    d = f'<linearGradient id="m" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="{a}"/><stop offset=".45" stop-color="{b}"/><stop offset="1" stop-color="{c}"/></linearGradient><linearGradient id="t" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#d5d6da"/><stop offset=".48" stop-color="#dcdde0"/><stop offset=".5" stop-color="#fff"/></linearGradient>'
    w, s = word(name.upper(), {'gold': 740, 'silver': 820, 'bronze': 850}[name], 490, {'gold': 625, 'silver': 598, 'bronze': 592}[name])
    ART['medal-' + name] = shield(d, 'url(#m)', '') + f'<g fill="none" stroke="#77787d" stroke-linejoin="round" stroke-width="{64/s}">{w}</g><g stroke="#fff" fill="#fff" stroke-linejoin="round" stroke-width="{16/s}">{w}</g><g fill="url(#t)">{w}</g></svg>'

flag = (f'<path data-w="26" stroke="{WHITE}" fill="none" d="M300 890 L560 150"/>'
        f'<path fill="{RED}" d="M548 182 C640 110 720 240 860 170 C850 300 800 370 760 480 C640 550 560 420 440 492 Z"/>'
        f'<path fill="{BLUE}" d="M512 285 C610 215 700 345 826 285 L798 372 C680 435 590 305 480 380 Z"/>')
drum = (f'<path fill="{BLUE}" d="M220 470 V720 C220 800 780 800 780 720 V470 Z"/>'
        f'<path fill="{RED}" d="M200 440 V500 C200 590 800 590 800 500 V440 Z"/><path fill="{RED}" d="M200 690 V745 C200 835 800 835 800 745 V690 C800 780 200 780 200 690 Z"/>'
        f'<ellipse fill="{WHITE}" cx="500" cy="440" rx="300" ry="82"/>'
        f'<path data-w="30" stroke="{BLUE}" fill="none" d="M585 440 L215 175"/><path data-w="30" stroke="{RED}" fill="none" d="M415 440 L785 175"/>')
rods = ''.join(f'<path stroke="{WHITE}" stroke-width="13" d="M{x} {y} V{y+150}"/>' for x, y in ((300, 580), (400, 597), (500, 602), (600, 597), (700, 580)))
horn = (f'<path data-w="44" stroke="{BLUE}" fill="none" d="M170 420 H700"/><path data-w="40" stroke="{BLUE}" fill="none" d="M300 420 C190 420 190 620 300 620 H590 C700 620 700 420 590 420"/>'
        f'<path fill="{BLUE}" d="M640 398 C760 396 820 350 860 262 C890 262 890 578 860 578 C820 490 760 444 640 442 Z"/>'
        f'<path data-w="26" stroke="{BLUE}" fill="none" d="M150 392 V448"/>'
        + ''.join(f'<path data-w="46" stroke="{RED}" fill="none" d="M{x} 345 V665"/><path data-w="26" stroke="{WHITE}" fill="none" d="M{x-16} 300 H{x+16}"/>' for x in (365, 445, 525)))
cup = (f'<path data-w="42" stroke="{WHITE}" fill="none" d="M330 290 H215 C215 440 280 490 365 500"/><path data-w="42" stroke="{WHITE}" fill="none" d="M670 290 H785 C785 440 720 490 635 500"/>'
       f'<path fill="{BLUE}" d="M320 220 H680 C680 440 620 560 500 580 C380 560 320 440 320 220 Z"/>'
       f'<path fill="{RED}" d="M462 570 H538 V660 H462 Z"/><path fill="{RED}" d="M365 660 H635 V740 H365 Z"/>')
star = f'<path fill="{WHITE}" d="M500 268 L531 340 L609 347 L550 398 L568 474 L500 434 L432 474 L450 398 L391 347 L469 340 Z"/>'
for name, art in (('badge-league', outlined(cup) + star), ('badge-guard', outlined(flag)), ('badge-percussion', outlined(drum) + rods), ('badge-winds', outlined(horn))):
    ART[name] = shield(FIELD, 'url(#bg)', YARDS + art) + '</svg>'

# Mike's three figures without their background.
src = open(sys.argv[2]).read()
body = src[src.index('</defs>'):]
paths = [p for p in re.findall(r'<path fill-rule[^>]*/>', body)]
ART['figures'] = '<svg xmlns="http://www.w3.org/2000/svg" viewBox="-6 40 740 686">' + ''.join(paths) + '</svg>'
for name, svg in ART.items():
    if not svg.endswith('</svg>'): svg += '</svg>'
    open(f'new/{name}.svg', 'w').write(svg)
    subprocess.run(['rsvg-convert', '-w', '1200' if name == 'figures' else '480', f'new/{name}.svg', '-o', f'new/{name}.png'], check=True)
