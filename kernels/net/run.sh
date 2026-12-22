# run.sh <out>: are the firmware files encrypted, and does Netgear have more of them? (https: plain http answers 403)
set -u; O=$PWD/$1; mkdir -p "$O" fw; G=https://www.downloads.netgear.com/files/GDC; A="Mozilla/5.0"
rm -f "$O/firmware.txt" "$O/more-firmware.txt"
{ i=0; for u in MR1100-100EUS/MR1100EUS_V12.06.11.00_00.zip MR1100/MR1100NAS_V12.06.11.00_00.zip MR1100/MR1100-100NAS_23113828_NTG9x50C_12.05.05.00_00_GenericNA_01.02.secc.spk MR1100-100EUS/MR1100-100EUS_23113509_NTG9x50C_12.06.03.00_00_Generic_05.01.secc.spk MR1100-1TLAUS/MR1100-1TLAUS_23113199_NTG9x50C_12.06.02.00_00_TELSTRA_04.04.secc.spk; do
  i=$((i+1)); f=fw/$i-$(basename "$u"); curl -fsSL --retry 3 --max-time 900 -A "$A" -o "$f" "$G/$u" || { echo "DOWNLOAD FAILED $u"; continue; }; sha256sum "$f"; case "$f" in *.zip) 7z x -y -ofw/$i.d "$f" >/dev/null; rm "$f";; esac; done
find fw -name '*.spk' -print0 | xargs -0 python3 -I kernels/net/probe.py; } > "$O/firmware.txt" 2>&1; cat "$O/firmware.txt"
{ mkdir -p rend; cd rend; npm i -s playwright-core@1.47.2 >/dev/null 2>&1; cat > r.js <<'R'
const { chromium } = require('playwright-core');
(async () => { const b = await chromium.launch({ executablePath: '/usr/bin/google-chrome', args: ['--no-sandbox'] });
  const pg = await b.newPage(); const urls = new Set();
  const grab = s => { for (const m of (s.match(/https?:(?:\\?\/){2}[a-z0-9.]*downloads\.netgear\.com[^"'\s<>\\]*(?:\\\/[^"'\s<>\\]*)*/gi) || [])) urls.add(m.replace(/\\\//g, '/')); };
  pg.on('response', async r => { try { if (/json|javascript|html|text/.test(r.headers()['content-type'] || '')) grab(await r.text()); } catch (e) {} });
  for (const u of ['https://www.netgear.com/support/product/mr1100/', 'https://www.netgear.com/support/download/?model=MR1100', 'https://www.netgear.com/uk/support/product/mr1100/', 'https://www.netgear.com/au/support/product/mr1100/']) {
    let r; try { r = await pg.goto(u, { waitUntil: 'networkidle', timeout: 45000 }); } catch (e) { console.log(u, e.message.split('\n')[0]); }
    console.log(u, r && r.status(), await pg.title()); await pg.waitForTimeout(3000); try { grab(await pg.content()); } catch (e) {} }
  console.log('download links on the pages:'); for (const u of [...urls].sort()) console.log('  ' + u); await b.close(); })();
R
timeout 300 node r.js; cd ..; echo "== guessed names (the first five are known to exist: a control)"
for n in MR1100-100EUS/MR1100EUS_V12.06.11.00_00.zip MR1100/MR1100NAS_V12.06.11.00_00.zip $(for v in 12.06.08.00 12.04.02.00 12.06.21.00 12.06.39.00 12.05.05.12 12.05.05.14 12.02.06.00 12.02.06.01 10.20.05.02 12.06.03.00 12.05.05.00; do
  echo MR1100/MR1100NAS_V${v}_00.zip MR1100-100EUS/MR1100EUS_V${v}_00.zip MR1100/MR1100_V${v}.zip MR1100-1RDMES/MR1100RDMES_V${v}_00.zip MR1100-1EEEUS/MR1100EEEUS_V${v}_00.zip
  for p in 01.02 02.02 03.00 04.00 05.03; do echo MR1100/MR1100-100NAS_23113828_NTG9x50C_${v}_00_GenericNA_$p.secc.spk; done
  for p in 02.04 04.03 05.01 06.02 08.00 09.00; do echo MR1100-100EUS/MR1100-100EUS_23113509_NTG9x50C_${v}_00_Generic_$p.secc.spk; done; done); do echo "$(curl -sIL -o /dev/null -w '%{http_code}' --max-time 30 -A "$A" "$G/$n") $n"; done; } > "$O/more-firmware.txt" 2>&1
grep -v '^40[34]' "$O/more-firmware.txt"; cut -c1-3 "$O/more-firmware.txt" | sort | uniq -c
