#!/usr/bin/env python3
"""Build the Vialera iOS web core (www/index.html) from the Android v2.1 core.

Source of truth: ~/workspace/pepvault/billing-v2.1-search/app-src/assets/index.html
The Android tree is NEVER modified. Every edit below is asserted (exact match
count) so a source drift fails loudly instead of silently shipping a bad cut.

Edits = Jim's approved iOS-only cuts (2026-12-02) + platform copy swaps:
  1. Promo-code entry OUT (Apple 3.1.1): both entry blocks, the salted-hash
     checker, its wiring. A slim Pro-status renderer stays (subscription /
     grandfathered text only — the More sheet's status line).
  2. Reconstitution calculator OUT (Apple 1.4.2): tab, screen, calc(),
     wiring, nav names. (The vial form's concentration line is the user's
     own vial record and stays, as do glossary definitions.)
  3. Prices & Vendors OUT (Apple 1.4.3): tab entry, screen, PRICES data,
     renderers, library price blocks, disclosure modal + hook, copy.
  4. Platform copy: Google Play / Play Store -> App Store wording;
     viewport-fit=cover + a safe-area top-inset CSS override for the
     sticky header (Android padded its container natively).
"""
import re
import shutil
import sys
from pathlib import Path

SRC = Path.home() / "workspace/pepvault/billing-v2.1-search/app-src/assets/index.html"
DST = Path(__file__).resolve().parent.parent / "www" / "index.html"
FONT_SRC = SRC.parent / "inter-var.woff2"

html = SRC.read_text(encoding="utf-8")
orig_len = len(html)


def sub(pattern, repl, count, flags=0, literal=False):
    global html
    if literal:
        found = html.count(pattern)
        assert found == count, f"literal {pattern[:60]!r}: found {found}, expected {count}"
        html = html.replace(pattern, repl)
    else:
        found = len(re.findall(pattern, html, flags))
        assert found == count, f"regex {pattern[:60]!r}: found {found}, expected {count}"
        html = re.sub(pattern, repl, html, flags=flags)


def cut_between(start_marker, end_marker, keep_end=False):
    """Remove text from start_marker through end_marker (inclusive)."""
    global html
    i = html.find(start_marker)
    assert i >= 0, f"cut start not found: {start_marker[:60]!r}"
    j = html.find(end_marker, i)
    assert j >= 0, f"cut end not found: {end_marker[:60]!r}"
    j += 0 if keep_end else len(end_marker)
    html = html[:i] + html[j:]


# ---------------------------------------------------------------- platform
sub('<meta name="viewport" content="width=device-width, initial-scale=1, maximum-scale=1">',
    '<meta name="viewport" content="width=device-width, initial-scale=1, maximum-scale=1, viewport-fit=cover">',
    1, literal=True)
sub('</style>',
    '\n/* iOS (Capacitor): keep the sticky header clear of the status bar / notch.\n'
    '   Android padded its WebView container natively; the page uses env() here. */\n'
    'header{padding-top:calc(var(--sp-5) + env(safe-area-inset-top))}\n</style>',
    1, literal=True)

# ------------------------------------------------------- calculator cut (1.4.2)
sub(' <button data-t="calc">Calculator</button>', '', 1, literal=True)
cut_between('<!-- CALC -->', '</section>')
# the section cut leaves the trailing newline structure intact; also drop calc() itself
i = html.find('function calc(){')
assert i >= 0
depth, j = 0, i
while True:
    c = html[j]
    if c == '{':
        depth += 1
    elif c == '}':
        depth -= 1
        if depth == 0:
            break
    j += 1
html = html[:i] + html[j + 1:]
sub('["c-mg","c-bac","c-dose","c-units"].forEach(function(i){$(i).addEventListener("input",calc)}); $("c-syr").addEventListener("change",calc);\n',
    '', 1, literal=True)
sub('renderAdh();calc();syncReminders()', 'renderAdh();syncReminders()', 1, literal=True)
sub('var PRO_TABS={vials:1,calc:1,levels:1,check:1,adh:1,sym:1,labs:1,photos:1,prices:1,gloss:1,retaresearch:1};',
    'var PRO_TABS={vials:1,levels:1,check:1,adh:1,sym:1,labs:1,photos:1,gloss:1,retaresearch:1};',
    1, literal=True)
sub('var ROOTS={home:1,proto:1,vials:1,calc:1,levels:1,check:1,lib:1};',
    'var ROOTS={home:1,proto:1,vials:1,levels:1,check:1,lib:1};', 1, literal=True)
sub('vials:"Vials",calc:"Calculator",levels:"Levels"', 'vials:"Vials",levels:"Levels"', 1, literal=True)
sub('prices:"Prices",', '', 1, literal=True)

# --------------------------------------------------- Prices & Vendors cut (1.4.3)
cut_between('/*__PRICES_BEGIN__*/', '/*__PRICES_END__*/')
cut_between('<!-- PRICES (v1.6) -->', '</section>')
# More-sheet navcard for Prices (button block incl. its SVG)
i = html.find('<button class="navcard" data-goto="prices">')
assert i >= 0
j = html.find('</button>', i) + len('</button>')
html = html[:i] + html[j:]
# Disclosure modal (whole element sits right before <footer>)
cut_between('<div id="disc-modal"', '<footer>', keep_end=True)
# Prices JS: from PRICES_ACK_KEY through just before icsEsc; keep __vLabel.
i = html.find('var PRICES_ACK_KEY=')
assert i >= 0
j = html.find('function icsEsc(', i)
assert j > i
html = html[:i] + 'var __vLabel="";\n' + html[j:]
sub('/* ================= v1.6: prices & vendors, disclosure, glossary, ICS, check-in trends, vial label photos ================= */',
    '/* ================= v1.6: glossary, ICS, check-in trends, vial label photos ================= */',
    1, literal=True)
# Wiring + renderAll + library hooks
sub('$("pr-q").addEventListener("input",renderPrices);\n$("pr-about").onclick=function(){ discShow() };\n$("disc-ok").onclick=function(){ discHide() };\n',
    '', 1, literal=True)
sub('renderPhotos();renderSym();renderPrices();renderGloss();', 'renderPhotos();renderSym();renderGloss();', 1, literal=True)
sub(r'\+priceBlockFor\(p\)', '', 1)
sub(' bindPriceBlocks();', '', 1, literal=True)
# Reta research keeps its warning banner — inlined from the data row it used
# (Retatrutide PRICES row, field 11), since the PRICES table is gone.
sub('var ri=PRICE_BY_LIB[RETA]; var warn=ri!=null?warnBanner(PRICES[ri]):"";',
    'var warn="<div class=\'warnbanner\'>\\u26a0 WARNING: Investigational only, in clinical trials - no legitimate retail sale for human use.</div>";',
    1, literal=True)
# Disclosure-on-first-open hook: the whole later <script> element goes.
cut_between('<script>\n/* v1.6: price-data disclosure on first open of the Prices view',
            '</script>')
# Copy that pointed at the removed section
sub('   <li>Prices &amp; vendors (reference only)</li>\n', '', 1, literal=True)
sub(' The Prices &amp; Vendors reference in More shows public listing data for information only (see its disclosure) — it is separate from your own records, and your records are never shared with it.',
    '', 1, literal=True)
sub('backup &amp; export, prices &amp; vendors, cost math, and the cited research views.',
    'backup &amp; export, cost math, and the cited research views.', 1, literal=True)

# ------------------------------------------------------------ promo cut (3.1.1)
# Entry blocks on the More sheet and the Pro screen.
i = html.find('<div class="promoblock"><label for="more-promo-code">')
assert i >= 0
j = html.find('<p class="mut" id="more-promo-status"></p></div>', i) + len('<p class="mut" id="more-promo-status"></p></div>')
html = html[:i] + html[j:]
i = html.find('<div class="promoblock"><label for="pro-promo-code">')
assert i >= 0
j = html.find('<p class="mut" id="pro-promo-status"></p></div>', i) + len('<p class="mut" id="pro-promo-status"></p></div>')
html = html[:i] + html[j:]
sub('.promoblock{border-top:1px solid var(--outline);margin-top:var(--sp-3);padding-top:var(--sp-3)}\n',
    '', 1, literal=True)
sub('/* vc17: global search panel + promo blocks */', '/* vc17: global search panel */', 1, literal=True)
# renderPro's promo branch (a promo grant can never exist on iOS).
sub(r'if\(TIER\.promo\)pl\.push\("<p><b>Pro [^<]*promo code\.</b></p>.*?\);', '', 1)
# The hash checker + guard + apply flow: cut from the promo comment through
# the __promo export; a slim Pro-status renderer (subscription/grandfathered
# only) replaces it so the More sheet keeps its status line.
i = html.find('/* --- promo codes: only salted SHA-256 hashes ship')
assert i >= 0
end_marker = 'window.__promo={apply:applyPromoFrom,hashes:PROMO_HASHES,status:promoStatusText};'
j = html.find(end_marker, i)
assert j > i
j += len(end_marker)
slim = ('/* --- iOS: no in-app promo entry (Apple 3.1.1). Family/tester access\n'
        '   uses TestFlight + App Store Connect offer codes. This renderer keeps\n'
        '   only the Pro status line for the More sheet. --- */\n'
        'function promoStatusText(){ if(TIER.grandfathered)return "Pro is active \\u2014 you are grandfathered."; '
        'if(TIER.owned.length)return "Pro \\u2014 subscription."; return "" }\n'
        'function renderPromoStatus(){ var m=document.getElementById("more-pro-status"); if(m)m.textContent=promoStatusText() }\n'
        'window.renderPromoStatus=renderPromoStatus;')
html = html[:i] + slim + html[j:]
sub('/* ================= vc17: global search + promo codes ================= */',
    '/* ================= vc17: global search ================= */', 1, literal=True)

# ------------------------------------------------------- platform copy swaps
swaps = [
    ('Subscriptions live with Google Play; Vialera never sees your card.',
     'Subscriptions live with Apple; Vialera never sees your card.'),
    ('Full access, billed monthly by Google Play. Cancel anytime in the Play Store.',
     'Full access, billed monthly through the App Store. Cancel anytime in Settings.'),
    ('Full access, billed yearly by Google Play.',
     'Full access, billed yearly through the App Store.'),
    ('<p class="mut" id="pro-status">Checking Google Play…</p>',
     '<p class="mut" id="pro-status">Checking the App Store…</p>'),
    ('Payments are handled by Google Play — Vialera never sees your card. Subscriptions renew until cancelled; manage them in the Play Store app.',
     'Payments are handled by Apple — Vialera never sees your card. Subscriptions renew until cancelled; manage them in the Settings app under Subscriptions.'),
    ('Prices shown are from Google Play for your account and region.',
     'Prices shown are from the App Store for your account and region.'),
    ('st.textContent="Checking Google Play…" };',
     'st.textContent="Checking the App Store…" };'),
    ('else if(TIER.billing==="connecting"){ st.textContent="Checking Google Play…" }',
     'else if(TIER.billing==="connecting"){ st.textContent="Checking the App Store…" }'),
    ("Purchases aren't available right now — Google Play Billing didn't respond on this device. That is expected before Pro launches in the Play Store, and on devices without the Play Store. The prices above are the launch prices; free basic logging keeps working either way.",
     "Purchases aren't available right now — the App Store didn't respond on this device. That is expected before Pro launches in the App Store. The prices above are the launch prices; free basic logging keeps working either way."),
    ('Manage subscriptions any time in the Play Store app.',
     'Manage subscriptions any time in the Settings app.'),
    ('Purchases are only available in the Android app.',
     'Purchases are only available in the Vialera app.'),
    ("won't appear until you allow them for Vialera in Android settings.",
     "won't appear until you allow them for Vialera in iOS Settings."),
]
for old, new in swaps:
    sub(old, new, 1, literal=True)

DST.parent.mkdir(parents=True, exist_ok=True)
DST.write_text(html, encoding="utf-8")
shutil.copyfile(FONT_SRC, DST.parent / "inter-var.woff2")
print(f"wrote {DST} ({len(html)} chars, source {orig_len}) + inter-var.woff2")
