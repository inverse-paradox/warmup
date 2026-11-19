#!/bin/bash

# A simple bash script to warm up a website's cache by curling every URL in a sitemap.
# Supports both regular sitemaps and sitemap index files.

# --- Configuration ---
# Set a custom User-Agent string. Some servers or analytics might block the default curl User-Agent.
USER_AGENT="CacheWarmerBot/1.0 (+https://inverseparadox.com)"

# --- Script Logic ---

# Parse arguments.
SITEMAP_URL_ARG=""
WAIT_MS=0
URL_LIST=false
APPEND_PARAMS=""

for arg in "$@"; do
  case "$arg" in
    --append-params=*)
      params="${arg#--append-params=}"
      if [ -z "$params" ]; then
        echo "❌ Error: --append-params requires a non-empty query string."
        exit 1
      fi
      if [ -n "$APPEND_PARAMS" ]; then
        APPEND_PARAMS="${APPEND_PARAMS}&${params}"
      else
        APPEND_PARAMS="$params"
      fi
      ;;
    --append-params)
      echo "❌ Error: Use --append-params=<query string>."
      exit 1
      ;;
    --wait=*)
      WAIT_MS="${arg#--wait=}"
      ;;
    -w=*)
      WAIT_MS="${arg#-w=}"
      ;;
    --bare|-b)
      URL_LIST=true
      ;;
    --help|-h)
      echo "Usage: $0 <url> [options]"
      echo ""
      echo "Warms up a website's cache by visiting every URL in an XML sitemap or plain-text URL list."
      echo ""
      echo "Arguments:"
      echo "  <url>           URL of the sitemap (XML) or URL list (plain text) to process."
      echo ""
      echo "Options:"
      echo "  --bare, -b      Treat the file at <url> as a plain-text list of URLs (one per line)."
      echo "                  Blank lines and lines beginning with # are ignored."
      echo "  --wait=<ms>,"
      echo "  -w=<ms>         Add a delay of <ms> milliseconds between requests."
      echo "                  Default: 0 (no delay)."
      echo "  --append-params=<params>"
      echo "                  Append query parameters to every fetched URL."
      echo "                  Separate parameters with & or repeat the option."
      echo "  --help, -h      Show this help message and exit."
      echo ""
      echo "Examples:"
      echo "  $0 https://www.example.com/sitemap_index.xml"
      echo "  $0 https://www.example.com/sitemap.xml --wait=200"
      echo "  $0 https://www.example.com/urls.txt --bare --wait=500"
      echo "  $0 https://www.example.com/sitemap.xml --append-params='nocache=1&source=warmup'"
      exit 0
      ;;
    *)
      SITEMAP_URL_ARG="$arg"
      ;;
  esac
done

# Check if a URL was provided as an argument.
if [ -z "$SITEMAP_URL_ARG" ]; then
  echo "❌ Error: No URL provided."
  echo "Usage: $0 <url> [--wait=<ms>|-w=<ms>] [--bare|-b] [--append-params=<params>]"
  echo "Examples:"
  echo "  $0 https://www.example.com/sitemap_index.xml --wait=200"
  echo "  $0 https://www.example.com/urls.txt -b -w=500"
  exit 1
fi

append_params() {
  local url="$1" fragment="" separator=""
  if [ -z "$APPEND_PARAMS" ]; then
    printf '%s' "$url"
    return
  fi
  if [[ "$url" == *"#"* ]]; then
    fragment="#${url#*#}"
    url="${url%%#*}"
  fi
  case "$url" in
    *\?* ) case "$url" in *\?|*\&) ;; *) separator="&" ;; esac ;;
    * ) separator="?" ;;
  esac
  printf '%s%s%s%s' "$url" "$separator" "$APPEND_PARAMS" "$fragment"
}

COUNT=0
START_TIME=$SECONDS

# --- Plain-text URL list mode ---
if [ "$URL_LIST" = true ]; then
  LIST_URL=$(append_params "$SITEMAP_URL_ARG")
  echo "📄  Fetching URL list from: $LIST_URL"

  CONTENT=$(curl -sL "$LIST_URL")

  if [ -z "$CONTENT" ]; then
    echo "❌ Error: Could not fetch URL list: $LIST_URL"
    exit 1
  fi

  while IFS= read -r url; do
    # Skip blank lines and comment lines.
    [[ -z "$url" || "$url" == \#* ]] && continue
    url=$(append_params "$url")
    echo "    ➡️  $url"
    curl -sL -o /dev/null -A "$USER_AGENT" "$url"
    COUNT=$((COUNT + 1))
    if [ "$WAIT_MS" -gt 0 ]; then
      sleep "$(echo "scale=3; $WAIT_MS / 1000" | bc)"
    fi
  done <<< "$CONTENT"

  ELAPSED=$((SECONDS - START_TIME))
  MINUTES=$((ELAPSED / 60))
  SECS=$((ELAPSED % 60))

  if [ "$COUNT" -eq 0 ]; then
    echo "\n❌ Error: No URLs found in the list."
    exit 1
  fi

  echo "\n🔥 Done! Warmed up the cache for $COUNT pages in ${MINUTES}m ${SECS}s."
  exit 0
fi

# Queue of sitemaps to process, starting with the one provided.
SITEMAP_QUEUE=("$SITEMAP_URL_ARG")

while [ ${#SITEMAP_QUEUE[@]} -gt 0 ]; do
  # Dequeue the first sitemap URL.
  SITEMAP_URL="${SITEMAP_QUEUE[0]}"
  SITEMAP_QUEUE=("${SITEMAP_QUEUE[@]:1}")
  SITEMAP_URL=$(append_params "$SITEMAP_URL")

  echo "
📥  Fetching sitemap from: $SITEMAP_URL"

  # Download the sitemap content.
  CONTENT=$(curl -sL "$SITEMAP_URL")

  if [ -z "$CONTENT" ]; then
    echo "⚠️  Warning: Could not fetch sitemap: $SITEMAP_URL"
    continue
  fi

  # Check if this is a sitemap index (contains <sitemap> elements).
  # Sitemap index files use <sitemapindex> as root with <sitemap> children,
  # whereas regular sitemaps use <urlset> as root with <url> children.
  CHILD_COUNT=$(echo "$CONTENT" | grep -c '<sitemap>')
  if [ "$CHILD_COUNT" -gt 0 ]; then
    echo "📋  Sitemap index detected. Queuing $CHILD_COUNT sitemaps..."

    # Extract child sitemap URLs and add each to the queue.
    while IFS= read -r child_url; do
      child_url="${child_url//&amp;/\&}"
      [ -n "$child_url" ] && SITEMAP_QUEUE+=("$child_url")
    done < <(echo "$CONTENT" | grep -o '<loc>[^<]*</loc>' | sed 's/<loc>\(.*\)<\/loc>/\1/')

  else
    # Regular sitemap — extract page URLs and warm them up.
    # 1. `grep -o '<loc>[^<]*</loc>'`: Matches and extracts the full <loc> tags.
    # 2. `sed 's/<loc>\(.*\)<\/loc>/\1/'`: Removes the tags, leaving only the URL.
    URLS=$(echo "$CONTENT" | grep -o '<loc>[^<]*</loc>' | sed 's/<loc>\(.*\)<\/loc>/\1/')

    if [ -z "$URLS" ]; then
      echo "⚠️  Warning: No URLs found in sitemap: $SITEMAP_URL"
      continue
    fi

    for url in $URLS; do
      url="${url//&amp;/\&}"
      url=$(append_params "$url")
      echo "    ➡️  $url"

      # Curl the URL.
      # -s: Silent mode (don't show progress meter)
      # -L: Follow redirects
      # -o /dev/null: Discard the output (we don't need to see the page content)
      # -A "$USER_AGENT": Use the custom User-Agent string defined above.
      curl -sL -o /dev/null -A "$USER_AGENT" "$url"

      COUNT=$((COUNT+1))

      if [ "$WAIT_MS" -gt 0 ]; then
        sleep "$(echo "scale=3; $WAIT_MS / 1000" | bc)"
      fi
    done
  fi

done

if [ "$COUNT" -eq 0 ]; then
  echo "
❌ Error: No pages were warmed up. Please check the sitemap URL and format."
  exit 1
fi

ELAPSED=$((SECONDS - START_TIME))
MINUTES=$((ELAPSED / 60))
SECS=$((ELAPSED % 60))

echo "
🔥 Done! Warmed up the cache for $COUNT pages in ${MINUTES}m ${SECS}s."
