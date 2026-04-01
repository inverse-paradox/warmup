#!/bin/bash

# Installs warmup.sh to /usr/local/bin/warmup and sets execution permissions.

INSTALL_DIR="/usr/local/bin"
INSTALL_NAME="warmup"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SOURCE="$SCRIPT_DIR/warmup.sh"

if [ ! -f "$SOURCE" ]; then
  echo "❌ Error: warmup.sh not found at $SOURCE"
  exit 1
fi

if [ ! -w "$INSTALL_DIR" ]; then
  echo "❌ Error: $INSTALL_DIR is not writable. Try running with sudo."
  exit 1
fi

if ! cp "$SOURCE" "$INSTALL_DIR/$INSTALL_NAME"; then
  echo "❌ Error: Failed to copy warmup.sh to $INSTALL_DIR/$INSTALL_NAME"
  exit 1
fi
chmod +x "$INSTALL_DIR/$INSTALL_NAME"

echo "✅ warmup installed to $INSTALL_DIR/$INSTALL_NAME"
