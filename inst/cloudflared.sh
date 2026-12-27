# shellcheck shell=bash
# Installs cloudflared into the folder $1, if it is missing
install_cloudflared() {
  ! command -v cloudflared >/dev/null || return 0
  local file sum
  case $(uname -sm) in
    'Linux x86_64') file=cloudflared-linux-amd64 sum=758796d8fdea3c095a6899865e50a7a80b99d12d63a6e0e881ac14dcb1da51c2 ;;
    'Linux aarch64') file=cloudflared-linux-arm64 sum=4dcab96c353485a9b7f3919c2762f2875560553469460c821a696b6f16e2d947 ;;
    *) echo "crew.gha: install cloudflared first on $(uname -sm)" && return 1 ;;
  esac
  curl -fsSL --retry 3 -o "$1/cloudflared" "https://github.com/cloudflare/cloudflared/releases/download/2026.12.2/$file" &&
    echo "$sum  $1/cloudflared" | sha256sum -c - >/dev/null &&
    chmod +x "$1/cloudflared" && PATH=$1:$PATH
}
