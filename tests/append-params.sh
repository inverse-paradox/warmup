#!/bin/bash
set -eu

root="$(cd "$(dirname "$0")/.." && pwd)"
tmpdir="$(mktemp -d)"
trap 'rm -rf "$tmpdir"' EXIT

cat > "$tmpdir/curl" <<'EOF'
#!/bin/bash
for url in "$@"; do :; done
printf '%s\n' "$url" >> "$CURL_LOG"
case "$url" in
  https://example.com/index*)
    echo '<sitemapindex><sitemap><loc>https://example.com/child?x=1&amp;y=2#part</loc></sitemap></sitemapindex>'
    ;;
  https://example.com/child*)
    echo '<urlset><url><loc>https://example.com/page?x=1&amp;y=2#part</loc></url></urlset>'
    ;;
  https://example.com/list*)
    printf '%s\n' 'https://example.com/a' 'https://example.com/b?' 'https://example.com/c?x=1&' 'https://example.com/d#part'
    ;;
esac
EOF
chmod +x "$tmpdir/curl"
export PATH="$tmpdir:$PATH" CURL_LOG="$tmpdir/log"

bash "$root/warmup.sh" 'https://example.com/index?original=1#top' \
  '--append-params=nocache=1&source=warmup' '--append-params=other=2' > /dev/null
cat > "$tmpdir/expected" <<'EOF'
https://example.com/index?original=1&nocache=1&source=warmup&other=2#top
https://example.com/child?x=1&y=2&nocache=1&source=warmup&other=2#part
https://example.com/page?x=1&y=2&nocache=1&source=warmup&other=2#part
EOF
diff -u "$tmpdir/expected" "$CURL_LOG"

: > "$CURL_LOG"
bash "$root/warmup.sh" 'https://example.com/list' --bare '--append-params=nocache=1' > /dev/null
cat > "$tmpdir/expected" <<'EOF'
https://example.com/list?nocache=1
https://example.com/a?nocache=1
https://example.com/b?nocache=1
https://example.com/c?x=1&nocache=1
https://example.com/d?nocache=1#part
EOF
diff -u "$tmpdir/expected" "$CURL_LOG"

: > "$CURL_LOG"
bash "$root/warmup.sh" 'https://example.com/list' --bare > /dev/null
cat > "$tmpdir/expected" <<'EOF'
https://example.com/list
https://example.com/a
https://example.com/b?
https://example.com/c?x=1&
https://example.com/d#part
EOF
diff -u "$tmpdir/expected" "$CURL_LOG"

if bash "$root/warmup.sh" 'https://example.com/list' --append-params= > /dev/null; then
  echo "Empty --append-params unexpectedly succeeded" >&2
  exit 1
fi

echo "append-params tests passed"
