# Maintainer recipes for this tap. Run `just` to list them.
#
# Signing setup (one-off; repeat to rotate):
#   just csr                       private key + CSR for a CI-only certificate
#   (Apple portal)                 create the certificate from the CSR, download the .cer
#   just p12 <file.cer>            bundle certificate + key into a password-protected .p12
#   just secrets <p8> <id> <iss>   check the notary key, then upload everything to Actions secrets
#   just cleanup                   delete the local key material
#   just enable                    turn the build workflow on
#
# The certificate is used ONLY by this tap's CI. Its private key is generated
# outside the keychain, sits in `work` until `cleanup`, and after that exists
# only in GitHub's encrypted secrets. If it ever leaks, revoke just this
# certificate: only ColimaUI builds signed with it stop installing. Your other
# Developer ID certificates and anything signed with them are unaffected. (If
# the portal offers no Revoke button for a Developer ID certificate, Apple
# handles it via product-security@apple.com.)

set shell := ["bash", "-euo", "pipefail", "-c"]

repo := "georgeharker/homebrew-colima-ui"
workflow := "build.yml"
team_id := "B8V3694RNX"

# Blank GH_TOKEN so gh uses the keyring login, which can manage Actions secrets.
gh := "GH_TOKEN= gh"
work := trim_end_matches(env("TMPDIR", "/tmp"), "/") / "homebrew-colima-ui-signing"

default:
    @just --list --unsorted

# 1. New private key + CSR for a Developer ID Application certificate used only by this tap's CI
csr:
    #!/usr/bin/env bash
    set -euo pipefail
    umask 077
    mkdir -p "{{ work }}"
    if [[ -e "{{ work }}/ci.key" ]]; then
      echo "{{ work }}/ci.key already exists; run 'just cleanup' to start over." >&2
      exit 1
    fi
    openssl genpkey -algorithm RSA -pkeyopt rsa_keygen_bits:2048 -out "{{ work }}/ci.key"
    openssl req -new -key "{{ work }}/ci.key" -out "{{ work }}/ci.csr" \
      -subj "/CN=homebrew-colima-ui CI/O=George Harker"
    cat <<EOF

    CSR written to {{ work }}/ci.csr

    Next, in the Apple Developer portal:
      1. https://developer.apple.com/account/resources/certificates/add
      2. Choose "Developer ID Application", then the "G2 Sub-CA" profile type.
      3. Upload {{ work }}/ci.csr
      4. Download the certificate, then run:  just p12 ~/Downloads/developerID_application.cer
    EOF

# 2. Bundle the downloaded certificate with the key into a .p12 (and check it imports like CI does)
p12 cer:
    #!/usr/bin/env bash
    set -euo pipefail
    umask 077
    w="{{ work }}"
    [[ -f "$w/ci.key" ]] || { echo "No key in $w; run 'just csr' first." >&2; exit 1; }

    # Apple serves DER; accept PEM too.
    openssl x509 -inform DER -in "{{ cer }}" -out "$w/ci.pem" 2>/dev/null \
      || openssl x509 -in "{{ cer }}" -out "$w/ci.pem"

    # Right key, right kind of certificate, right team, current (G2) authority.
    if [[ "$(openssl x509 -in "$w/ci.pem" -noout -pubkey)" != "$(openssl pkey -in "$w/ci.key" -pubout)" ]]; then
      echo "{{ cer }} was not issued for $w/ci.key." >&2; exit 1
    fi
    subject=$(openssl x509 -in "$w/ci.pem" -noout -subject -nameopt RFC2253)
    issuer=$(openssl x509 -in "$w/ci.pem" -noout -issuer -nameopt RFC2253)
    [[ "$subject" == *"Developer ID Application"*"({{ team_id }})"* ]] \
      || { echo "Not a Developer ID Application certificate for team {{ team_id }}: $subject" >&2; exit 1; }
    [[ "$issuer" == *"OU=G2"* ]] \
      || { echo "Issued by the old Developer ID authority (expires 2027-02-01); pick the G2 Sub-CA: $issuer" >&2; exit 1; }

    openssl rand -hex 24 | tr -d '\n' > "$w/p12.pass"
    # SHA1/3DES: the PKCS#12 encryption macOS's `security import` accepts
    # (OpenSSL's modern default is rejected).
    openssl pkcs12 -export -inkey "$w/ci.key" -in "$w/ci.pem" \
      -name "homebrew-colima-ui CI" -out "$w/ci.p12" -passout "file:$w/p12.pass" \
      -keypbe PBE-SHA1-3DES -certpbe PBE-SHA1-3DES -macalg sha1

    # Import it the way the workflow will, into a throwaway keychain.
    kc="$w/check.keychain-db"
    kc_pass=$(openssl rand -hex 16)
    security create-keychain -p "$kc_pass" "$kc"
    trap 'security delete-keychain "$kc" 2>/dev/null || true' EXIT
    security unlock-keychain -p "$kc_pass" "$kc"
    security import "$w/ci.p12" -k "$kc" -P "$(cat "$w/p12.pass")" -T /usr/bin/codesign >/dev/null
    # -v: only identities that chain to Apple's trusted G2 authority.
    security find-identity -v -p codesigning "$kc" | grep -qF "Developer ID Application" \
      || { echo "The .p12 imported, but it gives no valid signing identity." >&2; exit 1; }
    echo "OK: ci.p12 imports as a valid Developer ID signing identity."
    openssl x509 -in "$w/ci.pem" -noout -fingerprint -sha1 | sed 's/.*=//; s/://g; s/^/   SHA-1:       /'
    openssl x509 -in "$w/ci.pem" -noout -enddate | sed 's/notAfter=/   Valid until: /'
    echo "Next:  just secrets <AuthKey_XXXX.p8> <key-id> <issuer-id>"

# 3. Check the App Store Connect API key works for notarization, then upload all secrets
secrets p8 key_id issuer:
    #!/usr/bin/env bash
    set -euo pipefail
    w="{{ work }}"
    for f in ci.p12 p12.pass; do
      [[ -s "$w/$f" ]] || { echo "Missing $w/$f; run 'just p12' first." >&2; exit 1; }
    done
    grep -q 'BEGIN PRIVATE KEY' "{{ p8 }}" \
      || { echo "{{ p8 }} doesn't look like an App Store Connect .p8 key." >&2; exit 1; }

    echo "Checking the notary key with Apple..."
    xcrun notarytool history --key "{{ p8 }}" --key-id "{{ key_id }}" --issuer "{{ issuer }}" >/dev/null \
      || { echo "Apple rejected the API key; check the key ID and issuer ID." >&2; exit 1; }

    base64 -i "$w/ci.p12" | {{ gh }} secret set APPLE_CERTIFICATE -R {{ repo }}
    {{ gh }} secret set APPLE_CERTIFICATE_PASSWORD -R {{ repo }} < "$w/p12.pass"
    {{ gh }} secret set APPLE_API_KEY_P8 -R {{ repo }} < "{{ p8 }}"
    printf '%s' "{{ key_id }}" | {{ gh }} secret set APPLE_API_KEY_ID -R {{ repo }}
    printf '%s' "{{ issuer }}" | {{ gh }} secret set APPLE_API_ISSUER -R {{ repo }}
    {{ gh }} secret list -R {{ repo }}
    echo
    echo "Uploaded. Now run 'just cleanup', and delete {{ p8 }} unless you're keeping it in a vault."

# 4. Delete local key material (the key then exists only in GitHub's secrets)
cleanup:
    #!/usr/bin/env bash
    set -euo pipefail
    if [[ -d "{{ work }}" ]]; then
      rm -rf "{{ work }}"
      echo "Removed {{ work }}"
    else
      echo "Nothing to clean up."
    fi

# Turn the build workflow on (daily schedule + manual runs)
enable:
    {{ gh }} workflow enable {{ workflow }} -R {{ repo }}

# Turn the build workflow off
disable:
    {{ gh }} workflow disable {{ workflow }} -R {{ repo }}

# Start a build now: the latest upstream release, or a given version; force rebuilds an existing release
build version="" force="false":
    {{ gh }} workflow run {{ workflow }} -R {{ repo }} -f version={{ version }} -f force={{ force }}

# Follow the most recent build
watch:
    #!/usr/bin/env bash
    set -euo pipefail
    run_id=$({{ gh }} run list -R {{ repo }} --workflow {{ workflow }} --limit 1 --json databaseId --jq '.[0].databaseId')
    {{ gh }} run watch "$run_id" -R {{ repo }} --exit-status

# Check a published release: provenance attestation, notarization, and who signed it
verify version:
    #!/usr/bin/env bash
    set -euo pipefail
    d=$(mktemp -d)
    trap 'hdiutil detach -quiet "$d/mnt" 2>/dev/null || true; rm -rf "$d"' EXIT
    dmg="ColimaUI_{{ version }}_aarch64.dmg"
    {{ gh }} release download "v{{ version }}" -R {{ repo }} -p "$dmg" -D "$d"
    {{ gh }} attestation verify "$d/$dmg" -R {{ repo }}
    xcrun stapler validate "$d/$dmg"
    spctl -a -vv -t open --context context:primary-signature "$d/$dmg"
    hdiutil attach -nobrowse -readonly -quiet -mountpoint "$d/mnt" "$d/$dmg"
    spctl -a -vv -t exec "$d/mnt/ColimaUI.app"
    for f in "$d"/mnt/ColimaUI.app/Contents/MacOS/*; do
      # Capture first: `codesign | grep -q` can SIGPIPE codesign and fail under pipefail.
      info=$(codesign -dv "$f" 2>&1)
      [[ "$info" == *"TeamIdentifier={{ team_id }}"* ]] \
        || { echo "$f is not signed by team {{ team_id }}" >&2; exit 1; }
    done
    echo "OK: ColimaUI {{ version }} is attested, notarized and signed by team {{ team_id }}."
