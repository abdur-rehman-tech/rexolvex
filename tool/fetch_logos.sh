#!/bin/bash
# Loads the website icon of each company. A missing one is no problem: the app shows its own icon.
cd "$(dirname "$0")/.." || exit 1
for p in lesco:lesco.gov.pk iesco:iesco.com.pk fesco:fesco.com.pk gepco:gepco.com.pk mepco:mepco.com.pk pesco:pesco.gov.pk hesco:hesco.gov.pk sepco:sepco.com.pk qesco:qesco.com.pk kelectric:ke.com.pk sngpl:sngpl.com.pk ssgc:ssgc.com.pk nadra:nadra.gov.pk passportoffice:dgip.gov.pk cda:cda.gov.pk fbr:fbr.gov.pk pakistanpost:pakpost.gov.pk railways:pakrail.gov.pk jazz:jazz.com.pk zong:zong.com.pk telenor:telenor.com.pk ufone:ufone.com ptcl:ptcl.com.pk nayatel:nayatel.com stormfiber:stormfiber.com hbl:hbl.com ubl:ubldigital.com mcb:mcb.com.pk nbp:nbp.com.pk abl:abl.com meezan:meezanbank.com alfalah:bankalfalah.com airuniversity:au.edu.pk nust:nust.edu.pk comsats:comsats.edu.pk qau:qau.edu.pk fastnuces:nu.edu.pk numl:numl.edu.pk iiui:iiu.edu.pk bahriauniversity:bahria.edu.pk aiou:aiou.edu.pk virtualuniversity:vu.edu.pk lums:lums.edu.pk daraz:daraz.pk foodpanda:foodpanda.pk careem:careem.com indrive:indrive.com yango:yango.com bykea:bykea.com tcs:tcsexpress.com leopards:leopardscourier.com mandp:mulphilog.com postex:postex.pk; do
  f="assets/photos/logo_${p%%:*}.png"
  curl -sfL -m 15 -o "$f" "https://www.google.com/s2/favicons?domain=${p#*:}&sz=128"
  w=$(python3 -c "import struct,sys;b=open(sys.argv[1],'rb').read(24);print(struct.unpack('>I',b[16:20])[0] if b[:4]==b'\x89PNG' else 0)" "$f" 2>/dev/null)
  if [ "${w:-0}" -ge 32 ]; then echo "ok ${p%%:*}"; else rm -f "$f"; echo "skipped ${p%%:*}"; fi
done
