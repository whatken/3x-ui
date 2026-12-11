#!/usr/bin/env bash
# x-ui-kit —— 3x-ui v3.11.0（带一键中转 / 一键协议模板 / 自动放行防火墙）安装与迁移工具
#
#   bash x-ui-kit.sh install                     全新安装（随机端口/路径/账号密码，安装时会问域名）
#   bash x-ui-kit.sh install <备份文件.tar.gz>    重装系统后：安装并恢复备份（端口、账号、节点、证书全部原样）
#   bash x-ui-kit.sh install <x-ui.db>           用一个数据库文件恢复（缺的证书自动补，证书名称 = 节点 SNI）
#   加 --domain 域名 可直接指定证书域名、不再询问（不加且直接回车 = 不用域名，用 IP 访问）
#   加 --bin 文件 用指定的已编译程序（不加时自动用同目录的 x-ui-linux-amd64 / arm64，找不到才现场编译）
#   x-ui-kit upgrade     已装好的机器：只换成新版程序（数据、端口、账号都不变）
#   x-ui-kit bbr         开启 BBR 加速（install / upgrade 会自动开启）
#   x-ui-kit enable-web-domain  启用面板里的「域名证书」功能（install / upgrade 会自动启用）
#   x-ui-kit cert [域名]  域名已解析到本机时申请正式证书（Let's Encrypt，自动续期）到 /root/ygkkkca
#   x-ui-kit backup      备份数据库 + 所有节点用到的证书文件，生成 /root/x-ui-kit-backup-日期.tar.gz
#   x-ui-kit fixcerts    给入站引用、但磁盘上不存在的证书补一张自签证书（证书名称 = 入站的 SNI）
#   x-ui-kit openports   在系统防火墙放行所有节点端口和面板端口
#   x-ui-kit resetlogin  重新随机生成面板账号密码
#   x-ui-kit info        显示面板地址
set -euo pipefail

XUI_VER="v3.11.0"
GO_VER="1.27.3"
NODE_MAJOR="26"
XUI_DIR="/usr/local/x-ui"
DB_DIR="/etc/x-ui"
DB_FILE="$DB_DIR/x-ui.db"
BUILD_DIR="/root/x-ui-v3-build"
TOOLS_DIR="/root/.x-ui-v3-tools"
KIT_LIB="/usr/local/lib/x-ui-kit"
HELPER="$KIT_LIB/helper.py"
LEGACY_CERT_DIR="/root/ygkkkca"
DEFAULT_CN="cloudflare.node-ssl.cdn-alibaba.com"
CERT_DOMAIN="none"
KIT_VER="2026.12.11.4"
KIT_DIR="$DB_DIR/kit"
BIN_CACHE="/root/.x-ui-kit-bin"
KIT_REPO="whatken/3x-ui"
KIT_BRANCH="x-ui-kit"
KIT_RAW="https://raw.githubusercontent.com/$KIT_REPO/$KIT_BRANCH/x-ui-kit.sh"
KIT_BIN_URL="https://raw.githubusercontent.com/$KIT_REPO/$KIT_BRANCH/bin"
PREBUILT_SHA_AMD64="a510305f0c26374f4fe13f6ca889cf6d900e83c65a35e46f6c1a436ab36ef46c"
PREBUILT_SHA_ARM64="1383262c81521178c65b81ecf0503a9d3db745ad5e6263237e0e191bd7de5bfb"
DOMAIN_SET=0
BIN_ARG=""
export KIT_DEFAULT_CN="$DEFAULT_CN" XUI_DB="$DB_FILE"

red() { echo -e "\033[31m$*\033[0m"; }
green() { echo -e "\033[32m$*\033[0m"; }
yellow() { echo -e "\033[33m$*\033[0m"; }

# GODUCK banner: one 256-colour step per row, cyan to pink; plain text when not a terminal.
banner() {
  local note="${1:-}" i=0 c line
  local colors=(51 45 81 141 177 213)
  echo
  while IFS= read -r line; do
    c=${colors[$i]}; i=$((i + 1))
    if [ -t 1 ] && [ -z "${NO_COLOR:-}" ]; then printf '  \033[1;38;5;%sm%s\033[0m\n' "$c" "$line"; else printf '  %s\n' "$line"; fi
  done <<'ART_EOF'
 ██████╗  ██████╗ ██████╗ ██╗   ██╗ ██████╗██╗  ██╗
██╔════╝ ██╔═══██╗██╔══██╗██║   ██║██╔════╝██║ ██╔╝
██║  ███╗██║   ██║██║  ██║██║   ██║██║     █████╔╝
██║   ██║██║   ██║██║  ██║██║   ██║██║     ██╔═██╗
╚██████╔╝╚██████╔╝██████╔╝╚██████╔╝╚██████╗██║  ██╗
 ╚═════╝  ╚═════╝ ╚═════╝  ╚═════╝  ╚═════╝╚═╝  ╚═╝
ART_EOF
  if [ -t 1 ] && [ -z "${NO_COLOR:-}" ]; then
    printf '  \033[38;5;45m▸\033[0m \033[38;5;250m3X-UI %s · x-ui-kit %s\033[0m' "$XUI_VER" "$KIT_VER"
    [ -n "$note" ] && printf '   \033[1;38;5;213m%s\033[0m' "$note"
    printf '\n\n'
  else
    printf '  > 3X-UI %s · x-ui-kit %s   %s\n\n' "$XUI_VER" "$KIT_VER" "$note"
  fi
}
rand_str() { (LC_ALL=C tr -dc 'a-zA-Z0-9' </dev/urandom 2>/dev/null | head -c "$1") || true; }

[ "$(id -u)" -eq 0 ] || { red "请用 root 运行"; exit 1; }

write_helper() {
  mkdir -p "$KIT_LIB"
  base64 -d > "$HELPER" <<'HELPER_EOF'
IyEvdXNyL2Jpbi9lbnYgcHl0aG9uMwoiIiJ4LXVpLWtpdCBoZWxwZXI6IGluc3BlY3RzIGluYm91
bmRzIGluIHRoZSBwYW5lbCBkYXRhYmFzZS4KCiAgZmlsZXMgICAgIHByaW50IGV2ZXJ5IGNlcnRp
ZmljYXRlL2tleSBmaWxlIHRoZSBpbmJvdW5kcyByZWZlcmVuY2UgKGV4aXN0aW5nIG9uZXMpCiAg
Zml4ICAgICAgIGNyZWF0ZSBhIHNlbGYtc2lnbmVkIGNlcnQgZm9yIGV2ZXJ5IHJlZmVyZW5jZWQg
cGFpciB0aGF0IGlzIG1pc3NpbmcKICBwb3J0cyAgICAgcHJpbnQgInBvcnQvcHJvdG8iIGZvciBl
dmVyeSBlbmFibGVkIGxvY2FsIGluYm91bmQKICBzZXR0aW5nIEsgICAgICAgICAgIHByaW50IHRo
ZSB2YWx1ZSBvZiBzZXR0aW5ncyBrZXkgSyAoZW1wdHkgaWYgdW5zZXQpCiAgc2V0c2V0dGluZyBL
IFYgICAgICBzZXQgc2V0dGluZ3Mga2V5IEsgdG8gVgogIHVzZXIgICAgICAgICAgICAgICAgcHJp
bnQgdGhlIGZpcnN0IHBhbmVsIHVzZXJuYW1lCiAgY291bnQgICAgICAgICAgICAgICBwcmludCB0
aGUgbnVtYmVyIG9mIGluYm91bmRzIChmYWlscyBpZiB0aGUgZmlsZSBpcyBub3QgYSBwYW5lbCBE
QikKIiIiCmltcG9ydCBqc29uCmltcG9ydCBvcwppbXBvcnQgc3FsaXRlMwppbXBvcnQgc3VicHJv
Y2VzcwppbXBvcnQgc3lzCgpEQiA9IG9zLmVudmlyb24uZ2V0KCdYVUlfREInLCAnL2V0Yy94LXVp
L3gtdWkuZGInKQpERUZBVUxUX0NOID0gb3MuZW52aXJvbi5nZXQoJ0tJVF9ERUZBVUxUX0NOJywg
J2Nsb3VkZmxhcmUubm9kZS1zc2wuY2RuLWFsaWJhYmEuY29tJykKVURQX09OTFkgPSB7J2h5c3Rl
cmlhJywgJ3R1aWMnLCAnd2lyZWd1YXJkJywgJ2FtbmV6aWF3ZycsICdtYXNxdWUnfQpUQ1BfVURQ
ID0geydzaGFkb3dzb2NrcycsICdtaXhlZCcsICd0dW5uZWwnLCAnZG9rb2RlbW8tZG9vcicsICdz
b2Nrcyd9CgoKZGVmIGxvYWQodGV4dCk6CiAgICB0cnk6CiAgICAgICAgdiA9IGpzb24ubG9hZHMo
dGV4dCBvciAne30nKQogICAgICAgIHJldHVybiB2IGlmIGlzaW5zdGFuY2UodiwgZGljdCkgZWxz
ZSB7fQogICAgZXhjZXB0IFZhbHVlRXJyb3I6CiAgICAgICAgcmV0dXJuIHt9CgoKZGVmIGluYm91
bmRzKCk6CiAgICBjb24gPSBzcWxpdGUzLmNvbm5lY3QoREIpCiAgICBjb2xzID0ge3JbMV0gZm9y
IHIgaW4gY29uLmV4ZWN1dGUoJ1BSQUdNQSB0YWJsZV9pbmZvKGluYm91bmRzKScpfQogICAgbm9k
ZSA9ICcsIG5vZGVfaWQnIGlmICdub2RlX2lkJyBpbiBjb2xzIGVsc2UgJywgTlVMTCcKICAgIHJv
d3MgPSBjb24uZXhlY3V0ZSgKICAgICAgICAnU0VMRUNUIHBvcnQsIHByb3RvY29sLCBsaXN0ZW4s
IGVuYWJsZSwgc2V0dGluZ3MsIHN0cmVhbV9zZXR0aW5ncycgKyBub2RlICsgJyBGUk9NIGluYm91
bmRzJwogICAgKS5mZXRjaGFsbCgpCiAgICBjb24uY2xvc2UoKQogICAgcmV0dXJuIHJvd3MKCgpk
ZWYgY2VydF9wYWlycyhwcm90b2NvbCwgc2V0dGluZ3MsIHN0cmVhbSk6CiAgICAiIiJZaWVsZCAo
Y2VydEZpbGUsIGtleUZpbGUsIHNlcnZlck5hbWUpIHJlZmVyZW5jZWQgYnkgb25lIGluYm91bmQu
IiIiCiAgICB0bHMgPSBzdHJlYW0uZ2V0KCd0bHNTZXR0aW5ncycpIGlmIGlzaW5zdGFuY2Uoc3Ry
ZWFtLmdldCgndGxzU2V0dGluZ3MnKSwgZGljdCkgZWxzZSB7fQogICAgc25pID0gdGxzLmdldCgn
c2VydmVyTmFtZScpIG9yICcnCiAgICBmb3IgYyBpbiB0bHMuZ2V0KCdjZXJ0aWZpY2F0ZXMnKSBv
ciBbXToKICAgICAgICBpZiBub3QgaXNpbnN0YW5jZShjLCBkaWN0KToKICAgICAgICAgICAgY29u
dGludWUKICAgICAgICBjZiwga2YgPSBjLmdldCgnY2VydGlmaWNhdGVGaWxlJykgb3IgJycsIGMu
Z2V0KCdrZXlGaWxlJykgb3IgJycKICAgICAgICBpZiBjLmdldCgndXNlRmlsZScpIGlzIEZhbHNl
IGFuZCBjLmdldCgnY2VydGlmaWNhdGUnKToKICAgICAgICAgICAgY29udGludWUgICMgaW5saW5l
IGNlcnRpZmljYXRlLCBub3RoaW5nIG9uIGRpc2sKICAgICAgICBpZiBjZiBvciBrZjoKICAgICAg
ICAgICAgeWllbGQgY2YsIGtmLCBzbmkKICAgIGlmIHByb3RvY29sID09ICd0dWljJzoKICAgICAg
ICBzcnYgPSBzZXR0aW5ncy5nZXQoJ3NlcnZlcicpIGlmIGlzaW5zdGFuY2Uoc2V0dGluZ3MuZ2V0
KCdzZXJ2ZXInKSwgZGljdCkgZWxzZSB7fQogICAgICAgIGNmID0gc3J2LmdldCgnY2VydGlmaWNh
dGUnKSBvciBzZXR0aW5ncy5nZXQoJ2NlcnRpZmljYXRlJykgb3IgJycKICAgICAgICBrZiA9IHNy
di5nZXQoJ3ByaXZhdGVfa2V5Jykgb3Igc2V0dGluZ3MuZ2V0KCdwcml2YXRlX2tleScpIG9yICcn
CiAgICAgICAgaWYgY2Ygb3Iga2Y6CiAgICAgICAgICAgIHlpZWxkIGNmLCBrZiwgc3J2LmdldCgn
c25pJykgb3Igc2V0dGluZ3MuZ2V0KCdzbmknKSBvciAnJwoKCmRlZiBnZW5fY2VydChjZiwga2Ys
IGNuKToKICAgIGZvciBwIGluIChjZiwga2YpOgogICAgICAgIG9zLm1ha2VkaXJzKG9zLnBhdGgu
ZGlybmFtZShwKSBvciAnLicsIGV4aXN0X29rPVRydWUpCiAgICBzdWJwcm9jZXNzLnJ1bihbJ29w
ZW5zc2wnLCAnZWNwYXJhbScsICctZ2Vua2V5JywgJy1uYW1lJywgJ3ByaW1lMjU2djEnLCAnLW91
dCcsIGtmXSwKICAgICAgICAgICAgICAgICAgIGNoZWNrPVRydWUsIGNhcHR1cmVfb3V0cHV0PVRy
dWUpCiAgICBzdWJwcm9jZXNzLnJ1bihbJ29wZW5zc2wnLCAncmVxJywgJy1uZXcnLCAnLXg1MDkn
LCAnLWRheXMnLCAnMzY1MCcsICcta2V5Jywga2YsICctb3V0JywgY2YsCiAgICAgICAgICAgICAg
ICAgICAgJy1zdWJqJywgJy9DTj0nICsgY25dLCBjaGVjaz1UcnVlLCBjYXB0dXJlX291dHB1dD1U
cnVlKQogICAgb3MuY2htb2Qoa2YsIDBvNjAwKQogICAgb3MuY2htb2QoY2YsIDBvNjQ0KQoKCmRl
ZiBzaW1wbGUobW9kZSwgYXJncyk6CiAgICBjb24gPSBzcWxpdGUzLmNvbm5lY3QoREIpCiAgICB0
cnk6CiAgICAgICAgaWYgbW9kZSA9PSAnc2V0dGluZyc6CiAgICAgICAgICAgIHJvdyA9IGNvbi5l
eGVjdXRlKCdTRUxFQ1QgdmFsdWUgRlJPTSBzZXR0aW5ncyBXSEVSRSBrZXkgPSA/JywgKGFyZ3Nb
MF0sKSkuZmV0Y2hvbmUoKQogICAgICAgICAgICBwcmludChyb3dbMF0gaWYgcm93IGFuZCByb3db
MF0gaXMgbm90IE5vbmUgZWxzZSAnJykKICAgICAgICBlbGlmIG1vZGUgPT0gJ3NldHNldHRpbmcn
OgogICAgICAgICAgICBjb24uZXhlY3V0ZSgnREVMRVRFIEZST00gc2V0dGluZ3MgV0hFUkUga2V5
ID0gPycsIChhcmdzWzBdLCkpCiAgICAgICAgICAgIGNvbi5leGVjdXRlKCdJTlNFUlQgSU5UTyBz
ZXR0aW5ncyhrZXksIHZhbHVlKSBWQUxVRVMgKD8sID8pJywgKGFyZ3NbMF0sIGFyZ3NbMV0pKQog
ICAgICAgICAgICBjb24uY29tbWl0KCkKICAgICAgICBlbGlmIG1vZGUgPT0gJ3VzZXInOgogICAg
ICAgICAgICByb3cgPSBjb24uZXhlY3V0ZSgnU0VMRUNUIHVzZXJuYW1lIEZST00gdXNlcnMgTElN
SVQgMScpLmZldGNob25lKCkKICAgICAgICAgICAgcHJpbnQocm93WzBdIGlmIHJvdyBlbHNlICcn
KQogICAgICAgIGVsaWYgbW9kZSA9PSAnY291bnQnOgogICAgICAgICAgICBwcmludChjb24uZXhl
Y3V0ZSgnU0VMRUNUIGNvdW50KCopIEZST00gaW5ib3VuZHMnKS5mZXRjaG9uZSgpWzBdKQogICAg
ZmluYWxseToKICAgICAgICBjb24uY2xvc2UoKQoKCmRlZiBtYWluKCk6CiAgICBtb2RlID0gc3lz
LmFyZ3ZbMV0gaWYgbGVuKHN5cy5hcmd2KSA+IDEgZWxzZSAnJwogICAgaWYgbm90IG9zLnBhdGgu
ZXhpc3RzKERCKToKICAgICAgICBzeXMuZXhpdCgxIGlmIG1vZGUgPT0gJ2NvdW50JyBlbHNlIDAp
CiAgICBpZiBtb2RlIGluICgnc2V0dGluZycsICdzZXRzZXR0aW5nJywgJ3VzZXInLCAnY291bnQn
KToKICAgICAgICBzaW1wbGUobW9kZSwgc3lzLmFyZ3ZbMjpdKQogICAgICAgIHJldHVybgogICAg
c2VlbiA9IHNldCgpCiAgICBmb3IgcG9ydCwgcHJvdG9jb2wsIGxpc3RlbiwgZW5hYmxlLCBzZXR0
aW5ncywgc3RyZWFtLCBub2RlX2lkIGluIGluYm91bmRzKCk6CiAgICAgICAgcHJvdG9jb2wgPSAo
cHJvdG9jb2wgb3IgJycpLmxvd2VyKCkKICAgICAgICBzZXR0aW5ncywgc3RyZWFtID0gbG9hZChz
ZXR0aW5ncyksIGxvYWQoc3RyZWFtKQogICAgICAgIGlmIG1vZGUgPT0gJ3BvcnRzJzoKICAgICAg
ICAgICAgaWYgbm90IGVuYWJsZSBvciBub2RlX2lkIGlzIG5vdCBOb25lIG9yIG5vdCBwb3J0Ogog
ICAgICAgICAgICAgICAgY29udGludWUKICAgICAgICAgICAgaWYgKGxpc3RlbiBvciAnJykuc3Ry
aXAoKSBpbiAoJzEyNy4wLjAuMScsICc6OjEnLCAnbG9jYWxob3N0Jyk6CiAgICAgICAgICAgICAg
ICBjb250aW51ZQogICAgICAgICAgICBwcm90b3MgPSBbJ3VkcCddIGlmIHByb3RvY29sIGluIFVE
UF9PTkxZIGVsc2UgWyd0Y3AnLCAndWRwJ10gaWYgcHJvdG9jb2wgaW4gVENQX1VEUCBlbHNlIFsn
dGNwJ10KICAgICAgICAgICAgZm9yIHByIGluIHByb3RvczoKICAgICAgICAgICAgICAgIGtleSA9
ICclcy8lcycgJSAocG9ydCwgcHIpCiAgICAgICAgICAgICAgICBpZiBrZXkgbm90IGluIHNlZW46
CiAgICAgICAgICAgICAgICAgICAgc2Vlbi5hZGQoa2V5KQogICAgICAgICAgICAgICAgICAgIHBy
aW50KGtleSkKICAgICAgICAgICAgY29udGludWUKICAgICAgICBmb3IgY2YsIGtmLCBzbmkgaW4g
Y2VydF9wYWlycyhwcm90b2NvbCwgc2V0dGluZ3MsIHN0cmVhbSk6CiAgICAgICAgICAgIGlmIG1v
ZGUgPT0gJ2ZpbGVzJzoKICAgICAgICAgICAgICAgIGZvciBwIGluIChjZiwga2YpOgogICAgICAg
ICAgICAgICAgICAgIGlmIHAgYW5kIG9zLnBhdGguaXNmaWxlKHApIGFuZCBwIG5vdCBpbiBzZWVu
OgogICAgICAgICAgICAgICAgICAgICAgICBzZWVuLmFkZChwKQogICAgICAgICAgICAgICAgICAg
ICAgICBwcmludChwKQogICAgICAgICAgICBlbGlmIG1vZGUgPT0gJ2ZpeCc6CiAgICAgICAgICAg
ICAgICBpZiBub3QgY2Ygb3Igbm90IGtmIG9yIChjZiwga2YpIGluIHNlZW46CiAgICAgICAgICAg
ICAgICAgICAgY29udGludWUKICAgICAgICAgICAgICAgIHNlZW4uYWRkKChjZiwga2YpKQogICAg
ICAgICAgICAgICAgaWYgb3MucGF0aC5pc2ZpbGUoY2YpIGFuZCBvcy5wYXRoLmlzZmlsZShrZik6
CiAgICAgICAgICAgICAgICAgICAgY29udGludWUKICAgICAgICAgICAgICAgIGNuID0gc25pIG9y
IERFRkFVTFRfQ04KICAgICAgICAgICAgICAgIGdlbl9jZXJ0KGNmLCBrZiwgY24pCiAgICAgICAg
ICAgICAgICBwcmludCgnY3JlYXRlZCAlcyAoQ049JXMpIGZvciBwb3J0ICVzJyAlIChjZiwgY24s
IHBvcnQpKQoKCmlmIF9fbmFtZV9fID09ICdfX21haW5fXyc6CiAgICBtYWluKCkK
HELPER_EOF
  chmod 755 "$HELPER"
}

install_self() {
  write_helper
  local self
  self="$(readlink -f "$0" 2>/dev/null || echo "$0")"
  if [ -f "$self" ] && [ "$self" != "/usr/local/bin/x-ui-kit" ]; then
    install -m 755 "$self" /usr/local/bin/x-ui-kit
  elif [ ! -f "$self" ]; then
    # Run as `bash <(curl ...)`: there is no file to copy, fetch it again.
    curl -fsSL "$KIT_RAW" -o /usr/local/bin/x-ui-kit.tmp && chmod 755 /usr/local/bin/x-ui-kit.tmp &&
      mv -f /usr/local/bin/x-ui-kit.tmp /usr/local/bin/x-ui-kit || yellow "    下载 x-ui-kit 到 /usr/local/bin 失败"
  fi
}

panel_settings() {
  local out
  out=$("$XUI_DIR/x-ui" setting -show true 2>/dev/null || true)
  PANEL_PORT=$(printf '%s\n' "$out" | awk '$1 == "port:" {print $2}')
  PANEL_PATH=$(printf '%s\n' "$out" | awk '$1 == "webBasePath:" {print $2}' | tr -d '/')
  PANEL_PORT=${PANEL_PORT%%$'\n'*}
  PANEL_PATH=${PANEL_PATH%%$'\n'*}
}

panel_host() {
  local domain=""
  [ -f "$LEGACY_CERT_DIR/ca.log" ] && domain=$(head -n1 "$LEGACY_CERT_DIR/ca.log" | tr -d '[:space:]')
  if [ "$(panel_scheme)" = https ] && [ -n "$domain" ] && cert_is_trusted_for "$domain"; then
    echo "$domain"
  else
    server_ip
  fi
}

panel_scheme() {
  local cert
  cert=$(python3 "$HELPER" setting webCertFile 2>/dev/null || true)
  if [ -n "$cert" ] && [ -f "$cert" ]; then echo https; else echo http; fi
}

server_ip() {
  local ip
  ip=$(curl -4 -s --max-time 5 https://api4.ipify.org || true)
  echo "${ip:-你的服务器IP}"
}

firewall_allow() {
  local spec="$1"
  if command -v ufw >/dev/null && ufw status 2>/dev/null | grep "Status: active" >/dev/null; then
    ufw allow "$spec" >/dev/null && echo "    放行 $spec"
  elif command -v firewall-cmd >/dev/null && firewall-cmd --state >/dev/null 2>&1; then
    firewall-cmd --permanent --add-port="$spec" >/dev/null && echo "    放行 $spec"
  fi
}

cmd_openports() {
  write_helper
  local active=0
  if command -v ufw >/dev/null && ufw status 2>/dev/null | grep "Status: active" >/dev/null; then active=1; fi
  if command -v firewall-cmd >/dev/null && firewall-cmd --state >/dev/null 2>&1; then active=1; fi
  if [ $active = 0 ]; then
    yellow "系统防火墙（ufw/firewalld）没有开启，无需放行。云服务商安全组仍需自己放行。"
    return 0
  fi
  panel_settings
  [ -n "${PANEL_PORT:-}" ] && firewall_allow "${PANEL_PORT}/tcp"
  local sub_enable sub_port
  sub_enable=$(python3 "$HELPER" setting subEnable 2>/dev/null || true)
  sub_port=$(python3 "$HELPER" setting subPort 2>/dev/null || true)
  [ "$sub_enable" = "true" ] && firewall_allow "${sub_port:-2096}/tcp"
  local spec
  while IFS= read -r spec; do
    [ -n "$spec" ] && firewall_allow "$spec"
  done < <(python3 "$HELPER" ports)
  if command -v firewall-cmd >/dev/null && firewall-cmd --state >/dev/null 2>&1; then firewall-cmd --reload >/dev/null; fi
  green "端口放行完成。云服务商安全组也要放行同样的端口。"
}

port_busy() {
  if command -v ss >/dev/null 2>&1; then
    ss -ltnH 2>/dev/null | awk '{print $4}' | grep -E "[:.]$1\$" >/dev/null && return 0
  fi
  (exec 3<>"/dev/tcp/127.0.0.1/$1") 2>/dev/null
}

port_busy_any() {
  port_busy "$1" && return 0
  command -v ss >/dev/null 2>&1 && ss -lunH 2>/dev/null | awk '{print $4}' | grep -E "[:.]$1\$" >/dev/null
}

pick_free_port() {
  local p avoid="${1:-}"
  for _ in $(seq 1 200); do
    p=$(shuf -i 20000-60000 -n 1)
    [ "$p" = "$avoid" ] && continue
    port_busy_any "$p" || { echo "$p"; return 0; }
  done
  shuf -i 20000-60000 -n 1
}

self_signed_domain_cert() {
  local domain="$1"
  mkdir -p "$LEGACY_CERT_DIR"
  openssl ecparam -genkey -name prime256v1 -out "$LEGACY_CERT_DIR/private.key" 2>/dev/null
  openssl req -new -x509 -days 3650 -key "$LEGACY_CERT_DIR/private.key" -out "$LEGACY_CERT_DIR/cert.crt" \
    -subj "/CN=$domain" -addext "subjectAltName=DNS:$domain" 2>/dev/null \
    || openssl req -new -x509 -days 3650 -key "$LEGACY_CERT_DIR/private.key" -out "$LEGACY_CERT_DIR/cert.crt" -subj "/CN=$domain" 2>/dev/null
  chmod 600 "$LEGACY_CERT_DIR/private.key"
}

cert_is_trusted_for() {
  local domain="$1" f="$LEGACY_CERT_DIR/cert.crt"
  [ -f "$f" ] || return 1
  openssl x509 -in "$f" -noout -checkend 1209600 >/dev/null 2>&1 || return 1
  openssl x509 -in "$f" -noout -text 2>/dev/null | grep -q "DNS:$domain" || return 1
  local subj issuer
  subj=$(openssl x509 -in "$f" -noout -subject 2>/dev/null | sed 's/^subject= *//')
  issuer=$(openssl x509 -in "$f" -noout -issuer 2>/dev/null | sed 's/^issuer= *//')
  [ "$subj" != "$issuer" ]
}

# Issue a Let's Encrypt certificate for the domain into /root/ygkkkca when the domain
# points at this server; otherwise keep a usable certificate there (self-signed).
cmd_cert() {
  local domain="${1:-$CERT_DOMAIN}" strict="${2:-}"
  [ -n "$domain" ] && [ "$domain" != none ] || { red "用法：x-ui-kit cert 域名"; return 1; }
  local myip dip
  myip=$(curl -4 -s --max-time 6 https://api4.ipify.org || true)
  dip=$(getent ahostsv4 "$domain" 2>/dev/null | awk 'NR == 1 {print $1}' || true)
  echo "    域名 $domain 解析到：${dip:-（无法解析）}，本机 IP：${myip:-未知}"
  if [ -n "$myip" ] && [ "$dip" = "$myip" ]; then
    local acme="/root/.acme.sh/acme.sh" mode=""
    if ! port_busy 80; then mode="--standalone --httpport 80"
    elif ! port_busy 443; then mode="--alpn --tlsport 443"
    fi
    if [ -n "$mode" ]; then
      case "$mode" in *standalone*) firewall_allow 80/tcp ;; *) firewall_allow 443/tcp ;; esac
      if [ ! -x "$acme" ]; then
        command -v socat >/dev/null || { apt-get install -y socat >/dev/null 2>&1 || dnf install -y socat >/dev/null 2>&1 || yum install -y socat >/dev/null 2>&1 || true; }
        curl -fsSL https://get.acme.sh | sh -s email="admin@${domain#*.}" >/dev/null 2>&1 || true
      fi
      if [ -x "$acme" ]; then
        "$acme" --set-default-ca --server letsencrypt >/dev/null 2>&1 || true
        # shellcheck disable=SC2086
        if "$acme" --issue -d "$domain" $mode --keylength ec-256 >/tmp/x-ui-kit-acme.log 2>&1 \
          || grep -q "Domains not changed\|Skip, Next renewal" /tmp/x-ui-kit-acme.log; then
          mkdir -p "$LEGACY_CERT_DIR"
          if "$acme" --install-cert -d "$domain" --ecc \
               --key-file "$LEGACY_CERT_DIR/private.key" \
               --fullchain-file "$LEGACY_CERT_DIR/cert.crt" \
               --reloadcmd "systemctl restart x-ui" >/dev/null 2>&1; then
            chmod 600 "$LEGACY_CERT_DIR/private.key"
            echo "$domain" > "$LEGACY_CERT_DIR/ca.log"
            green "    已为 $domain 申请正式证书（Let's Encrypt，自动续期）"
            return 0
          fi
        fi
        yellow "    正式证书申请失败（详情：/tmp/x-ui-kit-acme.log）"
      fi
    else
      yellow "    80 和 443 端口都被占用，无法自动申请正式证书"
    fi
  else
    yellow "    域名没有解析到本机，暂时无法申请正式证书"
  fi
  [ "$strict" = strict ] && return 1
  if cert_is_trusted_for "$domain"; then
    green "    保留现有的 $domain 正式证书（还在有效期内）"
  elif [ -f "$LEGACY_CERT_DIR/cert.crt" ] && [ -f "$LEGACY_CERT_DIR/private.key" ]; then
    # Keep a restored certificate as-is so nothing changes for existing clients.
    green "    保留现有的证书 $LEGACY_CERT_DIR/cert.crt（$(openssl x509 -in "$LEGACY_CERT_DIR/cert.crt" -noout -subject 2>/dev/null | sed 's/^subject= *//')）"
    yellow "    把 $domain 解析到本机后，运行：x-ui-kit cert $domain 换成正式证书"
  else
    self_signed_domain_cert "$domain"
    echo "$domain" > "$LEGACY_CERT_DIR/ca.log"
    yellow "    已生成 $domain 的自签证书（节点可正常使用；面板浏览器会提示不安全）"
    yellow "    把 $domain 解析到本机后，运行：x-ui-kit cert $domain 换成正式证书"
  fi
}

cmd_fixcerts() {
  write_helper
  [ -f "$DB_FILE" ] || { red "没有找到数据库 $DB_FILE"; return 1; }
  local out
  out=$(python3 "$HELPER" fix)
  if [ -n "$out" ]; then
    printf '%s\n' "$out" | sed 's/^/    /'
    green "已补齐缺失的证书文件（客户端需开启「允许不安全」/ 跳过证书验证，和以前一样）。"
  else
    green "所有入站引用的证书文件都存在，无需补齐。"
  fi
}

cmd_backup() {
  write_helper
  [ -f "$DB_FILE" ] || { red "没有找到数据库 $DB_FILE"; exit 1; }
  local ts out paths=() f
  ts=$(date +%Y%m%d-%H%M%S)
  out="/root/x-ui-kit-backup-${ts}.tar.gz"
  for f in "$DB_DIR" "$LEGACY_CERT_DIR" /root/cert /root/x-ui-login.txt; do
    [ -e "$f" ] && paths+=("${f#/}")
  done
  while IFS= read -r f; do
    case "$f" in
      "$DB_DIR"/*|"$LEGACY_CERT_DIR"/*|/root/cert/*) ;;   # already inside a saved folder
      /*) [ -e "$f" ] && paths+=("${f#/}") ;;
    esac
  done < <(python3 "$HELPER" files)
  systemctl stop x-ui 2>/dev/null || true
  local rc=0
  tar -czf "$out" -C / "${paths[@]}" || rc=$?
  systemctl start x-ui 2>/dev/null || true
  [ $rc = 0 ] || { red "打包失败"; exit 1; }
  chmod 600 "$out"
  tar -tzf "$out" >/dev/null
  green "备份完成：$out（$(du -h "$out" | cut -f1)）"
  yellow "请把这个文件下载到你自己的电脑上保存（宝塔「文件」或 scp）。"
  yellow "重装系统后：bash x-ui-kit.sh install $(basename "$out")"
}

cmd_resetlogin() {
  write_helper
  local u p
  u=$(rand_str 10); p=$(rand_str 16)
  "$XUI_DIR/x-ui" setting -username "$u" -password "$p" >/dev/null
  systemctl restart x-ui
  panel_settings
  local url="$(panel_scheme)://$(panel_host):${PANEL_PORT}/${PANEL_PATH}/"
  umask 077
  printf '管理地址: %s\n用户名:   %s\n密码:     %s\n' "$url" "$u" "$p" | tee /root/x-ui-login.txt
}

cmd_info() {
  banner
  write_helper
  panel_settings
  echo "管理地址: $(panel_scheme)://$(panel_host):${PANEL_PORT}/${PANEL_PATH}/"
  echo "BBR 加速: $( [ "$(sysctl -n net.ipv4.tcp_congestion_control 2>/dev/null)" = bbr ] && echo 已开启 || echo "未开启（运行 x-ui-kit bbr 开启）")"
  [ -f /root/x-ui-login.txt ] && { echo "--- /root/x-ui-login.txt ---"; cat /root/x-ui-login.txt; }
}

valid_domain() {
  [[ "$1" =~ ^[a-z0-9]([a-z0-9-]*[a-z0-9])?(\.[a-z0-9]([a-z0-9-]*[a-z0-9])?)+$ ]]
}

dns_ip() { getent ahostsv4 "$1" 2>/dev/null | awk 'NR == 1 {print $1}' || true; }

# Ask for the panel / certificate domain at install time (only when run in a
# terminal and --domain was not given), and wait for its DNS if the user wants.
ask_domain() {
  [ "$DOMAIN_SET" = 1 ] && return 0
  [ -t 0 ] || return 0
  local def="${1:-$CERT_DOMAIN}" ans ip dip
  ip=$(server_ip)
  echo
  green "==> 设置面板 / 证书域名"
  echo  "    本机 IP：$ip"
  echo  "    用域名前，先在域名后台添加一条 A 记录：域名 → $ip"
  while :; do
    if [ "$def" = none ]; then
      read -rp "    请输入域名（直接回车 = 先不用域名，用 IP 访问；以后可在面板「域名证书」里添加）：" ans
    else
      read -rp "    请输入域名（直接回车用 $def，输入 none 表示不用域名）：" ans
    fi
    ans=$(printf '%s' "${ans:-$def}" | tr 'A-Z' 'a-z' | tr -d '[:space:]')
    ans=${ans#https://}; ans=${ans#http://}; ans=${ans%/}
    if [ "$ans" = none ] || valid_domain "$ans"; then break; fi
    red "    域名格式不对，例如 panel.example.com"
  done
  CERT_DOMAIN="$ans"
  [ "$CERT_DOMAIN" = none ] && { yellow "    先不用域名：面板通过 IP 访问；以后在面板首页「域名证书」里一键添加"; return 0; }
  while :; do
    dip=$(dns_ip "$CERT_DOMAIN")
    if [ -n "$dip" ] && [ "$dip" = "$ip" ]; then
      green "    $CERT_DOMAIN 已解析到本机，安装时会自动申请正式证书"
      return 0
    fi
    yellow "    $CERT_DOMAIN 现在解析到：${dip:-（还没有解析）}，不是本机 $ip"
    read -rp "    改好解析后按回车重新检查；输入 s 先跳过（用自签证书，装好后可在面板「域名证书」里一键申请）：" ans
    [[ "$ans" =~ ^[Ss]$ ]] && return 0
  done
}

script_dir() { dirname "$(readlink -f "$0" 2>/dev/null || echo "$0")"; }

# Print the path of a ready-made panel binary for this machine, if there is one.
find_prebuilt() {
  local arch="$1" f want got
  if [ -n "$BIN_ARG" ]; then
    [ -f "$BIN_ARG" ] || { red "找不到 --bin 指定的文件：$BIN_ARG" >&2; return 1; }
    readlink -f "$BIN_ARG"; return 0
  fi
  case "$arch" in amd64) want="$PREBUILT_SHA_AMD64" ;; arm64) want="$PREBUILT_SHA_ARM64" ;; *) want="" ;; esac
  for f in "$(script_dir)/x-ui-linux-$arch" "/root/x-ui-linux-$arch" "/root/x-ui-kit/x-ui-linux-$arch"; do
    [ -f "$f" ] || continue
    got=$(sha256sum "$f" | awk '{print $1}')
    if [ -n "$want" ] && [ "$got" = "$want" ]; then readlink -f "$f"; return 0; fi
    yellow "    $f 校验不通过（没传完整，或者不是这个版本的程序），不使用" >&2
  done
  f="$BIN_CACHE/x-ui-${XUI_VER}-${KIT_VER}-${arch}"
  [ -x "$f" ] && { echo "$f"; return 0; }
  # Not uploaded next to the script: download it from the GitHub release.
  if [ -n "$want" ]; then
    mkdir -p "$BIN_CACHE"
    echo "    从 GitHub 下载编译好的程序 x-ui-linux-$arch ..." >&2
    if curl -fL --retry 3 --connect-timeout 15 "$KIT_BIN_URL/x-ui-linux-$arch.gz" | gzip -dc > "$f.part" &&
       [ "$(sha256sum "$f.part" | awk '{print $1}')" = "$want" ]; then
      chmod 755 "$f.part" && mv -f "$f.part" "$f"
      echo "$f"; return 0
    fi
    rm -f "$f.part"
    yellow "    下载失败或校验不通过" >&2
  fi
  return 1
}

detect_arch() {
  case "$(uname -m)" in
    x86_64|amd64) GOARCH=amd64; NODE_ARCH=x64 ;;
    aarch64|arm64) GOARCH=arm64; NODE_ARCH=arm64 ;;
    *) red "只支持 amd64 / arm64，当前是 $(uname -m)"; exit 1 ;;
  esac
}

install_deps() {
  local build="$1" pkgs
  if command -v apt-get >/dev/null; then
    export DEBIAN_FRONTEND=noninteractive
    pkgs="curl tar xz-utils ca-certificates sqlite3 openssl python3 socat"
    [ "$build" = 1 ] && pkgs="$pkgs git gcc libc6-dev"
    # shellcheck disable=SC2086
    apt-get install -y $pkgs >/dev/null 2>&1 || { apt-get update -y >/dev/null && apt-get install -y $pkgs >/dev/null; }
  else
    local pm=dnf; command -v dnf >/dev/null || pm=yum
    command -v $pm >/dev/null || { red "不认识的包管理器，请手动安装 curl tar xz sqlite3 openssl python3"; exit 1; }
    pkgs="curl tar xz ca-certificates sqlite openssl python3 socat"
    [ "$build" = 1 ] && pkgs="$pkgs git gcc glibc-devel"
    # shellcheck disable=SC2086
    $pm install -y $pkgs >/dev/null
  fi
}

write_dropin() {
  # The v3 service is sandboxed (ProtectSystem=full): let it update the ufw/firewalld
  # rule files, or opening node ports from the panel silently fails.
  mkdir -p /etc/systemd/system/x-ui.service.d
  cat > /etc/systemd/system/x-ui.service.d/20-xui-kit-firewall.conf <<'UNIT_EOF'
[Service]
ReadWritePaths=-/etc/ufw -/etc/firewalld
ReadWriteDirectories=-/etc/ufw -/etc/firewalld
UNIT_EOF
}

# The panel cannot issue certificates from its sandbox; it drops the domain into
# /etc/x-ui/kit/request and this root service does the work.
cmd_enable_web_domain() {
  install_self
  mkdir -p "$KIT_DIR"; chmod 700 "$KIT_DIR"
  echo "$KIT_VER" > "$KIT_DIR/enabled"
  cat > /etc/systemd/system/x-ui-kit-domain.service <<'UNIT_EOF'
[Unit]
Description=x-ui-kit: change the panel domain requested from the web panel

[Service]
Type=oneshot
ExecStart=/usr/local/bin/x-ui-kit web-domain
TimeoutStartSec=900
UNIT_EOF
  cat > /etc/systemd/system/x-ui-kit-domain.path <<UNIT_EOF
[Unit]
Description=x-ui-kit: watch for panel domain change requests

[Path]
PathExists=$KIT_DIR/request
Unit=x-ui-kit-domain.service

[Install]
WantedBy=multi-user.target
UNIT_EOF
  systemctl daemon-reload
  systemctl enable --now x-ui-kit-domain.path >/dev/null 2>&1 || systemctl restart x-ui-kit-domain.path
  green "    已启用面板里的「域名证书」功能"
}

web_status() {
  python3 - "$KIT_DIR/status.json" "$@" <<'PY_EOF'
import json, os, sys, time
path, state, domain, msg, logf = sys.argv[1:6]
log = ''
if logf and os.path.exists(logf):
    with open(logf, errors='replace') as f:
        log = f.read()[-8000:]
tmp = path + '.tmp'
with open(tmp, 'w') as f:
    json.dump({'state': state, 'domain': domain, 'message': msg, 'log': log, 'time': int(time.time())}, f, ensure_ascii=False)
os.replace(tmp, path)
PY_EOF
}

# Run by x-ui-kit-domain.service when the panel asks for a new domain.
cmd_web_domain() {
  local req="$KIT_DIR/request" domain log=/var/log/x-ui-kit-domain.log msg dip
  [ -f "$req" ] || return 0
  domain=$(head -n1 "$req" | tr 'A-Z' 'a-z' | tr -d '[:space:]' || true)
  rm -f "$req"
  if ! valid_domain "$domain"; then web_status fail "$domain" "域名格式不正确" ""; return 0; fi
  write_helper
  web_status running "$domain" "" ""
  { echo "$(date '+%F %T') 申请 $domain 的证书"; cmd_cert "$domain" strict; } >"$log" 2>&1 || true
  sed -i 's/\x1b\[[0-9;]*m//g' "$log" 2>/dev/null || true
  if cert_is_trusted_for "$domain"; then
    echo "$domain" > "$LEGACY_CERT_DIR/ca.log"
    "$XUI_DIR/x-ui" setting -webCert "$LEGACY_CERT_DIR/cert.crt" -webCertKey "$LEGACY_CERT_DIR/private.key" >>"$log" 2>&1 || true
    if [ -n "$(python3 "$HELPER" setting webDomain 2>/dev/null || true)" ]; then
      python3 "$HELPER" setsetting webDomain "$domain"
    fi
    echo "$(date '+%F %T') 完成，重启面板" >>"$log"
    web_status ok "$domain" "" "$log"
    systemctl restart x-ui
    return 0
  fi
  if grep -q "没有解析到本机" "$log"; then
    dip=$(dns_ip "$domain")
    msg="域名没有解析到本机（现在解析到 ${dip:-无}，本机 $(server_ip)），请先改 A 记录"
  elif grep -q "端口都被占用" "$log"; then
    msg="80 和 443 端口都被别的程序占用（比如宝塔 / nginx），无法申请证书"
  elif ! grep -q "正式证书申请失败" "$log"; then
    msg="证书申请失败，请看下面的详细日志"
  elif grep -qi "rateLimited\|too many certificates" /tmp/x-ui-kit-acme.log 2>/dev/null; then
    msg="这个域名申请次数超过了 Let's Encrypt 的限制，请过几个小时再试"
  elif grep -qi "timeout\|connection refused\|Connection reset\|firewall\|Invalid response" /tmp/x-ui-kit-acme.log 2>/dev/null; then
    msg="Let's Encrypt 访问不到本机 80 端口：请在云服务商安全组放行 80 端口（TCP）后重试"
  else
    msg="证书申请失败，请看下面的详细日志"
  fi
  if grep -q "正式证书申请失败" "$log" && [ -s /tmp/x-ui-kit-acme.log ]; then
    { echo "---- acme.sh 日志（最后 30 行）"; tail -n 30 /tmp/x-ui-kit-acme.log; } >>"$log" 2>/dev/null || true
  fi
  web_status fail "$domain" "$msg" "$log"
}

# Put the panel binary for this kit in $NEW_BIN: the bundled prebuilt one when it
# is there (a minute), otherwise build it from source (10~40 minutes).
obtain_binary() {
  if [ -n "$BIN_ARG" ] && [ ! -f "$BIN_ARG" ]; then red "找不到 --bin 指定的文件：$BIN_ARG"; exit 1; fi
  if NEW_BIN=$(find_prebuilt "$GOARCH"); then
    install_deps 0
    chmod 755 "$NEW_BIN" 2>/dev/null || true
    if "$NEW_BIN" -v >/dev/null 2>&1; then
      green "    使用已编译好的程序：$NEW_BIN（跳过编译）"
      return 0
    fi
    yellow "    $NEW_BIN 无法运行，改为现场编译"
  fi
  yellow "    没有找到已编译好的程序（x-ui-linux-${GOARCH}），现场编译，需要 10~40 分钟"
  install_deps 1
  build_from_source
  mkdir -p "$BIN_CACHE"
  NEW_BIN="$BIN_CACHE/x-ui-${XUI_VER}-${KIT_VER}-${GOARCH}"
  install -m 755 "$BUILD_DIR/x-ui-relay" "$NEW_BIN"
  cp -f "$NEW_BIN" "/root/x-ui-linux-${GOARCH}.selfbuilt" 2>/dev/null || true
}

# Turn on BBR (with fq) and keep it across reboots; skip when it is on or unsupported.
enable_bbr() {
  local cur avail
  cur=$(sysctl -n net.ipv4.tcp_congestion_control 2>/dev/null || true)
  if [ "$cur" = bbr ]; then
    green "    BBR 已经是开启状态"
    return 0
  fi
  modprobe tcp_bbr 2>/dev/null || true
  avail=$(sysctl -n net.ipv4.tcp_available_congestion_control 2>/dev/null || true)
  if ! printf '%s' "$avail" | grep -qw bbr; then
    yellow "    这台机器的内核不支持 BBR（$(uname -r)，需要 4.9 以上），已跳过"
    return 0
  fi
  echo tcp_bbr > /etc/modules-load.d/x-ui-kit-bbr.conf 2>/dev/null || true
  cat > /etc/sysctl.d/99-x-ui-kit-bbr.conf <<'SYSCTL_EOF'
net.core.default_qdisc=fq
net.ipv4.tcp_congestion_control=bbr
SYSCTL_EOF
  sysctl -q -p /etc/sysctl.d/99-x-ui-kit-bbr.conf >/dev/null 2>&1 || true
  cur=$(sysctl -n net.ipv4.tcp_congestion_control 2>/dev/null || true)
  if [ "$cur" = bbr ]; then
    green "    已开启 BBR 加速（重启后也会保持）"
  else
    yellow "    没能开启 BBR（容器类 VPS 如 OpenVZ / LXC 不允许修改），已跳过"
  fi
}

wait_running() {
  local ok=0
  for _ in $(seq 1 20); do
    sleep 1
    if systemctl is-active --quiet x-ui; then ok=1; break; fi
  done
  sleep 3
  systemctl is-active --quiet x-ui || ok=0
  [ $ok = 1 ]
}

build_from_source() {
  # The React build needs ~2 GB of memory; add temporary swap on small machines.
  TMP_SWAP=""
  local mem_kb swap_kb
  mem_kb=$(awk '/MemTotal/{print $2}' /proc/meminfo)
  swap_kb=$(awk '/SwapTotal/{print $2}' /proc/meminfo)
  if [ $((mem_kb + swap_kb)) -lt 3000000 ]; then
    yellow "    内存较小，临时添加 2G swap 用于编译（结束后自动删除）"
    TMP_SWAP=/root/.x-ui-v3-swap
    (fallocate -l 2G "$TMP_SWAP" 2>/dev/null || dd if=/dev/zero of="$TMP_SWAP" bs=1M count=2048 status=none)
    chmod 600 "$TMP_SWAP"; mkswap "$TMP_SWAP" >/dev/null; swapon "$TMP_SWAP"
  fi
  trap 'if [ -n "${TMP_SWAP:-}" ] && [ -f "$TMP_SWAP" ]; then swapoff "$TMP_SWAP" 2>/dev/null || true; rm -f "$TMP_SWAP"; fi' EXIT

  # ------------------------------------------------------------ toolchains
  echo "    下载 Go ${GO_VER} 和 Node.js ${NODE_MAJOR}"
  mkdir -p "$TOOLS_DIR"
  if [ ! -x "$TOOLS_DIR/go/bin/go" ] || ! "$TOOLS_DIR/go/bin/go" version | grep -q "go${GO_VER}"; then
    rm -rf "$TOOLS_DIR/go"
    curl -fsSL --retry 3 "https://go.dev/dl/go${GO_VER}.linux-${GOARCH}.tar.gz" | tar -xz -C "$TOOLS_DIR"
  fi
  local NODE_SUMS NODE_TAR NODE_DIR
  NODE_SUMS=$(curl -fsSL --retry 3 "https://nodejs.org/dist/latest-v${NODE_MAJOR}.x/SHASUMS256.txt")
  NODE_TAR=$(printf '%s\n' "$NODE_SUMS" | awk -v s="-linux-${NODE_ARCH}.tar.xz" 'length($2) > length(s) && substr($2, length($2) - length(s) + 1) == s {print $2}')
  NODE_TAR=${NODE_TAR%%$'\n'*}
  [ -n "$NODE_TAR" ] || { red "找不到 Node.js ${NODE_MAJOR} 的下载包"; exit 1; }
  NODE_DIR="$TOOLS_DIR/${NODE_TAR%.tar.xz}"
  if [ ! -x "$NODE_DIR/bin/node" ]; then
    curl -fsSL --retry 3 "https://nodejs.org/dist/latest-v${NODE_MAJOR}.x/${NODE_TAR}" | tar -xJ -C "$TOOLS_DIR"
  fi
  export PATH="$NODE_DIR/bin:$TOOLS_DIR/go/bin:$PATH" GOTOOLCHAIN=local CGO_ENABLED=1
  echo "    $(go version) / node $(node -v) / npm $(npm -v)"

  # ------------------------------------------------------------ build
  echo "    下载 ${XUI_VER} 源码、打补丁、编译"
  rm -rf "$BUILD_DIR"
  git -c advice.detachedHead=false clone -q --depth 1 --branch "$XUI_VER" https://github.com/MHSanaei/3x-ui "$BUILD_DIR"
  cd "$BUILD_DIR"
  base64 -d > relay-feature.patch <<'PATCH_EOF'
ZGlmZiAtLWdpdCBhL2Zyb250ZW5kL3NyYy9jb21wb25lbnRzL2NvbW1hbmQtcGFsZXR0ZS9Db21t
YW5kUGFsZXR0ZS50c3ggYi9mcm9udGVuZC9zcmMvY29tcG9uZW50cy9jb21tYW5kLXBhbGV0dGUv
Q29tbWFuZFBhbGV0dGUudHN4CmluZGV4IGNhODUwNTUuLmI3ODMyYzEgMTAwNjQ0Ci0tLSBhL2Zy
b250ZW5kL3NyYy9jb21wb25lbnRzL2NvbW1hbmQtcGFsZXR0ZS9Db21tYW5kUGFsZXR0ZS50c3gK
KysrIGIvZnJvbnRlbmQvc3JjL2NvbXBvbmVudHMvY29tbWFuZC1wYWxldHRlL0NvbW1hbmRQYWxl
dHRlLnRzeApAQCAtODMsNyArODMsNiBAQCBleHBvcnQgY29uc3QgUEFMRVRURV9LRVlXT1JEUzog
UmVjb3JkPHN0cmluZywgc3RyaW5nW10+ID0gewogICAnL3NldHRpbmdzJzogWydzZXR0aW5ncycs
ICdjb25maWcnLCAncG9ydCcsICdwYXNzd29yZCcsICdzc2wnLCAndGVsZWdyYW0nXSwKICAgJy94
cmF5JzogWyd4cmF5JywgJ3RlbXBsYXRlcycsICdiYWxhbmNlcicsICdkbnMnXSwKICAgJy9hcGkt
ZG9jcyc6IFsnYXBpJywgJ2FwaSBkb2NzJywgJ3N3YWdnZXInLCAncmVzdCBhcGknLCAnZW5kcG9p
bnRzJ10sCi0gICcvc3BvbnNvcnMnOiBbJ3Nwb25zb3JzJywgJ3Nwb25zb3InLCAncGFydG5lcnMn
XSwKIH07CiAKIGV4cG9ydCBkZWZhdWx0IGZ1bmN0aW9uIENvbW1hbmRQYWxldHRlKCkgewpkaWZm
IC0tZ2l0IGEvZnJvbnRlbmQvc3JjL2NvbXBvbmVudHMvZ29kdWNrL0dvZHVja0hlcm8udHN4IGIv
ZnJvbnRlbmQvc3JjL2NvbXBvbmVudHMvZ29kdWNrL0dvZHVja0hlcm8udHN4Cm5ldyBmaWxlIG1v
ZGUgMTAwNjQ0CmluZGV4IDAwMDAwMDAuLjZkNjU2NDUKLS0tIC9kZXYvbnVsbAorKysgYi9mcm9u
dGVuZC9zcmMvY29tcG9uZW50cy9nb2R1Y2svR29kdWNrSGVyby50c3gKQEAgLTAsMCArMSw0NCBA
QAoraW1wb3J0ICcuL2dvZHVjay5jc3MnOworCisvLyBCbG9jay1sZXR0ZXIgIkdPRFVDSyIgKEFO
U0kgU2hhZG93IHN0eWxlKSwgc2hhcmVkIHdpdGggdGhlIHgtdWkta2l0IGluc3RhbGxlciBiYW5u
ZXIuCitleHBvcnQgY29uc3QgR09EVUNLX0FSVCA9IFsKKyAgJyDilojilojilojilojilojiloji
lZcgIOKWiOKWiOKWiOKWiOKWiOKWiOKVlyDilojilojilojilojilojilojilZcg4paI4paI4pWX
ICAg4paI4paI4pWXIOKWiOKWiOKWiOKWiOKWiOKWiOKVl+KWiOKWiOKVlyAg4paI4paI4pWXJywK
KyAgJ+KWiOKWiOKVlOKVkOKVkOKVkOKVkOKVnSDilojilojilZTilZDilZDilZDilojilojilZfi
lojilojilZTilZDilZDilojilojilZfilojilojilZEgICDilojilojilZHilojilojilZTilZDi
lZDilZDilZDilZ3ilojilojilZEg4paI4paI4pWU4pWdJywKKyAgJ+KWiOKWiOKVkSAg4paI4paI
4paI4pWX4paI4paI4pWRICAg4paI4paI4pWR4paI4paI4pWRICDilojilojilZHilojilojilZEg
ICDilojilojilZHilojilojilZEgICAgIOKWiOKWiOKWiOKWiOKWiOKVlOKVnSAnLAorICAn4paI
4paI4pWRICAg4paI4paI4pWR4paI4paI4pWRICAg4paI4paI4pWR4paI4paI4pWRICDilojiloji
lZHilojilojilZEgICDilojilojilZHilojilojilZEgICAgIOKWiOKWiOKVlOKVkOKWiOKWiOKV
lyAnLAorICAn4pWa4paI4paI4paI4paI4paI4paI4pWU4pWd4pWa4paI4paI4paI4paI4paI4paI
4pWU4pWd4paI4paI4paI4paI4paI4paI4pWU4pWd4pWa4paI4paI4paI4paI4paI4paI4pWU4pWd
4pWa4paI4paI4paI4paI4paI4paI4pWX4paI4paI4pWRICDilojilojilZcnLAorICAnIOKVmuKV
kOKVkOKVkOKVkOKVkOKVnSAg4pWa4pWQ4pWQ4pWQ4pWQ4pWQ4pWdIOKVmuKVkOKVkOKVkOKVkOKV
kOKVnSAg4pWa4pWQ4pWQ4pWQ4pWQ4pWQ4pWdICDilZrilZDilZDilZDilZDilZDilZ3ilZrilZDi
lZ0gIOKVmuKVkOKVnScsCitdLmpvaW4oJ1xuJyk7CisKK2ludGVyZmFjZSBHb2R1Y2tIZXJvUHJv
cHMgeworICB2ZXJzaW9uPzogc3RyaW5nOworfQorCitleHBvcnQgZGVmYXVsdCBmdW5jdGlvbiBH
b2R1Y2tIZXJvKHsgdmVyc2lvbiB9OiBHb2R1Y2tIZXJvUHJvcHMpIHsKKyAgcmV0dXJuICgKKyAg
ICA8c2VjdGlvbiBjbGFzc05hbWU9ImdvZHVjay1oZXJvIiBhcmlhLWxhYmVsPSJHT0RVQ0siPgor
ICAgICAgPGRpdiBjbGFzc05hbWU9ImdvZHVjay1oZXJvLWdyaWQiIGFyaWEtaGlkZGVuPSJ0cnVl
IiAvPgorICAgICAgPGRpdiBjbGFzc05hbWU9ImdvZHVjay1oZXJvLXNjYW4iIGFyaWEtaGlkZGVu
PSJ0cnVlIiAvPgorICAgICAgPHByZSBjbGFzc05hbWU9ImdvZHVjay1hcnQiIGFyaWEtaGlkZGVu
PSJ0cnVlIj4KKyAgICAgICAge0dPRFVDS19BUlR9CisgICAgICA8L3ByZT4KKyAgICAgIDxkaXYg
Y2xhc3NOYW1lPSJnb2R1Y2staGVyby1tZXRhIj4KKyAgICAgICAgPHNwYW4gY2xhc3NOYW1lPSJn
b2R1Y2staGVyby10YWciPgorICAgICAgICAgIDxzcGFuIGNsYXNzTmFtZT0iZ29kdWNrLWRvdCIg
YXJpYS1oaWRkZW49InRydWUiIC8+CisgICAgICAgICAgU0VDVVJFIMK3IEZBU1QgwrcgU1RBQkxF
CisgICAgICAgIDwvc3Bhbj4KKyAgICAgICAgPHNwYW4gY2xhc3NOYW1lPSJnb2R1Y2staGVyby1z
dWIiPgorICAgICAgICAgIHt2ZXJzaW9uID8gYDNYLVVJICR7dmVyc2lvbn1gIDogJzNYLVVJJ30g
wrcgeC11aS1raXQKKyAgICAgICAgICA8c3BhbiBjbGFzc05hbWU9ImdvZHVjay1jdXJzb3IiIGFy
aWEtaGlkZGVuPSJ0cnVlIj4KKyAgICAgICAgICAgIF8KKyAgICAgICAgICA8L3NwYW4+CisgICAg
ICAgIDwvc3Bhbj4KKyAgICAgIDwvZGl2PgorICAgIDwvc2VjdGlvbj4KKyAgKTsKK30KKworLy8g
R3JhZGllbnQgd29yZG1hcmsgZm9yIHRoZSBzaWRlYmFyLCBkcmF3ZXIgYW5kIGxvZ2luIGNhcmQu
CitleHBvcnQgZnVuY3Rpb24gR29kdWNrV29yZG1hcmsoeyBzaG9ydCA9IGZhbHNlLCBjbGFzc05h
bWUgPSAnJyB9OiB7IHNob3J0PzogYm9vbGVhbjsgY2xhc3NOYW1lPzogc3RyaW5nIH0pIHsKKyAg
cmV0dXJuIDxzcGFuIGNsYXNzTmFtZT17YGdvZHVjay10ZXh0ICR7Y2xhc3NOYW1lfWAudHJpbSgp
fT57c2hvcnQgPyAnR0QnIDogJ0dPRFVDSyd9PC9zcGFuPjsKK30KZGlmZiAtLWdpdCBhL2Zyb250
ZW5kL3NyYy9jb21wb25lbnRzL2dvZHVjay9nb2R1Y2suY3NzIGIvZnJvbnRlbmQvc3JjL2NvbXBv
bmVudHMvZ29kdWNrL2dvZHVjay5jc3MKbmV3IGZpbGUgbW9kZSAxMDA2NDQKaW5kZXggMDAwMDAw
MC4uYzUyOTA4MQotLS0gL2Rldi9udWxsCisrKyBiL2Zyb250ZW5kL3NyYy9jb21wb25lbnRzL2dv
ZHVjay9nb2R1Y2suY3NzCkBAIC0wLDAgKzEsMTc5IEBACisvKiBHT0RVQ0sgYnJhbmRpbmc6IGFu
aW1hdGVkIGdyYWRpZW50IHdvcmRtYXJrIGFuZCBkYXNoYm9hcmQgaGVyby4gKi8KKworLmdvZHVj
ay10ZXh0IHsKKyAgYmFja2dyb3VuZDogbGluZWFyLWdyYWRpZW50KDkwZGVnLCAjMjJkM2VlLCAj
ODE4Y2Y4LCAjZjQ3MmI2LCAjMjJkM2VlKTsKKyAgYmFja2dyb3VuZC1zaXplOiAzMDAlIDEwMCU7
CisgIC13ZWJraXQtYmFja2dyb3VuZC1jbGlwOiB0ZXh0OworICBiYWNrZ3JvdW5kLWNsaXA6IHRl
eHQ7CisgIGNvbG9yOiB0cmFuc3BhcmVudDsKKyAgLXdlYmtpdC10ZXh0LWZpbGwtY29sb3I6IHRy
YW5zcGFyZW50OworICBmb250LXdlaWdodDogODAwOworICBsZXR0ZXItc3BhY2luZzogMS41cHg7
CisgIGFuaW1hdGlvbjogZ29kdWNrLWZsb3cgNnMgbGluZWFyIGluZmluaXRlOworfQorCisuZ29k
dWNrLWhlcm8geworICBwb3NpdGlvbjogcmVsYXRpdmU7CisgIG92ZXJmbG93OiBoaWRkZW47Cisg
IGRpc3BsYXk6IGZsZXg7CisgIGFsaWduLWl0ZW1zOiBjZW50ZXI7CisgIGp1c3RpZnktY29udGVu
dDogc3BhY2UtYmV0d2VlbjsKKyAgZmxleC13cmFwOiB3cmFwOworICBnYXA6IDEycHggMjRweDsK
KyAgbWFyZ2luLWJvdHRvbTogMTZweDsKKyAgcGFkZGluZzogMThweCAyNHB4OworICBib3JkZXIt
cmFkaXVzOiAxNHB4OworICBiYWNrZ3JvdW5kOgorICAgIHJhZGlhbC1ncmFkaWVudCgxMjAlIDE0
MCUgYXQgMCUgMCUsIHJnYmEoMzQsIDIxMSwgMjM4LCAwLjE2KSwgdHJhbnNwYXJlbnQgNTUlKSwK
KyAgICByYWRpYWwtZ3JhZGllbnQoMTIwJSAxNDAlIGF0IDEwMCUgMTAwJSwgcmdiYSgyNDQsIDEx
NCwgMTgyLCAwLjE0KSwgdHJhbnNwYXJlbnQgNTUlKSwKKyAgICAjMGIxMDIwOworICBib3JkZXI6
IDFweCBzb2xpZCByZ2JhKDEyOSwgMTQwLCAyNDgsIDAuMzUpOworICBib3gtc2hhZG93OgorICAg
IDAgMCAwIDFweCByZ2JhKDM0LCAyMTEsIDIzOCwgMC4wNikgaW5zZXQsCisgICAgMCAxMHB4IDMw
cHggLTEycHggcmdiYSg5OSwgMTAyLCAyNDEsIDAuNDUpOworfQorCisuZ29kdWNrLWhlcm8tZ3Jp
ZCB7CisgIHBvc2l0aW9uOiBhYnNvbHV0ZTsKKyAgaW5zZXQ6IDA7CisgIGJhY2tncm91bmQtaW1h
Z2U6CisgICAgbGluZWFyLWdyYWRpZW50KHJnYmEoMTI5LCAxNDAsIDI0OCwgMC4wOCkgMXB4LCB0
cmFuc3BhcmVudCAxcHgpLAorICAgIGxpbmVhci1ncmFkaWVudCg5MGRlZywgcmdiYSgxMjksIDE0
MCwgMjQ4LCAwLjA4KSAxcHgsIHRyYW5zcGFyZW50IDFweCk7CisgIGJhY2tncm91bmQtc2l6ZTog
MjJweCAyMnB4OworICBtYXNrLWltYWdlOiBsaW5lYXItZ3JhZGllbnQoOTBkZWcsIHJnYmEoMCwg
MCwgMCwgMC45KSwgdHJhbnNwYXJlbnQgODUlKTsKKyAgcG9pbnRlci1ldmVudHM6IG5vbmU7Cit9
CisKKy5nb2R1Y2staGVyby1zY2FuIHsKKyAgcG9zaXRpb246IGFic29sdXRlOworICBpbnNldDog
MDsKKyAgYmFja2dyb3VuZDogbGluZWFyLWdyYWRpZW50KDE4MGRlZywgdHJhbnNwYXJlbnQsIHJn
YmEoMzQsIDIxMSwgMjM4LCAwLjEwKSwgdHJhbnNwYXJlbnQpOworICBoZWlnaHQ6IDQwJTsKKyAg
YW5pbWF0aW9uOiBnb2R1Y2stc2NhbiA1cyBlYXNlLWluLW91dCBpbmZpbml0ZTsKKyAgcG9pbnRl
ci1ldmVudHM6IG5vbmU7Cit9CisKKy5nb2R1Y2stYXJ0IHsKKyAgcG9zaXRpb246IHJlbGF0aXZl
OworICBtYXJnaW46IDA7CisgIGZvbnQtZmFtaWx5OiAnSmV0QnJhaW5zIE1vbm8nLCAnQ2FzY2Fk
aWEgTW9ubycsICdNZW5sbycsICdDb25zb2xhcycsICdEZWphVnUgU2FucyBNb25vJywgbW9ub3Nw
YWNlOworICBmb250LXNpemU6IGNsYW1wKDVweCwgMS4wNXZ3LCAxMnB4KTsKKyAgbGluZS1oZWln
aHQ6IDEuMDg7CisgIHdoaXRlLXNwYWNlOiBwcmU7CisgIGJhY2tncm91bmQ6IGxpbmVhci1ncmFk
aWVudCg5MGRlZywgIzIyZDNlZSAwJSwgIzgxOGNmOCAzNSUsICNjMDg0ZmMgNTUlLCAjZjQ3MmI2
IDc1JSwgIzIyZDNlZSAxMDAlKTsKKyAgYmFja2dyb3VuZC1zaXplOiAyNTAlIDEwMCU7CisgIC13
ZWJraXQtYmFja2dyb3VuZC1jbGlwOiB0ZXh0OworICBiYWNrZ3JvdW5kLWNsaXA6IHRleHQ7Cisg
IGNvbG9yOiB0cmFuc3BhcmVudDsKKyAgLXdlYmtpdC10ZXh0LWZpbGwtY29sb3I6IHRyYW5zcGFy
ZW50OworICBmaWx0ZXI6IGRyb3Atc2hhZG93KDAgMCA2cHggcmdiYSgxMjksIDE0MCwgMjQ4LCAw
LjU1KSk7CisgIGFuaW1hdGlvbjogZ29kdWNrLWZsb3cgN3MgbGluZWFyIGluZmluaXRlOworfQor
CisuZ29kdWNrLWhlcm8tbWV0YSB7CisgIHBvc2l0aW9uOiByZWxhdGl2ZTsKKyAgZGlzcGxheTog
ZmxleDsKKyAgZmxleC1kaXJlY3Rpb246IGNvbHVtbjsKKyAgYWxpZ24taXRlbXM6IGZsZXgtZW5k
OworICBnYXA6IDZweDsKKyAgZm9udC1mYW1pbHk6ICdKZXRCcmFpbnMgTW9ubycsICdDYXNjYWRp
YSBNb25vJywgJ01lbmxvJywgJ0NvbnNvbGFzJywgbW9ub3NwYWNlOworfQorCisuZ29kdWNrLWhl
cm8tdGFnIHsKKyAgZGlzcGxheTogaW5saW5lLWZsZXg7CisgIGFsaWduLWl0ZW1zOiBjZW50ZXI7
CisgIGdhcDogOHB4OworICBwYWRkaW5nOiA0cHggMTBweDsKKyAgYm9yZGVyLXJhZGl1czogOTk5
cHg7CisgIGZvbnQtc2l6ZTogMTFweDsKKyAgbGV0dGVyLXNwYWNpbmc6IDJweDsKKyAgY29sb3I6
ICNhNWYzZmM7CisgIGJhY2tncm91bmQ6IHJnYmEoMzQsIDIxMSwgMjM4LCAwLjA4KTsKKyAgYm9y
ZGVyOiAxcHggc29saWQgcmdiYSgzNCwgMjExLCAyMzgsIDAuMzUpOworfQorCisuZ29kdWNrLWRv
dCB7CisgIHdpZHRoOiA3cHg7CisgIGhlaWdodDogN3B4OworICBib3JkZXItcmFkaXVzOiA1MCU7
CisgIGJhY2tncm91bmQ6ICMyMmQzZWU7CisgIGJveC1zaGFkb3c6IDAgMCA4cHggIzIyZDNlZTsK
KyAgYW5pbWF0aW9uOiBnb2R1Y2stcHVsc2UgMS42cyBlYXNlLWluLW91dCBpbmZpbml0ZTsKK30K
KworLmdvZHVjay1oZXJvLXN1YiB7CisgIGZvbnQtc2l6ZTogMTJweDsKKyAgY29sb3I6IHJnYmEo
MTk5LCAyMTAsIDI1NCwgMC43NSk7CisgIGxldHRlci1zcGFjaW5nOiAwLjVweDsKK30KKworLmdv
ZHVjay1jdXJzb3IgeworICBtYXJnaW4tbGVmdDogMnB4OworICBjb2xvcjogI2Y0NzJiNjsKKyAg
YW5pbWF0aW9uOiBnb2R1Y2stYmxpbmsgMXMgc3RlcHMoMSkgaW5maW5pdGU7Cit9CisKK0BtZWRp
YSAobWF4LXdpZHRoOiA2NDBweCkgeworICAuZ29kdWNrLWhlcm8geworICAgIHBhZGRpbmc6IDE0
cHggMTZweDsKKyAgICBqdXN0aWZ5LWNvbnRlbnQ6IGNlbnRlcjsKKyAgfQorICAuZ29kdWNrLWhl
cm8tbWV0YSB7CisgICAgYWxpZ24taXRlbXM6IGNlbnRlcjsKKyAgfQorfQorCitAa2V5ZnJhbWVz
IGdvZHVjay1mbG93IHsKKyAgdG8geworICAgIGJhY2tncm91bmQtcG9zaXRpb246IDI1MCUgMDsK
KyAgfQorfQorCitAa2V5ZnJhbWVzIGdvZHVjay1zY2FuIHsKKyAgMCUgeworICAgIHRyYW5zZm9y
bTogdHJhbnNsYXRlWSgtMTEwJSk7CisgIH0KKyAgMTAwJSB7CisgICAgdHJhbnNmb3JtOiB0cmFu
c2xhdGVZKDI2MCUpOworICB9Cit9CisKK0BrZXlmcmFtZXMgZ29kdWNrLXB1bHNlIHsKKyAgNTAl
IHsKKyAgICBvcGFjaXR5OiAwLjM1OworICAgIHRyYW5zZm9ybTogc2NhbGUoMC44KTsKKyAgfQor
fQorCitAa2V5ZnJhbWVzIGdvZHVjay1ibGluayB7CisgIDUwJSB7CisgICAgb3BhY2l0eTogMDsK
KyAgfQorfQorCitAbWVkaWEgKHByZWZlcnMtcmVkdWNlZC1tb3Rpb246IHJlZHVjZSkgeworICAu
Z29kdWNrLXRleHQsCisgIC5nb2R1Y2stYXJ0LAorICAuZ29kdWNrLWhlcm8tc2NhbiwKKyAgLmdv
ZHVjay1kb3QsCisgIC5nb2R1Y2stY3Vyc29yIHsKKyAgICBhbmltYXRpb246IG5vbmU7CisgIH0K
K30KKworLyogVGhlIGxvZ2luIGNhcmQgc3R5bGVzIC5icmFuZC1uYW1lIHdpdGggaXRzIG93biBn
cmFkaWVudDsga2VlcCB0aGUgR09EVUNLIG9uZS4gKi8KKy5nb2R1Y2stdGV4dC5icmFuZC1uYW1l
LAorLmxvZ2luLWFwcC5pcy1kYXJrIC5nb2R1Y2stdGV4dC5icmFuZC1uYW1lIHsKKyAgZm9udC1z
aXplOiAzMnB4OworICBiYWNrZ3JvdW5kOiBsaW5lYXItZ3JhZGllbnQoOTBkZWcsICMyMmQzZWUs
ICM4MThjZjgsICNmNDcyYjYsICMyMmQzZWUpOworICBiYWNrZ3JvdW5kLXNpemU6IDMwMCUgMTAw
JTsKKyAgLXdlYmtpdC1iYWNrZ3JvdW5kLWNsaXA6IHRleHQ7CisgIGJhY2tncm91bmQtY2xpcDog
dGV4dDsKKyAgZmlsdGVyOiBkcm9wLXNoYWRvdygwIDAgMTBweCByZ2JhKDEyOSwgMTQwLCAyNDgs
IDAuNDUpKTsKK30KKworLmxvZ2luLWFwcCAuYnJhbmQtYWNjZW50LAorLmxvZ2luLWFwcC5pcy1k
YXJrIC5icmFuZC1hY2NlbnQgeworICB3aWR0aDogNjRweDsKKyAgYmFja2dyb3VuZDogbGluZWFy
LWdyYWRpZW50KDkwZGVnLCAjMjJkM2VlLCAjODE4Y2Y4LCAjZjQ3MmI2KTsKK30KZGlmZiAtLWdp
dCBhL2Zyb250ZW5kL3NyYy9sYXlvdXRzL0FwcFNpZGViYXIudHN4IGIvZnJvbnRlbmQvc3JjL2xh
eW91dHMvQXBwU2lkZWJhci50c3gKaW5kZXggZTg2Y2MyNi4uOWY3Yzg1MCAxMDA2NDQKLS0tIGEv
ZnJvbnRlbmQvc3JjL2xheW91dHMvQXBwU2lkZWJhci50c3gKKysrIGIvZnJvbnRlbmQvc3JjL2xh
eW91dHMvQXBwU2lkZWJhci50c3gKQEAgLTEzLDcgKzEzLDYgQEAgaW1wb3J0IHsKICAgRGF0YWJh
c2VPdXRsaW5lZCwKICAgRGlzY29yZE91dGxpbmVkLAogICBHaXRodWJPdXRsaW5lZCwKLSAgSGVh
cnRPdXRsaW5lZCwKICAgTG9nb3V0T3V0bGluZWQsCiAgIE1haWxPdXRsaW5lZCwKICAgTWVudU91
dGxpbmVkLApAQCAtMzUsOSArMzQsOSBAQCBpbXBvcnQgeyBwYXVzZUFuaW1hdGlvbnNVbnRpbExl
YXZlLCB1c2VUaGVtZSB9IGZyb20gJ0AvaG9va3MvdXNlVGhlbWUnOwogaW1wb3J0IHsgdXNlQWxs
U2V0dGluZ3MgfSBmcm9tICdAL2FwaS9xdWVyaWVzL3VzZUFsbFNldHRpbmdzJzsKIGltcG9ydCB7
IHVzZUNvbW1hbmRQYWxldHRlIH0gZnJvbSAnQC9jb21wb25lbnRzL2NvbW1hbmQtcGFsZXR0ZS91
c2VDb21tYW5kUGFsZXR0ZSc7CiBpbXBvcnQgeyBQQU5FTF9ST1VURVMgfSBmcm9tICdAL3JvdXRl
cy9wYW5lbFJvdXRlcyc7CitpbXBvcnQgeyBHb2R1Y2tXb3JkbWFyayB9IGZyb20gJ0AvY29tcG9u
ZW50cy9nb2R1Y2svR29kdWNrSGVybyc7CiBpbXBvcnQgJy4vQXBwU2lkZWJhci5jc3MnOwogCi1j
b25zdCBET05BVEVfVVJMID0gJ2h0dHBzOi8vZG9uYXRlLnNhbmFlaS5kZXYvJzsKIC8vIFRoZSBw
YWxldHRlIGxpc3RlbnMgZm9yIEN0cmwgYXMgd2VsbCBhcyBDbWQsIHNvIHRoZSBjaGlwIG11c3Qg
bm90IHNob3cgYQogLy8gTWFjIGdseXBoIHRvIHRoZSBMaW51eCBhbmQgV2luZG93cyBvcGVyYXRv
cnMgd2hvIGFyZSBtb3N0IG9mIHRoaXMgcGFuZWwncy4KIGNvbnN0IFNIT1JUQ1VUX01PRElGSUVS
ID0gL01hY3xpUGhvbmV8aVBhZHxpUG9kLy50ZXN0KG5hdmlnYXRvci51c2VyQWdlbnQpID8gJ+KM
mCcgOiAnQ3RybCc7CkBAIC01MCwyMCArNDksNiBAQCBjb25zdCBTSURFQkFSX1BJTk5FRF9LRVkg
PSAnc2lkZWJhci1waW5uZWQnOwogCiBsZXQgaG92ZXJlZEFjcm9zc1JlbW91bnRzID0gZmFsc2U7
CiAKLWZ1bmN0aW9uIERvbmF0ZUJ1dHRvbih7IGFyaWFMYWJlbCB9OiB7IGFyaWFMYWJlbDogc3Ry
aW5nIH0pIHsKLSAgcmV0dXJuICgKLSAgICA8YQotICAgICAgaHJlZj17RE9OQVRFX1VSTH0KLSAg
ICAgIHRhcmdldD0iX2JsYW5rIgotICAgICAgcmVsPSJub29wZW5lciBub3JlZmVycmVyIgotICAg
ICAgY2xhc3NOYW1lPSJzaWRlYmFyLWRvbmF0ZSIKLSAgICAgIGFyaWEtbGFiZWw9e2FyaWFMYWJl
bH0KLSAgICAgIHRpdGxlPXthcmlhTGFiZWx9Ci0gICAgPgotICAgICAgPEhlYXJ0T3V0bGluZWQg
YXJpYS1oaWRkZW4gLz4KLSAgICA8L2E+Ci0gICk7Ci19CiAKIGZ1bmN0aW9uIERvY3NCdXR0b24o
eyBhcmlhTGFiZWwgfTogeyBhcmlhTGFiZWw6IHN0cmluZyB9KSB7CiAgIHJldHVybiAoCkBAIC0z
NjcsNyArMzUyLDcgQEAgZXhwb3J0IGRlZmF1bHQgZnVuY3Rpb24gQXBwU2lkZWJhcigpIHsKICAg
ICAgID4KICAgICAgICAgPGRpdiBjbGFzc05hbWU9InNpZGVyLWJyYW5kIj4KICAgICAgICAgICA8
ZGl2IGNsYXNzTmFtZT0iYnJhbmQtYmxvY2siPgotICAgICAgICAgICAgPHNwYW4gY2xhc3NOYW1l
PSJicmFuZC10ZXh0Ij57cmFpbENvbGxhcHNlZCA/ICczWCcgOiAnM1gtVUknfTwvc3Bhbj4KKyAg
ICAgICAgICAgIDxHb2R1Y2tXb3JkbWFyayBzaG9ydD17cmFpbENvbGxhcHNlZH0gY2xhc3NOYW1l
PSJicmFuZC10ZXh0IiAvPgogICAgICAgICAgIDwvZGl2PgogICAgICAgICAgIHshcmFpbENvbGxh
cHNlZCAmJiAoCiAgICAgICAgICAgICA8ZGl2IGNsYXNzTmFtZT0iYnJhbmQtYWN0aW9ucyI+CkBA
IC0zODIsNyArMzY3LDYgQEAgZXhwb3J0IGRlZmF1bHQgZnVuY3Rpb24gQXBwU2lkZWJhcigpIHsK
ICAgICAgICAgICAgICAgICB7cGlubmVkID8gPFB1c2hwaW5GaWxsZWQgYXJpYS1oaWRkZW4gLz4g
OiA8UHVzaHBpbk91dGxpbmVkIGFyaWEtaGlkZGVuIC8+fQogICAgICAgICAgICAgICA8L2J1dHRv
bj4KICAgICAgICAgICAgICAgPERvY3NCdXR0b24gYXJpYUxhYmVsPXt0KCdtZW51LmRvY3MnKSB8
fCAnRG9jdW1lbnRhdGlvbid9IC8+Ci0gICAgICAgICAgICAgIDxEb25hdGVCdXR0b24gYXJpYUxh
YmVsPXt0KCdtZW51LmRvbmF0ZScpIHx8ICdEb25hdGUnfSAvPgogICAgICAgICAgICAgICA8VGhl
bWVDeWNsZUJ1dHRvbgogICAgICAgICAgICAgICAgIGlkPSJ0aGVtZS1jeWNsZSIKICAgICAgICAg
ICAgICAgICBpc0Rhcms9e2lzRGFya30KQEAgLTQ1NSwxMSArNDM5LDEwIEBAIGV4cG9ydCBkZWZh
dWx0IGZ1bmN0aW9uIEFwcFNpZGViYXIoKSB7CiAgICAgICA+CiAgICAgICAgIDxkaXYgY2xhc3NO
YW1lPSJkcmF3ZXItaGVhZGVyIj4KICAgICAgICAgICA8ZGl2IGNsYXNzTmFtZT0iYnJhbmQtYmxv
Y2siPgotICAgICAgICAgICAgPHNwYW4gY2xhc3NOYW1lPSJkcmF3ZXItYnJhbmQiPjNYLVVJPC9z
cGFuPgorICAgICAgICAgICAgPEdvZHVja1dvcmRtYXJrIGNsYXNzTmFtZT0iZHJhd2VyLWJyYW5k
IiAvPgogICAgICAgICAgIDwvZGl2PgogICAgICAgICAgIDxkaXYgY2xhc3NOYW1lPSJkcmF3ZXIt
aGVhZGVyLWFjdGlvbnMiPgogICAgICAgICAgICAgPERvY3NCdXR0b24gYXJpYUxhYmVsPXt0KCdt
ZW51LmRvY3MnKSB8fCAnRG9jdW1lbnRhdGlvbid9IC8+Ci0gICAgICAgICAgICA8RG9uYXRlQnV0
dG9uIGFyaWFMYWJlbD17dCgnbWVudS5kb25hdGUnKSB8fCAnRG9uYXRlJ30gLz4KICAgICAgICAg
ICAgIDxUaGVtZUN5Y2xlQnV0dG9uCiAgICAgICAgICAgICAgIGlkPSJ0aGVtZS1jeWNsZS1kcmF3
ZXIiCiAgICAgICAgICAgICAgIGlzRGFyaz17aXNEYXJrfQpkaWZmIC0tZ2l0IGEvZnJvbnRlbmQv
c3JjL2xpYi94cmF5L2luYm91bmQtbGluay50cyBiL2Zyb250ZW5kL3NyYy9saWIveHJheS9pbmJv
dW5kLWxpbmsudHMKaW5kZXggZTUwZjRjZi4uMjE5MDg1YyAxMDA2NDQKLS0tIGEvZnJvbnRlbmQv
c3JjL2xpYi94cmF5L2luYm91bmQtbGluay50cworKysgYi9mcm9udGVuZC9zcmMvbGliL3hyYXkv
aW5ib3VuZC1saW5rLnRzCkBAIC05ODksNyArOTg5LDEwIEBAIGV4cG9ydCBmdW5jdGlvbiBnZW5U
dWljTGluayhpbnB1dDogR2VuVHVpY0xpbmtJbnB1dCk6IHN0cmluZyB7CiAgICAgKHNlcnZlci51
ZHBfcmVsYXlfbW9kZSBhcyBzdHJpbmcpIHx8IChyYXdTZXR0aW5ncy51ZHBfcmVsYXlfbW9kZSBh
cyBzdHJpbmcpIHx8ICduYXRpdmUnOwogICB1cmwuc2VhcmNoUGFyYW1zLnNldCgndWRwX3JlbGF5
X21vZGUnLCB1ZHBSZWxheSk7CiAKLSAgY29uc3QgYWxsb3dJbnNlY3VyZSA9IGV4dGVybmFsUHJv
eHk/LmFsbG93SW5zZWN1cmUgPyAnMScgOiAnMCc7CisgIC8vIFNlbGYtc2lnbmVkIGNlcnRzIGZy
b20gdGhlIHByb3RvY29sIHRlbXBsYXRlcyBjYW5ub3QgYmUgdmVyaWZpZWQsIGFuZCBUVUlDCisg
IC8vIGxpbmtzIGhhdmUgbm8gcGluIHBhcmFtZXRlciwgc28gdGhvc2UgbGlua3MgbXVzdCBza2lw
IHZlcmlmaWNhdGlvbi4KKyAgY29uc3Qgc2VsZlNpZ25lZCA9IFN0cmluZyhzZXJ2ZXIuY2VydGlm
aWNhdGUgPz8gJycpLmluY2x1ZGVzKCcvY2VydHMvc2VsZnNpZ25lZC0nKTsKKyAgY29uc3QgYWxs
b3dJbnNlY3VyZSA9IGV4dGVybmFsUHJveHk/LmFsbG93SW5zZWN1cmUgfHwgc2VsZlNpZ25lZCA/
ICcxJyA6ICcwJzsKICAgdXJsLnNlYXJjaFBhcmFtcy5zZXQoJ2FsbG93X2luc2VjdXJlJywgYWxs
b3dJbnNlY3VyZSk7CiAKICAgaWYgKHJlbWFyaykgewpkaWZmIC0tZ2l0IGEvZnJvbnRlbmQvc3Jj
L3BhZ2VzL2luYm91bmRzL0luYm91bmRUZW1wbGF0ZU1vZGFsLnRzeCBiL2Zyb250ZW5kL3NyYy9w
YWdlcy9pbmJvdW5kcy9JbmJvdW5kVGVtcGxhdGVNb2RhbC50c3gKbmV3IGZpbGUgbW9kZSAxMDA2
NDQKaW5kZXggMDAwMDAwMC4uZjZlYzhkMAotLS0gL2Rldi9udWxsCisrKyBiL2Zyb250ZW5kL3Ny
Yy9wYWdlcy9pbmJvdW5kcy9JbmJvdW5kVGVtcGxhdGVNb2RhbC50c3gKQEAgLTAsMCArMSw1MjMg
QEAKK2ltcG9ydCB7IHVzZUNhbGxiYWNrLCB1c2VFZmZlY3QsIHVzZVN0YXRlIH0gZnJvbSAncmVh
Y3QnOworaW1wb3J0IHsgdXNlVHJhbnNsYXRpb24gfSBmcm9tICdyZWFjdC1pMThuZXh0JzsKK2lt
cG9ydCB7CisgIEFsZXJ0LAorICBCdXR0b24sCisgIEZvcm0sCisgIElucHV0LAorICBJbnB1dE51
bWJlciwKKyAgbWVzc2FnZSwKKyAgTW9kYWwsCisgIFNlbGVjdCwKKyAgU3BhY2UsCisgIFRhZywK
KyAgVG9vbHRpcCwKKyAgVHlwb2dyYXBoeSwKK30gZnJvbSAnYW50ZCc7CitpbXBvcnQgeyBSYWRh
ckNoYXJ0T3V0bGluZWQsIFN5bmNPdXRsaW5lZCB9IGZyb20gJ0BhbnQtZGVzaWduL2ljb25zJzsK
KworaW1wb3J0IHsgSHR0cFV0aWwsIFJhbmRvbVV0aWwgfSBmcm9tICdAL3V0aWxzJzsKK2ltcG9y
dCB7CisgIGNyZWF0ZURlZmF1bHRIeXN0ZXJpYUNsaWVudCwKKyAgY3JlYXRlRGVmYXVsdEh5c3Rl
cmlhSW5ib3VuZFNldHRpbmdzLAorICBjcmVhdGVEZWZhdWx0VHJvamFuQ2xpZW50LAorICBjcmVh
dGVEZWZhdWx0VHJvamFuSW5ib3VuZFNldHRpbmdzLAorICBjcmVhdGVEZWZhdWx0VHVpY0NsaWVu
dCwKKyAgY3JlYXRlRGVmYXVsdFR1aWNJbmJvdW5kU2V0dGluZ3MsCisgIGNyZWF0ZURlZmF1bHRW
bGVzc0NsaWVudCwKKyAgY3JlYXRlRGVmYXVsdFZsZXNzSW5ib3VuZFNldHRpbmdzLAorfSBmcm9t
ICdAL2xpYi94cmF5L2luYm91bmQtZGVmYXVsdHMnOworaW1wb3J0IHsKKyAgY3JlYXRlSHlzdGVy
aWFUbHNTZXR0aW5nc1dpdGhEZWZhdWx0Q2VydCwKKyAgY3JlYXRlVGxzU2V0dGluZ3NXaXRoRGVm
YXVsdENlcnQsCit9IGZyb20gJ0AvbGliL3hyYXkvaW5ib3VuZC10bHMtZGVmYXVsdHMnOworaW1w
b3J0IHsgZm9ybVZhbHVlc1RvV2lyZVBheWxvYWQsIHJhd0luYm91bmRUb0Zvcm1WYWx1ZXMgfSBm
cm9tICdAL2xpYi94cmF5L2luYm91bmQtZm9ybS1hZGFwdGVyJzsKK2ltcG9ydCB7IGNvbXBvc2VJ
bmJvdW5kVGFnIH0gZnJvbSAnQC9saWIveHJheS9pbmJvdW5kLXRhZyc7CitpbXBvcnQgeyBJbmJv
dW5kRm9ybVNjaGVtYSB9IGZyb20gJ0Avc2NoZW1hcy9mb3Jtcy9pbmJvdW5kLWZvcm0nOworaW1w
b3J0IHsgU25pZmZpbmdTY2hlbWEgfSBmcm9tICdAL3NjaGVtYXMvcHJpbWl0aXZlcy9zbmlmZmlu
Zyc7CitpbXBvcnQgeyBUY3BTdHJlYW1TZXR0aW5nc1NjaGVtYSB9IGZyb20gJ0Avc2NoZW1hcy9w
cm90b2NvbHMvc3RyZWFtL3RjcCc7CitpbXBvcnQgeyBIeXN0ZXJpYVN0cmVhbVNldHRpbmdzU2No
ZW1hIH0gZnJvbSAnQC9zY2hlbWFzL3Byb3RvY29scy9zdHJlYW0vaHlzdGVyaWEnOworaW1wb3J0
IHsgUmVhbGl0eVN0cmVhbVNldHRpbmdzU2NoZW1hIH0gZnJvbSAnQC9zY2hlbWFzL3Byb3RvY29s
cy9zZWN1cml0eS9yZWFsaXR5JzsKK2ltcG9ydCB0eXBlIHsgUmVhbGl0eVNjYW5SZXN1bHQgfSBm
cm9tICdAL2dlbmVyYXRlZC90eXBlcyc7CisKK3R5cGUgUmF3ID0gUmVjb3JkPHN0cmluZywgdW5r
bm93bj47CisKK3R5cGUgSXRlbUtleSA9ICd2bGVzc19yZWFsaXR5JyB8ICd0cm9qYW5fdGxzJyB8
ICdoeXN0ZXJpYTInIHwgJ3R1aWMnOwordHlwZSBUZW1wbGF0ZUtleSA9ICdhbGwnIHwgSXRlbUtl
eSB8ICdhbnl0bHMnOworCitpbnRlcmZhY2UgVGVtcGxhdGVJdGVtIHsKKyAga2V5OiBJdGVtS2V5
OworICBsYWJlbDogc3RyaW5nOworICByZW1hcms6IHN0cmluZzsKKyAgcHJvdG9jb2w6IHN0cmlu
ZzsKKyAgcG9ydDogbnVtYmVyOworfQorCitpbnRlcmZhY2UgU2VsZlNpZ25lZENlcnQgeworICBj
ZXJ0OiBzdHJpbmc7CisgIGtleTogc3RyaW5nOworICBzaGEyNTY6IHN0cmluZzsKKyAgY2VydEZp
bGU6IHN0cmluZzsKKyAga2V5RmlsZTogc3RyaW5nOworfQorCitpbnRlcmZhY2UgSW5ib3VuZFRl
bXBsYXRlTW9kYWxQcm9wcyB7CisgIG9wZW46IGJvb2xlYW47CisgIG9uQ2xvc2U6ICgpID0+IHZv
aWQ7CisgIHVzZWRQb3J0czogbnVtYmVyW107CisgIG9uQ3JlYXRlZDogKCkgPT4gdm9pZDsKK30K
KworY29uc3QgSVRFTVM6IFJlY29yZDxJdGVtS2V5LCBPbWl0PFRlbXBsYXRlSXRlbSwgJ3BvcnQn
Pj4gPSB7CisgIHZsZXNzX3JlYWxpdHk6IHsKKyAgICBrZXk6ICd2bGVzc19yZWFsaXR5JywKKyAg
ICBsYWJlbDogJ1ZMRVNTICsgUmVhbGl0eSAoVmlzaW9uKScsCisgICAgcmVtYXJrOiAnVkxFU1Mt
UmVhbGl0eScsCisgICAgcHJvdG9jb2w6ICd2bGVzcycsCisgIH0sCisgIHRyb2phbl90bHM6IHsg
a2V5OiAndHJvamFuX3RscycsIGxhYmVsOiAnVHJvamFuJywgcmVtYXJrOiAnVHJvamFuLVRMUycs
IHByb3RvY29sOiAndHJvamFuJyB9LAorICBoeXN0ZXJpYTI6IHsga2V5OiAnaHlzdGVyaWEyJywg
bGFiZWw6ICdIeXN0ZXJpYTInLCByZW1hcms6ICdIeXN0ZXJpYTInLCBwcm90b2NvbDogJ2h5c3Rl
cmlhJyB9LAorICB0dWljOiB7IGtleTogJ3R1aWMnLCBsYWJlbDogJ1RVSUMgdjUnLCByZW1hcms6
ICdUVUlDJywgcHJvdG9jb2w6ICd0dWljJyB9LAorfTsKKworY29uc3QgQUxMX0tFWVM6IEl0ZW1L
ZXlbXSA9IFsndmxlc3NfcmVhbGl0eScsICd0cm9qYW5fdGxzJywgJ2h5c3RlcmlhMicsICd0dWlj
J107Citjb25zdCBTRUxGX1NJR05FRDogSXRlbUtleVtdID0gWyd0cm9qYW5fdGxzJywgJ2h5c3Rl
cmlhMicsICd0dWljJ107CisKK2Z1bmN0aW9uIHBlbUxpbmVzKHBlbTogc3RyaW5nKTogc3RyaW5n
W10geworICByZXR1cm4gcGVtLnNwbGl0KCdcbicpLmZpbHRlcigobGluZSkgPT4gbGluZS50cmlt
KCkgIT09ICcnKTsKK30KKworLy8gSW5saW5lIGNlcnRpZmljYXRlLCB0aGUgc2FtZSBzaGFwZSB0
aGUgVExTIGZvcm0gcHJvZHVjZXMgd2l0aCAidXNlRmlsZSIgb2ZmLgorZnVuY3Rpb24gd2l0aElu
bGluZUNlcnQodGxzOiBSYXcsIGNlcnQ6IFNlbGZTaWduZWRDZXJ0LCBzbmk6IHN0cmluZyk6IFJh
dyB7CisgIGNvbnN0IGNlcnRzID0gQXJyYXkuaXNBcnJheSh0bHMuY2VydGlmaWNhdGVzKSA/ICh0
bHMuY2VydGlmaWNhdGVzIGFzIFJhd1tdKSA6IFtdOworICBjb25zdCBiYXNlID0gY2VydHNbMF0g
Pz8ge307CisgIHRscy5jZXJ0aWZpY2F0ZXMgPSBbCisgICAgeworICAgICAgLi4uYmFzZSwKKyAg
ICAgIHVzZUZpbGU6IGZhbHNlLAorICAgICAgY2VydGlmaWNhdGVGaWxlOiAnJywKKyAgICAgIGtl
eUZpbGU6ICcnLAorICAgICAgY2VydGlmaWNhdGU6IHBlbUxpbmVzKGNlcnQuY2VydCksCisgICAg
ICBrZXk6IHBlbUxpbmVzKGNlcnQua2V5KSwKKyAgICB9LAorICBdOworICB0bHMuc2VydmVyTmFt
ZSA9IHNuaTsKKyAgY29uc3Qgc2V0dGluZ3MgPQorICAgIHRscy5zZXR0aW5ncyAmJiB0eXBlb2Yg
dGxzLnNldHRpbmdzID09PSAnb2JqZWN0JyAmJiAhQXJyYXkuaXNBcnJheSh0bHMuc2V0dGluZ3Mp
CisgICAgICA/IHsgLi4uKHRscy5zZXR0aW5ncyBhcyBSYXcpIH0KKyAgICAgIDoge307CisgIC8v
IENsaWVudHMgcGluIHRoZSBzZWxmLXNpZ25lZCBjZXJ0aWZpY2F0ZSAoc2hhcmUtbGluayAicGNz
IikgaW5zdGVhZCBvZiBhbGxvd0luc2VjdXJlLgorICBzZXR0aW5ncy5waW5uZWRQZWVyQ2VydFNo
YTI1NiA9IFtjZXJ0LnNoYTI1Nl07CisgIHRscy5zZXR0aW5ncyA9IHNldHRpbmdzOworICByZXR1
cm4gdGxzOworfQorCitleHBvcnQgaW50ZXJmYWNlIFRlbXBsYXRlQ29udGV4dCB7CisgIHJlYWxp
dHlUYXJnZXQ6IHN0cmluZzsKKyAgcmVhbGl0eU5hbWVzOiBzdHJpbmdbXTsKKyAgc25pOiBzdHJp
bmc7CisgIGtleXM/OiB7IHByaXZhdGVLZXk6IHN0cmluZzsgcHVibGljS2V5OiBzdHJpbmcgfTsK
KyAgY2VydD86IFNlbGZTaWduZWRDZXJ0OworfQorCisvLyBCdWlsZHMgc2V0dGluZ3Mvc3RyZWFt
U2V0dGluZ3MgZm9yIG9uZSB0ZW1wbGF0ZSwgbWlycm9yaW5nIHdoYXQgdGhlIGluYm91bmQKKy8v
IGZvcm0gc2V0cyB3aGVuIHRoYXQgcHJvdG9jb2wgYW5kIHNlY3VyaXR5IGFyZSBwaWNrZWQgYnkg
aGFuZC4KK2V4cG9ydCBmdW5jdGlvbiBidWlsZFRlbXBsYXRlSW5ib3VuZChrZXk6IEl0ZW1LZXks
IGN0eDogVGVtcGxhdGVDb250ZXh0KTogUmF3IHsKKyAgY29uc3QgdGNwID0gVGNwU3RyZWFtU2V0
dGluZ3NTY2hlbWEucGFyc2UoeyBoZWFkZXI6IHsgdHlwZTogJ25vbmUnIH0gfSk7CisgIGlmIChr
ZXkgPT09ICd2bGVzc19yZWFsaXR5JykgeworICAgIGlmICghY3R4LmtleXMpIHRocm93IG5ldyBF
cnJvcigneDI1NTE5Jyk7CisgICAgY29uc3QgcmVhbGl0eSA9IFJlYWxpdHlTdHJlYW1TZXR0aW5n
c1NjaGVtYS5wYXJzZSh7fSkgYXMgUmF3OworICAgIGNvbnN0IGhvc3QgPSBjdHgucmVhbGl0eVRh
cmdldC5zcGxpdCgnOicpWzBdID8/ICcnOworICAgIHJlYWxpdHkudGFyZ2V0ID0gY3R4LnJlYWxp
dHlUYXJnZXQ7CisgICAgcmVhbGl0eS5zZXJ2ZXJOYW1lcyA9IGN0eC5yZWFsaXR5TmFtZXMubGVu
Z3RoID4gMCA/IGN0eC5yZWFsaXR5TmFtZXMgOiBbaG9zdF07CisgICAgcmVhbGl0eS5zaG9ydElk
cyA9IFJhbmRvbVV0aWwucmFuZG9tU2hvcnRJZHMoKQorICAgICAgLnNwbGl0KCcsJykKKyAgICAg
IC5tYXAoKHMpID0+IHMudHJpbSgpKQorICAgICAgLmZpbHRlcihCb29sZWFuKTsKKyAgICByZWFs
aXR5LnByaXZhdGVLZXkgPSBjdHgua2V5cy5wcml2YXRlS2V5OworICAgIGNvbnN0IGNsaWVudFNp
ZGUgPSB7IC4uLihyZWFsaXR5LnNldHRpbmdzIGFzIFJhdykgfTsKKyAgICBjbGllbnRTaWRlLnB1
YmxpY0tleSA9IGN0eC5rZXlzLnB1YmxpY0tleTsKKyAgICBjbGllbnRTaWRlLnNwaWRlclggPSBg
LyR7UmFuZG9tVXRpbC5yYW5kb21TZXEoMTUpfWA7CisgICAgcmVhbGl0eS5zZXR0aW5ncyA9IGNs
aWVudFNpZGU7CisgICAgcmV0dXJuIHsKKyAgICAgIHNldHRpbmdzOiB7CisgICAgICAgIC4uLmNy
ZWF0ZURlZmF1bHRWbGVzc0luYm91bmRTZXR0aW5ncygpLAorICAgICAgICBjbGllbnRzOiBbY3Jl
YXRlRGVmYXVsdFZsZXNzQ2xpZW50KHsgZmxvdzogJ3h0bHMtcnByeC12aXNpb24nIH0pXSwKKyAg
ICAgIH0sCisgICAgICBzdHJlYW1TZXR0aW5nczogeyBuZXR3b3JrOiAndGNwJywgc2VjdXJpdHk6
ICdyZWFsaXR5JywgdGNwU2V0dGluZ3M6IHRjcCwgcmVhbGl0eVNldHRpbmdzOiByZWFsaXR5IH0s
CisgICAgfTsKKyAgfQorICBjb25zdCBjZXJ0ID0gY3R4LmNlcnQ7CisgIGlmICghY2VydCkgdGhy
b3cgbmV3IEVycm9yKCdjZXJ0aWZpY2F0ZScpOworICBpZiAoa2V5ID09PSAndHJvamFuX3Rscycp
IHsKKyAgICByZXR1cm4geworICAgICAgc2V0dGluZ3M6IHsgLi4uY3JlYXRlRGVmYXVsdFRyb2ph
bkluYm91bmRTZXR0aW5ncygpLCBjbGllbnRzOiBbY3JlYXRlRGVmYXVsdFRyb2phbkNsaWVudCgp
XSB9LAorICAgICAgc3RyZWFtU2V0dGluZ3M6IHsKKyAgICAgICAgbmV0d29yazogJ3RjcCcsCisg
ICAgICAgIHNlY3VyaXR5OiAndGxzJywKKyAgICAgICAgdGNwU2V0dGluZ3M6IHRjcCwKKyAgICAg
ICAgdGxzU2V0dGluZ3M6IHdpdGhJbmxpbmVDZXJ0KGNyZWF0ZVRsc1NldHRpbmdzV2l0aERlZmF1
bHRDZXJ0KCd0Y3AnKSwgY2VydCwgY3R4LnNuaSksCisgICAgICB9LAorICAgIH07CisgIH0KKyAg
aWYgKGtleSA9PT0gJ2h5c3RlcmlhMicpIHsKKyAgICByZXR1cm4geworICAgICAgc2V0dGluZ3M6
IHsKKyAgICAgICAgLi4uY3JlYXRlRGVmYXVsdEh5c3RlcmlhSW5ib3VuZFNldHRpbmdzKCksCisg
ICAgICAgIGNsaWVudHM6IFtjcmVhdGVEZWZhdWx0SHlzdGVyaWFDbGllbnQoKV0sCisgICAgICB9
LAorICAgICAgc3RyZWFtU2V0dGluZ3M6IHsKKyAgICAgICAgbmV0d29yazogJ2h5c3RlcmlhJywK
KyAgICAgICAgc2VjdXJpdHk6ICd0bHMnLAorICAgICAgICBoeXN0ZXJpYVNldHRpbmdzOiBIeXN0
ZXJpYVN0cmVhbVNldHRpbmdzU2NoZW1hLnBhcnNlKHt9KSwKKyAgICAgICAgdGxzU2V0dGluZ3M6
IHdpdGhJbmxpbmVDZXJ0KGNyZWF0ZUh5c3RlcmlhVGxzU2V0dGluZ3NXaXRoRGVmYXVsdENlcnQo
KSwgY2VydCwgY3R4LnNuaSksCisgICAgICAgIGZpbmFsbWFzazogeworICAgICAgICAgIHRjcDog
W10sCisgICAgICAgICAgdWRwOiBbeyB0eXBlOiAnc2FsYW1hbmRlcicsIHNldHRpbmdzOiB7IHBh
c3N3b3JkOiBSYW5kb21VdGlsLnJhbmRvbUxvd2VyQW5kTnVtKDE2KSB9IH1dLAorICAgICAgICB9
LAorICAgICAgfSwKKyAgICB9OworICB9CisgIC8vIFRVSUMgcnVucyBvdXRzaWRlIFhyYXkgYW5k
IHJlYWRzIGl0cyBjZXJ0aWZpY2F0ZSBmcm9tIGZpbGVzLgorICBjb25zdCB0dWljID0gY3JlYXRl
RGVmYXVsdFR1aWNJbmJvdW5kU2V0dGluZ3MoKSBhcyB1bmtub3duIGFzIFJhdzsKKyAgdHVpYy5z
ZXJ2ZXIgPSB7CisgICAgLi4uKHR1aWMuc2VydmVyIGFzIFJhdyksCisgICAgY2VydGlmaWNhdGU6
IGNlcnQuY2VydEZpbGUsCisgICAgcHJpdmF0ZV9rZXk6IGNlcnQua2V5RmlsZSwKKyAgICBzbmk6
IGN0eC5zbmksCisgIH07CisgIHR1aWMuY2xpZW50cyA9IFtjcmVhdGVEZWZhdWx0VHVpY0NsaWVu
dCgpXTsKKyAgcmV0dXJuIHsKKyAgICBzZXR0aW5nczogdHVpYywKKyAgICBzdHJlYW1TZXR0aW5n
czogeyBuZXR3b3JrOiAndGNwJywgc2VjdXJpdHk6ICdub25lJywgdGNwU2V0dGluZ3M6IHRjcCB9
LAorICB9OworfQorCisvLyBSdW5zIHRoZSBidWlsdCBpbmJvdW5kIHRocm91Z2ggdGhlIHNhbWUg
c2NoZW1hIGFuZCB3aXJlIGFkYXB0ZXIgYXMgdGhlIGZvcm0uCitleHBvcnQgZnVuY3Rpb24gdGVt
cGxhdGVQYXlsb2FkKAorICBpdGVtOiBQaWNrPFRlbXBsYXRlSXRlbSwgJ3Byb3RvY29sJyB8ICdw
b3J0Jz4sCisgIGJ1aWx0OiBSYXcsCisgIHJlbWFyazogc3RyaW5nLAorKTogeyBwYXlsb2FkPzog
UmV0dXJuVHlwZTx0eXBlb2YgZm9ybVZhbHVlc1RvV2lyZVBheWxvYWQ+OyBlcnJvcj86IHN0cmlu
ZzsgaXNzdWVzPzogdW5rbm93biB9IHsKKyAgY29uc3Qgc2V0dGluZ3MgPSBidWlsdC5zZXR0aW5n
cyBhcyBSYXc7CisgIGNvbnN0IHN0cmVhbVNldHRpbmdzID0gYnVpbHQuc3RyZWFtU2V0dGluZ3Mg
YXMgUmF3OworICBjb25zdCB2YWx1ZXMgPSByYXdJbmJvdW5kVG9Gb3JtVmFsdWVzKHsKKyAgICBw
cm90b2NvbDogaXRlbS5wcm90b2NvbCwKKyAgICBzZXR0aW5ncywKKyAgICBzdHJlYW1TZXR0aW5n
cywKKyAgICBzbmlmZmluZzogU25pZmZpbmdTY2hlbWEucGFyc2Uoe30pLAorICAgIHBvcnQ6IGl0
ZW0ucG9ydCwKKyAgICBsaXN0ZW46ICcnLAorICAgIHRhZzogY29tcG9zZUluYm91bmRUYWcoewor
ICAgICAgcG9ydDogaXRlbS5wb3J0LAorICAgICAgbm9kZUlkOiBudWxsLAorICAgICAgcHJvdG9j
b2w6IGl0ZW0ucHJvdG9jb2wsCisgICAgICBzdHJlYW1TZXR0aW5ncywKKyAgICAgIHNldHRpbmdz
LAorICAgIH0pLAorICAgIHJlbWFyaywKKyAgICBlbmFibGU6IHRydWUsCisgICAgdHJhZmZpY1Jl
c2V0OiAnbmV2ZXInLAorICAgIHNoYXJlQWRkclN0cmF0ZWd5OiAnbGlzdGVuJywKKyAgfSk7Cisg
IGNvbnN0IHBhcnNlZCA9IEluYm91bmRGb3JtU2NoZW1hLnNhZmVQYXJzZSh2YWx1ZXMpOworICBp
ZiAoIXBhcnNlZC5zdWNjZXNzKSB7CisgICAgY29uc3QgaXNzdWUgPSBwYXJzZWQuZXJyb3IuaXNz
dWVzWzBdOworICAgIHJldHVybiB7CisgICAgICBlcnJvcjogYCR7aXNzdWU/LnBhdGguam9pbign
LicpID8/ICcnfSAke2lzc3VlPy5tZXNzYWdlID8/ICcnfWAudHJpbSgpLAorICAgICAgaXNzdWVz
OiBwYXJzZWQuZXJyb3IuaXNzdWVzLAorICAgIH07CisgIH0KKyAgcmV0dXJuIHsgcGF5bG9hZDog
Zm9ybVZhbHVlc1RvV2lyZVBheWxvYWQocGFyc2VkLmRhdGEpIH07Cit9CisKK2V4cG9ydCBkZWZh
dWx0IGZ1bmN0aW9uIEluYm91bmRUZW1wbGF0ZU1vZGFsKHsKKyAgb3BlbiwKKyAgb25DbG9zZSwK
KyAgdXNlZFBvcnRzLAorICBvbkNyZWF0ZWQsCit9OiBJbmJvdW5kVGVtcGxhdGVNb2RhbFByb3Bz
KSB7CisgIGNvbnN0IHsgdCB9ID0gdXNlVHJhbnNsYXRpb24oKTsKKyAgY29uc3QgW21lc3NhZ2VB
cGksIGNvbnRleHRIb2xkZXJdID0gbWVzc2FnZS51c2VNZXNzYWdlKCk7CisgIGNvbnN0IFt0ZW1w
bGF0ZSwgc2V0VGVtcGxhdGVdID0gdXNlU3RhdGU8VGVtcGxhdGVLZXk+KCdhbGwnKTsKKyAgY29u
c3QgW3JlbWFya1ByZWZpeCwgc2V0UmVtYXJrUHJlZml4XSA9IHVzZVN0YXRlKCcnKTsKKyAgY29u
c3QgW2l0ZW1zLCBzZXRJdGVtc10gPSB1c2VTdGF0ZTxUZW1wbGF0ZUl0ZW1bXT4oW10pOworICBj
b25zdCBbcG9ydExvYWRpbmcsIHNldFBvcnRMb2FkaW5nXSA9IHVzZVN0YXRlKGZhbHNlKTsKKyAg
Y29uc3QgW3JlYWxpdHlUYXJnZXQsIHNldFJlYWxpdHlUYXJnZXRdID0gdXNlU3RhdGUoJycpOwor
ICBjb25zdCBbcmVhbGl0eU5hbWVzLCBzZXRSZWFsaXR5TmFtZXNdID0gdXNlU3RhdGU8c3RyaW5n
W10+KFtdKTsKKyAgY29uc3QgW3NjYW4sIHNldFNjYW5dID0gdXNlU3RhdGU8UmVhbGl0eVNjYW5S
ZXN1bHQgfCBudWxsPihudWxsKTsKKyAgY29uc3QgW3NjYW5uaW5nLCBzZXRTY2FubmluZ10gPSB1
c2VTdGF0ZShmYWxzZSk7CisgIGNvbnN0IFtzbmksIHNldFNuaV0gPSB1c2VTdGF0ZSgnd3d3LmJp
bmcuY29tJyk7CisgIGNvbnN0IFtjcmVhdGluZywgc2V0Q3JlYXRpbmddID0gdXNlU3RhdGUoZmFs
c2UpOworCisgIGNvbnN0IHJhbmRvbVBvcnRzID0gdXNlQ2FsbGJhY2soCisgICAgYXN5bmMgKGxp
c3Q6IFRlbXBsYXRlSXRlbVtdKSA9PiB7CisgICAgICBzZXRQb3J0TG9hZGluZyh0cnVlKTsKKyAg
ICAgIGNvbnN0IG1zZyA9IGF3YWl0IEh0dHBVdGlsLnBvc3Q8bnVtYmVyW10+KAorICAgICAgICAn
L3BhbmVsL2FwaS94cmF5L3JlbGF5L2ZyZWVQb3J0cycsCisgICAgICAgIHsgY291bnQ6IGxpc3Qu
bGVuZ3RoLCBleGNsdWRlOiB1c2VkUG9ydHMuam9pbignLCcpIH0sCisgICAgICAgIHsgc2lsZW50
OiB0cnVlIH0sCisgICAgICApOworICAgICAgc2V0UG9ydExvYWRpbmcoZmFsc2UpOworICAgICAg
Y29uc3QgcG9ydHMgPSBtc2cuc3VjY2VzcyAmJiBBcnJheS5pc0FycmF5KG1zZy5vYmopID8gbXNn
Lm9iaiA6IFtdOworICAgICAgc2V0SXRlbXMoCisgICAgICAgIGxpc3QubWFwKChpdGVtLCBpKSA9
PiAoeworICAgICAgICAgIC4uLml0ZW0sCisgICAgICAgICAgcG9ydDogcG9ydHNbaV0gPz8gUmFu
ZG9tVXRpbC5yYW5kb21JbnRlZ2VyKDIwMDAwLCA2MDAwMCksCisgICAgICAgIH0pKSwKKyAgICAg
ICk7CisgICAgfSwKKyAgICBbdXNlZFBvcnRzXSwKKyAgKTsKKworICBjb25zdCBzY2FuUmVhbGl0
eSA9IHVzZUNhbGxiYWNrKGFzeW5jICgpID0+IHsKKyAgICBzZXRTY2FubmluZyh0cnVlKTsKKyAg
ICBjb25zdCBtc2cgPSBhd2FpdCBIdHRwVXRpbC5wb3N0PFJlYWxpdHlTY2FuUmVzdWx0W10+KAor
ICAgICAgJy9wYW5lbC9hcGkvc2VydmVyL3NjYW5SZWFsaXR5VGFyZ2V0cycsCisgICAgICB7fSwK
KyAgICAgIHsgc2lsZW50OiB0cnVlIH0sCisgICAgKTsKKyAgICBzZXRTY2FubmluZyhmYWxzZSk7
CisgICAgY29uc3QgcmVzdWx0cyA9IG1zZy5zdWNjZXNzICYmIEFycmF5LmlzQXJyYXkobXNnLm9i
aikgPyBtc2cub2JqIDogW107CisgICAgY29uc3QgYmVzdCA9IHJlc3VsdHMuZmluZCgocikgPT4g
ci5mZWFzaWJsZSkgPz8gbnVsbDsKKyAgICBzZXRTY2FuKGJlc3QpOworICAgIGlmIChiZXN0KSB7
CisgICAgICBzZXRSZWFsaXR5VGFyZ2V0KGJlc3QudGFyZ2V0KTsKKyAgICAgIGNvbnN0IG5hbWVz
ID0KKyAgICAgICAgKGJlc3QuY2VydFZhbGlkIHx8IGJlc3QuY2VydENoYWluVmFsaWQpICYmIGJl
c3Quc2VydmVyTmFtZXM/Lmxlbmd0aAorICAgICAgICAgID8gYmVzdC5zZXJ2ZXJOYW1lcworICAg
ICAgICAgIDogW2Jlc3QuaG9zdF07CisgICAgICBzZXRSZWFsaXR5TmFtZXMobmFtZXMpOworICAg
ICAgc2V0U25pKG5hbWVzWzBdID8/ICd3d3cuYmluZy5jb20nKTsKKyAgICB9IGVsc2UgeworICAg
ICAgbWVzc2FnZUFwaS53YXJuaW5nKHQoJ3BhZ2VzLmluYm91bmRzLnRwbC5zY2FuRmFpbGVkJykp
OworICAgIH0KKyAgfSwgW21lc3NhZ2VBcGksIHRdKTsKKworICB1c2VFZmZlY3QoKCkgPT4gewor
ICAgIGlmICghb3BlbikgcmV0dXJuOworICAgIHNldFRlbXBsYXRlKCdhbGwnKTsKKyAgICBzZXRS
ZW1hcmtQcmVmaXgoJycpOworICAgIHNldFNjYW4obnVsbCk7CisgICAgc2V0UmVhbGl0eVRhcmdl
dCgnJyk7CisgICAgc2V0UmVhbGl0eU5hbWVzKFtdKTsKKyAgICBzZXRTbmkoJ3d3dy5iaW5nLmNv
bScpOworICAgIHZvaWQgcmFuZG9tUG9ydHMoQUxMX0tFWVMubWFwKChrKSA9PiAoeyAuLi5JVEVN
U1trXSwgcG9ydDogMCB9KSkpOworICAgIHZvaWQgc2NhblJlYWxpdHkoKTsKKyAgICAvKiBlc2xp
bnQtZGlzYWJsZS1uZXh0LWxpbmUgcmVhY3QtaG9va3MvZXhoYXVzdGl2ZS1kZXBzICovCisgIH0s
IFtvcGVuXSk7CisKKyAgY29uc3Qgb25UZW1wbGF0ZUNoYW5nZSA9IChuZXh0OiBUZW1wbGF0ZUtl
eSkgPT4geworICAgIHNldFRlbXBsYXRlKG5leHQpOworICAgIGlmIChuZXh0ID09PSAnYW55dGxz
JykgeworICAgICAgc2V0SXRlbXMoW10pOworICAgICAgcmV0dXJuOworICAgIH0KKyAgICBjb25z
dCBrZXlzID0gbmV4dCA9PT0gJ2FsbCcgPyBBTExfS0VZUyA6IFtuZXh0XTsKKyAgICB2b2lkIHJh
bmRvbVBvcnRzKGtleXMubWFwKChrKSA9PiAoeyAuLi5JVEVNU1trXSwgcG9ydDogMCB9KSkpOwor
ICB9OworCisgIGNvbnN0IGhhc1JlYWxpdHkgPSBpdGVtcy5zb21lKChpKSA9PiBpLmtleSA9PT0g
J3ZsZXNzX3JlYWxpdHknKTsKKyAgY29uc3QgaGFzU2VsZlNpZ25lZCA9IGl0ZW1zLnNvbWUoKGkp
ID0+IFNFTEZfU0lHTkVELmluY2x1ZGVzKGkua2V5KSk7CisgIGNvbnN0IHBvcnRDb25mbGljdCA9
IChpdGVtOiBUZW1wbGF0ZUl0ZW0pID0+CisgICAgdXNlZFBvcnRzLmluY2x1ZGVzKGl0ZW0ucG9y
dCkgfHwgaXRlbXMuZmlsdGVyKChpKSA9PiBpLnBvcnQgPT09IGl0ZW0ucG9ydCkubGVuZ3RoID4g
MTsKKyAgY29uc3QgcmVhbGl0eU9rID0gIWhhc1JlYWxpdHkgfHwgL15bXlxzOi9dKzpcZCskLy50
ZXN0KHJlYWxpdHlUYXJnZXQpOworICBjb25zdCBpc1ZhbGlkID0KKyAgICBpdGVtcy5sZW5ndGgg
PiAwICYmCisgICAgaXRlbXMuZXZlcnkoKGkpID0+IGkucG9ydCA+IDAgJiYgaS5wb3J0IDw9IDY1
NTM1ICYmICFwb3J0Q29uZmxpY3QoaSkpICYmCisgICAgcmVhbGl0eU9rICYmCisgICAgKCFoYXNT
ZWxmU2lnbmVkIHx8IHNuaS50cmltKCkgIT09ICcnKTsKKworICBjb25zdCBidWlsZEluYm91bmQg
PSBhc3luYyAoaXRlbTogVGVtcGxhdGVJdGVtKTogUHJvbWlzZTxSYXc+ID0+IHsKKyAgICBjb25z
dCBjdHg6IFRlbXBsYXRlQ29udGV4dCA9IHsgcmVhbGl0eVRhcmdldCwgcmVhbGl0eU5hbWVzLCBz
bmk6IHNuaS50cmltKCkgfTsKKyAgICBpZiAoaXRlbS5rZXkgPT09ICd2bGVzc19yZWFsaXR5Jykg
eworICAgICAgY29uc3Qga2V5cyA9IGF3YWl0IEh0dHBVdGlsLmdldDx7IHByaXZhdGVLZXk6IHN0
cmluZzsgcHVibGljS2V5OiBzdHJpbmcgfT4oCisgICAgICAgICcvcGFuZWwvYXBpL3NlcnZlci9n
ZXROZXdYMjU1MTlDZXJ0JywKKyAgICAgICAgdW5kZWZpbmVkLAorICAgICAgICB7IHNpbGVudDog
dHJ1ZSB9LAorICAgICAgKTsKKyAgICAgIGlmICgha2V5cy5zdWNjZXNzIHx8ICFrZXlzLm9iaikg
dGhyb3cgbmV3IEVycm9yKCd4MjU1MTknKTsKKyAgICAgIGN0eC5rZXlzID0ga2V5cy5vYmo7Cisg
ICAgfSBlbHNlIHsKKyAgICAgIGNvbnN0IGNlcnRNc2cgPSBhd2FpdCBIdHRwVXRpbC5wb3N0PFNl
bGZTaWduZWRDZXJ0PigKKyAgICAgICAgJy9wYW5lbC9hcGkveHJheS9yZWxheS9zZWxmU2lnbmVk
Q2VydCcsCisgICAgICAgIHsgc25pOiBjdHguc25pIH0sCisgICAgICAgIHsgc2lsZW50OiB0cnVl
IH0sCisgICAgICApOworICAgICAgaWYgKCFjZXJ0TXNnLnN1Y2Nlc3MgfHwgIWNlcnRNc2cub2Jq
KSB0aHJvdyBuZXcgRXJyb3IoY2VydE1zZy5tc2cgfHwgJ2NlcnRpZmljYXRlJyk7CisgICAgICBj
dHguY2VydCA9IGNlcnRNc2cub2JqOworICAgIH0KKyAgICByZXR1cm4gYnVpbGRUZW1wbGF0ZUlu
Ym91bmQoaXRlbS5rZXksIGN0eCk7CisgIH07CisKKyAgY29uc3Qgb25DcmVhdGUgPSBhc3luYyAo
KSA9PiB7CisgICAgaWYgKCFpc1ZhbGlkKSByZXR1cm47CisgICAgc2V0Q3JlYXRpbmcodHJ1ZSk7
CisgICAgbGV0IGNyZWF0ZWQgPSAwOworICAgIHRyeSB7CisgICAgICBmb3IgKGNvbnN0IGl0ZW0g
b2YgaXRlbXMpIHsKKyAgICAgICAgdHJ5IHsKKyAgICAgICAgICBjb25zdCBidWlsdCA9IGF3YWl0
IGJ1aWxkSW5ib3VuZChpdGVtKTsKKyAgICAgICAgICBjb25zdCByZW1hcmsgPSByZW1hcmtQcmVm
aXgudHJpbSgpCisgICAgICAgICAgICA/IGAke3JlbWFya1ByZWZpeC50cmltKCl9LSR7aXRlbS5y
ZW1hcmt9YAorICAgICAgICAgICAgOiBpdGVtLnJlbWFyazsKKyAgICAgICAgICBjb25zdCByZXN1
bHQgPSB0ZW1wbGF0ZVBheWxvYWQoaXRlbSwgYnVpbHQsIHJlbWFyayk7CisgICAgICAgICAgaWYg
KCFyZXN1bHQucGF5bG9hZCkgeworICAgICAgICAgICAgY29uc29sZS5lcnJvcignW0luYm91bmRU
ZW1wbGF0ZU1vZGFsXSB2YWxpZGF0aW9uIGZhaWxlZCcsIHJlc3VsdC5pc3N1ZXMpOworICAgICAg
ICAgICAgbWVzc2FnZUFwaS5lcnJvcihgJHtpdGVtLmxhYmVsfTogJHtyZXN1bHQuZXJyb3J9YCk7
CisgICAgICAgICAgICBjb250aW51ZTsKKyAgICAgICAgICB9CisgICAgICAgICAgY29uc3QgcGF5
bG9hZCA9IHJlc3VsdC5wYXlsb2FkOworICAgICAgICAgIGNvbnN0IG1zZyA9IGF3YWl0IEh0dHBV
dGlsLnBvc3QoJy9wYW5lbC9hcGkvaW5ib3VuZHMvYWRkJywgcGF5bG9hZCwgeyBzaWxlbnRTdWNj
ZXNzOiB0cnVlIH0pOworICAgICAgICAgIGlmIChtc2cuc3VjY2VzcykgY3JlYXRlZCsrOworICAg
ICAgICB9IGNhdGNoIChlKSB7CisgICAgICAgICAgY29uc29sZS5lcnJvcignW0luYm91bmRUZW1w
bGF0ZU1vZGFsXScsIGUpOworICAgICAgICAgIG1lc3NhZ2VBcGkuZXJyb3IoYCR7aXRlbS5sYWJl
bH06ICR7KGUgYXMgRXJyb3IpLm1lc3NhZ2V9YCk7CisgICAgICAgIH0KKyAgICAgIH0KKyAgICB9
IGZpbmFsbHkgeworICAgICAgc2V0Q3JlYXRpbmcoZmFsc2UpOworICAgIH0KKyAgICBpZiAoY3Jl
YXRlZCA+IDApIHsKKyAgICAgIG1lc3NhZ2VBcGkuc3VjY2Vzcyh0KCdwYWdlcy5pbmJvdW5kcy50
cGwuZG9uZScsIHsgY291bnQ6IGNyZWF0ZWQgfSkpOworICAgICAgb25DcmVhdGVkKCk7CisgICAg
ICBvbkNsb3NlKCk7CisgICAgfQorICB9OworCisgIGNvbnN0IHRlbXBsYXRlT3B0aW9ucyA9IFsK
KyAgICB7IHZhbHVlOiAnYWxsJywgbGFiZWw6IGDimIUgJHt0KCdwYWdlcy5pbmJvdW5kcy50cGwu
YWxsJyl9YCB9LAorICAgIHsgdmFsdWU6ICd2bGVzc19yZWFsaXR5JywgbGFiZWw6IElURU1TLnZs
ZXNzX3JlYWxpdHkubGFiZWwgfSwKKyAgICB7IHZhbHVlOiAndHJvamFuX3RscycsIGxhYmVsOiBg
VHJvamFuICgke3QoJ3BhZ2VzLmluYm91bmRzLnRwbC5zZWxmU2lnbmVkJyl9KWAgfSwKKyAgICB7
IHZhbHVlOiAnaHlzdGVyaWEyJywgbGFiZWw6IGBIeXN0ZXJpYTIgKCR7dCgncGFnZXMuaW5ib3Vu
ZHMudHBsLnNlbGZTaWduZWQnKX0pYCB9LAorICAgIHsgdmFsdWU6ICd0dWljJywgbGFiZWw6IGBU
VUlDICgke3QoJ3BhZ2VzLmluYm91bmRzLnRwbC5zZWxmU2lnbmVkJyl9KWAgfSwKKyAgICB7Cisg
ICAgICB2YWx1ZTogJ2FueXRscycsCisgICAgICBsYWJlbDogYEFueVRMUyAoJHt0KCdwYWdlcy5p
bmJvdW5kcy50cGwudW5zdXBwb3J0ZWQnKX0pYCwKKyAgICAgIGRpc2FibGVkOiB0cnVlLAorICAg
IH0sCisgIF07CisKKyAgcmV0dXJuICgKKyAgICA8TW9kYWwKKyAgICAgIG9wZW49e29wZW59Cisg
ICAgICB0aXRsZT17dCgncGFnZXMuaW5ib3VuZHMudHBsLnRpdGxlJyl9CisgICAgICBvbkNhbmNl
bD17b25DbG9zZX0KKyAgICAgIG9uT2s9eygpID0+IHZvaWQgb25DcmVhdGUoKX0KKyAgICAgIG9r
VGV4dD17dCgncGFnZXMuaW5ib3VuZHMudHBsLmNyZWF0ZScpfQorICAgICAgY2FuY2VsVGV4dD17
dCgnY2xvc2UnKX0KKyAgICAgIG9rQnV0dG9uUHJvcHM9e3sgZGlzYWJsZWQ6ICFpc1ZhbGlkIHx8
IHBvcnRMb2FkaW5nIH19CisgICAgICBjb25maXJtTG9hZGluZz17Y3JlYXRpbmd9CisgICAgICBt
YXNrQ2xvc2FibGU9e2ZhbHNlfQorICAgICAgZGVzdHJveU9uSGlkZGVuCisgICAgPgorICAgICAg
e2NvbnRleHRIb2xkZXJ9CisgICAgICA8Rm9ybSBsYXlvdXQ9InZlcnRpY2FsIj4KKyAgICAgICAg
PEZvcm0uSXRlbSBsYWJlbD17dCgncGFnZXMuaW5ib3VuZHMudHBsLnRlbXBsYXRlJyl9PgorICAg
ICAgICAgIDxTZWxlY3QKKyAgICAgICAgICAgIHZhbHVlPXt0ZW1wbGF0ZX0KKyAgICAgICAgICAg
IG9uQ2hhbmdlPXsodjogVGVtcGxhdGVLZXkpID0+IG9uVGVtcGxhdGVDaGFuZ2Uodil9CisgICAg
ICAgICAgICBvcHRpb25zPXt0ZW1wbGF0ZU9wdGlvbnN9CisgICAgICAgICAgLz4KKyAgICAgICAg
PC9Gb3JtLkl0ZW0+CisgICAgICAgIDxGb3JtLkl0ZW0gbGFiZWw9e3QoJ3BhZ2VzLmluYm91bmRz
LnRwbC5yZW1hcmsnKX0+CisgICAgICAgICAgPElucHV0CisgICAgICAgICAgICB2YWx1ZT17cmVt
YXJrUHJlZml4fQorICAgICAgICAgICAgcGxhY2Vob2xkZXI9IkhLIgorICAgICAgICAgICAgb25D
aGFuZ2U9eyhlKSA9PiBzZXRSZW1hcmtQcmVmaXgoZS50YXJnZXQudmFsdWUpfQorICAgICAgICAg
IC8+CisgICAgICAgIDwvRm9ybS5JdGVtPgorCisgICAgICAgIHtpdGVtcy5tYXAoKGl0ZW0sIGlk
eCkgPT4gKAorICAgICAgICAgIDxGb3JtLkl0ZW0KKyAgICAgICAgICAgIGtleT17aXRlbS5rZXl9
CisgICAgICAgICAgICBsYWJlbD17aXRlbS5sYWJlbH0KKyAgICAgICAgICAgIHZhbGlkYXRlU3Rh
dHVzPXtwb3J0Q29uZmxpY3QoaXRlbSkgPyAnZXJyb3InIDogdW5kZWZpbmVkfQorICAgICAgICAg
ICAgaGVscD17cG9ydENvbmZsaWN0KGl0ZW0pID8gdCgncGFnZXMuaW5ib3VuZHMudHBsLnBvcnRV
c2VkJykgOiB1bmRlZmluZWR9CisgICAgICAgICAgPgorICAgICAgICAgICAgPFNwYWNlPgorICAg
ICAgICAgICAgICA8VHlwb2dyYXBoeS5UZXh0Pnt0KCdwYWdlcy5pbmJvdW5kcy5wb3J0Jyl9PC9U
eXBvZ3JhcGh5LlRleHQ+CisgICAgICAgICAgICAgIDxJbnB1dE51bWJlcgorICAgICAgICAgICAg
ICAgIG1pbj17MX0KKyAgICAgICAgICAgICAgICBtYXg9ezY1NTM1fQorICAgICAgICAgICAgICAg
IHZhbHVlPXtpdGVtLnBvcnR9CisgICAgICAgICAgICAgICAgb25DaGFuZ2U9eyh2KSA9PgorICAg
ICAgICAgICAgICAgICAgc2V0SXRlbXMoKHByZXYpID0+CisgICAgICAgICAgICAgICAgICAgIHBy
ZXYubWFwKChwLCBpKSA9PiAoaSA9PT0gaWR4ID8geyAuLi5wLCBwb3J0OiBOdW1iZXIodikgfHwg
MCB9IDogcCkpLAorICAgICAgICAgICAgICAgICAgKQorICAgICAgICAgICAgICAgIH0KKyAgICAg
ICAgICAgICAgLz4KKyAgICAgICAgICAgICAgPFRvb2x0aXAgdGl0bGU9e3QoJ3BhZ2VzLmluYm91
bmRzLnRwbC5yYW5kb21Qb3J0Jyl9PgorICAgICAgICAgICAgICAgIDxCdXR0b24KKyAgICAgICAg
ICAgICAgICAgIHNpemU9InNtYWxsIgorICAgICAgICAgICAgICAgICAgaWNvbj17PFN5bmNPdXRs
aW5lZCBhcmlhLWhpZGRlbiAvPn0KKyAgICAgICAgICAgICAgICAgIGxvYWRpbmc9e3BvcnRMb2Fk
aW5nfQorICAgICAgICAgICAgICAgICAgb25DbGljaz17KCkgPT4gdm9pZCByYW5kb21Qb3J0cyhp
dGVtcyl9CisgICAgICAgICAgICAgICAgLz4KKyAgICAgICAgICAgICAgPC9Ub29sdGlwPgorICAg
ICAgICAgICAgPC9TcGFjZT4KKyAgICAgICAgICA8L0Zvcm0uSXRlbT4KKyAgICAgICAgKSl9CisK
KyAgICAgICAge2hhc1JlYWxpdHkgJiYgKAorICAgICAgICAgIDxGb3JtLkl0ZW0gbGFiZWw9e3Qo
J3BhZ2VzLmluYm91bmRzLnRwbC5yZWFsaXR5VGFyZ2V0Jyl9PgorICAgICAgICAgICAgPFNwYWNl
LkNvbXBhY3Qgc3R5bGU9e3sgd2lkdGg6ICcxMDAlJyB9fT4KKyAgICAgICAgICAgICAgPElucHV0
CisgICAgICAgICAgICAgICAgdmFsdWU9e3JlYWxpdHlUYXJnZXR9CisgICAgICAgICAgICAgICAg
cGxhY2Vob2xkZXI9Ind3dy5leGFtcGxlLmNvbTo0NDMiCisgICAgICAgICAgICAgICAgb25DaGFu
Z2U9eyhlKSA9PiB7CisgICAgICAgICAgICAgICAgICBzZXRSZWFsaXR5VGFyZ2V0KGUudGFyZ2V0
LnZhbHVlLnRyaW0oKSk7CisgICAgICAgICAgICAgICAgICBzZXRSZWFsaXR5TmFtZXMoW10pOwor
ICAgICAgICAgICAgICAgICAgc2V0U2NhbihudWxsKTsKKyAgICAgICAgICAgICAgICB9fQorICAg
ICAgICAgICAgICAvPgorICAgICAgICAgICAgICA8QnV0dG9uCisgICAgICAgICAgICAgICAgaWNv
bj17PFJhZGFyQ2hhcnRPdXRsaW5lZCBhcmlhLWhpZGRlbiAvPn0KKyAgICAgICAgICAgICAgICBs
b2FkaW5nPXtzY2FubmluZ30KKyAgICAgICAgICAgICAgICBvbkNsaWNrPXsoKSA9PiB2b2lkIHNj
YW5SZWFsaXR5KCl9CisgICAgICAgICAgICAgID4KKyAgICAgICAgICAgICAgICB7dCgncGFnZXMu
aW5ib3VuZHMudHBsLnNjYW4nKX0KKyAgICAgICAgICAgICAgPC9CdXR0b24+CisgICAgICAgICAg
ICA8L1NwYWNlLkNvbXBhY3Q+CisgICAgICAgICAgICB7c2NhbiAmJiAoCisgICAgICAgICAgICAg
IDxTcGFjZSBzaXplPXs0fSBzdHlsZT17eyBtYXJnaW5Ub3A6IDYgfX0gd3JhcD4KKyAgICAgICAg
ICAgICAgICA8VGFnIGNvbG9yPSJncmVlbiI+e3QoJ3BhZ2VzLmluYm91bmRzLnRwbC5zY2FuQmVz
dCcpfTwvVGFnPgorICAgICAgICAgICAgICAgIDxUeXBvZ3JhcGh5LlRleHQgdHlwZT0ic2Vjb25k
YXJ5Ij4KKyAgICAgICAgICAgICAgICAgIHtzY2FuLmhvc3R9IMK3IHtzY2FuLmxhdGVuY3lNc30g
bXMgwrcge3NjYW4udGxzVmVyc2lvbn0KKyAgICAgICAgICAgICAgICA8L1R5cG9ncmFwaHkuVGV4
dD4KKyAgICAgICAgICAgICAgPC9TcGFjZT4KKyAgICAgICAgICAgICl9CisgICAgICAgICAgPC9G
b3JtLkl0ZW0+CisgICAgICAgICl9CisKKyAgICAgICAge2hhc1NlbGZTaWduZWQgJiYgKAorICAg
ICAgICAgIDxGb3JtLkl0ZW0gbGFiZWw9e3QoJ3BhZ2VzLmluYm91bmRzLnRwbC5jZXJ0U25pJyl9
PgorICAgICAgICAgICAgPElucHV0IHZhbHVlPXtzbml9IG9uQ2hhbmdlPXsoZSkgPT4gc2V0U25p
KGUudGFyZ2V0LnZhbHVlLnRyaW0oKSl9IC8+CisgICAgICAgICAgPC9Gb3JtLkl0ZW0+CisgICAg
ICAgICl9CisKKyAgICAgICAge3RlbXBsYXRlID09PSAnYW55dGxzJyAmJiAoCisgICAgICAgICAg
PEFsZXJ0IHR5cGU9Indhcm5pbmciIHNob3dJY29uIHRpdGxlPXt0KCdwYWdlcy5pbmJvdW5kcy50
cGwuYW55dGxzSGludCcpfSAvPgorICAgICAgICApfQorICAgICAgICB7aXRlbXMubGVuZ3RoID4g
MCAmJiB0ZW1wbGF0ZSAhPT0gJ2FueXRscycgJiYgKAorICAgICAgICAgIDxBbGVydAorICAgICAg
ICAgICAgdHlwZT0iaW5mbyIKKyAgICAgICAgICAgIHNob3dJY29uCisgICAgICAgICAgICB0aXRs
ZT17dCgncGFnZXMuaW5ib3VuZHMudHBsLmZpcmV3YWxsJyl9CisgICAgICAgICAgICBkZXNjcmlw
dGlvbj17aXRlbXMKKyAgICAgICAgICAgICAgLm1hcCgoaSkgPT4gYCR7aS5wb3J0fS8ke2kua2V5
ID09PSAnaHlzdGVyaWEyJyB8fCBpLmtleSA9PT0gJ3R1aWMnID8gJ3VkcCcgOiAndGNwJ31gKQor
ICAgICAgICAgICAgICAuam9pbignLCAnKX0KKyAgICAgICAgICAvPgorICAgICAgICApfQorICAg
ICAgICB7aGFzU2VsZlNpZ25lZCAmJiB0ZW1wbGF0ZSAhPT0gJ2FueXRscycgJiYgKAorICAgICAg
ICAgIDxBbGVydAorICAgICAgICAgICAgdHlwZT0id2FybmluZyIKKyAgICAgICAgICAgIHNob3dJ
Y29uCisgICAgICAgICAgICBzdHlsZT17eyBtYXJnaW5Ub3A6IDggfX0KKyAgICAgICAgICAgIHRp
dGxlPXt0KCdwYWdlcy5pbmJvdW5kcy50cGwuc2VsZlNpZ25lZEhpbnQnKX0KKyAgICAgICAgICAv
PgorICAgICAgICApfQorICAgICAgPC9Gb3JtPgorICAgIDwvTW9kYWw+CisgICk7Cit9CmRpZmYg
LS1naXQgYS9mcm9udGVuZC9zcmMvcGFnZXMvaW5ib3VuZHMvSW5ib3VuZHNQYWdlLnRzeCBiL2Zy
b250ZW5kL3NyYy9wYWdlcy9pbmJvdW5kcy9JbmJvdW5kc1BhZ2UudHN4CmluZGV4IGZmMWQ1NDYu
LjczZjViMWQgMTAwNjQ0Ci0tLSBhL2Zyb250ZW5kL3NyYy9wYWdlcy9pbmJvdW5kcy9JbmJvdW5k
c1BhZ2UudHN4CisrKyBiL2Zyb250ZW5kL3NyYy9wYWdlcy9pbmJvdW5kcy9JbmJvdW5kc1BhZ2Uu
dHN4CkBAIC00OCw2ICs0OCw3IEBAIGNvbnN0IFByb21wdE1vZGFsID0gbGF6eSgoKSA9PiBpbXBv
cnQoJ0AvY29tcG9uZW50cy9mZWVkYmFjay9Qcm9tcHRNb2RhbCcpKTsKIGltcG9ydCB7IHVzZUlu
Ym91bmRzIH0gZnJvbSAnLi91c2VJbmJvdW5kcyc7CiBpbXBvcnQgeyBJbmJvdW5kTGlzdCB9IGZy
b20gJy4vbGlzdCc7CiBpbXBvcnQgeyBMYXp5TW91bnQgfSBmcm9tICdAL2NvbXBvbmVudHMvdXRp
bGl0eSc7CitpbXBvcnQgSW5ib3VuZFRlbXBsYXRlTW9kYWwgZnJvbSAnLi9JbmJvdW5kVGVtcGxh
dGVNb2RhbCc7CiBjb25zdCBJbmJvdW5kRm9ybU1vZGFsID0gbGF6eSgoKSA9PiBpbXBvcnQoJy4v
Zm9ybS9JbmJvdW5kRm9ybU1vZGFsJykpOwogY29uc3QgQ2xvbmVJbmJvdW5kTW9kYWwgPSBsYXp5
KCgpID0+IGltcG9ydCgnLi9DbG9uZUluYm91bmRNb2RhbCcpKTsKIGNvbnN0IEluYm91bmRJbmZv
TW9kYWwgPSBsYXp5KCgpID0+IGltcG9ydCgnLi9pbmZvL0luYm91bmRJbmZvTW9kYWwnKSk7CkBA
IC00NTcsNiArNDU4LDEzIEBAIGV4cG9ydCBkZWZhdWx0IGZ1bmN0aW9uIEluYm91bmRzUGFnZSgp
IHsKICAgICB9KTsKICAgfSwgW29wZW5Qcm9tcHQsIHJlZnJlc2gsIHRdKTsKIAorICBjb25zdCBb
dGVtcGxhdGVPcGVuLCBzZXRUZW1wbGF0ZU9wZW5dID0gdXNlU3RhdGUoZmFsc2UpOworICBjb25z
dCBvbk9wZW5UZW1wbGF0ZSA9IHVzZUNhbGxiYWNrKCgpID0+IHNldFRlbXBsYXRlT3Blbih0cnVl
KSwgW10pOworICBjb25zdCB0ZW1wbGF0ZVVzZWRQb3J0cyA9IHVzZU1lbW8oCisgICAgKCkgPT4g
KGRiSW5ib3VuZHMgfHwgW10pLm1hcCgoaWIpID0+IE51bWJlcihpYi5wb3J0KSkuZmlsdGVyKChw
KSA9PiBwID4gMCksCisgICAgW2RiSW5ib3VuZHNdLAorICApOworCiAgIGNvbnN0IG9uQWRkSW5i
b3VuZCA9IHVzZUNhbGxiYWNrKCgpID0+IHsKICAgICBzZXRGb3JtTW9kZSgnYWRkJyk7CiAgICAg
c2V0Rm9ybURiSW5ib3VuZChudWxsKTsKQEAgLTc5Nyw2ICs4MDUsNyBAQCBleHBvcnQgZGVmYXVs
dCBmdW5jdGlvbiBJbmJvdW5kc1BhZ2UoKSB7CiAgICAgICAgICAgICAgICAgICAgICAgaGFzQWN0
aXZlTm9kZT17c2hvd05vZGVJbmZvfQogICAgICAgICAgICAgICAgICAgICAgIGhvc3RzPXtob3N0
c30KICAgICAgICAgICAgICAgICAgICAgICBvbkFkZEluYm91bmQ9e29uQWRkSW5ib3VuZH0KKyAg
ICAgICAgICAgICAgICAgICAgICBvbk9wZW5UZW1wbGF0ZT17b25PcGVuVGVtcGxhdGV9CiAgICAg
ICAgICAgICAgICAgICAgICAgb25HZW5lcmFsQWN0aW9uPXtvbkdlbmVyYWxBY3Rpb259CiAgICAg
ICAgICAgICAgICAgICAgICAgb25Sb3dBY3Rpb249eyh7IGtleSwgZGJJbmJvdW5kIH0pID0+CiAg
ICAgICAgICAgICAgICAgICAgICAgICBvblJvd0FjdGlvbih7IGtleSwgZGJJbmJvdW5kOiBkYklu
Ym91bmQgYXMgdW5rbm93biBhcyBEQkluYm91bmQgfSkKQEAgLTgxMCw2ICs4MTksMTQgQEAgZXhw
b3J0IGRlZmF1bHQgZnVuY3Rpb24gSW5ib3VuZHNQYWdlKCkgewogICAgICAgICAgIDwvTGF5b3V0
LkNvbnRlbnQ+CiAgICAgICAgIDwvTGF5b3V0PgogCisgICAgICAgIDxMYXp5TW91bnQgd2hlbj17
dGVtcGxhdGVPcGVufT4KKyAgICAgICAgICA8SW5ib3VuZFRlbXBsYXRlTW9kYWwKKyAgICAgICAg
ICAgIG9wZW49e3RlbXBsYXRlT3Blbn0KKyAgICAgICAgICAgIG9uQ2xvc2U9eygpID0+IHNldFRl
bXBsYXRlT3BlbihmYWxzZSl9CisgICAgICAgICAgICB1c2VkUG9ydHM9e3RlbXBsYXRlVXNlZFBv
cnRzfQorICAgICAgICAgICAgb25DcmVhdGVkPXtyZWZyZXNofQorICAgICAgICAgIC8+CisgICAg
ICAgIDwvTGF6eU1vdW50PgogICAgICAgICA8TGF6eU1vdW50IHdoZW49e2Zvcm1PcGVufT4KICAg
ICAgICAgICA8SW5ib3VuZEZvcm1Nb2RhbAogICAgICAgICAgICAgb3Blbj17Zm9ybU9wZW59CmRp
ZmYgLS1naXQgYS9mcm9udGVuZC9zcmMvcGFnZXMvaW5ib3VuZHMvbGlzdC9JbmJvdW5kTGlzdC50
c3ggYi9mcm9udGVuZC9zcmMvcGFnZXMvaW5ib3VuZHMvbGlzdC9JbmJvdW5kTGlzdC50c3gKaW5k
ZXggYmFkOTE0NC4uYjlmZWFjMCAxMDA2NDQKLS0tIGEvZnJvbnRlbmQvc3JjL3BhZ2VzL2luYm91
bmRzL2xpc3QvSW5ib3VuZExpc3QudHN4CisrKyBiL2Zyb250ZW5kL3NyYy9wYWdlcy9pbmJvdW5k
cy9saXN0L0luYm91bmRMaXN0LnRzeApAQCAtMjUsNiArMjUsNyBAQCBpbXBvcnQgewogICBJbmZv
Q2lyY2xlT3V0bGluZWQsCiAgIERlbGV0ZU91dGxpbmVkLAogICBTZWFyY2hPdXRsaW5lZCwKKyAg
VGh1bmRlcmJvbHRPdXRsaW5lZCwKIH0gZnJvbSAnQGFudC1kZXNpZ24vaWNvbnMnOwogCiBpbXBv
cnQgeyBIdHRwVXRpbCB9IGZyb20gJ0AvdXRpbHMnOwpAQCAtNjEsNiArNjIsNyBAQCBleHBvcnQg
ZGVmYXVsdCBmdW5jdGlvbiBJbmJvdW5kTGlzdCh7CiAgIGhhc0FjdGl2ZU5vZGUsCiAgIGhvc3Rz
LAogICBvbkFkZEluYm91bmQsCisgIG9uT3BlblRlbXBsYXRlLAogICBvbkdlbmVyYWxBY3Rpb24s
CiAgIG9uUm93QWN0aW9uLAogICBvbkJ1bGtEZWxldGUsCkBAIC0yMzAsNiArMjMyLDE2IEBAIGV4
cG9ydCBkZWZhdWx0IGZ1bmN0aW9uIEluYm91bmRMaXN0KHsKICAgICAgICAgICA+CiAgICAgICAg
ICAgICB7IWlzTW9iaWxlICYmIHQoJ3BhZ2VzLmluYm91bmRzLmFkZEluYm91bmQnKX0KICAgICAg
ICAgICA8L0J1dHRvbj4KKyAgICAgICAgICB7b25PcGVuVGVtcGxhdGUgJiYgKAorICAgICAgICAg
ICAgPEJ1dHRvbgorICAgICAgICAgICAgICB0eXBlPSJwcmltYXJ5IgorICAgICAgICAgICAgICBv
bkNsaWNrPXtvbk9wZW5UZW1wbGF0ZX0KKyAgICAgICAgICAgICAgaWNvbj17PFRodW5kZXJib2x0
T3V0bGluZWQgYXJpYS1oaWRkZW4gLz59CisgICAgICAgICAgICAgIGFyaWEtbGFiZWw9e3QoJ3Bh
Z2VzLmluYm91bmRzLnRwbC50aXRsZScpfQorICAgICAgICAgICAgPgorICAgICAgICAgICAgICB7
IWlzTW9iaWxlICYmIHQoJ3BhZ2VzLmluYm91bmRzLnRwbC50aXRsZScpfQorICAgICAgICAgICAg
PC9CdXR0b24+CisgICAgICAgICAgKX0KICAgICAgICAgICA8RHJvcGRvd24gdHJpZ2dlcj17Wydj
bGljayddfSBtZW51PXtnZW5lcmFsQWN0aW9uc01lbnV9PgogICAgICAgICAgICAgPEJ1dHRvbgog
ICAgICAgICAgICAgICB0eXBlPSJwcmltYXJ5IgpkaWZmIC0tZ2l0IGEvZnJvbnRlbmQvc3JjL3Bh
Z2VzL2luYm91bmRzL2xpc3QvdHlwZXMudHMgYi9mcm9udGVuZC9zcmMvcGFnZXMvaW5ib3VuZHMv
bGlzdC90eXBlcy50cwppbmRleCBhYjc2ZTMzLi5iMThjY2Y1IDEwMDY0NAotLS0gYS9mcm9udGVu
ZC9zcmMvcGFnZXMvaW5ib3VuZHMvbGlzdC90eXBlcy50cworKysgYi9mcm9udGVuZC9zcmMvcGFn
ZXMvaW5ib3VuZHMvbGlzdC90eXBlcy50cwpAQCAtODAsNiArODAsNyBAQCBleHBvcnQgaW50ZXJm
YWNlIEluYm91bmRMaXN0UHJvcHMgewogICBoYXNBY3RpdmVOb2RlOiBib29sZWFuOwogICBob3N0
czogSG9zdFJlY29yZFtdOwogICBvbkFkZEluYm91bmQ6ICgpID0+IHZvaWQ7CisgIG9uT3BlblRl
bXBsYXRlPzogKCkgPT4gdm9pZDsKICAgb25HZW5lcmFsQWN0aW9uOiAoa2V5OiBHZW5lcmFsQWN0
aW9uKSA9PiB2b2lkOwogICBvblJvd0FjdGlvbjogKGFjdGlvbjogeyBrZXk6IFJvd0FjdGlvbjsg
ZGJJbmJvdW5kOiBEQkluYm91bmRSZWNvcmQgfSkgPT4gdm9pZDsKICAgb25CdWxrRGVsZXRlOiAo
aWRzOiBudW1iZXJbXSkgPT4gUHJvbWlzZTxib29sZWFuPjsKZGlmZiAtLWdpdCBhL2Zyb250ZW5k
L3NyYy9wYWdlcy9pbmRleC9CYWNrdXBNb2RhbC50c3ggYi9mcm9udGVuZC9zcmMvcGFnZXMvaW5k
ZXgvQmFja3VwTW9kYWwudHN4CmluZGV4IDQ3M2QzMDUuLjNmNmJhYTQgMTAwNjQ0Ci0tLSBhL2Zy
b250ZW5kL3NyYy9wYWdlcy9pbmRleC9CYWNrdXBNb2RhbC50c3gKKysrIGIvZnJvbnRlbmQvc3Jj
L3BhZ2VzL2luZGV4L0JhY2t1cE1vZGFsLnRzeApAQCAtMSw3ICsxLDcgQEAKIGltcG9ydCB7IHVz
ZVN0YXRlIH0gZnJvbSAncmVhY3QnOwogaW1wb3J0IHsgdXNlVHJhbnNsYXRpb24gfSBmcm9tICdy
ZWFjdC1pMThuZXh0JzsKIGltcG9ydCB7IEJ1dHRvbiwgQ2hlY2tib3gsIE1vZGFsIH0gZnJvbSAn
YW50ZCc7Ci1pbXBvcnQgeyBEb3dubG9hZE91dGxpbmVkLCBVcGxvYWRPdXRsaW5lZCB9IGZyb20g
J0BhbnQtZGVzaWduL2ljb25zJzsKK2ltcG9ydCB7IERvd25sb2FkT3V0bGluZWQsIEhpc3RvcnlP
dXRsaW5lZCwgVXBsb2FkT3V0bGluZWQgfSBmcm9tICdAYW50LWRlc2lnbi9pY29ucyc7CiAKIGlt
cG9ydCB7IEh0dHBVdGlsLCBQcm9taXNlVXRpbCB9IGZyb20gJ0AvdXRpbHMnOwogaW1wb3J0ICcu
L0JhY2t1cE1vZGFsLmNzcyc7CkBAIC0xMSw2ICsxMSwxNSBAQCBpbnRlcmZhY2UgQnVzeUV2ZW50
IHsKICAgdGlwPzogc3RyaW5nOwogfQogCitpbnRlcmZhY2UgTGVnYWN5SW1wb3J0UmVwb3J0IHsK
KyAgaW5ib3VuZHM6IG51bWJlcjsKKyAgY2VydHNDcmVhdGVkOiBzdHJpbmdbXTsKKyAgcG9ydHNP
cGVuZWQ6IHN0cmluZ1tdOworICBwYW5lbFBvcnQ6IG51bWJlcjsKKyAgcGFuZWxQYXRoOiBzdHJp
bmc7CisgIHBhbmVsVGxzOiBib29sZWFuOworfQorCiBpbnRlcmZhY2UgQmFja3VwTW9kYWxQcm9w
cyB7CiAgIG9wZW46IGJvb2xlYW47CiAgIGJhc2VQYXRoOiBzdHJpbmc7CkBAIC02Nyw2ICs3Niw1
MyBAQCBleHBvcnQgZGVmYXVsdCBmdW5jdGlvbiBCYWNrdXBNb2RhbCh7CiAgICAgZmlsZUlucHV0
LmNsaWNrKCk7CiAgIH0KIAorICAvLyBPbmUtc3RlcCBpbXBvcnQgb2YgYW4gb2xkZXIgcGFuZWwn
cyB4LXVpLmRiOiB0YWtlcyB0aGUgb2xkIHBhbmVsIGFkZHJlc3MgYW5kCisgIC8vIGxvZ2lucywg
cmVwbGFjZXMgbWlzc2luZyBjZXJ0aWZpY2F0ZSBmaWxlcyBhbmQgb3BlbnMgdGhlIHBvcnRzLCB0
aGVuIGZvbGxvd3MgdGhlIHBhbmVsLgorICBmdW5jdGlvbiBpbXBvcnRMZWdhY3lEYigpIHsKKyAg
ICBjb25zdCBmaWxlSW5wdXQgPSBkb2N1bWVudC5jcmVhdGVFbGVtZW50KCdpbnB1dCcpOworICAg
IGZpbGVJbnB1dC50eXBlID0gJ2ZpbGUnOworICAgIGZpbGVJbnB1dC5hY2NlcHQgPSAnLmRiJzsK
KyAgICBmaWxlSW5wdXQuYWRkRXZlbnRMaXN0ZW5lcignY2hhbmdlJywgYXN5bmMgKGUpID0+IHsK
KyAgICAgIGNvbnN0IGRiRmlsZSA9IChlLnRhcmdldCBhcyBIVE1MSW5wdXRFbGVtZW50KS5maWxl
cz8uWzBdOworICAgICAgaWYgKCFkYkZpbGUpIHJldHVybjsKKworICAgICAgY29uc3QgZm9ybURh
dGEgPSBuZXcgRm9ybURhdGEoKTsKKyAgICAgIGZvcm1EYXRhLmFwcGVuZCgnZGInLCBkYkZpbGUp
OworICAgICAgZm9ybURhdGEuYXBwZW5kKCdrZWVwSG9zdFNldHRpbmdzJywgJ2ZhbHNlJyk7CisK
KyAgICAgIG9uQ2xvc2UoKTsKKyAgICAgIG9uQnVzeSh7IGJ1c3k6IHRydWUsIHRpcDogYCR7dCgn
cGFnZXMuaW5kZXgubGVnYWN5SW1wb3J0Jyl94oCmYCB9KTsKKworICAgICAgY29uc3QgdXBsb2Fk
ID0gYXdhaXQgSHR0cFV0aWwucG9zdDxMZWdhY3lJbXBvcnRSZXBvcnQ+KAorICAgICAgICAnL3Bh
bmVsL2FwaS9zZXJ2ZXIvaW1wb3J0TGVnYWN5REInLAorICAgICAgICBmb3JtRGF0YSwKKyAgICAg
ICAgeyBoZWFkZXJzOiB7ICdDb250ZW50LVR5cGUnOiAnbXVsdGlwYXJ0L2Zvcm0tZGF0YScgfSB9
LAorICAgICAgKTsKKyAgICAgIGlmICghdXBsb2FkPy5zdWNjZXNzKSB7CisgICAgICAgIG9uQnVz
eSh7IGJ1c3k6IGZhbHNlIH0pOworICAgICAgICByZXR1cm47CisgICAgICB9CisgICAgICBjb25z
dCByID0gdXBsb2FkLm9iajsKKyAgICAgIGNvbnN0IHBvcnQgPSByPy5wYW5lbFBvcnQgfHwgTnVt
YmVyKHdpbmRvdy5sb2NhdGlvbi5wb3J0KSB8fCAwOworICAgICAgY29uc3QgcGF0aCA9IHI/LnBh
bmVsUGF0aCB8fCAnLyc7CisgICAgICBjb25zdCBzY2hlbWUgPSByPy5wYW5lbFRscyA/ICdodHRw
cycgOiAnaHR0cCc7CisgICAgICBjb25zdCB0YXJnZXQgPSBgJHtzY2hlbWV9Oi8vJHt3aW5kb3cu
bG9jYXRpb24uaG9zdG5hbWV9JHtwb3J0ID8gYDoke3BvcnR9YCA6ICcnfSR7cGF0aH1gOworICAg
ICAgb25CdXN5KHsKKyAgICAgICAgYnVzeTogdHJ1ZSwKKyAgICAgICAgdGlwOiB0KCdwYWdlcy5p
bmRleC5sZWdhY3lJbXBvcnREb25lJywgeworICAgICAgICAgIGluYm91bmRzOiByPy5pbmJvdW5k
cyA/PyAwLAorICAgICAgICAgIGNlcnRzOiByPy5jZXJ0c0NyZWF0ZWQ/Lmxlbmd0aCA/PyAwLAor
ICAgICAgICAgIHBvcnRzOiByPy5wb3J0c09wZW5lZD8ubGVuZ3RoID8/IDAsCisgICAgICAgICAg
dXJsOiB0YXJnZXQsCisgICAgICAgIH0pLAorICAgICAgfSk7CisgICAgICAvLyBUaGUgcGFuZWwg
cmVzdGFydHMgb24gdGhlIGltcG9ydGVkIHBvcnQvcGF0aDsgZ2l2ZSBpdCB0aW1lLCB0aGVuIGZv
bGxvdyBpdC4KKyAgICAgIGF3YWl0IFByb21pc2VVdGlsLnNsZWVwKDkwMDApOworICAgICAgd2lu
ZG93LmxvY2F0aW9uLmhyZWYgPSB0YXJnZXQ7CisgICAgfSk7CisgICAgZmlsZUlucHV0LmNsaWNr
KCk7CisgIH0KKwogICByZXR1cm4gKAogICAgIDxNb2RhbCBvcGVuPXtvcGVufSB0aXRsZT17dCgn
cGFnZXMuaW5kZXguYmFja3VwVGl0bGUnKX0gZm9vdGVyPXtudWxsfSBvbkNhbmNlbD17b25DbG9z
ZX0+CiAgICAgICB7aXNQb3N0Z3JlcyAmJiAoCkBAIC0xMjQsNiArMTgwLDIxIEBAIGV4cG9ydCBk
ZWZhdWx0IGZ1bmN0aW9uIEJhY2t1cE1vZGFsKHsKICAgICAgICAgICAvPgogICAgICAgICA8L2Rp
dj4KIAorICAgICAgICB7IWlzUG9zdGdyZXMgJiYgKAorICAgICAgICAgIDxkaXYgY2xhc3NOYW1l
PSJiYWNrdXAtaXRlbSI+CisgICAgICAgICAgICA8ZGl2IGNsYXNzTmFtZT0iYmFja3VwLW1ldGEi
PgorICAgICAgICAgICAgICA8ZGl2IGNsYXNzTmFtZT0iYmFja3VwLXRpdGxlIj57dCgncGFnZXMu
aW5kZXgubGVnYWN5SW1wb3J0Jyl9PC9kaXY+CisgICAgICAgICAgICAgIDxkaXYgY2xhc3NOYW1l
PSJiYWNrdXAtZGVzY3JpcHRpb24iPnt0KCdwYWdlcy5pbmRleC5sZWdhY3lJbXBvcnREZXNjJyl9
PC9kaXY+CisgICAgICAgICAgICA8L2Rpdj4KKyAgICAgICAgICAgIDxCdXR0b24KKyAgICAgICAg
ICAgICAgdHlwZT0icHJpbWFyeSIKKyAgICAgICAgICAgICAgYXJpYS1sYWJlbD17dCgncGFnZXMu
aW5kZXgubGVnYWN5SW1wb3J0Jyl9CisgICAgICAgICAgICAgIG9uQ2xpY2s9e2ltcG9ydExlZ2Fj
eURifQorICAgICAgICAgICAgICBpY29uPXs8SGlzdG9yeU91dGxpbmVkIGFyaWEtaGlkZGVuIC8+
fQorICAgICAgICAgICAgLz4KKyAgICAgICAgICA8L2Rpdj4KKyAgICAgICAgKX0KKwogICAgICAg
ICA8ZGl2IGNsYXNzTmFtZT0iYmFja3VwLWl0ZW0iPgogICAgICAgICAgIDxkaXYgY2xhc3NOYW1l
PSJiYWNrdXAtbWV0YSI+CiAgICAgICAgICAgICA8Q2hlY2tib3gKZGlmZiAtLWdpdCBhL2Zyb250
ZW5kL3NyYy9wYWdlcy9pbmRleC9Eb21haW5Nb2RhbC50c3ggYi9mcm9udGVuZC9zcmMvcGFnZXMv
aW5kZXgvRG9tYWluTW9kYWwudHN4Cm5ldyBmaWxlIG1vZGUgMTAwNjQ0CmluZGV4IDAwMDAwMDAu
LjY2MzY2NDMKLS0tIC9kZXYvbnVsbAorKysgYi9mcm9udGVuZC9zcmMvcGFnZXMvaW5kZXgvRG9t
YWluTW9kYWwudHN4CkBAIC0wLDAgKzEsMzUzIEBACitpbXBvcnQgeyB1c2VDYWxsYmFjaywgdXNl
RWZmZWN0LCB1c2VSZWYsIHVzZVN0YXRlIH0gZnJvbSAicmVhY3QiOworaW1wb3J0IHsgdXNlVHJh
bnNsYXRpb24gfSBmcm9tICJyZWFjdC1pMThuZXh0IjsKK2ltcG9ydCB7CisgIEFsZXJ0LAorICBC
dXR0b24sCisgIERlc2NyaXB0aW9ucywKKyAgSW5wdXQsCisgIE1vZGFsLAorICBTcGFjZSwKKyAg
U3BpbiwKKyAgVGFnLAorICBUeXBvZ3JhcGh5LAorfSBmcm9tICJhbnRkIjsKK2ltcG9ydCB7Cisg
IEdsb2JhbE91dGxpbmVkLAorICBTYWZldHlDZXJ0aWZpY2F0ZU91dGxpbmVkLAorICBTZWFyY2hP
dXRsaW5lZCwKK30gZnJvbSAiQGFudC1kZXNpZ24vaWNvbnMiOworCitpbXBvcnQgeyBIdHRwVXRp
bCB9IGZyb20gIkAvdXRpbHMiOworCitpbnRlcmZhY2UgS2l0Sm9iIHsKKyAgc3RhdGU6ICIiIHwg
InF1ZXVlZCIgfCAicnVubmluZyIgfCAib2siIHwgImZhaWwiOworICBkb21haW46IHN0cmluZzsK
KyAgbWVzc2FnZTogc3RyaW5nOworICBsb2c6IHN0cmluZzsKKyAgdGltZTogbnVtYmVyOworfQor
CitpbnRlcmZhY2UgS2l0RG9tYWluSW5mbyB7CisgIGF2YWlsYWJsZTogYm9vbGVhbjsKKyAgZG9t
YWluOiBzdHJpbmc7CisgIGNlcnRTdWJqZWN0OiBzdHJpbmc7CisgIGNlcnRJc3N1ZXI6IHN0cmlu
ZzsKKyAgY2VydE5hbWVzOiBzdHJpbmdbXSB8IG51bGw7CisgIGNlcnROb3RBZnRlcjogbnVtYmVy
OworICB0cnVzdGVkOiBib29sZWFuOworICBzZXJ2ZXJJcDogc3RyaW5nOworICBqb2I6IEtpdEpv
YjsKK30KKworaW50ZXJmYWNlIEtpdERvbWFpbkNoZWNrIHsKKyAgZG9tYWluOiBzdHJpbmc7Cisg
IHJlc29sdmVkOiBzdHJpbmdbXTsKKyAgc2VydmVySXA6IHN0cmluZzsKKyAgbWF0Y2g6IGJvb2xl
YW47Cit9CisKK2ludGVyZmFjZSBEb21haW5Nb2RhbFByb3BzIHsKKyAgb3BlbjogYm9vbGVhbjsK
KyAgb25DbG9zZTogKCkgPT4gdm9pZDsKK30KKworLy8gVGhlIFVSTCB0aGUgcGFuZWwgd2lsbCBh
bnN3ZXIgb24gb25jZSBpdCBzZXJ2ZXMgdGhlIGdpdmVuIGRvbWFpbi4KK2V4cG9ydCBmdW5jdGlv
biBwYW5lbFVybEZvcihkb21haW46IHN0cmluZyk6IHN0cmluZyB7CisgIGNvbnN0IHBvcnQgPSB3
aW5kb3cubG9jYXRpb24ucG9ydCA/IGA6JHt3aW5kb3cubG9jYXRpb24ucG9ydH1gIDogIiI7Cisg
IGNvbnN0IGJhc2UgPSB3aW5kb3cuWF9VSV9CQVNFX1BBVEggfHwgIi8iOworICByZXR1cm4gYGh0
dHBzOi8vJHtkb21haW59JHtwb3J0fSR7YmFzZS5zdGFydHNXaXRoKCIvIikgPyBiYXNlIDogYC8k
e2Jhc2V9YH1gOworfQorCitleHBvcnQgZGVmYXVsdCBmdW5jdGlvbiBEb21haW5Nb2RhbCh7IG9w
ZW4sIG9uQ2xvc2UgfTogRG9tYWluTW9kYWxQcm9wcykgeworICBjb25zdCB7IHQgfSA9IHVzZVRy
YW5zbGF0aW9uKCk7CisgIGNvbnN0IFtpbmZvLCBzZXRJbmZvXSA9IHVzZVN0YXRlPEtpdERvbWFp
bkluZm8gfCBudWxsPihudWxsKTsKKyAgY29uc3QgW2RvbWFpbiwgc2V0RG9tYWluXSA9IHVzZVN0
YXRlKCIiKTsKKyAgY29uc3QgW2NoZWNrLCBzZXRDaGVja10gPSB1c2VTdGF0ZTxLaXREb21haW5D
aGVjayB8IG51bGw+KG51bGwpOworICBjb25zdCBbY2hlY2tpbmcsIHNldENoZWNraW5nXSA9IHVz
ZVN0YXRlKGZhbHNlKTsKKyAgY29uc3QgW3N1Ym1pdHRpbmcsIHNldFN1Ym1pdHRpbmddID0gdXNl
U3RhdGUoZmFsc2UpOworICBjb25zdCBbd2F0Y2hpbmcsIHNldFdhdGNoaW5nXSA9IHVzZVN0YXRl
KGZhbHNlKTsKKyAgY29uc3QgdGltZXIgPSB1c2VSZWY8bnVtYmVyIHwgdW5kZWZpbmVkPih1bmRl
ZmluZWQpOworCisgIGNvbnN0IGxvYWQgPSB1c2VDYWxsYmFjayhhc3luYyAoKSA9PiB7CisgICAg
Ly8gVGhlIHBhbmVsIHJlc3RhcnRzIGF0IHRoZSBlbmQgb2YgYSBjaGFuZ2UsIHNvIGZhaWxlZCBw
b2xscyBhcmUgZXhwZWN0ZWQuCisgICAgY29uc3QgbXNnID0gYXdhaXQgSHR0cFV0aWwuZ2V0PEtp
dERvbWFpbkluZm8+KAorICAgICAgIi9wYW5lbC9hcGkvc2VydmVyL2tpdERvbWFpbiIsCisgICAg
ICB1bmRlZmluZWQsCisgICAgICB7CisgICAgICAgIHNpbGVudDogdHJ1ZSwKKyAgICAgIH0sCisg
ICAgKTsKKyAgICBpZiAobXNnPy5zdWNjZXNzICYmIG1zZy5vYmopIHsKKyAgICAgIHNldEluZm8o
bXNnLm9iaik7CisgICAgICByZXR1cm4gbXNnLm9iajsKKyAgICB9CisgICAgcmV0dXJuIG51bGw7
CisgIH0sIFtdKTsKKworICB1c2VFZmZlY3QoKCkgPT4geworICAgIGlmICghb3BlbikgcmV0dXJu
OworICAgIHZvaWQgbG9hZCgpOworICB9LCBbb3BlbiwgbG9hZF0pOworCisgIC8vIFBvbGwgd2hp
bGUgYSBjaGFuZ2UgaXMgcXVldWVkIG9yIHJ1bm5pbmcuCisgIHVzZUVmZmVjdCgoKSA9PiB7Cisg
ICAgY29uc3Qgc3RhdGUgPSBpbmZvPy5qb2I/LnN0YXRlOworICAgIGNvbnN0IGJ1c3kgPSBzdGF0
ZSA9PT0gInF1ZXVlZCIgfHwgc3RhdGUgPT09ICJydW5uaW5nIjsKKyAgICBpZiAoIW9wZW4gfHwg
IShidXN5IHx8IHdhdGNoaW5nKSkgcmV0dXJuOworICAgIHRpbWVyLmN1cnJlbnQgPSB3aW5kb3cu
c2V0VGltZW91dChhc3luYyAoKSA9PiB7CisgICAgICBjb25zdCBuZXh0ID0gYXdhaXQgbG9hZCgp
OworICAgICAgY29uc3QgcyA9IG5leHQ/LmpvYj8uc3RhdGU7CisgICAgICBpZiAocyA9PT0gIm9r
IiB8fCBzID09PSAiZmFpbCIpIHNldFdhdGNoaW5nKGZhbHNlKTsKKyAgICAgIGVsc2UgaWYgKCFu
ZXh0KSBzZXRJbmZvKChjdXIpID0+IChjdXIgPyB7IC4uLmN1ciB9IDogY3VyKSk7IC8vIHJldHJ5
IHdoaWxlIHRoZSBwYW5lbCByZXN0YXJ0cworICAgIH0sIDMwMDApOworICAgIHJldHVybiAoKSA9
PiB3aW5kb3cuY2xlYXJUaW1lb3V0KHRpbWVyLmN1cnJlbnQpOworICB9LCBbb3BlbiwgaW5mbywg
d2F0Y2hpbmcsIGxvYWRdKTsKKworICBhc3luYyBmdW5jdGlvbiBydW5DaGVjaygpIHsKKyAgICBp
ZiAoIWRvbWFpbi50cmltKCkpIHJldHVybjsKKyAgICBzZXRDaGVja2luZyh0cnVlKTsKKyAgICBj
b25zdCBtc2cgPSBhd2FpdCBIdHRwVXRpbC5wb3N0PEtpdERvbWFpbkNoZWNrPigKKyAgICAgICIv
cGFuZWwvYXBpL3NlcnZlci9raXREb21haW5DaGVjayIsCisgICAgICB7CisgICAgICAgIGRvbWFp
bjogZG9tYWluLnRyaW0oKSwKKyAgICAgIH0sCisgICAgKTsKKyAgICBzZXRDaGVja2luZyhmYWxz
ZSk7CisgICAgc2V0Q2hlY2sobXNnPy5zdWNjZXNzICYmIG1zZy5vYmogPyBtc2cub2JqIDogbnVs
bCk7CisgIH0KKworICBhc3luYyBmdW5jdGlvbiBhcHBseSgpIHsKKyAgICBpZiAoIWNoZWNrPy5t
YXRjaCkgcmV0dXJuOworICAgIHNldFN1Ym1pdHRpbmcodHJ1ZSk7CisgICAgY29uc3QgbXNnID0g
YXdhaXQgSHR0cFV0aWwucG9zdCgKKyAgICAgICIvcGFuZWwvYXBpL3NlcnZlci9raXREb21haW4i
LAorICAgICAgeyBkb21haW46IGNoZWNrLmRvbWFpbiB9LAorICAgICAgeworICAgICAgICBzaWxl
bnRTdWNjZXNzOiB0cnVlLAorICAgICAgfSwKKyAgICApOworICAgIHNldFN1Ym1pdHRpbmcoZmFs
c2UpOworICAgIGlmIChtc2c/LnN1Y2Nlc3MpIHsKKyAgICAgIHNldFdhdGNoaW5nKHRydWUpOwor
ICAgICAgc2V0SW5mbygoY3VyKSA9PgorICAgICAgICBjdXIKKyAgICAgICAgICA/IHsKKyAgICAg
ICAgICAgICAgLi4uY3VyLAorICAgICAgICAgICAgICBqb2I6IHsKKyAgICAgICAgICAgICAgICBz
dGF0ZTogInF1ZXVlZCIsCisgICAgICAgICAgICAgICAgZG9tYWluOiBjaGVjay5kb21haW4sCisg
ICAgICAgICAgICAgICAgbWVzc2FnZTogIiIsCisgICAgICAgICAgICAgICAgbG9nOiAiIiwKKyAg
ICAgICAgICAgICAgICB0aW1lOiAwLAorICAgICAgICAgICAgICB9LAorICAgICAgICAgICAgfQor
ICAgICAgICAgIDogY3VyLAorICAgICAgKTsKKyAgICB9CisgIH0KKworICBjb25zdCBqb2IgPSBp
bmZvPy5qb2I7CisgIGNvbnN0IGJ1c3kgPQorICAgIGpvYj8uc3RhdGUgPT09ICJxdWV1ZWQiIHx8
IGpvYj8uc3RhdGUgPT09ICJydW5uaW5nIiB8fCBzdWJtaXR0aW5nOworICBjb25zdCBpcCA9IGNo
ZWNrPy5zZXJ2ZXJJcCB8fCBpbmZvPy5zZXJ2ZXJJcCB8fCAiPyI7CisKKyAgbGV0IGNlcnRUYWcg
PSA8VGFnPnt0KCJwYWdlcy5pbmRleC5raXREb21haW4uY2VydE1pc3NpbmciKX08L1RhZz47Cisg
IGlmIChpbmZvPy5jZXJ0Tm90QWZ0ZXIpIHsKKyAgICBjb25zdCBkYXRlID0gbmV3IERhdGUoaW5m
by5jZXJ0Tm90QWZ0ZXIgKiAxMDAwKS50b0xvY2FsZURhdGVTdHJpbmcoKTsKKyAgICBjZXJ0VGFn
ID0gKAorICAgICAgPFNwYWNlIHNpemU9ezR9IHdyYXA+CisgICAgICAgIHtpbmZvLnRydXN0ZWQg
PyAoCisgICAgICAgICAgPFRhZyBjb2xvcj0ic3VjY2VzcyI+CisgICAgICAgICAgICB7dCgicGFn
ZXMuaW5kZXgua2l0RG9tYWluLmNlcnRUcnVzdGVkIiwgeworICAgICAgICAgICAgICBpc3N1ZXI6
IGluZm8uY2VydElzc3VlciwKKyAgICAgICAgICAgIH0pfQorICAgICAgICAgIDwvVGFnPgorICAg
ICAgICApIDogKAorICAgICAgICAgIDxUYWcgY29sb3I9Indhcm5pbmciPnt0KCJwYWdlcy5pbmRl
eC5raXREb21haW4uY2VydFNlbGYiKX08L1RhZz4KKyAgICAgICAgKX0KKyAgICAgICAgPFR5cG9n
cmFwaHkuVGV4dCB0eXBlPSJzZWNvbmRhcnkiPgorICAgICAgICAgIHt0KCJwYWdlcy5pbmRleC5r
aXREb21haW4uZXhwaXJlcyIsIHsgZGF0ZSB9KX0KKyAgICAgICAgPC9UeXBvZ3JhcGh5LlRleHQ+
CisgICAgICA8L1NwYWNlPgorICAgICk7CisgIH0KKworICByZXR1cm4gKAorICAgIDxNb2RhbAor
ICAgICAgb3Blbj17b3Blbn0KKyAgICAgIHRpdGxlPXsKKyAgICAgICAgPFNwYWNlPgorICAgICAg
ICAgIDxTYWZldHlDZXJ0aWZpY2F0ZU91dGxpbmVkIC8+CisgICAgICAgICAge3QoInBhZ2VzLmlu
ZGV4LmtpdERvbWFpbi50aXRsZSIpfQorICAgICAgICA8L1NwYWNlPgorICAgICAgfQorICAgICAg
Zm9vdGVyPXtudWxsfQorICAgICAgb25DYW5jZWw9e29uQ2xvc2V9CisgICAgICB3aWR0aD17NTYw
fQorICAgICAgZGVzdHJveU9uSGlkZGVuCisgICAgPgorICAgICAgeyFpbmZvID8gKAorICAgICAg
ICA8ZGl2IHN0eWxlPXt7IHRleHRBbGlnbjogImNlbnRlciIsIHBhZGRpbmc6IDI0IH19PgorICAg
ICAgICAgIDxTcGluIC8+CisgICAgICAgIDwvZGl2PgorICAgICAgKSA6ICgKKyAgICAgICAgPFNw
YWNlIGRpcmVjdGlvbj0idmVydGljYWwiIHNpemU9Im1pZGRsZSIgc3R5bGU9e3sgd2lkdGg6ICIx
MDAlIiB9fT4KKyAgICAgICAgICA8RGVzY3JpcHRpb25zIHNpemU9InNtYWxsIiBjb2x1bW49ezF9
IGJvcmRlcmVkPgorICAgICAgICAgICAgPERlc2NyaXB0aW9ucy5JdGVtIGxhYmVsPXt0KCJwYWdl
cy5pbmRleC5raXREb21haW4uY3VycmVudCIpfT4KKyAgICAgICAgICAgICAge2luZm8uZG9tYWlu
ID8gKAorICAgICAgICAgICAgICAgIDxUeXBvZ3JhcGh5LlRleHQgc3Ryb25nPntpbmZvLmRvbWFp
bn08L1R5cG9ncmFwaHkuVGV4dD4KKyAgICAgICAgICAgICAgKSA6ICgKKyAgICAgICAgICAgICAg
ICB0KCJwYWdlcy5pbmRleC5raXREb21haW4ubm9uZSIpCisgICAgICAgICAgICAgICl9CisgICAg
ICAgICAgICA8L0Rlc2NyaXB0aW9ucy5JdGVtPgorICAgICAgICAgICAgPERlc2NyaXB0aW9ucy5J
dGVtIGxhYmVsPXt0KCJwYWdlcy5pbmRleC5raXREb21haW4uY2VydCIpfT4KKyAgICAgICAgICAg
ICAge2NlcnRUYWd9CisgICAgICAgICAgICA8L0Rlc2NyaXB0aW9ucy5JdGVtPgorICAgICAgICAg
ICAgPERlc2NyaXB0aW9ucy5JdGVtIGxhYmVsPXt0KCJwYWdlcy5pbmRleC5raXREb21haW4uc2Vy
dmVySXAiKX0+CisgICAgICAgICAgICAgIDxUeXBvZ3JhcGh5LlRleHQgY29weWFibGU+e2luZm8u
c2VydmVySXAgfHwgIi0ifTwvVHlwb2dyYXBoeS5UZXh0PgorICAgICAgICAgICAgPC9EZXNjcmlw
dGlvbnMuSXRlbT4KKyAgICAgICAgICA8L0Rlc2NyaXB0aW9ucz4KKworICAgICAgICAgIHshaW5m
by5hdmFpbGFibGUgJiYgKAorICAgICAgICAgICAgPEFsZXJ0CisgICAgICAgICAgICAgIHR5cGU9
Indhcm5pbmciCisgICAgICAgICAgICAgIHNob3dJY29uCisgICAgICAgICAgICAgIHRpdGxlPXt0
KCJwYWdlcy5pbmRleC5raXREb21haW4udW5hdmFpbGFibGUiKX0KKyAgICAgICAgICAgIC8+Cisg
ICAgICAgICAgKX0KKworICAgICAgICAgIHtqb2I/LnN0YXRlID09PSAicXVldWVkIiAmJiAoCisg
ICAgICAgICAgICA8QWxlcnQKKyAgICAgICAgICAgICAgdHlwZT0iaW5mbyIKKyAgICAgICAgICAg
ICAgc2hvd0ljb24KKyAgICAgICAgICAgICAgaWNvbj17PFNwaW4gc2l6ZT0ic21hbGwiIC8+fQor
ICAgICAgICAgICAgICB0aXRsZT17dCgicGFnZXMuaW5kZXgua2l0RG9tYWluLnF1ZXVlZCIpfQor
ICAgICAgICAgICAgLz4KKyAgICAgICAgICApfQorICAgICAgICAgIHtqb2I/LnN0YXRlID09PSAi
cnVubmluZyIgJiYgKAorICAgICAgICAgICAgPEFsZXJ0CisgICAgICAgICAgICAgIHR5cGU9Imlu
Zm8iCisgICAgICAgICAgICAgIHNob3dJY29uCisgICAgICAgICAgICAgIGljb249ezxTcGluIHNp
emU9InNtYWxsIiAvPn0KKyAgICAgICAgICAgICAgdGl0bGU9e3QoInBhZ2VzLmluZGV4LmtpdERv
bWFpbi5ydW5uaW5nIiwgeyBkb21haW46IGpvYi5kb21haW4gfSl9CisgICAgICAgICAgICAvPgor
ICAgICAgICAgICl9CisgICAgICAgICAge2pvYj8uc3RhdGUgPT09ICJvayIgJiYgKAorICAgICAg
ICAgICAgPEFsZXJ0CisgICAgICAgICAgICAgIHR5cGU9InN1Y2Nlc3MiCisgICAgICAgICAgICAg
IHNob3dJY29uCisgICAgICAgICAgICAgIHRpdGxlPXt0KCJwYWdlcy5pbmRleC5raXREb21haW4u
b2siLCB7IGRvbWFpbjogam9iLmRvbWFpbiB9KX0KKyAgICAgICAgICAgICAgZGVzY3JpcHRpb249
eworICAgICAgICAgICAgICAgIDxTcGFjZSBkaXJlY3Rpb249InZlcnRpY2FsIiBzaXplPXs0fT4K
KyAgICAgICAgICAgICAgICAgIDxUeXBvZ3JhcGh5LlRleHQgY29weWFibGUgY29kZT4KKyAgICAg
ICAgICAgICAgICAgICAge3BhbmVsVXJsRm9yKGpvYi5kb21haW4pfQorICAgICAgICAgICAgICAg
ICAgPC9UeXBvZ3JhcGh5LlRleHQ+CisgICAgICAgICAgICAgICAgICA8QnV0dG9uCisgICAgICAg
ICAgICAgICAgICAgIHR5cGU9InByaW1hcnkiCisgICAgICAgICAgICAgICAgICAgIHNpemU9InNt
YWxsIgorICAgICAgICAgICAgICAgICAgICBocmVmPXtwYW5lbFVybEZvcihqb2IuZG9tYWluKX0K
KyAgICAgICAgICAgICAgICAgICAgaWNvbj17PEdsb2JhbE91dGxpbmVkIC8+fQorICAgICAgICAg
ICAgICAgICAgPgorICAgICAgICAgICAgICAgICAgICB7dCgicGFnZXMuaW5kZXgua2l0RG9tYWlu
Lm9wZW4iKX0KKyAgICAgICAgICAgICAgICAgIDwvQnV0dG9uPgorICAgICAgICAgICAgICAgIDwv
U3BhY2U+CisgICAgICAgICAgICAgIH0KKyAgICAgICAgICAgIC8+CisgICAgICAgICAgKX0KKyAg
ICAgICAgICB7am9iPy5zdGF0ZSA9PT0gImZhaWwiICYmICgKKyAgICAgICAgICAgIDxBbGVydAor
ICAgICAgICAgICAgICB0eXBlPSJlcnJvciIKKyAgICAgICAgICAgICAgc2hvd0ljb24KKyAgICAg
ICAgICAgICAgdGl0bGU9e3QoInBhZ2VzLmluZGV4LmtpdERvbWFpbi5mYWlsIiwgeyBtc2c6IGpv
Yi5tZXNzYWdlIH0pfQorICAgICAgICAgICAgLz4KKyAgICAgICAgICApfQorICAgICAgICAgIHtq
b2I/LmxvZyAmJiAoam9iLnN0YXRlID09PSAib2siIHx8IGpvYi5zdGF0ZSA9PT0gImZhaWwiKSAm
JiAoCisgICAgICAgICAgICA8ZGV0YWlscz4KKyAgICAgICAgICAgICAgPHN1bW1hcnk+e3QoInBh
Z2VzLmluZGV4LmtpdERvbWFpbi5sb2ciKX08L3N1bW1hcnk+CisgICAgICAgICAgICAgIDxwcmUK
KyAgICAgICAgICAgICAgICBzdHlsZT17eworICAgICAgICAgICAgICAgICAgbWF4SGVpZ2h0OiAy
MDAsCisgICAgICAgICAgICAgICAgICBvdmVyZmxvdzogImF1dG8iLAorICAgICAgICAgICAgICAg
ICAgZm9udFNpemU6IDEyLAorICAgICAgICAgICAgICAgICAgd2hpdGVTcGFjZTogInByZS13cmFw
IiwKKyAgICAgICAgICAgICAgICB9fQorICAgICAgICAgICAgICA+CisgICAgICAgICAgICAgICAg
e2pvYi5sb2d9CisgICAgICAgICAgICAgIDwvcHJlPgorICAgICAgICAgICAgPC9kZXRhaWxzPgor
ICAgICAgICAgICl9CisKKyAgICAgICAgICA8ZGl2PgorICAgICAgICAgICAgPFR5cG9ncmFwaHku
VGV4dCBzdHJvbmc+CisgICAgICAgICAgICAgIHt0KCJwYWdlcy5pbmRleC5raXREb21haW4ubmV3
RG9tYWluIil9CisgICAgICAgICAgICA8L1R5cG9ncmFwaHkuVGV4dD4KKyAgICAgICAgICAgIDxT
cGFjZS5Db21wYWN0IHN0eWxlPXt7IHdpZHRoOiAiMTAwJSIsIG1hcmdpblRvcDogNiB9fT4KKyAg
ICAgICAgICAgICAgPElucHV0CisgICAgICAgICAgICAgICAgdmFsdWU9e2RvbWFpbn0KKyAgICAg
ICAgICAgICAgICBkaXNhYmxlZD17YnVzeSB8fCAhaW5mby5hdmFpbGFibGV9CisgICAgICAgICAg
ICAgICAgcGxhY2Vob2xkZXI9e3QoInBhZ2VzLmluZGV4LmtpdERvbWFpbi5wbGFjZWhvbGRlciIp
fQorICAgICAgICAgICAgICAgIHByZWZpeD17PEdsb2JhbE91dGxpbmVkIC8+fQorICAgICAgICAg
ICAgICAgIG9uQ2hhbmdlPXsoZSkgPT4geworICAgICAgICAgICAgICAgICAgc2V0RG9tYWluKGUu
dGFyZ2V0LnZhbHVlKTsKKyAgICAgICAgICAgICAgICAgIHNldENoZWNrKG51bGwpOworICAgICAg
ICAgICAgICAgIH19CisgICAgICAgICAgICAgICAgb25QcmVzc0VudGVyPXtydW5DaGVja30KKyAg
ICAgICAgICAgICAgLz4KKyAgICAgICAgICAgICAgPEJ1dHRvbgorICAgICAgICAgICAgICAgIGlj
b249ezxTZWFyY2hPdXRsaW5lZCAvPn0KKyAgICAgICAgICAgICAgICBsb2FkaW5nPXtjaGVja2lu
Z30KKyAgICAgICAgICAgICAgICBkaXNhYmxlZD17YnVzeSB8fCAhaW5mby5hdmFpbGFibGUgfHwg
IWRvbWFpbi50cmltKCl9CisgICAgICAgICAgICAgICAgb25DbGljaz17cnVuQ2hlY2t9CisgICAg
ICAgICAgICAgID4KKyAgICAgICAgICAgICAgICB7dCgicGFnZXMuaW5kZXgua2l0RG9tYWluLmNo
ZWNrIil9CisgICAgICAgICAgICAgIDwvQnV0dG9uPgorICAgICAgICAgICAgPC9TcGFjZS5Db21w
YWN0PgorICAgICAgICAgIDwvZGl2PgorCisgICAgICAgICAge2NoZWNrICYmICgKKyAgICAgICAg
ICAgIDxBbGVydAorICAgICAgICAgICAgICB0eXBlPXtjaGVjay5tYXRjaCA/ICJzdWNjZXNzIiA6
ICJ3YXJuaW5nIn0KKyAgICAgICAgICAgICAgc2hvd0ljb24KKyAgICAgICAgICAgICAgdGl0bGU9
eworICAgICAgICAgICAgICAgIGNoZWNrLm1hdGNoCisgICAgICAgICAgICAgICAgICA/IHQoInBh
Z2VzLmluZGV4LmtpdERvbWFpbi5tYXRjaCIsIHsKKyAgICAgICAgICAgICAgICAgICAgICBkb21h
aW46IGNoZWNrLmRvbWFpbiwKKyAgICAgICAgICAgICAgICAgICAgICBpcCwKKyAgICAgICAgICAg
ICAgICAgICAgfSkKKyAgICAgICAgICAgICAgICAgIDogY2hlY2sucmVzb2x2ZWQubGVuZ3RoCisg
ICAgICAgICAgICAgICAgICAgID8gdCgicGFnZXMuaW5kZXgua2l0RG9tYWluLm1pc21hdGNoIiwg
eworICAgICAgICAgICAgICAgICAgICAgICAgZG9tYWluOiBjaGVjay5kb21haW4sCisgICAgICAg
ICAgICAgICAgICAgICAgICByZXNvbHZlZDogY2hlY2sucmVzb2x2ZWQuam9pbigiLCAiKSwKKyAg
ICAgICAgICAgICAgICAgICAgICAgIGlwLAorICAgICAgICAgICAgICAgICAgICAgIH0pCisgICAg
ICAgICAgICAgICAgICAgIDogdCgicGFnZXMuaW5kZXgua2l0RG9tYWluLnVucmVzb2x2ZWQiLCB7
CisgICAgICAgICAgICAgICAgICAgICAgICBkb21haW46IGNoZWNrLmRvbWFpbiwKKyAgICAgICAg
ICAgICAgICAgICAgICAgIGlwLAorICAgICAgICAgICAgICAgICAgICAgIH0pCisgICAgICAgICAg
ICAgIH0KKyAgICAgICAgICAgIC8+CisgICAgICAgICAgKX0KKworICAgICAgICAgIDxCdXR0b24K
KyAgICAgICAgICAgIHR5cGU9InByaW1hcnkiCisgICAgICAgICAgICBibG9jaworICAgICAgICAg
ICAgaWNvbj17PFNhZmV0eUNlcnRpZmljYXRlT3V0bGluZWQgLz59CisgICAgICAgICAgICBkaXNh
YmxlZD17IWNoZWNrPy5tYXRjaCB8fCBidXN5fQorICAgICAgICAgICAgbG9hZGluZz17YnVzeX0K
KyAgICAgICAgICAgIG9uQ2xpY2s9e2FwcGx5fQorICAgICAgICAgID4KKyAgICAgICAgICAgIHt0
KCJwYWdlcy5pbmRleC5raXREb21haW4uYXBwbHkiKX0KKyAgICAgICAgICA8L0J1dHRvbj4KKyAg
ICAgICAgICA8VHlwb2dyYXBoeS5QYXJhZ3JhcGgKKyAgICAgICAgICAgIHR5cGU9InNlY29uZGFy
eSIKKyAgICAgICAgICAgIHN0eWxlPXt7IG1hcmdpbkJvdHRvbTogMCwgZm9udFNpemU6IDEyIH19
CisgICAgICAgICAgPgorICAgICAgICAgICAge3QoInBhZ2VzLmluZGV4LmtpdERvbWFpbi5hcHBs
eUhpbnQiKX0KKyAgICAgICAgICAgIDxiciAvPgorICAgICAgICAgICAge3QoInBhZ2VzLmluZGV4
LmtpdERvbWFpbi5ub3RlIil9CisgICAgICAgICAgPC9UeXBvZ3JhcGh5LlBhcmFncmFwaD4KKyAg
ICAgICAgPC9TcGFjZT4KKyAgICAgICl9CisgICAgPC9Nb2RhbD4KKyAgKTsKK30KZGlmZiAtLWdp
dCBhL2Zyb250ZW5kL3NyYy9wYWdlcy9pbmRleC9JbmRleFBhZ2UudHN4IGIvZnJvbnRlbmQvc3Jj
L3BhZ2VzL2luZGV4L0luZGV4UGFnZS50c3gKaW5kZXggYzZkNGZlZi4uNjQ5NzUxZCAxMDA2NDQK
LS0tIGEvZnJvbnRlbmQvc3JjL3BhZ2VzL2luZGV4L0luZGV4UGFnZS50c3gKKysrIGIvZnJvbnRl
bmQvc3JjL3BhZ2VzL2luZGV4L0luZGV4UGFnZS50c3gKQEAgLTIyLDcgKzIyLDYgQEAgaW1wb3J0
IHsgdXNlU3RhdHVzUXVlcnkgfSBmcm9tICdAL2FwaS9xdWVyaWVzL3VzZVN0YXR1c1F1ZXJ5JzsK
IGltcG9ydCB7IHVzZU1lZGlhUXVlcnkgfSBmcm9tICdAL2hvb2tzL3VzZU1lZGlhUXVlcnknOwog
aW1wb3J0IEFwcFNpZGViYXIgZnJvbSAnQC9sYXlvdXRzL0FwcFNpZGViYXInOwogaW1wb3J0IHsg
TGF6eU1vdW50IH0gZnJvbSAnQC9jb21wb25lbnRzL3V0aWxpdHknOwotaW1wb3J0IFNwb25zb3JT
bG90IGZyb20gJ0AvY29tcG9uZW50cy9zcG9uc29yL1Nwb25zb3JTbG90JzsKIGltcG9ydCB7IHNl
dE1lc3NhZ2VJbnN0YW5jZSB9IGZyb20gJ0AvdXRpbHMvbWVzc2FnZUJ1cyc7CiBpbXBvcnQgT3Zl
cnZpZXdBY3Rpb25CYXIgZnJvbSAnLi9PdmVydmlld0FjdGlvbkJhcic7CiBpbXBvcnQgVml0YWxU
aWxlIGZyb20gJy4vVml0YWxUaWxlJzsKQEAgLTM0LDcgKzMzLDkgQEAgaW1wb3J0IHR5cGUgeyBQ
YW5lbFVwZGF0ZUluZm8gfSBmcm9tICcuL1BhbmVsVXBkYXRlTW9kYWwnOwogY29uc3QgSnNvbkVk
aXRvciA9IGxhenkoKCkgPT4gaW1wb3J0KCdAL2NvbXBvbmVudHMvZm9ybS9Kc29uRWRpdG9yJykp
OwogY29uc3QgUGFuZWxVcGRhdGVNb2RhbCA9IGxhenkoKCkgPT4gaW1wb3J0KCcuL1BhbmVsVXBk
YXRlTW9kYWwnKSk7CiBjb25zdCBMb2dNb2RhbCA9IGxhenkoKCkgPT4gaW1wb3J0KCcuL0xvZ01v
ZGFsJykpOworaW1wb3J0IEdvZHVja0hlcm8gZnJvbSAnQC9jb21wb25lbnRzL2dvZHVjay9Hb2R1
Y2tIZXJvJzsKIGNvbnN0IEJhY2t1cE1vZGFsID0gbGF6eSgoKSA9PiBpbXBvcnQoJy4vQmFja3Vw
TW9kYWwnKSk7Citjb25zdCBEb21haW5Nb2RhbCA9IGxhenkoKCkgPT4gaW1wb3J0KCcuL0RvbWFp
bk1vZGFsJykpOwogY29uc3QgU3lzdGVtSGlzdG9yeU1vZGFsID0gbGF6eSgoKSA9PiBpbXBvcnQo
Jy4vU3lzdGVtSGlzdG9yeU1vZGFsJykpOwogY29uc3QgWHJheU1ldHJpY3NNb2RhbCA9IGxhenko
KCkgPT4gaW1wb3J0KCcuL1hyYXlNZXRyaWNzTW9kYWwnKSk7CiBjb25zdCBYcmF5TG9nTW9kYWwg
PSBsYXp5KCgpID0+IGltcG9ydCgnLi9YcmF5TG9nTW9kYWwnKSk7CkBAIC02NSw2ICs2Niw3IEBA
IGV4cG9ydCBkZWZhdWx0IGZ1bmN0aW9uIEluZGV4UGFnZSgpIHsKICAgY29uc3QgW3Nob3dJcCwg
c2V0U2hvd0lwXSA9IHVzZVN0YXRlKGZhbHNlKTsKICAgY29uc3QgW2xvZ3NPcGVuLCBzZXRMb2dz
T3Blbl0gPSB1c2VTdGF0ZShmYWxzZSk7CiAgIGNvbnN0IFtiYWNrdXBPcGVuLCBzZXRCYWNrdXBP
cGVuXSA9IHVzZVN0YXRlKGZhbHNlKTsKKyAgY29uc3QgW2RvbWFpbk9wZW4sIHNldERvbWFpbk9w
ZW5dID0gdXNlU3RhdGUoZmFsc2UpOwogICBjb25zdCBbcGFuZWxVcGRhdGVPcGVuLCBzZXRQYW5l
bFVwZGF0ZU9wZW5dID0gdXNlU3RhdGUoZmFsc2UpOwogICBjb25zdCBbc3lzSGlzdG9yeU9wZW4s
IHNldFN5c0hpc3RvcnlPcGVuXSA9IHVzZVN0YXRlKGZhbHNlKTsKICAgY29uc3QgW3hyYXlNZXRy
aWNzT3Blbiwgc2V0WHJheU1ldHJpY3NPcGVuXSA9IHVzZVN0YXRlKGZhbHNlKTsKQEAgLTE5NCw2
ICsxOTYsNyBAQCBleHBvcnQgZGVmYXVsdCBmdW5jdGlvbiBJbmRleFBhZ2UoKSB7CiAgICAgICAg
ICAgICAgICAgLz4KICAgICAgICAgICAgICAgKSA6ICgKICAgICAgICAgICAgICAgICA8ZGl2IGNs
YXNzTmFtZT0ib3YtcGFnZSI+CisgICAgICAgICAgICAgICAgICA8R29kdWNrSGVybyB2ZXJzaW9u
PXtkaXNwbGF5VmVyc2lvbn0gLz4KICAgICAgICAgICAgICAgICAgIDxPdmVydmlld0FjdGlvbkJh
cgogICAgICAgICAgICAgICAgICAgICBzdGF0dXM9e3N0YXR1c30KICAgICAgICAgICAgICAgICAg
ICAgaXNNb2JpbGU9e2lzTW9iaWxlfQpAQCAtMjA4LDEzICsyMTEsMTMgQEAgZXhwb3J0IGRlZmF1
bHQgZnVuY3Rpb24gSW5kZXhQYWdlKCkgewogICAgICAgICAgICAgICAgICAgICBvbk9wZW5BbW5l
emlhV0dMb2dzPXsoKSA9PiBzZXRBbW5lemlhd2dMb2dzT3Blbih0cnVlKX0KICAgICAgICAgICAg
ICAgICAgICAgb25PcGVuQ29uZmlnPXtvcGVuQ29uZmlnfQogICAgICAgICAgICAgICAgICAgICBv
bk9wZW5CYWNrdXA9eygpID0+IHNldEJhY2t1cE9wZW4odHJ1ZSl9CisgICAgICAgICAgICAgICAg
ICAgIG9uT3BlbkRvbWFpbj17KCkgPT4gc2V0RG9tYWluT3Blbih0cnVlKX0KICAgICAgICAgICAg
ICAgICAgICAgb25PcGVuU3lzdGVtSGlzdG9yeT17KCkgPT4gc2V0U3lzSGlzdG9yeU9wZW4odHJ1
ZSl9CiAgICAgICAgICAgICAgICAgICAgIG9uT3BlblhyYXlNZXRyaWNzPXsoKSA9PiBzZXRYcmF5
TWV0cmljc09wZW4odHJ1ZSl9CiAgICAgICAgICAgICAgICAgICAgIG9uT3BlblBhbmVsVXBkYXRl
PXsoKSA9PiBzZXRQYW5lbFVwZGF0ZU9wZW4odHJ1ZSl9CiAgICAgICAgICAgICAgICAgICAgIG9u
T3BlblZlcnNpb25Td2l0Y2g9eygpID0+IHNldFZlcnNpb25PcGVuKHRydWUpfQogICAgICAgICAg
ICAgICAgICAgLz4KIAotICAgICAgICAgICAgICAgICAgPFNwb25zb3JTbG90IHNsb3Q9ImRhc2hi
b2FyZCIgLz4KIAogICAgICAgICAgICAgICAgICAge2hlYWx0aCAmJiAoCiAgICAgICAgICAgICAg
ICAgICAgIDxkaXYgY2xhc3NOYW1lPSJvdi1oZWFsdGgiIHN0eWxlPXt7IGNvbG9yOiBoZWFsdGgu
Y29sb3IgfX0+CkBAIC0zMjcsNiArMzMwLDkgQEAgZXhwb3J0IGRlZmF1bHQgZnVuY3Rpb24gSW5k
ZXhQYWdlKCkgewogICAgICAgICAgICAgb25CdXN5PXtzZXRCdXN5fQogICAgICAgICAgIC8+CiAg
ICAgICAgIDwvTGF6eU1vdW50PgorICAgICAgICA8TGF6eU1vdW50IHdoZW49e2RvbWFpbk9wZW59
PgorICAgICAgICAgIDxEb21haW5Nb2RhbCBvcGVuPXtkb21haW5PcGVufSBvbkNsb3NlPXsoKSA9
PiBzZXREb21haW5PcGVuKGZhbHNlKX0gLz4KKyAgICAgICAgPC9MYXp5TW91bnQ+CiAgICAgICAg
IDxMYXp5TW91bnQgd2hlbj17c3lzSGlzdG9yeU9wZW59PgogICAgICAgICAgIDxTeXN0ZW1IaXN0
b3J5TW9kYWwKICAgICAgICAgICAgIG9wZW49e3N5c0hpc3RvcnlPcGVufQpkaWZmIC0tZ2l0IGEv
ZnJvbnRlbmQvc3JjL3BhZ2VzL2luZGV4L092ZXJ2aWV3QWN0aW9uQmFyLnRzeCBiL2Zyb250ZW5k
L3NyYy9wYWdlcy9pbmRleC9PdmVydmlld0FjdGlvbkJhci50c3gKaW5kZXggOTAwY2UxZS4uZWJl
YzAzOCAxMDA2NDQKLS0tIGEvZnJvbnRlbmQvc3JjL3BhZ2VzL2luZGV4L092ZXJ2aWV3QWN0aW9u
QmFyLnRzeAorKysgYi9mcm9udGVuZC9zcmMvcGFnZXMvaW5kZXgvT3ZlcnZpZXdBY3Rpb25CYXIu
dHN4CkBAIC0xMyw2ICsxMyw3IEBAIGltcG9ydCB7CiAgIEZpbGVUZXh0T3V0bGluZWQsCiAgIFBv
d2Vyb2ZmT3V0bGluZWQsCiAgIFJlbG9hZE91dGxpbmVkLAorICBTYWZldHlDZXJ0aWZpY2F0ZU91
dGxpbmVkLAogfSBmcm9tICdAYW50LWRlc2lnbi9pY29ucyc7CiAKIGltcG9ydCB7IGZvcm1hdFBh
bmVsVmVyc2lvbiB9IGZyb20gJ0AvbGliL3BhbmVsLXZlcnNpb24nOwpAQCAtMzMsNiArMzQsNyBA
QCBpbnRlcmZhY2UgT3ZlcnZpZXdBY3Rpb25CYXJQcm9wcyB7CiAgIG9uT3BlbkFtbmV6aWFXR0xv
Z3M6ICgpID0+IHZvaWQ7CiAgIG9uT3BlbkNvbmZpZzogKCkgPT4gdm9pZDsKICAgb25PcGVuQmFj
a3VwOiAoKSA9PiB2b2lkOworICBvbk9wZW5Eb21haW46ICgpID0+IHZvaWQ7CiAgIG9uT3BlblN5
c3RlbUhpc3Rvcnk6ICgpID0+IHZvaWQ7CiAgIG9uT3BlblhyYXlNZXRyaWNzOiAoKSA9PiB2b2lk
OwogICBvbk9wZW5QYW5lbFVwZGF0ZTogKCkgPT4gdm9pZDsKQEAgLTY3LDYgKzY5LDcgQEAgZXhw
b3J0IGRlZmF1bHQgZnVuY3Rpb24gT3ZlcnZpZXdBY3Rpb25CYXIoewogICBvbk9wZW5BbW5lemlh
V0dMb2dzLAogICBvbk9wZW5Db25maWcsCiAgIG9uT3BlbkJhY2t1cCwKKyAgb25PcGVuRG9tYWlu
LAogICBvbk9wZW5TeXN0ZW1IaXN0b3J5LAogICBvbk9wZW5YcmF5TWV0cmljcywKICAgb25PcGVu
UGFuZWxVcGRhdGUsCkBAIC0xMzIsNiArMTM1LDEyIEBAIGV4cG9ydCBkZWZhdWx0IGZ1bmN0aW9u
IE92ZXJ2aWV3QWN0aW9uQmFyKHsKICAgICAgICAgdGV4dDogdCgncGFnZXMuaW5kZXguYmFja3Vw
VGl0bGUnKSwKICAgICAgICAgb25DbGljazogb25PcGVuQmFja3VwLAogICAgICAgfSwKKyAgICAg
IHsKKyAgICAgICAga2V5OiAnZG9tYWluJywKKyAgICAgICAgaWNvbjogPFNhZmV0eUNlcnRpZmlj
YXRlT3V0bGluZWQgYXJpYS1oaWRkZW4gLz4sCisgICAgICAgIHRleHQ6IHQoJ3BhZ2VzLmluZGV4
LmtpdERvbWFpbkJ0bicpLAorICAgICAgICBvbkNsaWNrOiBvbk9wZW5Eb21haW4sCisgICAgICB9
LAogICAgIF0sCiAgICAgWwogICAgICAgewpkaWZmIC0tZ2l0IGEvZnJvbnRlbmQvc3JjL3BhZ2Vz
L2xvZ2luL0xvZ2luUGFnZS50c3ggYi9mcm9udGVuZC9zcmMvcGFnZXMvbG9naW4vTG9naW5QYWdl
LnRzeAppbmRleCBiYzliMWM3Li45OTBkMTg0IDEwMDY0NAotLS0gYS9mcm9udGVuZC9zcmMvcGFn
ZXMvbG9naW4vTG9naW5QYWdlLnRzeAorKysgYi9mcm9udGVuZC9zcmMvcGFnZXMvbG9naW4vTG9n
aW5QYWdlLnRzeApAQCAtMjMsMTAgKzIzLDEwIEBAIGltcG9ydCB7CiB9IGZyb20gJ0BhbnQtZGVz
aWduL2ljb25zJzsKIAogaW1wb3J0IHsgRm9ybVByb3ZpZGVyLCB1c2VGb3JtIH0gZnJvbSAncmVh
Y3QtaG9vay1mb3JtJzsKK2ltcG9ydCB7IEdvZHVja1dvcmRtYXJrIH0gZnJvbSAnQC9jb21wb25l
bnRzL2dvZHVjay9Hb2R1Y2tIZXJvJzsKIGltcG9ydCB7IEh0dHBVdGlsLCBMYW5ndWFnZU1hbmFn
ZXIgfSBmcm9tICdAL3V0aWxzJzsKIGltcG9ydCB7IEZvcm1GaWVsZCwgcmhmWm9kVmFsaWRhdGUg
fSBmcm9tICdAL2NvbXBvbmVudHMvZm9ybS9yaGYnOwogaW1wb3J0IHsgc2V0TWVzc2FnZUluc3Rh
bmNlIH0gZnJvbSAnQC91dGlscy9tZXNzYWdlQnVzJzsKLWltcG9ydCBTcG9uc29yU2xvdCBmcm9t
ICdAL2NvbXBvbmVudHMvc3BvbnNvci9TcG9uc29yU2xvdCc7CiBpbXBvcnQgeyBwYXVzZUFuaW1h
dGlvbnNVbnRpbExlYXZlLCB1c2VUaGVtZSB9IGZyb20gJ0AvaG9va3MvdXNlVGhlbWUnOwogaW1w
b3J0IHsgTG9naW5Gb3JtU2NoZW1hLCBUd29GYWN0b3JDb2RlU2NoZW1hLCB0eXBlIExvZ2luRm9y
bVZhbHVlcyB9IGZyb20gJ0Avc2NoZW1hcy9sb2dpbic7CiBpbXBvcnQgJy4vTG9naW5QYWdlLmNz
cyc7CkBAIC0xODYsNyArMTg2LDcgQEAgZXhwb3J0IGRlZmF1bHQgZnVuY3Rpb24gTG9naW5QYWdl
KCkgewogICAgICAgICAgICAgKSA6ICgKICAgICAgICAgICAgICAgPGRpdiBjbGFzc05hbWU9Imxv
Z2luLWNhcmQiPgogICAgICAgICAgICAgICAgIDxkaXYgY2xhc3NOYW1lPSJicmFuZCI+Ci0gICAg
ICAgICAgICAgICAgICA8c3BhbiBjbGFzc05hbWU9ImJyYW5kLW5hbWUiPjNYLVVJPC9zcGFuPgor
ICAgICAgICAgICAgICAgICAgPEdvZHVja1dvcmRtYXJrIGNsYXNzTmFtZT0iYnJhbmQtbmFtZSIg
Lz4KICAgICAgICAgICAgICAgICAgIDxzcGFuIGNsYXNzTmFtZT0iYnJhbmQtYWNjZW50IiBhcmlh
LWhpZGRlbj0idHJ1ZSIgLz4KICAgICAgICAgICAgICAgICA8L2Rpdj4KICAgICAgICAgICAgICAg
ICA8aDIgY2xhc3NOYW1lPSJ3ZWxjb21lIj4KQEAgLTI1NCw3ICsyNTQsNiBAQCBleHBvcnQgZGVm
YXVsdCBmdW5jdGlvbiBMb2dpblBhZ2UoKSB7CiAgICAgICAgICAgICAgICAgICAgIDwvRm9ybS5J
dGVtPgogICAgICAgICAgICAgICAgICAgPC9Gb3JtPgogICAgICAgICAgICAgICAgIDwvRm9ybVBy
b3ZpZGVyPgotICAgICAgICAgICAgICAgIDxTcG9uc29yU2xvdCBzbG90PSJsb2dpbiIgdmFyaWFu
dD0iY29tcGFjdCIgY2xhc3NOYW1lPSJsb2dpbi1zcG9uc29yIiAvPgogICAgICAgICAgICAgICA8
L2Rpdj4KICAgICAgICAgICAgICl9CiAgICAgICAgICAgPC9kaXY+CmRpZmYgLS1naXQgYS9mcm9u
dGVuZC9zcmMvcGFnZXMveHJheS9vdXRib3VuZHMvT3V0Ym91bmRzVGFiLnRzeCBiL2Zyb250ZW5k
L3NyYy9wYWdlcy94cmF5L291dGJvdW5kcy9PdXRib3VuZHNUYWIudHN4CmluZGV4IGI1M2E4NmUu
LjA4MjVjY2QgMTAwNjQ0Ci0tLSBhL2Zyb250ZW5kL3NyYy9wYWdlcy94cmF5L291dGJvdW5kcy9P
dXRib3VuZHNUYWIudHN4CisrKyBiL2Zyb250ZW5kL3NyYy9wYWdlcy94cmF5L291dGJvdW5kcy9P
dXRib3VuZHNUYWIudHN4CkBAIC0zNSw2ICszNSw3IEBAIGltcG9ydCB7CiAgIFdhcm5pbmdPdXRs
aW5lZCwKICAgRXhwb3J0T3V0bGluZWQsCiAgIEltcG9ydE91dGxpbmVkLAorICBCcmFuY2hlc091
dGxpbmVkLAogfSBmcm9tICdAYW50LWRlc2lnbi9pY29ucyc7CiAKIGltcG9ydCB7IGlzT3V0Ym91
bmRQcm90b2NvbCB9IGZyb20gJ0Avc2NoZW1hcy9wcmltaXRpdmVzJzsKQEAgLTQ0LDYgKzQ1LDcg
QEAgaW1wb3J0IFByb21wdE1vZGFsIGZyb20gJ0AvY29tcG9uZW50cy9mZWVkYmFjay9Qcm9tcHRN
b2RhbCc7CiBpbXBvcnQgVGV4dE1vZGFsIGZyb20gJ0AvY29tcG9uZW50cy9mZWVkYmFjay9UZXh0
TW9kYWwnOwogCiBpbXBvcnQgT3V0Ym91bmRGb3JtTW9kYWwgZnJvbSAnLi9PdXRib3VuZEZvcm1N
b2RhbCc7CitpbXBvcnQgUmVsYXlNb2RhbCBmcm9tICcuL1JlbGF5TW9kYWwnOwogaW1wb3J0IHsg
cHJvcGFnYXRlT3V0Ym91bmRUYWdSZW5hbWUgfSBmcm9tICcuLi9iYXNpY3MvaGVscGVycyc7CiBp
bXBvcnQgeyBwbGFuT3V0Ym91bmREZWxldGlvbiwgYXBwbHlPdXRib3VuZERlbGV0aW9uIH0gZnJv
bSAnLi4vcmVmZXJlbmNlLWNsZWFudXAnOwogaW1wb3J0IERlbGV0aW9uSW1wYWN0TGlzdCBmcm9t
ICcuLi9EZWxldGlvbkltcGFjdExpc3QnOwpAQCAtMTEwLDcgKzExMiw3IEBAIGV4cG9ydCBkZWZh
dWx0IGZ1bmN0aW9uIE91dGJvdW5kc1RhYih7CiAgIG91dGJvdW5kVGVzdFN0YXRlcywKICAgc3Vi
c2NyaXB0aW9uVGVzdFN0YXRlcywKICAgdGVzdGluZ0FsbCwKLSAgaW5ib3VuZFRhZ3M6IF9pbmJv
dW5kVGFncywKKyAgaW5ib3VuZFRhZ3MsCiAgIHN1YnNjcmlwdGlvbk91dGJvdW5kcywKICAgc3Vi
c2NyaXB0aW9uT3V0Ym91bmRUYWdzLAogICBpc01vYmlsZSwKQEAgLTI5MSw2ICsyOTMsNyBAQCBl
eHBvcnQgZGVmYXVsdCBmdW5jdGlvbiBPdXRib3VuZHNUYWIoewogICB9CiAKICAgY29uc3QgW2lt
cG9ydE9wZW4sIHNldEltcG9ydE9wZW5dID0gdXNlU3RhdGUoZmFsc2UpOworICBjb25zdCBbcmVs
YXlPcGVuLCBzZXRSZWxheU9wZW5dID0gdXNlU3RhdGUoZmFsc2UpOwogICBjb25zdCBbZXhwb3J0
T3Blbiwgc2V0RXhwb3J0T3Blbl0gPSB1c2VTdGF0ZShmYWxzZSk7CiAgIGNvbnN0IFtleHBvcnRD
b250ZW50LCBzZXRFeHBvcnRDb250ZW50XSA9IHVzZVN0YXRlKCcnKTsKIApAQCAtNTUxLDYgKzU1
NCwxMyBAQCBleHBvcnQgZGVmYXVsdCBmdW5jdGlvbiBPdXRib3VuZHNUYWIoewogICAgIDw+CiAg
ICAgICB7bW9kYWxDb250ZXh0SG9sZGVyfQogICAgICAge21lc3NhZ2VDb250ZXh0SG9sZGVyfQor
ICAgICAgPFJlbGF5TW9kYWwKKyAgICAgICAgb3Blbj17cmVsYXlPcGVufQorICAgICAgICBvbkNs
b3NlPXsoKSA9PiBzZXRSZWxheU9wZW4oZmFsc2UpfQorICAgICAgICB0ZW1wbGF0ZVNldHRpbmdz
PXt0ZW1wbGF0ZVNldHRpbmdzfQorICAgICAgICBpbmJvdW5kVGFncz17aW5ib3VuZFRhZ3N9Cisg
ICAgICAgIG9uRG9uZT17KCkgPT4gb25SZWZyZXNoWHJheURhdGE/LigpfQorICAgICAgLz4KICAg
ICAgIDxTcGFjZSBvcmllbnRhdGlvbj0idmVydGljYWwiIHNpemU9Im1pZGRsZSIgc3R5bGU9e3sg
d2lkdGg6ICcxMDAlJyB9fT4KICAgICAgICAgPFJvdyBndXR0ZXI9e1sxMiwgMTJdfSBhbGlnbj0i
bWlkZGxlIiBqdXN0aWZ5PSJzcGFjZS1iZXR3ZWVuIj4KICAgICAgICAgICA8Q29sIHhzPXsyNH0g
c209ezEyfT4KQEAgLTU1OCw2ICs1NjgsMTMgQEAgZXhwb3J0IGRlZmF1bHQgZnVuY3Rpb24gT3V0
Ym91bmRzVGFiKHsKICAgICAgICAgICAgICAgPEJ1dHRvbiB0eXBlPSJwcmltYXJ5IiBpY29uPXs8
UGx1c091dGxpbmVkIGFyaWEtaGlkZGVuIC8+fSBvbkNsaWNrPXtvcGVuQWRkfT4KICAgICAgICAg
ICAgICAgICB7IWlzTW9iaWxlICYmIHQoJ3BhZ2VzLnhyYXkuT3V0Ym91bmRzJyl9CiAgICAgICAg
ICAgICAgIDwvQnV0dG9uPgorICAgICAgICAgICAgICA8QnV0dG9uCisgICAgICAgICAgICAgICAg
dHlwZT0icHJpbWFyeSIKKyAgICAgICAgICAgICAgICBpY29uPXs8QnJhbmNoZXNPdXRsaW5lZCBh
cmlhLWhpZGRlbiAvPn0KKyAgICAgICAgICAgICAgICBvbkNsaWNrPXsoKSA9PiBzZXRSZWxheU9w
ZW4odHJ1ZSl9CisgICAgICAgICAgICAgID4KKyAgICAgICAgICAgICAgICB7IWlzTW9iaWxlICYm
IHQoJ3BhZ2VzLnhyYXkucmVsYXkudGl0bGUnKX0KKyAgICAgICAgICAgICAgPC9CdXR0b24+CiAg
ICAgICAgICAgICAgIDxCdXR0b24gaWNvbj17PENsb3VkT3V0bGluZWQgYXJpYS1oaWRkZW4gLz59
IG9uQ2xpY2s9e29wZW5TdWJNYW5hZ2VyfT4KICAgICAgICAgICAgICAgICB7dCgncGFnZXMueHJh
eS5vdXRib3VuZFN1Yi5tYW5hZ2UnKX0KICAgICAgICAgICAgICAgPC9CdXR0b24+CmRpZmYgLS1n
aXQgYS9mcm9udGVuZC9zcmMvcGFnZXMveHJheS9vdXRib3VuZHMvUmVsYXlNb2RhbC50c3ggYi9m
cm9udGVuZC9zcmMvcGFnZXMveHJheS9vdXRib3VuZHMvUmVsYXlNb2RhbC50c3gKbmV3IGZpbGUg
bW9kZSAxMDA2NDQKaW5kZXggMDAwMDAwMC4uZWM5OGJkMgotLS0gL2Rldi9udWxsCisrKyBiL2Zy
b250ZW5kL3NyYy9wYWdlcy94cmF5L291dGJvdW5kcy9SZWxheU1vZGFsLnRzeApAQCAtMCwwICsx
LDQ0MyBAQAoraW1wb3J0IHsgdXNlRWZmZWN0LCB1c2VNZW1vLCB1c2VSZWYsIHVzZVN0YXRlIH0g
ZnJvbSAncmVhY3QnOworaW1wb3J0IHsgdXNlVHJhbnNsYXRpb24gfSBmcm9tICdyZWFjdC1pMThu
ZXh0JzsKK2ltcG9ydCB7IEFsZXJ0LCBCdXR0b24sIEZvcm0sIElucHV0LCBtZXNzYWdlLCBNb2Rh
bCwgU2VsZWN0LCBTcGFjZSwgVGFnLCBUeXBvZ3JhcGh5IH0gZnJvbSAnYW50ZCc7CitpbXBvcnQg
eyBTYWZldHlDZXJ0aWZpY2F0ZU91dGxpbmVkLCBUaHVuZGVyYm9sdE91dGxpbmVkIH0gZnJvbSAn
QGFudC1kZXNpZ24vaWNvbnMnOworCitpbXBvcnQgeyBIdHRwVXRpbCB9IGZyb20gJ0AvdXRpbHMn
OworaW1wb3J0IHsgcGFyc2VPdXRib3VuZExpbmsgfSBmcm9tICdAL2xpYi94cmF5L291dGJvdW5k
LWxpbmstcGFyc2VyJzsKK2ltcG9ydCB7IGZldGNoWHJheUNvbmZpZyB9IGZyb20gJ0AvaG9va3Mv
dXNlWHJheVNldHRpbmcnOworaW1wb3J0IHR5cGUgeyBYcmF5U2V0dGluZ3NWYWx1ZSB9IGZyb20g
J0AvaG9va3MvdXNlWHJheVNldHRpbmcnOworCit0eXBlIFJhdyA9IFJlY29yZDxzdHJpbmcsIHVu
a25vd24+OworCitpbnRlcmZhY2UgUGVlckNlcnRJbmZvIHsKKyAgc2hhMjU2OiBzdHJpbmc7Cisg
IHN1YmplY3Q6IHN0cmluZzsKKyAgaXNzdWVyOiBzdHJpbmc7CisgIGRuc05hbWVzOiBzdHJpbmc7
CisgIG5vdEFmdGVyOiBudW1iZXI7CisgIHZhbGlkOiBib29sZWFuOworICB2ZXJpZnlFcnI6IHN0
cmluZzsKK30KKworaW50ZXJmYWNlIFJlbGF5VGVzdFJlc3VsdCB7CisgIHN1Y2Nlc3M6IGJvb2xl
YW47CisgIGRlbGF5OiBudW1iZXI7CisgIGVycm9yPzogc3RyaW5nOworfQorCitpbnRlcmZhY2Ug
UmVsYXlNb2RhbFByb3BzIHsKKyAgb3BlbjogYm9vbGVhbjsKKyAgb25DbG9zZTogKCkgPT4gdm9p
ZDsKKyAgdGVtcGxhdGVTZXR0aW5nczogWHJheVNldHRpbmdzVmFsdWUgfCBudWxsOworICBpbmJv
dW5kVGFnczogc3RyaW5nW107CisgIG9uRG9uZTogKCkgPT4gdm9pZDsKK30KKworY29uc3QgYXNS
ZWNvcmQgPSAodjogdW5rbm93bik6IFJhdyB8IG51bGwgPT4KKyAgdiAmJiB0eXBlb2YgdiA9PT0g
J29iamVjdCcgJiYgIUFycmF5LmlzQXJyYXkodikgPyAodiBhcyBSYXcpIDogbnVsbDsKKworZXhw
b3J0IGZ1bmN0aW9uIHJlbGF5U2VydmVyKG91dGJvdW5kOiBSYXcpOiB7IGFkZHJlc3M6IHN0cmlu
ZzsgcG9ydDogbnVtYmVyIH0gfCBudWxsIHsKKyAgY29uc3Qgc3QgPSBhc1JlY29yZChvdXRib3Vu
ZC5zZXR0aW5ncyk7CisgIGlmICghc3QpIHJldHVybiBudWxsOworICBpZiAodHlwZW9mIHN0LmFk
ZHJlc3MgPT09ICdzdHJpbmcnICYmIHN0LmFkZHJlc3MpIHsKKyAgICByZXR1cm4geyBhZGRyZXNz
OiBzdC5hZGRyZXNzLCBwb3J0OiBOdW1iZXIoc3QucG9ydCkgfHwgMCB9OworICB9CisgIGZvciAo
Y29uc3Qga2V5IG9mIFsndm5leHQnLCAnc2VydmVycyddKSB7CisgICAgY29uc3QgbGlzdCA9IHN0
W2tleV07CisgICAgaWYgKEFycmF5LmlzQXJyYXkobGlzdCkgJiYgbGlzdC5sZW5ndGggPiAwKSB7
CisgICAgICBjb25zdCBmaXJzdCA9IGFzUmVjb3JkKGxpc3RbMF0pOworICAgICAgaWYgKGZpcnN0
ICYmIHR5cGVvZiBmaXJzdC5hZGRyZXNzID09PSAnc3RyaW5nJykgeworICAgICAgICByZXR1cm4g
eyBhZGRyZXNzOiBmaXJzdC5hZGRyZXNzLCBwb3J0OiBOdW1iZXIoZmlyc3QucG9ydCkgfHwgMCB9
OworICAgICAgfQorICAgIH0KKyAgfQorICByZXR1cm4gbnVsbDsKK30KKworLy8gWHJheS1jb3Jl
IGRyb3BwZWQgYWxsb3dJbnNlY3VyZSwgc28gdGhlIHBhcnNlciBpZ25vcmVzIGl0OyBzdWNoIGxp
bmtzIG5lZWQgYSBwaW4gaW5zdGVhZC4KK2V4cG9ydCBmdW5jdGlvbiBsaW5rU2tpcHNDZXJ0Q2hl
Y2sobGluazogc3RyaW5nKTogYm9vbGVhbiB7CisgIHJldHVybiAvWz8mXShhbGxvd0luc2VjdXJl
fGluc2VjdXJlKT0oMXx0cnVlKSg/PSZ8I3wkKS9pLnRlc3QobGluayk7Cit9CisKK2V4cG9ydCBm
dW5jdGlvbiBpc1B1cmVJbmJvdW5kUnVsZShydWxlOiBSYXcpOiBib29sZWFuIHsKKyAgaWYgKCFB
cnJheS5pc0FycmF5KHJ1bGUuaW5ib3VuZFRhZykgfHwgdHlwZW9mIHJ1bGUub3V0Ym91bmRUYWcg
IT09ICdzdHJpbmcnKSByZXR1cm4gZmFsc2U7CisgIGlmICghcnVsZS5vdXRib3VuZFRhZyB8fCBy
dWxlLmJhbGFuY2VyVGFnKSByZXR1cm4gZmFsc2U7CisgIHJldHVybiBPYmplY3Qua2V5cyhydWxl
KS5ldmVyeSgoaykgPT4gWyd0eXBlJywgJ2luYm91bmRUYWcnLCAnb3V0Ym91bmRUYWcnLCAncnVs
ZVRhZyddLmluY2x1ZGVzKGspKTsKK30KKworLy8gQWRkcyB0aGUgb3V0Ym91bmQgYW5kIHJvdXRl
cyB0aGUgY2hvc2VuIGluYm91bmRzIHRvIGl0LCBhZnRlciB0aGUgYXBpL2Jsb2NrZWQKKy8vIHJ1
bGVzIHNvIGFkIGFuZCBwcml2YXRlLUlQIGJsb2NraW5nIHN0aWxsIGFwcGx5IGZpcnN0LgorZXhw
b3J0IGZ1bmN0aW9uIGFwcGx5UmVsYXkoY29uZmlnOiBSYXcsIG91dGJvdW5kOiBSYXcsIGluYm91
bmRUYWdzOiBzdHJpbmdbXSk6IFJhdyB7CisgIGNvbnN0IG5leHQgPSBKU09OLnBhcnNlKEpTT04u
c3RyaW5naWZ5KGNvbmZpZykpIGFzIFJhdzsKKyAgY29uc3Qgb3V0Ym91bmRzID0gQXJyYXkuaXNB
cnJheShuZXh0Lm91dGJvdW5kcykgPyAobmV4dC5vdXRib3VuZHMgYXMgUmF3W10pIDogW107Cisg
IG91dGJvdW5kcy5wdXNoKG91dGJvdW5kKTsKKyAgbmV4dC5vdXRib3VuZHMgPSBvdXRib3VuZHM7
CisgIGNvbnN0IHJvdXRpbmcgPSBhc1JlY29yZChuZXh0LnJvdXRpbmcpID8/IHt9OworICBjb25z
dCBydWxlczogUmF3W10gPSBbXTsKKyAgY29uc3QgY3VycmVudCA9IEFycmF5LmlzQXJyYXkocm91
dGluZy5ydWxlcykgPyAocm91dGluZy5ydWxlcyBhcyBSYXdbXSkgOiBbXTsKKyAgZm9yIChjb25z
dCByIG9mIGN1cnJlbnQpIHsKKyAgICBpZiAoaXNQdXJlSW5ib3VuZFJ1bGUocikpIHsKKyAgICAg
IGNvbnN0IHJlc3QgPSAoci5pbmJvdW5kVGFnIGFzIHN0cmluZ1tdKS5maWx0ZXIoKHRhZykgPT4g
IWluYm91bmRUYWdzLmluY2x1ZGVzKHRhZykpOworICAgICAgaWYgKHJlc3QubGVuZ3RoID09PSAw
KSBjb250aW51ZTsKKyAgICAgIHJ1bGVzLnB1c2goeyAuLi5yLCBpbmJvdW5kVGFnOiByZXN0IH0p
OworICAgIH0gZWxzZSB7CisgICAgICBydWxlcy5wdXNoKHIpOworICAgIH0KKyAgfQorICBsZXQg
cG9zID0gMDsKKyAgcnVsZXMuZm9yRWFjaCgociwgaSkgPT4geworICAgIGlmIChyLm91dGJvdW5k
VGFnID09PSAnYXBpJyB8fCByLm91dGJvdW5kVGFnID09PSAnYmxvY2tlZCcpIHBvcyA9IGkgKyAx
OworICB9KTsKKyAgcnVsZXMuc3BsaWNlKHBvcywgMCwgeyB0eXBlOiAnZmllbGQnLCBpbmJvdW5k
VGFnOiBpbmJvdW5kVGFncywgb3V0Ym91bmRUYWc6IG91dGJvdW5kLnRhZyB9KTsKKyAgcm91dGlu
Zy5ydWxlcyA9IHJ1bGVzOworICBuZXh0LnJvdXRpbmcgPSByb3V0aW5nOworICByZXR1cm4gbmV4
dDsKK30KKworZnVuY3Rpb24gd2l0aFBpbihvdXRib3VuZDogUmF3LCBwaW46IHN0cmluZyk6IFJh
dyB7CisgIGNvbnN0IG5leHQgPSBKU09OLnBhcnNlKEpTT04uc3RyaW5naWZ5KG91dGJvdW5kKSkg
YXMgUmF3OworICBjb25zdCB0bHMgPSBhc1JlY29yZChhc1JlY29yZChuZXh0LnN0cmVhbVNldHRp
bmdzKT8udGxzU2V0dGluZ3MpOworICBpZiAodGxzKSB0bHMucGlubmVkUGVlckNlcnRTaGEyNTYg
PSBwaW47CisgIHJldHVybiBuZXh0OworfQorCitmdW5jdGlvbiBkZWxheUNvbG9yKGQ6IG51bWJl
cik6IHN0cmluZyB7CisgIGlmIChkIDwgMCkgcmV0dXJuICdyZWQnOworICBpZiAoZCA8IDMwMCkg
cmV0dXJuICdncmVlbic7CisgIGlmIChkIDwgODAwKSByZXR1cm4gJ29yYW5nZSc7CisgIHJldHVy
biAndm9sY2Fubyc7Cit9CisKK2V4cG9ydCBkZWZhdWx0IGZ1bmN0aW9uIFJlbGF5TW9kYWwoewor
ICBvcGVuLAorICBvbkNsb3NlLAorICB0ZW1wbGF0ZVNldHRpbmdzLAorICBpbmJvdW5kVGFncywK
KyAgb25Eb25lLAorfTogUmVsYXlNb2RhbFByb3BzKSB7CisgIGNvbnN0IHsgdCB9ID0gdXNlVHJh
bnNsYXRpb24oKTsKKyAgY29uc3QgW21lc3NhZ2VBcGksIGNvbnRleHRIb2xkZXJdID0gbWVzc2Fn
ZS51c2VNZXNzYWdlKCk7CisgIGNvbnN0IFtsaW5rLCBzZXRMaW5rXSA9IHVzZVN0YXRlKCcnKTsK
KyAgY29uc3QgW291dGJvdW5kLCBzZXRPdXRib3VuZF0gPSB1c2VTdGF0ZTxSYXcgfCBudWxsPihu
dWxsKTsKKyAgY29uc3QgW3RhZywgc2V0VGFnXSA9IHVzZVN0YXRlKCcnKTsKKyAgY29uc3QgW3Nl
bGVjdGVkLCBzZXRTZWxlY3RlZF0gPSB1c2VTdGF0ZTxzdHJpbmdbXT4oW10pOworICBjb25zdCBb
aW5zZWN1cmUsIHNldEluc2VjdXJlXSA9IHVzZVN0YXRlKGZhbHNlKTsKKyAgY29uc3QgW2NlcnQs
IHNldENlcnRdID0gdXNlU3RhdGU8UGVlckNlcnRJbmZvIHwgbnVsbD4obnVsbCk7CisgIGNvbnN0
IFtjZXJ0TG9hZGluZywgc2V0Q2VydExvYWRpbmddID0gdXNlU3RhdGUoZmFsc2UpOworICBjb25z
dCBbY2VydEVycm9yLCBzZXRDZXJ0RXJyb3JdID0gdXNlU3RhdGUoJycpOworICBjb25zdCBbdGVz
dCwgc2V0VGVzdF0gPSB1c2VTdGF0ZTxSZWxheVRlc3RSZXN1bHQgfCBudWxsPihudWxsKTsKKyAg
Y29uc3QgW3Rlc3RpbmcsIHNldFRlc3RpbmddID0gdXNlU3RhdGUoZmFsc2UpOworICBjb25zdCBb
c2F2aW5nLCBzZXRTYXZpbmddID0gdXNlU3RhdGUoZmFsc2UpOworICBjb25zdCBwYXJzZWRMaW5r
UmVmID0gdXNlUmVmKCcnKTsKKworICBjb25zdCBjb25maWcgPSB0ZW1wbGF0ZVNldHRpbmdzIGFz
IHVua25vd24gYXMgUmF3IHwgbnVsbDsKKworICBjb25zdCBleGlzdGluZ1RhZ3MgPSB1c2VNZW1v
KCgpID0+IHsKKyAgICBjb25zdCBsaXN0ID0gQXJyYXkuaXNBcnJheShjb25maWc/Lm91dGJvdW5k
cykgPyAoY29uZmlnLm91dGJvdW5kcyBhcyB1bmtub3duW10pIDogW107CisgICAgcmV0dXJuIGxp
c3QKKyAgICAgIC5tYXAoKG8pID0+IGFzUmVjb3JkKG8pPy50YWcpCisgICAgICAuZmlsdGVyKCh2
KTogdiBpcyBzdHJpbmcgPT4gdHlwZW9mIHYgPT09ICdzdHJpbmcnICYmIHYgIT09ICcnKTsKKyAg
fSwgW2NvbmZpZ10pOworCisgIGNvbnN0IHJvdXRlZEluYm91bmRzID0gdXNlTWVtbygoKSA9PiB7
CisgICAgY29uc3QgbWFwOiBSZWNvcmQ8c3RyaW5nLCBzdHJpbmc+ID0ge307CisgICAgY29uc3Qg
cm91dGluZyA9IGFzUmVjb3JkKGNvbmZpZz8ucm91dGluZyk7CisgICAgY29uc3QgcnVsZXMgPSBB
cnJheS5pc0FycmF5KHJvdXRpbmc/LnJ1bGVzKSA/IChyb3V0aW5nLnJ1bGVzIGFzIHVua25vd25b
XSkgOiBbXTsKKyAgICBmb3IgKGNvbnN0IGl0ZW0gb2YgcnVsZXMpIHsKKyAgICAgIGNvbnN0IHIg
PSBhc1JlY29yZChpdGVtKTsKKyAgICAgIGlmICghciB8fCAhaXNQdXJlSW5ib3VuZFJ1bGUocikp
IGNvbnRpbnVlOworICAgICAgZm9yIChjb25zdCBpblRhZyBvZiByLmluYm91bmRUYWcgYXMgc3Ry
aW5nW10pIHsKKyAgICAgICAgaWYgKCFtYXBbaW5UYWddKSBtYXBbaW5UYWddID0gci5vdXRib3Vu
ZFRhZyBhcyBzdHJpbmc7CisgICAgICB9CisgICAgfQorICAgIHJldHVybiBtYXA7CisgIH0sIFtj
b25maWddKTsKKworICB1c2VFZmZlY3QoKCkgPT4geworICAgIGlmICghb3BlbikgcmV0dXJuOwor
ICAgIHNldExpbmsoJycpOworICAgIHNldE91dGJvdW5kKG51bGwpOworICAgIHNldFRhZygnJyk7
CisgICAgc2V0U2VsZWN0ZWQoW10pOworICAgIHNldEluc2VjdXJlKGZhbHNlKTsKKyAgICBzZXRD
ZXJ0KG51bGwpOworICAgIHNldENlcnRFcnJvcignJyk7CisgICAgc2V0VGVzdChudWxsKTsKKyAg
ICBwYXJzZWRMaW5rUmVmLmN1cnJlbnQgPSAnJzsKKyAgfSwgW29wZW5dKTsKKworICBjb25zdCBz
dHJlYW0gPSBhc1JlY29yZChvdXRib3VuZD8uc3RyZWFtU2V0dGluZ3MpOworICBjb25zdCB0bHMg
PSBzdHJlYW0/LnNlY3VyaXR5ID09PSAndGxzJyA/IGFzUmVjb3JkKHN0cmVhbS50bHNTZXR0aW5n
cykgOiBudWxsOworICBjb25zdCBpc1VkcCA9IG91dGJvdW5kPy5wcm90b2NvbCA9PT0gJ2h5c3Rl
cmlhJzsKKyAgY29uc3QgcGluID0gdHlwZW9mIHRscz8ucGlubmVkUGVlckNlcnRTaGEyNTYgPT09
ICdzdHJpbmcnID8gdGxzLnBpbm5lZFBlZXJDZXJ0U2hhMjU2IDogJyc7CisgIGNvbnN0IGR1cGxp
Y2F0ZVRhZyA9IHRhZyAhPT0gJycgJiYgZXhpc3RpbmdUYWdzLmluY2x1ZGVzKHRhZyk7CisgIGNv
bnN0IGNlcnRPayA9ICFpbnNlY3VyZSB8fCAhIWNlcnQ/LnZhbGlkIHx8IHBpbiAhPT0gJyc7Cisg
IGNvbnN0IGlzVmFsaWQgPQorICAgICEhb3V0Ym91bmQgJiYgdGFnICE9PSAnJyAmJiAhZHVwbGlj
YXRlVGFnICYmIHNlbGVjdGVkLmxlbmd0aCA+IDAgJiYgY2VydE9rICYmICFjZXJ0TG9hZGluZzsK
KyAgY29uc3Qgc2VydmVyID0gb3V0Ym91bmQgPyByZWxheVNlcnZlcihvdXRib3VuZCkgOiBudWxs
OworICBjb25zdCBtb3ZlZEluYm91bmRzID0gc2VsZWN0ZWQKKyAgICAuZmlsdGVyKChpblRhZykg
PT4gcm91dGVkSW5ib3VuZHNbaW5UYWddICYmIHJvdXRlZEluYm91bmRzW2luVGFnXSAhPT0gdGFn
KQorICAgIC5tYXAoKGluVGFnKSA9PiBgJHtpblRhZ30g4oaSICR7cm91dGVkSW5ib3VuZHNbaW5U
YWddfWApOworCisgIGNvbnN0IGZldGNoQ2VydCA9IGFzeW5jICh0YXJnZXQ6IFJhdykgPT4gewor
ICAgIGNvbnN0IHNydiA9IHJlbGF5U2VydmVyKHRhcmdldCk7CisgICAgY29uc3QgdGxzU2V0dGlu
Z3MgPSBhc1JlY29yZChhc1JlY29yZCh0YXJnZXQuc3RyZWFtU2V0dGluZ3MpPy50bHNTZXR0aW5n
cyk7CisgICAgaWYgKCFzcnYgfHwgIXRsc1NldHRpbmdzKSByZXR1cm47CisgICAgc2V0Q2VydExv
YWRpbmcodHJ1ZSk7CisgICAgc2V0Q2VydEVycm9yKCcnKTsKKyAgICBzZXRUZXN0KG51bGwpOwor
ICAgIGNvbnN0IGFscG4gPSBBcnJheS5pc0FycmF5KHRsc1NldHRpbmdzLmFscG4pID8gKHRsc1Nl
dHRpbmdzLmFscG4gYXMgc3RyaW5nW10pLmpvaW4oJywnKSA6ICcnOworICAgIGNvbnN0IG1zZyA9
IGF3YWl0IEh0dHBVdGlsLnBvc3Q8UGVlckNlcnRJbmZvPigKKyAgICAgICcvcGFuZWwvYXBpL3hy
YXkvcmVsYXkvcGVlckNlcnQnLAorICAgICAgeworICAgICAgICBhZGRyZXNzOiBzcnYuYWRkcmVz
cywKKyAgICAgICAgcG9ydDogc3J2LnBvcnQsCisgICAgICAgIHNuaTogdHlwZW9mIHRsc1NldHRp
bmdzLnNlcnZlck5hbWUgPT09ICdzdHJpbmcnID8gdGxzU2V0dGluZ3Muc2VydmVyTmFtZSA6ICcn
LAorICAgICAgICBhbHBuLAorICAgICAgfSwKKyAgICAgIHsgc2lsZW50OiB0cnVlIH0sCisgICAg
KTsKKyAgICBzZXRDZXJ0TG9hZGluZyhmYWxzZSk7CisgICAgaWYgKG1zZy5zdWNjZXNzICYmIG1z
Zy5vYmopIHsKKyAgICAgIGNvbnN0IGluZm8gPSBtc2cub2JqOworICAgICAgc2V0Q2VydChpbmZv
KTsKKyAgICAgIC8vIEEgdHJ1c3RlZCBjZXJ0aWZpY2F0ZSBuZWVkcyBubyBwaW4sIHNvIHRoZSBy
ZWxheSBzdXJ2aXZlcyB0aGUgc2VydmVyIHJlbmV3aW5nIGl0LgorICAgICAgc2V0T3V0Ym91bmQo
KHByZXYpID0+IChwcmV2ID8gd2l0aFBpbihwcmV2LCBpbmZvLnZhbGlkID8gJycgOiBpbmZvLnNo
YTI1NikgOiBwcmV2KSk7CisgICAgfSBlbHNlIHsKKyAgICAgIHNldENlcnQobnVsbCk7CisgICAg
ICBzZXRDZXJ0RXJyb3IobXNnLm1zZyB8fCB0KCdwYWdlcy54cmF5LnJlbGF5LmZhaWwnKSk7Cisg
ICAgfQorICB9OworCisgIGNvbnN0IHBhcnNlTGluayA9ICh2YWx1ZTogc3RyaW5nKSA9PiB7Cisg
ICAgY29uc3QgZmlyc3QgPSB2YWx1ZS50cmltKCkuc3BsaXQoL1xzKy8pWzBdID8/ICcnOworICAg
IGlmIChmaXJzdCA9PT0gcGFyc2VkTGlua1JlZi5jdXJyZW50KSByZXR1cm47CisgICAgcGFyc2Vk
TGlua1JlZi5jdXJyZW50ID0gZmlyc3Q7CisgICAgc2V0Q2VydChudWxsKTsKKyAgICBzZXRDZXJ0
RXJyb3IoJycpOworICAgIHNldFRlc3QobnVsbCk7CisgICAgY29uc3QgcGFyc2VkID0gZmlyc3Qg
PyBwYXJzZU91dGJvdW5kTGluayhmaXJzdCkgOiBudWxsOworICAgIHNldE91dGJvdW5kKHBhcnNl
ZCk7CisgICAgaWYgKCFwYXJzZWQpIHsKKyAgICAgIHNldEluc2VjdXJlKGZhbHNlKTsKKyAgICAg
IHJldHVybjsKKyAgICB9CisgICAgbGV0IGJhc2UgPSBTdHJpbmcocGFyc2VkLnRhZyA/PyAnJyku
cmVwbGFjZSgvXHMrL2csICctJyk7CisgICAgaWYgKCFiYXNlKSBiYXNlID0gYHJlbGF5LSR7U3Ry
aW5nKHBhcnNlZC5wcm90b2NvbCA/PyAnb3V0Jyl9YDsKKyAgICBsZXQgY2FuZGlkYXRlID0gYmFz
ZTsKKyAgICBmb3IgKGxldCBpID0gMjsgZXhpc3RpbmdUYWdzLmluY2x1ZGVzKGNhbmRpZGF0ZSk7
IGkrKykgY2FuZGlkYXRlID0gYCR7YmFzZX0tJHtpfWA7CisgICAgc2V0VGFnKGNhbmRpZGF0ZSk7
CisgICAgY29uc3QgcGFyc2VkU3RyZWFtID0gYXNSZWNvcmQocGFyc2VkLnN0cmVhbVNldHRpbmdz
KTsKKyAgICBjb25zdCBwYXJzZWRUbHMgPSBwYXJzZWRTdHJlYW0/LnNlY3VyaXR5ID09PSAndGxz
JyA/IGFzUmVjb3JkKHBhcnNlZFN0cmVhbS50bHNTZXR0aW5ncykgOiBudWxsOworICAgIGNvbnN0
IGhhc1BpbiA9CisgICAgICB0eXBlb2YgcGFyc2VkVGxzPy5waW5uZWRQZWVyQ2VydFNoYTI1NiA9
PT0gJ3N0cmluZycgJiYgcGFyc2VkVGxzLnBpbm5lZFBlZXJDZXJ0U2hhMjU2ICE9PSAnJzsKKyAg
ICBjb25zdCBza2lwcyA9ICEhcGFyc2VkVGxzICYmIGxpbmtTa2lwc0NlcnRDaGVjayhmaXJzdCkg
JiYgIWhhc1BpbjsKKyAgICBzZXRJbnNlY3VyZShza2lwcyk7CisgICAgaWYgKHNraXBzICYmIHBh
cnNlZC5wcm90b2NvbCAhPT0gJ2h5c3RlcmlhJykgdm9pZCBmZXRjaENlcnQocGFyc2VkKTsKKyAg
fTsKKworICBjb25zdCBidWlsZE91dGJvdW5kID0gKCk6IFJhdyB8IG51bGwgPT4gKG91dGJvdW5k
ID8geyAuLi5vdXRib3VuZCwgdGFnIH0gOiBudWxsKTsKKworICBjb25zdCBydW5UZXN0ID0gYXN5
bmMgKCk6IFByb21pc2U8UmVsYXlUZXN0UmVzdWx0IHwgbnVsbD4gPT4geworICAgIGNvbnN0IG9i
ID0gYnVpbGRPdXRib3VuZCgpOworICAgIGlmICghb2IpIHJldHVybiBudWxsOworICAgIHNldFRl
c3RpbmcodHJ1ZSk7CisgICAgY29uc3QgbXNnID0gYXdhaXQgSHR0cFV0aWwucG9zdDxSZWxheVRl
c3RSZXN1bHQ+KAorICAgICAgJy9wYW5lbC9hcGkveHJheS90ZXN0T3V0Ym91bmQnLAorICAgICAg
eyBvdXRib3VuZDogSlNPTi5zdHJpbmdpZnkob2IpLCBtb2RlOiAnaHR0cCcgfSwKKyAgICAgIHsg
c2lsZW50OiB0cnVlIH0sCisgICAgKTsKKyAgICBzZXRUZXN0aW5nKGZhbHNlKTsKKyAgICBjb25z
dCByZXN1bHQ6IFJlbGF5VGVzdFJlc3VsdCA9CisgICAgICBtc2cuc3VjY2VzcyAmJiBtc2cub2Jq
CisgICAgICAgID8gbXNnLm9iagorICAgICAgICA6IHsgc3VjY2VzczogZmFsc2UsIGRlbGF5OiAt
MSwgZXJyb3I6IG1zZy5tc2cgfHwgdCgncGFnZXMueHJheS5yZWxheS5mYWlsJykgfTsKKyAgICBz
ZXRUZXN0KHJlc3VsdCk7CisgICAgcmV0dXJuIHJlc3VsdDsKKyAgfTsKKworICBjb25zdCBvbk9r
ID0gYXN5bmMgKCkgPT4geworICAgIGNvbnN0IG9iID0gYnVpbGRPdXRib3VuZCgpOworICAgIGlm
ICghaXNWYWxpZCB8fCAhb2IgfHwgIWNvbmZpZykgcmV0dXJuOworICAgIHNldFNhdmluZyh0cnVl
KTsKKyAgICB0cnkgeworICAgICAgY29uc3QgcmVzdWx0ID0gYXdhaXQgcnVuVGVzdCgpOworICAg
ICAgLy8gQSBjb25maWcgWHJheSByZWplY3RzIHdvdWxkIHN0b3AgdGhlIHdob2xlIGNvcmUgKGV2
ZXJ5IGluYm91bmQpIGFmdGVyIHRoZSBzYXZlLgorICAgICAgaWYgKHJlc3VsdCAmJiAhcmVzdWx0
LnN1Y2Nlc3MgJiYgKHJlc3VsdC5lcnJvciA/PyAnJykuc3RhcnRzV2l0aCgnWHJheSBwcm9jZXNz
IGV4aXRlZCcpKSB7CisgICAgICAgIG1lc3NhZ2VBcGkuZXJyb3IodCgncGFnZXMueHJheS5yZWxh
eS5jb25maWdSZWplY3RlZCcpKTsKKyAgICAgICAgcmV0dXJuOworICAgICAgfQorICAgICAgbGV0
IHRlc3RVcmwgPSAnJzsKKyAgICAgIHRyeSB7CisgICAgICAgIHRlc3RVcmwgPSAoYXdhaXQgZmV0
Y2hYcmF5Q29uZmlnKCkpLm91dGJvdW5kVGVzdFVybCA/PyAnJzsKKyAgICAgIH0gY2F0Y2ggewor
ICAgICAgICBtZXNzYWdlQXBpLmVycm9yKHQoJ3BhZ2VzLnhyYXkucmVsYXkuZmFpbCcpKTsKKyAg
ICAgICAgcmV0dXJuOworICAgICAgfQorICAgICAgY29uc3QgbmV4dCA9IGFwcGx5UmVsYXkoY29u
ZmlnLCBvYiwgc2VsZWN0ZWQpOworICAgICAgY29uc3QgbXNnID0gYXdhaXQgSHR0cFV0aWwucG9z
dCgnL3BhbmVsL2FwaS94cmF5L3VwZGF0ZScsIHsKKyAgICAgICAgeHJheVNldHRpbmc6IEpTT04u
c3RyaW5naWZ5KG5leHQsIG51bGwsIDIpLAorICAgICAgICBvdXRib3VuZFRlc3RVcmw6IHRlc3RV
cmwsCisgICAgICB9KTsKKyAgICAgIGlmICghbXNnLnN1Y2Nlc3MpIHJldHVybjsKKyAgICAgIGlm
IChyZXN1bHQgJiYgIXJlc3VsdC5zdWNjZXNzKSBtZXNzYWdlQXBpLndhcm5pbmcodCgncGFnZXMu
eHJheS5yZWxheS5hZGRlZEJ1dEZhaWxlZCcpKTsKKyAgICAgIGVsc2UgbWVzc2FnZUFwaS5zdWNj
ZXNzKHQoJ3BhZ2VzLnhyYXkucmVsYXkuYWRkZWQnKSk7CisgICAgICBvbkRvbmUoKTsKKyAgICAg
IG9uQ2xvc2UoKTsKKyAgICB9IGZpbmFsbHkgeworICAgICAgc2V0U2F2aW5nKGZhbHNlKTsKKyAg
ICB9CisgIH07CisKKyAgcmV0dXJuICgKKyAgICA8TW9kYWwKKyAgICAgIG9wZW49e29wZW59Cisg
ICAgICB0aXRsZT17dCgncGFnZXMueHJheS5yZWxheS50aXRsZScpfQorICAgICAgb25DYW5jZWw9
e29uQ2xvc2V9CisgICAgICBvbk9rPXsoKSA9PiB2b2lkIG9uT2soKX0KKyAgICAgIG9rVGV4dD17
dCgncGFnZXMueHJheS5yZWxheS5hZGQnKX0KKyAgICAgIGNhbmNlbFRleHQ9e3QoJ2Nsb3NlJyl9
CisgICAgICBva0J1dHRvblByb3BzPXt7IGRpc2FibGVkOiAhaXNWYWxpZCB9fQorICAgICAgY29u
ZmlybUxvYWRpbmc9e3NhdmluZ30KKyAgICAgIG1hc2tDbG9zYWJsZT17ZmFsc2V9CisgICAgICBk
ZXN0cm95T25IaWRkZW4KKyAgICA+CisgICAgICB7Y29udGV4dEhvbGRlcn0KKyAgICAgIDxBbGVy
dCB0eXBlPSJpbmZvIiBzaG93SWNvbiB0aXRsZT17dCgncGFnZXMueHJheS5yZWxheS5kZXNjJyl9
IHN0eWxlPXt7IG1hcmdpbkJvdHRvbTogMTIgfX0gLz4KKyAgICAgIDxGb3JtIGxheW91dD0idmVy
dGljYWwiPgorICAgICAgICA8Rm9ybS5JdGVtIGxhYmVsPXt0KCdwYWdlcy54cmF5LnJlbGF5Lmxp
bmsnKX0+CisgICAgICAgICAgPElucHV0LlRleHRBcmVhCisgICAgICAgICAgICB2YWx1ZT17bGlu
a30KKyAgICAgICAgICAgIGF1dG9TaXplPXt7IG1pblJvd3M6IDMsIG1heFJvd3M6IDYgfX0KKyAg
ICAgICAgICAgIHBsYWNlaG9sZGVyPSJ2bGVzczovLyB2bWVzczovLyB0cm9qYW46Ly8gc3M6Ly8g
aHlzdGVyaWEyOi8vIgorICAgICAgICAgICAgb25DaGFuZ2U9eyhlKSA9PiB7CisgICAgICAgICAg
ICAgIHNldExpbmsoZS50YXJnZXQudmFsdWUpOworICAgICAgICAgICAgICBwYXJzZUxpbmsoZS50
YXJnZXQudmFsdWUpOworICAgICAgICAgICAgfX0KKyAgICAgICAgICAvPgorICAgICAgICAgIHts
aW5rLnRyaW0oKSAhPT0gJycgJiYgIW91dGJvdW5kICYmICgKKyAgICAgICAgICAgIDxUeXBvZ3Jh
cGh5LlRleHQgdHlwZT0iZGFuZ2VyIj57dCgncGFnZXMueHJheS5yZWxheS5iYWRMaW5rJyl9PC9U
eXBvZ3JhcGh5LlRleHQ+CisgICAgICAgICAgKX0KKyAgICAgICAgICB7b3V0Ym91bmQgJiYgKAor
ICAgICAgICAgICAgPFNwYWNlIHNpemU9ezR9IHdyYXAgc3R5bGU9e3sgbWFyZ2luVG9wOiA2IH19
PgorICAgICAgICAgICAgICA8VGFnIGNvbG9yPSJwdXJwbGUiPntTdHJpbmcob3V0Ym91bmQucHJv
dG9jb2wgPz8gJycpfTwvVGFnPgorICAgICAgICAgICAgICB7dHlwZW9mIHN0cmVhbT8ubmV0d29y
ayA9PT0gJ3N0cmluZycgJiYgPFRhZyBjb2xvcj0iYmx1ZSI+e3N0cmVhbS5uZXR3b3JrfTwvVGFn
Pn0KKyAgICAgICAgICAgICAge3R5cGVvZiBzdHJlYW0/LnNlY3VyaXR5ID09PSAnc3RyaW5nJyAm
JiBzdHJlYW0uc2VjdXJpdHkgIT09ICdub25lJyAmJiAoCisgICAgICAgICAgICAgICAgPFRhZyBj
b2xvcj0iZ3JlZW4iPntzdHJlYW0uc2VjdXJpdHl9PC9UYWc+CisgICAgICAgICAgICAgICl9Cisg
ICAgICAgICAgICAgIHtzZXJ2ZXIgJiYgKAorICAgICAgICAgICAgICAgIDxUeXBvZ3JhcGh5LlRl
eHQ+CisgICAgICAgICAgICAgICAgICB7c2VydmVyLmFkZHJlc3N9OntzZXJ2ZXIucG9ydH0KKyAg
ICAgICAgICAgICAgICA8L1R5cG9ncmFwaHkuVGV4dD4KKyAgICAgICAgICAgICAgKX0KKyAgICAg
ICAgICAgIDwvU3BhY2U+CisgICAgICAgICAgKX0KKyAgICAgICAgPC9Gb3JtLkl0ZW0+CisKKyAg
ICAgICAge3RscyAmJiAoCisgICAgICAgICAgPEZvcm0uSXRlbSBsYWJlbD17dCgncGFnZXMueHJh
eS5yZWxheS5jZXJ0Jyl9PgorICAgICAgICAgICAge2luc2VjdXJlICYmICgKKyAgICAgICAgICAg
ICAgPEFsZXJ0CisgICAgICAgICAgICAgICAgdHlwZT0id2FybmluZyIKKyAgICAgICAgICAgICAg
ICBzaG93SWNvbgorICAgICAgICAgICAgICAgIHN0eWxlPXt7IG1hcmdpbkJvdHRvbTogNiB9fQor
ICAgICAgICAgICAgICAgIHRpdGxlPXt0KGlzVWRwID8gJ3BhZ2VzLnhyYXkucmVsYXkuaW5zZWN1
cmVVZHBIaW50JyA6ICdwYWdlcy54cmF5LnJlbGF5Lmluc2VjdXJlSGludCcpfQorICAgICAgICAg
ICAgICAvPgorICAgICAgICAgICAgKX0KKyAgICAgICAgICAgIDxTcGFjZSB3cmFwPgorICAgICAg
ICAgICAgICB7IWlzVWRwICYmICgKKyAgICAgICAgICAgICAgICA8QnV0dG9uCisgICAgICAgICAg
ICAgICAgICBzaXplPSJzbWFsbCIKKyAgICAgICAgICAgICAgICAgIGljb249ezxTYWZldHlDZXJ0
aWZpY2F0ZU91dGxpbmVkIGFyaWEtaGlkZGVuIC8+fQorICAgICAgICAgICAgICAgICAgbG9hZGlu
Zz17Y2VydExvYWRpbmd9CisgICAgICAgICAgICAgICAgICBvbkNsaWNrPXsoKSA9PiBvdXRib3Vu
ZCAmJiB2b2lkIGZldGNoQ2VydChvdXRib3VuZCl9CisgICAgICAgICAgICAgICAgPgorICAgICAg
ICAgICAgICAgICAge3QoJ3BhZ2VzLnhyYXkucmVsYXkuZmV0Y2hDZXJ0Jyl9CisgICAgICAgICAg
ICAgICAgPC9CdXR0b24+CisgICAgICAgICAgICAgICl9CisgICAgICAgICAgICAgIHtjZXJ0ICYm
ICgKKyAgICAgICAgICAgICAgICA8VGFnIGNvbG9yPXtjZXJ0LnZhbGlkID8gJ2dyZWVuJyA6ICdv
cmFuZ2UnfT4KKyAgICAgICAgICAgICAgICAgIHt0KGNlcnQudmFsaWQgPyAncGFnZXMueHJheS5y
ZWxheS5jZXJ0VmFsaWQnIDogJ3BhZ2VzLnhyYXkucmVsYXkuY2VydFBpbm5lZCcpfQorICAgICAg
ICAgICAgICAgIDwvVGFnPgorICAgICAgICAgICAgICApfQorICAgICAgICAgICAgPC9TcGFjZT4K
KyAgICAgICAgICAgIDxJbnB1dAorICAgICAgICAgICAgICBzdHlsZT17eyBtYXJnaW5Ub3A6IDYg
fX0KKyAgICAgICAgICAgICAgcHJlZml4PSJTSEEyNTYiCisgICAgICAgICAgICAgIHBsYWNlaG9s
ZGVyPXt0KCdwYWdlcy54cmF5LnJlbGF5LnBpblBsYWNlaG9sZGVyJyl9CisgICAgICAgICAgICAg
IHZhbHVlPXtwaW59CisgICAgICAgICAgICAgIG9uQ2hhbmdlPXsoZSkgPT4KKyAgICAgICAgICAg
ICAgICBzZXRPdXRib3VuZCgocHJldikgPT4gKHByZXYgPyB3aXRoUGluKHByZXYsIGUudGFyZ2V0
LnZhbHVlLnRyaW0oKSkgOiBwcmV2KSkKKyAgICAgICAgICAgICAgfQorICAgICAgICAgICAgLz4K
KyAgICAgICAgICAgIHtjZXJ0ICYmICgKKyAgICAgICAgICAgICAgPFR5cG9ncmFwaHkuVGV4dCB0
eXBlPSJzZWNvbmRhcnkiIHN0eWxlPXt7IGZvbnRTaXplOiAxMiB9fT4KKyAgICAgICAgICAgICAg
ICB7Y2VydC5kbnNOYW1lcyB8fCBjZXJ0LnN1YmplY3R9IMK3IHt0KCdwYWdlcy54cmF5LnJlbGF5
LmNlcnRFeHBpcmUnKX17JyAnfQorICAgICAgICAgICAgICAgIHtuZXcgRGF0ZShjZXJ0Lm5vdEFm
dGVyKS50b0xvY2FsZURhdGVTdHJpbmcoKX0KKyAgICAgICAgICAgICAgPC9UeXBvZ3JhcGh5LlRl
eHQ+CisgICAgICAgICAgICApfQorICAgICAgICAgICAge2NlcnRFcnJvciAmJiAoCisgICAgICAg
ICAgICAgIDxkaXY+CisgICAgICAgICAgICAgICAgPFR5cG9ncmFwaHkuVGV4dCB0eXBlPSJkYW5n
ZXIiPntjZXJ0RXJyb3J9PC9UeXBvZ3JhcGh5LlRleHQ+CisgICAgICAgICAgICAgIDwvZGl2Pgor
ICAgICAgICAgICAgKX0KKyAgICAgICAgICA8L0Zvcm0uSXRlbT4KKyAgICAgICAgKX0KKworICAg
ICAgICA8Rm9ybS5JdGVtCisgICAgICAgICAgbGFiZWw9e3QoJ3BhZ2VzLnhyYXkub3V0Ym91bmQu
dGFnJyl9CisgICAgICAgICAgdmFsaWRhdGVTdGF0dXM9e2R1cGxpY2F0ZVRhZyA/ICd3YXJuaW5n
JyA6IHVuZGVmaW5lZH0KKyAgICAgICAgICBoZWxwPXtkdXBsaWNhdGVUYWcgPyB0KCdwYWdlcy54
cmF5LnJlbGF5LmR1cFRhZycpIDogdW5kZWZpbmVkfQorICAgICAgICA+CisgICAgICAgICAgPElu
cHV0IHZhbHVlPXt0YWd9IHBsYWNlaG9sZGVyPSJyZWxheS11cyIgb25DaGFuZ2U9eyhlKSA9PiBz
ZXRUYWcoZS50YXJnZXQudmFsdWUudHJpbSgpKX0gLz4KKyAgICAgICAgPC9Gb3JtLkl0ZW0+CisK
KyAgICAgICAgPEZvcm0uSXRlbQorICAgICAgICAgIGxhYmVsPXt0KCdwYWdlcy54cmF5LnJlbGF5
LmluYm91bmRzJyl9CisgICAgICAgICAgaGVscD17CisgICAgICAgICAgICBtb3ZlZEluYm91bmRz
Lmxlbmd0aCA+IDAKKyAgICAgICAgICAgICAgPyBgJHt0KCdwYWdlcy54cmF5LnJlbGF5LnJlcGxh
Y2VIaW50Jyl9ICR7bW92ZWRJbmJvdW5kcy5qb2luKCcsICcpfWAKKyAgICAgICAgICAgICAgOiB1
bmRlZmluZWQKKyAgICAgICAgICB9CisgICAgICAgID4KKyAgICAgICAgICA8U2VsZWN0CisgICAg
ICAgICAgICBtb2RlPSJtdWx0aXBsZSIKKyAgICAgICAgICAgIHZhbHVlPXtzZWxlY3RlZH0KKyAg
ICAgICAgICAgIG9uQ2hhbmdlPXsodjogc3RyaW5nW10pID0+IHNldFNlbGVjdGVkKHYpfQorICAg
ICAgICAgICAgcGxhY2Vob2xkZXI9e3QoJ3BhZ2VzLnhyYXkucmVsYXkuaW5ib3VuZHNIaW50Jyl9
CisgICAgICAgICAgICBvcHRpb25zPXtpbmJvdW5kVGFncworICAgICAgICAgICAgICAuZmlsdGVy
KChpblRhZykgPT4gaW5UYWcgJiYgaW5UYWcgIT09ICdhcGknKQorICAgICAgICAgICAgICAubWFw
KChpblRhZykgPT4gKHsgbGFiZWw6IGluVGFnLCB2YWx1ZTogaW5UYWcgfSkpfQorICAgICAgICAg
IC8+CisgICAgICAgIDwvRm9ybS5JdGVtPgorCisgICAgICAgIDxGb3JtLkl0ZW0gbGFiZWw9e3Qo
J3BhZ2VzLnhyYXkucmVsYXkudGVzdCcpfT4KKyAgICAgICAgICA8U3BhY2Ugd3JhcD4KKyAgICAg
ICAgICAgIDxCdXR0b24KKyAgICAgICAgICAgICAgaWNvbj17PFRodW5kZXJib2x0T3V0bGluZWQg
YXJpYS1oaWRkZW4gLz59CisgICAgICAgICAgICAgIGxvYWRpbmc9e3Rlc3Rpbmd9CisgICAgICAg
ICAgICAgIGRpc2FibGVkPXshb3V0Ym91bmR9CisgICAgICAgICAgICAgIG9uQ2xpY2s9eygpID0+
IHZvaWQgcnVuVGVzdCgpfQorICAgICAgICAgICAgPgorICAgICAgICAgICAgICB7dCgncGFnZXMu
eHJheS5yZWxheS50ZXN0Tm93Jyl9CisgICAgICAgICAgICA8L0J1dHRvbj4KKyAgICAgICAgICAg
IHt0ZXN0ICYmCisgICAgICAgICAgICAgICh0ZXN0LnN1Y2Nlc3MgPyAoCisgICAgICAgICAgICAg
ICAgPFRhZyBjb2xvcj17ZGVsYXlDb2xvcih0ZXN0LmRlbGF5KX0+e3Rlc3QuZGVsYXl9IG1zPC9U
YWc+CisgICAgICAgICAgICAgICkgOiAoCisgICAgICAgICAgICAgICAgPFRhZyBjb2xvcj0icmVk
Ij57dCgncGFnZXMueHJheS5yZWxheS5mYWlsJyl9PC9UYWc+CisgICAgICAgICAgICAgICkpfQor
ICAgICAgICAgIDwvU3BhY2U+CisgICAgICAgICAge3Rlc3QgJiYgIXRlc3Quc3VjY2VzcyAmJiB0
ZXN0LmVycm9yICYmICgKKyAgICAgICAgICAgIDxkaXY+CisgICAgICAgICAgICAgIDxUeXBvZ3Jh
cGh5LlRleHQgdHlwZT0iZGFuZ2VyIiBzdHlsZT17eyB3b3JkQnJlYWs6ICdicmVhay1hbGwnIH19
PgorICAgICAgICAgICAgICAgIHt0ZXN0LmVycm9yfQorICAgICAgICAgICAgICA8L1R5cG9ncmFw
aHkuVGV4dD4KKyAgICAgICAgICAgIDwvZGl2PgorICAgICAgICAgICl9CisgICAgICAgIDwvRm9y
bS5JdGVtPgorICAgICAgPC9Gb3JtPgorICAgIDwvTW9kYWw+CisgICk7Cit9CmRpZmYgLS1naXQg
YS9mcm9udGVuZC9zcmMvcm91dGVzL3BhbmVsUm91dGVzLnRzeCBiL2Zyb250ZW5kL3NyYy9yb3V0
ZXMvcGFuZWxSb3V0ZXMudHN4CmluZGV4IGIwMDNhMTEuLjYzZWEzYmUgMTAwNjQ0Ci0tLSBhL2Zy
b250ZW5kL3NyYy9yb3V0ZXMvcGFuZWxSb3V0ZXMudHN4CisrKyBiL2Zyb250ZW5kL3NyYy9yb3V0
ZXMvcGFuZWxSb3V0ZXMudHN4CkBAIC0zLDcgKzMsNiBAQCBpbXBvcnQgdHlwZSB7IENvbXBvbmVu
dFR5cGUgfSBmcm9tICdyZWFjdCc7CiBpbXBvcnQgewogICBBcGlPdXRsaW5lZCwKICAgQ2x1c3Rl
ck91dGxpbmVkLAotICBDcm93bk91dGxpbmVkLAogICBEYXNoYm9hcmRPdXRsaW5lZCwKICAgRXhw
b3J0T3V0bGluZWQsCiAgIEdsb2JhbE91dGxpbmVkLApAQCAtMjQsNyArMjMsNiBAQCBjb25zdCBI
b3N0c1BhZ2UgPSBsYXp5KCgpID0+IGltcG9ydCgnQC9wYWdlcy9ob3N0cy9Ib3N0c1BhZ2UnKSk7
CiBjb25zdCBTZXR0aW5nc1BhZ2UgPSBsYXp5KCgpID0+IGltcG9ydCgnQC9wYWdlcy9zZXR0aW5n
cy9TZXR0aW5nc1BhZ2UnKSk7CiBjb25zdCBYcmF5UGFnZSA9IGxhenkoKCkgPT4gaW1wb3J0KCdA
L3BhZ2VzL3hyYXkvWHJheVBhZ2UnKSk7CiBjb25zdCBBcGlEb2NzUGFnZSA9IGxhenkoKCkgPT4g
aW1wb3J0KCdAL3BhZ2VzL2FwaS1kb2NzL0FwaURvY3NQYWdlJykpOwotY29uc3QgU3BvbnNvcnNQ
YWdlID0gbGF6eSgoKSA9PiBpbXBvcnQoJ0AvcGFnZXMvc3BvbnNvcnMvU3BvbnNvcnNQYWdlJykp
OwogCiBleHBvcnQgaW50ZXJmYWNlIFBhbmVsUm91dGUgewogICBwYXRoOiBzdHJpbmc7CkBAIC00
Nyw3ICs0NSw2IEBAIGV4cG9ydCBjb25zdCBQQU5FTF9ST1VURVM6IFBhbmVsUm91dGVbXSA9IFsK
ICAgeyBwYXRoOiAnL3NldHRpbmdzJywgdGl0bGVLZXk6ICdtZW51LnNldHRpbmdzJywgaWNvbjog
U2V0dGluZ091dGxpbmVkLCBjb21wb25lbnQ6IFNldHRpbmdzUGFnZSB9LAogICB7IHBhdGg6ICcv
eHJheScsIHRpdGxlS2V5OiAnbWVudS54cmF5JywgaWNvbjogVG9vbE91dGxpbmVkLCBjb21wb25l
bnQ6IFhyYXlQYWdlIH0sCiAgIHsgcGF0aDogJy9hcGktZG9jcycsIHRpdGxlS2V5OiAnbWVudS5h
cGlEb2NzJywgaWNvbjogQXBpT3V0bGluZWQsIGNvbXBvbmVudDogQXBpRG9jc1BhZ2UgfSwKLSAg
eyBwYXRoOiAnL3Nwb25zb3JzJywgdGl0bGVLZXk6ICdtZW51LnNwb25zb3JzJywgaWNvbjogQ3Jv
d25PdXRsaW5lZCwgY29tcG9uZW50OiBTcG9uc29yc1BhZ2UgfSwKIF07CiAKIGV4cG9ydCBjb25z
dCBQQU5FTF9ST1VURV9QQVRIUyA9IFBBTkVMX1JPVVRFUy5tYXAoKHJvdXRlKSA9PiByb3V0ZS5w
YXRoKTsKZGlmZiAtLWdpdCBhL2Zyb250ZW5kL3NyYy90ZXN0L292ZXJ2aWV3LXVwZGF0ZS10YWct
a2V5Ym9hcmQudGVzdC50c3ggYi9mcm9udGVuZC9zcmMvdGVzdC9vdmVydmlldy11cGRhdGUtdGFn
LWtleWJvYXJkLnRlc3QudHN4CmluZGV4IDkzZWU2NDUuLmVjZGFlODYgMTAwNjQ0Ci0tLSBhL2Zy
b250ZW5kL3NyYy90ZXN0L292ZXJ2aWV3LXVwZGF0ZS10YWcta2V5Ym9hcmQudGVzdC50c3gKKysr
IGIvZnJvbnRlbmQvc3JjL3Rlc3Qvb3ZlcnZpZXctdXBkYXRlLXRhZy1rZXlib2FyZC50ZXN0LnRz
eApAQCAtMjgsNiArMjgsNyBAQCBkZXNjcmliZSgnT3ZlcnZpZXdBY3Rpb25CYXIgdXBkYXRlIHRh
ZycsICgpID0+IHsKICAgICAgICAgb25PcGVuQW1uZXppYVdHTG9ncz17bm9vcH0KICAgICAgICAg
b25PcGVuQ29uZmlnPXtub29wfQogICAgICAgICBvbk9wZW5CYWNrdXA9e25vb3B9CisgICAgICAg
IG9uT3BlbkRvbWFpbj17bm9vcH0KICAgICAgICAgb25PcGVuU3lzdGVtSGlzdG9yeT17bm9vcH0K
ICAgICAgICAgb25PcGVuWHJheU1ldHJpY3M9e25vb3B9CiAgICAgICAgIG9uT3BlblBhbmVsVXBk
YXRlPXtvbk9wZW5QYW5lbFVwZGF0ZX0KZGlmZiAtLWdpdCBhL2ludGVybmFsL2RhdGFiYXNlL2Ri
LmdvIGIvaW50ZXJuYWwvZGF0YWJhc2UvZGIuZ28KaW5kZXggMzY1NjkzNi4uZmIzMTEyMiAxMDA2
NDQKLS0tIGEvaW50ZXJuYWwvZGF0YWJhc2UvZGIuZ28KKysrIGIvaW50ZXJuYWwvZGF0YWJhc2Uv
ZGIuZ28KQEAgLTE3MzcsNiArMTczNywxMCBAQCBmdW5jIHJ1blNlZWRlcnMoaXNVc2Vyc0VtcHR5
IGJvb2wpIGVycm9yIHsKIAkJcmV0dXJuIGVycgogCX0KIAorCWlmIGVyciA6PSBub3JtYWxpemVJ
bmJvdW5kUGlubmVkUGVlckNlcnRTdHJpbmdzKCk7IGVyciAhPSBuaWwgeworCQlyZXR1cm4gZXJy
CisJfQorCiAJLy8gSWRlbXBvdGVudCwgbm90IHNlZWRlci1nYXRlZDogYmFkIHZhbHVlcyBjYW4g
cmUtZW50ZXIgdmlhIGEgcmVzdG9yZWQKIAkvLyBiYWNrdXAsIHNvIHJlLWNoZWNrIG9uIGV2ZXJ5
IHN0YXJ0LgogCXJldHVybiBub3JtYWxpemVTZXR0aW5nUGF0aHMoKQpkaWZmIC0tZ2l0IGEvaW50
ZXJuYWwvZGF0YWJhc2UvcmVsYXlfY29tcGF0LmdvIGIvaW50ZXJuYWwvZGF0YWJhc2UvcmVsYXlf
Y29tcGF0LmdvCm5ldyBmaWxlIG1vZGUgMTAwNjQ0CmluZGV4IDAwMDAwMDAuLjhiYzk3YWYKLS0t
IC9kZXYvbnVsbAorKysgYi9pbnRlcm5hbC9kYXRhYmFzZS9yZWxheV9jb21wYXQuZ28KQEAgLTAs
MCArMSw1MiBAQAorcGFja2FnZSBkYXRhYmFzZQorCitpbXBvcnQgKAorCSJlbmNvZGluZy9qc29u
IgorCSJsb2ciCisJInN0cmluZ3MiCisKKwkiZ2l0aHViLmNvbS9taHNhbmFlaS8zeC11aS92My9p
bnRlcm5hbC9kYXRhYmFzZS9tb2RlbCIKKykKKworLy8gbm9ybWFsaXplSW5ib3VuZFBpbm5lZFBl
ZXJDZXJ0U3RyaW5ncyBjb252ZXJ0cyB0bHNTZXR0aW5ncy5zZXR0aW5ncy5waW5uZWRQZWVyQ2Vy
dFNoYTI1NgorLy8gc3RvcmVkIGFzIGEgY29tbWEgc2VwYXJhdGVkIHN0cmluZyAod3JpdHRlbiBi
eSBwYXRjaGVkIDIueCBwYW5lbHMpIGludG8gdGhlCisvLyBbXXN0cmluZyBzaGFwZSB2MyBleHBl
Y3RzLiBJZGVtcG90ZW50LCBzbyBpdCBydW5zIG9uIGV2ZXJ5IHN0YXJ0IGFuZCBhbHNvCisvLyBm
aXhlcyB2YWx1ZXMgdGhhdCBjb21lIGJhY2sgdGhyb3VnaCBhIHJlc3RvcmVkIGJhY2t1cC4KK2Z1
bmMgbm9ybWFsaXplSW5ib3VuZFBpbm5lZFBlZXJDZXJ0U3RyaW5ncygpIGVycm9yIHsKKwl2YXIg
aW5ib3VuZHMgW11tb2RlbC5JbmJvdW5kCisJaWYgZXJyIDo9IGRiLlNlbGVjdCgiaWQiLCAic3Ry
ZWFtX3NldHRpbmdzIikuRmluZCgmaW5ib3VuZHMpLkVycm9yOyBlcnIgIT0gbmlsIHsKKwkJcmV0
dXJuIGVycgorCX0KKwlmb3IgXywgaW5ib3VuZCA6PSByYW5nZSBpbmJvdW5kcyB7CisJCWlmICFz
dHJpbmdzLkNvbnRhaW5zKGluYm91bmQuU3RyZWFtU2V0dGluZ3MsICJwaW5uZWRQZWVyQ2VydFNo
YTI1NiIpIHsKKwkJCWNvbnRpbnVlCisJCX0KKwkJdmFyIHN0cmVhbSBtYXBbc3RyaW5nXWFueQor
CQlpZiBlcnIgOj0ganNvbi5Vbm1hcnNoYWwoW11ieXRlKGluYm91bmQuU3RyZWFtU2V0dGluZ3Mp
LCAmc3RyZWFtKTsgZXJyICE9IG5pbCB7CisJCQljb250aW51ZQorCQl9CisJCXRscywgXyA6PSBz
dHJlYW1bInRsc1NldHRpbmdzIl0uKG1hcFtzdHJpbmddYW55KQorCQlzZXR0aW5ncywgXyA6PSB0
bHNbInNldHRpbmdzIl0uKG1hcFtzdHJpbmddYW55KQorCQlyYXcsIG9rIDo9IHNldHRpbmdzWyJw
aW5uZWRQZWVyQ2VydFNoYTI1NiJdLihzdHJpbmcpCisJCWlmICFvayB7CisJCQljb250aW51ZQor
CQl9CisJCXBpbnMgOj0gW11zdHJpbmd7fQorCQlmb3IgXywgcCA6PSByYW5nZSBzdHJpbmdzLlNw
bGl0KHJhdywgIiwiKSB7CisJCQlpZiBwID0gc3RyaW5ncy5UcmltU3BhY2UocCk7IHAgIT0gIiIg
eworCQkJCXBpbnMgPSBhcHBlbmQocGlucywgcCkKKwkJCX0KKwkJfQorCQlzZXR0aW5nc1sicGlu
bmVkUGVlckNlcnRTaGEyNTYiXSA9IHBpbnMKKwkJb3V0LCBlcnIgOj0ganNvbi5NYXJzaGFsSW5k
ZW50KHN0cmVhbSwgIiIsICIgICIpCisJCWlmIGVyciAhPSBuaWwgeworCQkJY29udGludWUKKwkJ
fQorCQlpZiBlcnIgOj0gZGIuTW9kZWwoJm1vZGVsLkluYm91bmR7fSkuV2hlcmUoImlkID0gPyIs
IGluYm91bmQuSWQpLgorCQkJVXBkYXRlKCJzdHJlYW1fc2V0dGluZ3MiLCBzdHJpbmcob3V0KSku
RXJyb3I7IGVyciAhPSBuaWwgeworCQkJcmV0dXJuIGVycgorCQl9CisJCWxvZy5QcmludGYoIlBp
bm5lZFBlZXJDZXJ0Rml4OiBjb252ZXJ0ZWQgcGluIHN0cmluZyB0byBsaXN0IGZvciBpbmJvdW5k
ICVkIiwgaW5ib3VuZC5JZCkKKwl9CisJcmV0dXJuIG5pbAorfQpkaWZmIC0tZ2l0IGEvaW50ZXJu
YWwvc3ViL3NlcnZpY2UuZ28gYi9pbnRlcm5hbC9zdWIvc2VydmljZS5nbwppbmRleCBiMmFhYWVh
Li5kNWQ4NjZmIDEwMDY0NAotLS0gYS9pbnRlcm5hbC9zdWIvc2VydmljZS5nbworKysgYi9pbnRl
cm5hbC9zdWIvc2VydmljZS5nbwpAQCAtOTgyLDYgKzk4MiwxMSBAQCBmdW5jIChzICpTdWJTZXJ2
aWNlKSBnZW5UdWljTGluayhpbmJvdW5kICptb2RlbC5JbmJvdW5kLCBlbWFpbCBzdHJpbmcpIHN0
cmluZyB7CiAJCXBhcmFtc1sidWRwX3JlbGF5X21vZGUiXSA9IGluc3QuVURQUmVsYXlNb2RlCiAJ
fQogCXBhcmFtc1siYWxsb3dfaW5zZWN1cmUiXSA9ICIwIgorCS8vIFNlbGYtc2lnbmVkIGNlcnRz
IGZyb20gdGhlIHByb3RvY29sIHRlbXBsYXRlcyBjYW5ub3QgYmUgdmVyaWZpZWQsIGFuZCBUVUlD
CisJLy8gbGlua3MgaGF2ZSBubyBwaW4gcGFyYW1ldGVyLCBzbyB0aG9zZSBsaW5rcyBtdXN0IHNr
aXAgdmVyaWZpY2F0aW9uLgorCWlmIHN0cmluZ3MuQ29udGFpbnMoaW5zdC5DZXJ0aWZpY2F0ZSwg
Ii9jZXJ0cy9zZWxmc2lnbmVkLSIpIHsKKwkJcGFyYW1zWyJhbGxvd19pbnNlY3VyZSJdID0gIjEi
CisJfQogCiAJc3RyZWFtIDo9IHVubWFyc2hhbFN0cmVhbVNldHRpbmdzKGluYm91bmQuU3RyZWFt
U2V0dGluZ3MpCiAJZXh0ZXJuYWxQcm94aWVzLCBfIDo9IHN0cmVhbVsiZXh0ZXJuYWxQcm94eSJd
LihbXWFueSkKZGlmZiAtLWdpdCBhL2ludGVybmFsL3dlYi9jb250cm9sbGVyL2luYm91bmQuZ28g
Yi9pbnRlcm5hbC93ZWIvY29udHJvbGxlci9pbmJvdW5kLmdvCmluZGV4IDdkYjk4MmEuLmI1ZTZl
NDEgMTAwNjQ0Ci0tLSBhL2ludGVybmFsL3dlYi9jb250cm9sbGVyL2luYm91bmQuZ28KKysrIGIv
aW50ZXJuYWwvd2ViL2NvbnRyb2xsZXIvaW5ib3VuZC5nbwpAQCAtMTg5LDYgKzE4OSw5IEBAIGZ1
bmMgKGEgKkluYm91bmRDb250cm9sbGVyKSBhZGRJbmJvdW5kKGMgKmdpbi5Db250ZXh0KSB7CiAJ
CXJldHVybgogCX0KIAlqc29uTXNnT2JqKGMsIEkxOG5XZWIoYywgInBhZ2VzLmluYm91bmRzLnRv
YXN0cy5pbmJvdW5kQ3JlYXRlU3VjY2VzcyIpLCBpbmJvdW5kLCBuaWwpCisJaWYgaW5ib3VuZCAh
PSBuaWwgJiYgaW5ib3VuZC5Ob2RlSUQgPT0gbmlsIHsKKwkJZ28gc2VydmljZS5PcGVuRmlyZXdh
bGxQb3J0KGluYm91bmQuTGlzdGVuLCBpbmJvdW5kLlBvcnQsIHN0cmluZyhpbmJvdW5kLlByb3Rv
Y29sKSkKKwl9CiAJaWYgbmVlZFJlc3RhcnQgewogCQlhLnhyYXlTZXJ2aWNlLlNldFRvTmVlZFJl
c3RhcnQoKQogCX0KQEAgLTI2OSw2ICsyNzIsOSBAQCBmdW5jIChhICpJbmJvdW5kQ29udHJvbGxl
cikgdXBkYXRlSW5ib3VuZChjICpnaW4uQ29udGV4dCkgewogCQlyZXR1cm4KIAl9CiAJanNvbk1z
Z09iaihjLCBJMThuV2ViKGMsICJwYWdlcy5pbmJvdW5kcy50b2FzdHMuaW5ib3VuZFVwZGF0ZVN1
Y2Nlc3MiKSwgaW5ib3VuZCwgbmlsKQorCWlmIGluYm91bmQgIT0gbmlsICYmIGluYm91bmQuTm9k
ZUlEID09IG5pbCB7CisJCWdvIHNlcnZpY2UuT3BlbkZpcmV3YWxsUG9ydChpbmJvdW5kLkxpc3Rl
biwgaW5ib3VuZC5Qb3J0LCBzdHJpbmcoaW5ib3VuZC5Qcm90b2NvbCkpCisJfQogCWlmIG5lZWRS
ZXN0YXJ0IHsKIAkJYS54cmF5U2VydmljZS5TZXRUb05lZWRSZXN0YXJ0KCkKIAl9CmRpZmYgLS1n
aXQgYS9pbnRlcm5hbC93ZWIvY29udHJvbGxlci9raXRfZG9tYWluLmdvIGIvaW50ZXJuYWwvd2Vi
L2NvbnRyb2xsZXIva2l0X2RvbWFpbi5nbwpuZXcgZmlsZSBtb2RlIDEwMDY0NAppbmRleCAwMDAw
MDAwLi40Mjk1MzI1Ci0tLSAvZGV2L251bGwKKysrIGIvaW50ZXJuYWwvd2ViL2NvbnRyb2xsZXIv
a2l0X2RvbWFpbi5nbwpAQCAtMCwwICsxLDQ4IEBACitwYWNrYWdlIGNvbnRyb2xsZXIKKworaW1w
b3J0ICgKKwkiZXJyb3JzIgorCisJImdpdGh1Yi5jb20vZ2luLWdvbmljL2dpbiIKKworCSJnaXRo
dWIuY29tL21oc2FuYWVpLzN4LXVpL3YzL2ludGVybmFsL3dlYi9zZXJ2aWNlIgorKQorCisvLyBr
aXRGYWlsIHJlcG9ydHMgYSBmYWlsdXJlIHdpdGggdGhlIGVycm9yIHRleHQgYWxvbmUgYXMgdGhl
IG1lc3NhZ2UuCitmdW5jIGtpdEZhaWwoYyAqZ2luLkNvbnRleHQsIGVyciBlcnJvcikgeyBqc29u
TXNnKGMsIGVyci5FcnJvcigpLCBlcnJvcnMuTmV3KCIiKSkgfQorCitmdW5jIChhICpTZXJ2ZXJD
b250cm9sbGVyKSBraXRTZXJ2ZXJJUCgpIHN0cmluZyB7CisJaWYgc3QgOj0gYS5zZXJ2ZXJTZXJ2
aWNlLkN1cnJlbnRTdGF0dXMoKTsgc3QgIT0gbmlsIHsKKwkJcmV0dXJuIHN0LlB1YmxpY0lQLklQ
djQKKwl9CisJcmV0dXJuICIiCit9CisKKy8vIGdldEtpdERvbWFpbiByZXR1cm5zIHRoZSBwYW5l
bCBkb21haW4sIGl0cyBjZXJ0aWZpY2F0ZSBhbmQgdGhlIGxhc3QgY2hhbmdlIGpvYi4KK2Z1bmMg
KGEgKlNlcnZlckNvbnRyb2xsZXIpIGdldEtpdERvbWFpbihjICpnaW4uQ29udGV4dCkgeworCWpz
b25PYmooYywgKCZzZXJ2aWNlLktpdERvbWFpblNlcnZpY2V7fSkuSW5mbyhhLmtpdFNlcnZlcklQ
KCkpLCBuaWwpCit9CisKKy8vIGNoZWNrS2l0RG9tYWluIHJlc29sdmVzIGEgZG9tYWluIGFuZCB0
ZWxscyB3aGV0aGVyIGl0IHBvaW50cyBhdCB0aGlzIHNlcnZlci4KK2Z1bmMgKGEgKlNlcnZlckNv
bnRyb2xsZXIpIGNoZWNrS2l0RG9tYWluKGMgKmdpbi5Db250ZXh0KSB7CisJcmVzLCBlcnIgOj0g
KCZzZXJ2aWNlLktpdERvbWFpblNlcnZpY2V7fSkuQ2hlY2soYy5Qb3N0Rm9ybSgiZG9tYWluIiks
IGEua2l0U2VydmVySVAoKSkKKwlpZiBlcnIgIT0gbmlsIHsKKwkJa2l0RmFpbChjLCBlcnIpCisJ
CXJldHVybgorCX0KKwlqc29uT2JqKGMsIHJlcywgbmlsKQorfQorCisvLyBzZXRLaXREb21haW4g
cXVldWVzIGEgZG9tYWluIGNoYW5nZSBmb3IgdGhlIHgtdWkta2l0IHJvb3QgaGVscGVyLgorZnVu
YyAoYSAqU2VydmVyQ29udHJvbGxlcikgc2V0S2l0RG9tYWluKGMgKmdpbi5Db250ZXh0KSB7CisJ
ZG9tYWluIDo9IGMuUG9zdEZvcm0oImRvbWFpbiIpCisJaWYgZG9tYWluID09ICIiIHsKKwkJa2l0
RmFpbChjLCBlcnJvcnMuTmV3KCLor7fovpPlhaXln5/lkI0iKSkKKwkJcmV0dXJuCisJfQorCWlm
IGVyciA6PSAoJnNlcnZpY2UuS2l0RG9tYWluU2VydmljZXt9KS5TdWJtaXQoZG9tYWluKTsgZXJy
ICE9IG5pbCB7CisJCWtpdEZhaWwoYywgZXJyKQorCQlyZXR1cm4KKwl9CisJanNvbk1zZyhjLCAi
5bey5o+Q5LqkIiwgbmlsKQorfQpkaWZmIC0tZ2l0IGEvaW50ZXJuYWwvd2ViL2NvbnRyb2xsZXIv
bGVnYWN5X2ltcG9ydC5nbyBiL2ludGVybmFsL3dlYi9jb250cm9sbGVyL2xlZ2FjeV9pbXBvcnQu
Z28KbmV3IGZpbGUgbW9kZSAxMDA2NDQKaW5kZXggMDAwMDAwMC4uYTExMTU3MwotLS0gL2Rldi9u
dWxsCisrKyBiL2ludGVybmFsL3dlYi9jb250cm9sbGVyL2xlZ2FjeV9pbXBvcnQuZ28KQEAgLTAs
MCArMSwzNSBAQAorcGFja2FnZSBjb250cm9sbGVyCisKK2ltcG9ydCAoCisJInRpbWUiCisKKwki
Z2l0aHViLmNvbS9naW4tZ29uaWMvZ2luIgorCisJImdpdGh1Yi5jb20vbWhzYW5hZWkvM3gtdWkv
djMvaW50ZXJuYWwvbG9nZ2VyIgorCSJnaXRodWIuY29tL21oc2FuYWVpLzN4LXVpL3YzL2ludGVy
bmFsL3dlYi9zZXJ2aWNlIgorKQorCisvLyBpbXBvcnRMZWdhY3lEQiBpbXBvcnRzIGEgZGF0YWJh
c2UgZnJvbSBhbiBvbGRlciBwYW5lbCBhbmQgbWFrZXMgaXQgcnVuIG9uIHRoaXMKKy8vIG1hY2hp
bmUgaW4gb25lIHN0ZXA6IHRoZSByZWd1bGFyIGltcG9ydCAod2l0aCBpdHMgMi54IGRhdGEgbWln
cmF0aW9uKSB0YWtpbmcgdGhlCisvLyBvbGQgcGFuZWwncyBhZGRyZXNzIGFuZCBsb2dpbnMsIHRo
ZW4gbWlzc2luZyBjZXJ0aWZpY2F0ZSBmaWxlcyBhcmUgcmVwbGFjZWQgYW5kCisvLyB0aGUgaW5i
b3VuZCwgcGFuZWwgYW5kIHN1YnNjcmlwdGlvbiBwb3J0cyBhcmUgYWxsb3dlZCBpbiB0aGUgaG9z
dCBmaXJld2FsbC4KK2Z1bmMgKGEgKlNlcnZlckNvbnRyb2xsZXIpIGltcG9ydExlZ2FjeURCKGMg
Kmdpbi5Db250ZXh0KSB7CisJZmlsZSwgXywgZXJyIDo9IGMuUmVxdWVzdC5Gb3JtRmlsZSgiZGIi
KQorCWlmIGVyciAhPSBuaWwgeworCQlqc29uTXNnKGMsIEkxOG5XZWIoYywgInBhZ2VzLmluZGV4
LnJlYWREYXRhYmFzZUVycm9yIiksIGVycikKKwkJcmV0dXJuCisJfQorCWRlZmVyIGZpbGUuQ2xv
c2UoKQorCWtlZXBIb3N0U2V0dGluZ3MgOj0gYy5SZXF1ZXN0LkZvcm1WYWx1ZSgia2VlcEhvc3RT
ZXR0aW5ncyIpID09ICJ0cnVlIgorCWlmIGVyciA6PSBhLnNlcnZlclNlcnZpY2UuSW1wb3J0REIo
ZmlsZSwga2VlcEhvc3RTZXR0aW5ncyk7IGVyciAhPSBuaWwgeworCQlqc29uTXNnKGMsIEkxOG5X
ZWIoYywgInBhZ2VzLmluZGV4LmltcG9ydERhdGFiYXNlRXJyb3IiKSwgZXJyKQorCQlyZXR1cm4K
Kwl9CisJcmVwb3J0LCBlcnIgOj0gKCZzZXJ2aWNlLlJlbGF5U2VydmljZXt9KS5SZXBhaXJBZnRl
ckltcG9ydCgpCisJaWYgZXJyICE9IG5pbCB7CisJCWxvZ2dlci5XYXJuaW5nZigibGVnYWN5IGlt
cG9ydDogcmVwYWlyIGZhaWxlZDogJXYiLCBlcnIpCisJCXJlcG9ydCA9ICZzZXJ2aWNlLkxlZ2Fj
eUltcG9ydFJlcG9ydHt9CisJfQorCV8gPSBhLnBhbmVsU2VydmljZS5SZXN0YXJ0UGFuZWwoMyAq
IHRpbWUuU2Vjb25kKQorCWpzb25PYmooYywgcmVwb3J0LCBuaWwpCit9CmRpZmYgLS1naXQgYS9p
bnRlcm5hbC93ZWIvY29udHJvbGxlci9yZWxheS5nbyBiL2ludGVybmFsL3dlYi9jb250cm9sbGVy
L3JlbGF5LmdvCm5ldyBmaWxlIG1vZGUgMTAwNjQ0CmluZGV4IDAwMDAwMDAuLjJlNzZiYjcKLS0t
IC9kZXYvbnVsbAorKysgYi9pbnRlcm5hbC93ZWIvY29udHJvbGxlci9yZWxheS5nbwpAQCAtMCww
ICsxLDU2IEBACitwYWNrYWdlIGNvbnRyb2xsZXIKKworaW1wb3J0ICgKKwkic3RyY29udiIKKwki
c3RyaW5ncyIKKworCSJnaXRodWIuY29tL2dpbi1nb25pYy9naW4iCispCisKKy8vIGluaXRSZWxh
eVJvdXRlcyByZWdpc3RlcnMgdGhlIG9uZS1jbGljayByZWxheSAvIHByb3RvY29sLXRlbXBsYXRl
IGhlbHBlcnMKKy8vIHVuZGVyIC9wYW5lbC9hcGkveHJheS9yZWxheS4KK2Z1bmMgKGEgKlhyYXlT
ZXR0aW5nQ29udHJvbGxlcikgaW5pdFJlbGF5Um91dGVzKGcgKmdpbi5Sb3V0ZXJHcm91cCkgewor
CXIgOj0gZy5Hcm91cCgiL3JlbGF5IikKKwlyLlBPU1QoIi9wZWVyQ2VydCIsIGEucmVsYXlQZWVy
Q2VydCkKKwlyLlBPU1QoIi9zZWxmU2lnbmVkQ2VydCIsIGEucmVsYXlTZWxmU2lnbmVkQ2VydCkK
KwlyLlBPU1QoIi9mcmVlUG9ydHMiLCBhLnJlbGF5RnJlZVBvcnRzKQorfQorCisvLyByZWxheVBl
ZXJDZXJ0IHJlcG9ydHMgdGhlIHJlbW90ZSBjZXJ0aWZpY2F0ZSBoYXNoIGFuZCB0cnVzdCBmb3Ig
YW4gU05JLCB1c2VkIHRvCisvLyByZXBsYWNlIGEgbGluaydzIHJlbW92ZWQgYWxsb3dJbnNlY3Vy
ZSB3aXRoIHBpbm5lZFBlZXJDZXJ0U2hhMjU2IHdoZW4gbmVlZGVkLgorZnVuYyAoYSAqWHJheVNl
dHRpbmdDb250cm9sbGVyKSByZWxheVBlZXJDZXJ0KGMgKmdpbi5Db250ZXh0KSB7CisJcG9ydCwg
XyA6PSBzdHJjb252LkF0b2koYy5Qb3N0Rm9ybSgicG9ydCIpKQorCXZhciBhbHBuIFtdc3RyaW5n
CisJaWYgdiA6PSBjLlBvc3RGb3JtKCJhbHBuIik7IHYgIT0gIiIgeworCQlhbHBuID0gc3RyaW5n
cy5TcGxpdCh2LCAiLCIpCisJfQorCWluZm8sIGVyciA6PSBhLlJlbGF5U2VydmljZS5GZXRjaFBl
ZXJDZXJ0KGMuUG9zdEZvcm0oImFkZHJlc3MiKSwgcG9ydCwgYy5Qb3N0Rm9ybSgic25pIiksIGFs
cG4pCisJaWYgZXJyICE9IG5pbCB7CisJCWpzb25Nc2coYywgInBlZXIgY2VydCIsIGVycikKKwkJ
cmV0dXJuCisJfQorCWpzb25PYmooYywgaW5mbywgbmlsKQorfQorCisvLyByZWxheVNlbGZTaWdu
ZWRDZXJ0IGNyZWF0ZXMgYSBzZWxmLXNpZ25lZCBjZXJ0aWZpY2F0ZSAoaW5saW5lIFBFTSBwbHVz
IGZpbGVzKS4KK2Z1bmMgKGEgKlhyYXlTZXR0aW5nQ29udHJvbGxlcikgcmVsYXlTZWxmU2lnbmVk
Q2VydChjICpnaW4uQ29udGV4dCkgeworCWNlcnQsIGVyciA6PSBhLlJlbGF5U2VydmljZS5HZW5T
ZWxmU2lnbmVkQ2VydChjLlBvc3RGb3JtKCJzbmkiKSkKKwlpZiBlcnIgIT0gbmlsIHsKKwkJanNv
bk1zZyhjLCAic2VsZi1zaWduZWQgY2VydCIsIGVycikKKwkJcmV0dXJuCisJfQorCWpzb25PYmoo
YywgY2VydCwgbmlsKQorfQorCisvLyByZWxheUZyZWVQb3J0cyByZXR1cm5zIHJhbmRvbSBwb3J0
cyB0aGF0IGFyZSBmcmVlIG9uIHRoaXMgc2VydmVyOyAiZXhjbHVkZSIKKy8vIGlzIGEgY29tbWEg
c2VwYXJhdGVkIGxpc3Qgb2YgcG9ydHMgYWxyZWFkeSB0YWtlbiBieSBpbmJvdW5kcy4KK2Z1bmMg
KGEgKlhyYXlTZXR0aW5nQ29udHJvbGxlcikgcmVsYXlGcmVlUG9ydHMoYyAqZ2luLkNvbnRleHQp
IHsKKwluLCBfIDo9IHN0cmNvbnYuQXRvaShjLlBvc3RGb3JtKCJjb3VudCIpKQorCWV4Y2x1ZGUg
Oj0gbWFwW2ludF1ib29se30KKwlmb3IgXywgdiA6PSByYW5nZSBzdHJpbmdzLlNwbGl0KGMuUG9z
dEZvcm0oImV4Y2x1ZGUiKSwgIiwiKSB7CisJCWlmIHAsIGVyciA6PSBzdHJjb252LkF0b2koc3Ry
aW5ncy5UcmltU3BhY2UodikpOyBlcnIgPT0gbmlsIHsKKwkJCWV4Y2x1ZGVbcF0gPSB0cnVlCisJ
CX0KKwl9CisJanNvbk9iaihjLCBhLlJlbGF5U2VydmljZS5GcmVlUG9ydHMobiwgZXhjbHVkZSks
IG5pbCkKK30KZGlmZiAtLWdpdCBhL2ludGVybmFsL3dlYi9jb250cm9sbGVyL3NlcnZlci5nbyBi
L2ludGVybmFsL3dlYi9jb250cm9sbGVyL3NlcnZlci5nbwppbmRleCBhN2ExMzg0Li4xNjhjNzY3
IDEwMDY0NAotLS0gYS9pbnRlcm5hbC93ZWIvY29udHJvbGxlci9zZXJ2ZXIuZ28KKysrIGIvaW50
ZXJuYWwvd2ViL2NvbnRyb2xsZXIvc2VydmVyLmdvCkBAIC03OCw2ICs3OCwxMCBAQCBmdW5jIChh
ICpTZXJ2ZXJDb250cm9sbGVyKSBpbml0Um91dGVyKGcgKmdpbi5Sb3V0ZXJHcm91cCkgewogCWcu
UE9TVCgiL3hyYXlsb2dzLzpjb3VudCIsIGEuZ2V0WHJheUxvZ3MpCiAJZy5QT1NUKCIvYW1uZXpp
YXdnbG9ncy86Y291bnQiLCBhLmdldEFtbmV6aWFXR0xvZ3MpCiAJZy5QT1NUKCIvaW1wb3J0REIi
LCBhLmltcG9ydERCKQorCWcuUE9TVCgiL2ltcG9ydExlZ2FjeURCIiwgYS5pbXBvcnRMZWdhY3lE
QikKKwlnLkdFVCgiL2tpdERvbWFpbiIsIGEuZ2V0S2l0RG9tYWluKQorCWcuUE9TVCgiL2tpdERv
bWFpbkNoZWNrIiwgYS5jaGVja0tpdERvbWFpbikKKwlnLlBPU1QoIi9raXREb21haW4iLCBhLnNl
dEtpdERvbWFpbikKIAlnLlBPU1QoIi9nZXROZXdFY2hDZXJ0IiwgYS5nZXROZXdFY2hDZXJ0KQog
CWcuUE9TVCgiL2dldENlcnRIYXNoIiwgYS5nZXRDZXJ0SGFzaCkKIAlnLlBPU1QoIi9nZXRSZW1v
dGVDZXJ0SGFzaCIsIGEuZ2V0UmVtb3RlQ2VydEhhc2gpCmRpZmYgLS1naXQgYS9pbnRlcm5hbC93
ZWIvY29udHJvbGxlci94cmF5X3NldHRpbmcuZ28gYi9pbnRlcm5hbC93ZWIvY29udHJvbGxlci94
cmF5X3NldHRpbmcuZ28KaW5kZXggMTZlYTVmYi4uMmRiNzk0YiAxMDA2NDQKLS0tIGEvaW50ZXJu
YWwvd2ViL2NvbnRyb2xsZXIveHJheV9zZXR0aW5nLmdvCisrKyBiL2ludGVybmFsL3dlYi9jb250
cm9sbGVyL3hyYXlfc2V0dGluZy5nbwpAQCAtMzAsNiArMzAsNyBAQCB0eXBlIFhyYXlTZXR0aW5n
Q29udHJvbGxlciBzdHJ1Y3QgewogCVBpYVNlcnZpY2UgICAgICAgICAgICAgICAgICBpbnRlZ3Jh
dGlvbi5QaWFTZXJ2aWNlCiAJT3V0Ym91bmRTdWJzY3JpcHRpb25TZXJ2aWNlIHNlcnZpY2UuT3V0
Ym91bmRTdWJzY3JpcHRpb25TZXJ2aWNlCiAJR2VvZGF0YVNlcnZpY2UgICAgICAgICAgICAgIHNl
cnZpY2UuR2VvZGF0YVNlcnZpY2UKKwlSZWxheVNlcnZpY2UgICAgICAgICAgICAgICAgc2Vydmlj
ZS5SZWxheVNlcnZpY2UKIH0KIAogLy8gTmV3WHJheVNldHRpbmdDb250cm9sbGVyIGNyZWF0ZXMg
YSBuZXcgWHJheVNldHRpbmdDb250cm9sbGVyIGFuZCBpbml0aWFsaXplcyBpdHMgcm91dGVzLgpA
QCAtNTMsNiArNTQsNyBAQCBmdW5jIChhICpYcmF5U2V0dGluZ0NvbnRyb2xsZXIpIGluaXRSb3V0
ZXIoZyAqZ2luLlJvdXRlckdyb3VwKSB7CiAJZy5QT1NUKCIvdXBkYXRlIiwgYS51cGRhdGVTZXR0
aW5nKQogCWcuUE9TVCgiL3Jlc2V0T3V0Ym91bmRzVHJhZmZpYyIsIGEucmVzZXRPdXRib3VuZHNU
cmFmZmljKQogCWcuUE9TVCgiL3Rlc3RPdXRib3VuZCIsIGEudGVzdE91dGJvdW5kKQorCWEuaW5p
dFJlbGF5Um91dGVzKGcpCiAJZy5QT1NUKCIvdGVzdE91dGJvdW5kcyIsIGEudGVzdE91dGJvdW5k
cykKIAlnLlBPU1QoIi9iYWxhbmNlclN0YXR1cyIsIGEuYmFsYW5jZXJTdGF0dXMpCiAJZy5QT1NU
KCIvYmFsYW5jZXJPdmVycmlkZSIsIGEuYmFsYW5jZXJPdmVycmlkZSkKZGlmZiAtLWdpdCBhL2lu
dGVybmFsL3dlYi9zZXJ2aWNlL2tpdF9kb21haW4uZ28gYi9pbnRlcm5hbC93ZWIvc2VydmljZS9r
aXRfZG9tYWluLmdvCm5ldyBmaWxlIG1vZGUgMTAwNjQ0CmluZGV4IDAwMDAwMDAuLjY5ODQzNjMK
LS0tIC9kZXYvbnVsbAorKysgYi9pbnRlcm5hbC93ZWIvc2VydmljZS9raXRfZG9tYWluLmdvCkBA
IC0wLDAgKzEsMTUyIEBACitwYWNrYWdlIHNlcnZpY2UKKworaW1wb3J0ICgKKwkiY29udGV4dCIK
KwkiY3J5cHRvL3g1MDkiCisJImVuY29kaW5nL2pzb24iCisJImVuY29kaW5nL3BlbSIKKwkiZXJy
b3JzIgorCSJuZXQiCisJIm9zIgorCSJwYXRoL2ZpbGVwYXRoIgorCSJyZWdleHAiCisJInN0cmlu
Z3MiCisJInRpbWUiCisKKwkiZ2l0aHViLmNvbS9taHNhbmFlaS8zeC11aS92My9pbnRlcm5hbC9j
b25maWciCispCisKKy8vIFRoZSBwYW5lbCBydW5zIHNhbmRib3hlZCAocmVhZC1vbmx5IC9yb290
LCBubyBwb3J0IDgwKSwgc28gaXQgY2Fubm90IGlzc3VlIGEKKy8vIGNlcnRpZmljYXRlIGl0c2Vs
Zi4gSXQgaGFuZHMgdGhlIGRvbWFpbiB0byB0aGUgeC11aS1raXQgcm9vdCBoZWxwZXIgaW5zdGVh
ZDoKKy8vIGl0IHdyaXRlcyA8ZGIgZm9sZGVyPi9raXQvcmVxdWVzdCwgYSBzeXN0ZW1kIHBhdGgg
dW5pdCBzdGFydHMKKy8vIGB4LXVpLWtpdCB3ZWItZG9tYWluYCwgYW5kIHRoYXQgd3JpdGVzIDxk
YiBmb2xkZXI+L2tpdC9zdGF0dXMuanNvbi4KKworLy8gS2l0Q2VydERpciBpcyB3aGVyZSB4LXVp
LWtpdCBrZWVwcyB0aGUgcGFuZWwvZG9tYWluIGNlcnRpZmljYXRlLgorY29uc3QgS2l0Q2VydERp
ciA9ICIvcm9vdC95Z2tra2NhIgorCit2YXIgZG9tYWluUmUgPSByZWdleHAuTXVzdENvbXBpbGUo
YF4oP2kpW2EtejAtOV0oW2EtejAtOS1dezAsNjF9W2EtejAtOV0pPyhcLlthLXowLTldKFthLXow
LTktXXswLDYxfVthLXowLTldKT8pKyRgKQorCisvLyBLaXRKb2IgaXMgdGhlIHN0YXRlIG9mIHRo
ZSBsYXN0IGRvbWFpbiBjaGFuZ2UsIGFzIHdyaXR0ZW4gYnkgdGhlIHJvb3QgaGVscGVyLgordHlw
ZSBLaXRKb2Igc3RydWN0IHsKKwlTdGF0ZSAgIHN0cmluZyBganNvbjoic3RhdGUiYCAvLyAiIiwg
cXVldWVkLCBydW5uaW5nLCBvaywgZmFpbAorCURvbWFpbiAgc3RyaW5nIGBqc29uOiJkb21haW4i
YAorCU1lc3NhZ2Ugc3RyaW5nIGBqc29uOiJtZXNzYWdlImAKKwlMb2cgICAgIHN0cmluZyBganNv
bjoibG9nImAKKwlUaW1lICAgIGludDY0ICBganNvbjoidGltZSJgCit9CisKKy8vIEtpdERvbWFp
bkluZm8gZGVzY3JpYmVzIHRoZSBwYW5lbCBkb21haW4gYW5kIGl0cyBjZXJ0aWZpY2F0ZS4KK3R5
cGUgS2l0RG9tYWluSW5mbyBzdHJ1Y3QgeworCUF2YWlsYWJsZSAgICBib29sICAgICBganNvbjoi
YXZhaWxhYmxlImAKKwlEb21haW4gICAgICAgc3RyaW5nICAgYGpzb246ImRvbWFpbiJgCisJQ2Vy
dFN1YmplY3QgIHN0cmluZyAgIGBqc29uOiJjZXJ0U3ViamVjdCJgCisJQ2VydElzc3VlciAgIHN0
cmluZyAgIGBqc29uOiJjZXJ0SXNzdWVyImAKKwlDZXJ0TmFtZXMgICAgW11zdHJpbmcgYGpzb246
ImNlcnROYW1lcyJgCisJQ2VydE5vdEFmdGVyIGludDY0ICAgIGBqc29uOiJjZXJ0Tm90QWZ0ZXIi
YAorCVRydXN0ZWQgICAgICBib29sICAgICBganNvbjoidHJ1c3RlZCJgCisJU2VydmVySVAgICAg
IHN0cmluZyAgIGBqc29uOiJzZXJ2ZXJJcCJgCisJSm9iICAgICAgICAgIEtpdEpvYiAgIGBqc29u
OiJqb2IiYAorfQorCisvLyBLaXREb21haW5DaGVjayBpcyB0aGUgRE5TIGNoZWNrIGZvciBhIGRv
bWFpbiBiZWZvcmUgaXQgaXMgc3VibWl0dGVkLgordHlwZSBLaXREb21haW5DaGVjayBzdHJ1Y3Qg
eworCURvbWFpbiAgIHN0cmluZyAgIGBqc29uOiJkb21haW4iYAorCVJlc29sdmVkIFtdc3RyaW5n
IGBqc29uOiJyZXNvbHZlZCJgCisJU2VydmVySVAgc3RyaW5nICAgYGpzb246InNlcnZlcklwImAK
KwlNYXRjaCAgICBib29sICAgICBganNvbjoibWF0Y2giYAorfQorCit0eXBlIEtpdERvbWFpblNl
cnZpY2Ugc3RydWN0e30KKworZnVuYyBraXREaXIoKSBzdHJpbmcgeyByZXR1cm4gZmlsZXBhdGgu
Sm9pbihjb25maWcuR2V0REJGb2xkZXJQYXRoKCksICJraXQiKSB9CisKKy8vIE5vcm1hbGl6ZURv
bWFpbiBsb3dlci1jYXNlcyBhbmQgdmFsaWRhdGVzIGEgZG9tYWluIG5hbWUuCitmdW5jIE5vcm1h
bGl6ZURvbWFpbihkIHN0cmluZykgKHN0cmluZywgZXJyb3IpIHsKKwlkID0gc3RyaW5ncy5Ub0xv
d2VyKHN0cmluZ3MuVHJpbVNwYWNlKGQpKQorCWQgPSBzdHJpbmdzLlRyaW1TdWZmaXgoc3RyaW5n
cy5UcmltUHJlZml4KHN0cmluZ3MuVHJpbVByZWZpeChkLCAiaHR0cHM6Ly8iKSwgImh0dHA6Ly8i
KSwgIi8iKQorCWlmIGxlbihkKSA+IDI1MyB8fCAhZG9tYWluUmUuTWF0Y2hTdHJpbmcoZCkgewor
CQlyZXR1cm4gIiIsIGVycm9ycy5OZXcoIuWfn+WQjeagvOW8j+S4jeato+ehru+8jOS+i+WmgiBw
YW5lbC5leGFtcGxlLmNvbSIpCisJfQorCXJldHVybiBkLCBuaWwKK30KKworZnVuYyByZWFkS2l0
Sm9iKCkgS2l0Sm9iIHsKKwl2YXIgam9iIEtpdEpvYgorCWlmIGIsIGVyciA6PSBvcy5SZWFkRmls
ZShmaWxlcGF0aC5Kb2luKGtpdERpcigpLCAic3RhdHVzLmpzb24iKSk7IGVyciA9PSBuaWwgewor
CQlfID0ganNvbi5Vbm1hcnNoYWwoYiwgJmpvYikKKwl9CisJLy8gQSByZXF1ZXN0IHRoZSBoZWxw
ZXIgaGFzIG5vdCBwaWNrZWQgdXAgeWV0LgorCWlmIGIsIGVyciA6PSBvcy5SZWFkRmlsZShmaWxl
cGF0aC5Kb2luKGtpdERpcigpLCAicmVxdWVzdCIpKTsgZXJyID09IG5pbCB7CisJCWlmIGQgOj0g
c3RyaW5ncy5UcmltU3BhY2Uoc3RyaW5nKGIpKTsgZCAhPSAiIiAmJiBqb2IuU3RhdGUgIT0gInJ1
bm5pbmciIHsKKwkJCWpvYiA9IEtpdEpvYntTdGF0ZTogInF1ZXVlZCIsIERvbWFpbjogZH0KKwkJ
fQorCX0KKwlyZXR1cm4gam9iCit9CisKKy8vIEluZm8gcmVwb3J0cyB0aGUgY3VycmVudCBkb21h
aW4sIGNlcnRpZmljYXRlIGFuZCB0aGUgbGFzdCBqb2IuCitmdW5jIChzICpLaXREb21haW5TZXJ2
aWNlKSBJbmZvKHNlcnZlcklQIHN0cmluZykgKktpdERvbWFpbkluZm8geworCWluZm8gOj0gJktp
dERvbWFpbkluZm97U2VydmVySVA6IHNlcnZlcklQLCBKb2I6IHJlYWRLaXRKb2IoKX0KKwlpZiBz
dCwgZXJyIDo9IG9zLlN0YXQoZmlsZXBhdGguSm9pbihraXREaXIoKSwgImVuYWJsZWQiKSk7IGVy
ciA9PSBuaWwgJiYgIXN0LklzRGlyKCkgeworCQlpbmZvLkF2YWlsYWJsZSA9IHRydWUKKwl9CisJ
aWYgYiwgZXJyIDo9IG9zLlJlYWRGaWxlKGZpbGVwYXRoLkpvaW4oS2l0Q2VydERpciwgImNhLmxv
ZyIpKTsgZXJyID09IG5pbCB7CisJCWluZm8uRG9tYWluID0gc3RyaW5ncy5UcmltU3BhY2Uoc3Ry
aW5ncy5TcGxpdE4oc3RyaW5nKGIpLCAiXG4iLCAyKVswXSkKKwl9CisJaWYgYiwgZXJyIDo9IG9z
LlJlYWRGaWxlKGZpbGVwYXRoLkpvaW4oS2l0Q2VydERpciwgImNlcnQuY3J0IikpOyBlcnIgPT0g
bmlsIHsKKwkJaWYgYmxrLCBfIDo9IHBlbS5EZWNvZGUoYik7IGJsayAhPSBuaWwgeworCQkJaWYg
YywgZXJyIDo9IHg1MDkuUGFyc2VDZXJ0aWZpY2F0ZShibGsuQnl0ZXMpOyBlcnIgPT0gbmlsIHsK
KwkJCQlpbmZvLkNlcnRTdWJqZWN0ID0gYy5TdWJqZWN0LkNvbW1vbk5hbWUKKwkJCQlpbmZvLkNl
cnRJc3N1ZXIgPSBjLklzc3Vlci5Db21tb25OYW1lCisJCQkJaWYgaW5mby5DZXJ0SXNzdWVyID09
ICIiICYmIGxlbihjLklzc3Vlci5Pcmdhbml6YXRpb24pID4gMCB7CisJCQkJCWluZm8uQ2VydElz
c3VlciA9IGMuSXNzdWVyLk9yZ2FuaXphdGlvblswXQorCQkJCX0KKwkJCQlpbmZvLkNlcnROYW1l
cyA9IGMuRE5TTmFtZXMKKwkJCQlpbmZvLkNlcnROb3RBZnRlciA9IGMuTm90QWZ0ZXIuVW5peCgp
CisJCQkJc2VsZlNpZ25lZCA6PSBjLlN1YmplY3QuU3RyaW5nKCkgPT0gYy5Jc3N1ZXIuU3RyaW5n
KCkKKwkJCQlpbmZvLlRydXN0ZWQgPSAhc2VsZlNpZ25lZCAmJiB0aW1lLk5vdygpLkJlZm9yZShj
Lk5vdEFmdGVyKSAmJgorCQkJCQlpbmZvLkRvbWFpbiAhPSAiIiAmJiBjLlZlcmlmeUhvc3RuYW1l
KGluZm8uRG9tYWluKSA9PSBuaWwKKwkJCX0KKwkJfQorCX0KKwlyZXR1cm4gaW5mbworfQorCisv
LyBDaGVjayByZXNvbHZlcyBhIGRvbWFpbiBhbmQgY29tcGFyZXMgaXQgd2l0aCB0aGUgc2VydmVy
J3MgcHVibGljIElQdjQuCitmdW5jIChzICpLaXREb21haW5TZXJ2aWNlKSBDaGVjayhkb21haW4s
IHNlcnZlcklQIHN0cmluZykgKCpLaXREb21haW5DaGVjaywgZXJyb3IpIHsKKwlkLCBlcnIgOj0g
Tm9ybWFsaXplRG9tYWluKGRvbWFpbikKKwlpZiBlcnIgIT0gbmlsIHsKKwkJcmV0dXJuIG5pbCwg
ZXJyCisJfQorCW91dCA6PSAmS2l0RG9tYWluQ2hlY2t7RG9tYWluOiBkLCBTZXJ2ZXJJUDogc2Vy
dmVySVAsIFJlc29sdmVkOiBbXXN0cmluZ3t9fQorCWN0eCwgY2FuY2VsIDo9IGNvbnRleHQuV2l0
aFRpbWVvdXQoY29udGV4dC5CYWNrZ3JvdW5kKCksIDUqdGltZS5TZWNvbmQpCisJZGVmZXIgY2Fu
Y2VsKCkKKwlpcHMsIF8gOj0gbmV0LkRlZmF1bHRSZXNvbHZlci5Mb29rdXBJUChjdHgsICJpcDQi
LCBkKQorCWZvciBfLCBpcCA6PSByYW5nZSBpcHMgeworCQlvdXQuUmVzb2x2ZWQgPSBhcHBlbmQo
b3V0LlJlc29sdmVkLCBpcC5TdHJpbmcoKSkKKwkJaWYgc2VydmVySVAgIT0gIiIgJiYgaXAuU3Ry
aW5nKCkgPT0gc2VydmVySVAgeworCQkJb3V0Lk1hdGNoID0gdHJ1ZQorCQl9CisJfQorCXJldHVy
biBvdXQsIG5pbAorfQorCisvLyBTdWJtaXQgYXNrcyB0aGUgcm9vdCBoZWxwZXIgdG8gc3dpdGNo
IHRoZSBwYW5lbCB0byBhIGRvbWFpbi4KK2Z1bmMgKHMgKktpdERvbWFpblNlcnZpY2UpIFN1Ym1p
dChkb21haW4gc3RyaW5nKSBlcnJvciB7CisJZCwgZXJyIDo9IE5vcm1hbGl6ZURvbWFpbihkb21h
aW4pCisJaWYgZXJyICE9IG5pbCB7CisJCXJldHVybiBlcnIKKwl9CisJaWYgXywgZXJyIDo9IG9z
LlN0YXQoZmlsZXBhdGguSm9pbihraXREaXIoKSwgImVuYWJsZWQiKSk7IGVyciAhPSBuaWwgewor
CQlyZXR1cm4gZXJyb3JzLk5ldygi5rKh5pyJ5qOA5rWL5YiwIHgtdWkta2l0IOeahOWfn+WQjeac
jeWKoe+8jOivt+WFiOWcqOacjeWKoeWZqOS4iui/kOihjOS4gOasoe+8mngtdWkta2l0IGVuYWJs
ZS13ZWItZG9tYWluIikKKwl9CisJaWYgam9iIDo9IHJlYWRLaXRKb2IoKTsgam9iLlN0YXRlID09
ICJydW5uaW5nIiAmJiB0aW1lLk5vdygpLlVuaXgoKS1qb2IuVGltZSA8IDYwMCB7CisJCXJldHVy
biBlcnJvcnMuTmV3KCLkuIrkuIDmrKHnmoTln5/lkI3kv67mlLnov5jlnKjov5vooYzkuK3vvIzo
r7fnqI3nrYkiKQorCX0KKwlfID0gb3MuUmVtb3ZlKGZpbGVwYXRoLkpvaW4oa2l0RGlyKCksICJz
dGF0dXMuanNvbiIpKQorCXRtcCA6PSBmaWxlcGF0aC5Kb2luKGtpdERpcigpLCAiLnJlcXVlc3Qu
dG1wIikKKwlpZiBlcnIgOj0gb3MuV3JpdGVGaWxlKHRtcCwgW11ieXRlKGQrIlxuIiksIDBvNjAw
KTsgZXJyICE9IG5pbCB7CisJCXJldHVybiBlcnIKKwl9CisJcmV0dXJuIG9zLlJlbmFtZSh0bXAs
IGZpbGVwYXRoLkpvaW4oa2l0RGlyKCksICJyZXF1ZXN0IikpCit9CmRpZmYgLS1naXQgYS9pbnRl
cm5hbC93ZWIvc2VydmljZS9sZWdhY3lfaW1wb3J0LmdvIGIvaW50ZXJuYWwvd2ViL3NlcnZpY2Uv
bGVnYWN5X2ltcG9ydC5nbwpuZXcgZmlsZSBtb2RlIDEwMDY0NAppbmRleCAwMDAwMDAwLi4xZjZi
NTkwCi0tLSAvZGV2L251bGwKKysrIGIvaW50ZXJuYWwvd2ViL3NlcnZpY2UvbGVnYWN5X2ltcG9y
dC5nbwpAQCAtMCwwICsxLDIwNyBAQAorcGFja2FnZSBzZXJ2aWNlCisKK2ltcG9ydCAoCisJImNy
eXB0by9zaGEyNTYiCisJImVuY29kaW5nL2hleCIKKwkiZW5jb2RpbmcvanNvbiIKKwkibmV0Igor
CSJvcyIKKwkicGF0aC9maWxlcGF0aCIKKwkic3RyY29udiIKKwkic3RyaW5ncyIKKworCSJnaXRo
dWIuY29tL21oc2FuYWVpLzN4LXVpL3YzL2ludGVybmFsL2NvbmZpZyIKKwkiZ2l0aHViLmNvbS9t
aHNhbmFlaS8zeC11aS92My9pbnRlcm5hbC9kYXRhYmFzZSIKKwkiZ2l0aHViLmNvbS9taHNhbmFl
aS8zeC11aS92My9pbnRlcm5hbC9kYXRhYmFzZS9tb2RlbCIKKwkiZ2l0aHViLmNvbS9taHNhbmFl
aS8zeC11aS92My9pbnRlcm5hbC9sb2dnZXIiCispCisKKy8vIExlZ2FjeUltcG9ydFJlcG9ydCBz
dW1tYXJpemVzIHdoYXQgUmVwYWlyQWZ0ZXJJbXBvcnQgY2hhbmdlZC4KK3R5cGUgTGVnYWN5SW1w
b3J0UmVwb3J0IHN0cnVjdCB7CisJSW5ib3VuZHMgICAgIGludCAgICAgIGBqc29uOiJpbmJvdW5k
cyJgCisJQ2VydHNDcmVhdGVkIFtdc3RyaW5nIGBqc29uOiJjZXJ0c0NyZWF0ZWQiYAorCVBvcnRz
T3BlbmVkICBbXXN0cmluZyBganNvbjoicG9ydHNPcGVuZWQiYAorCVBhbmVsUG9ydCAgICBpbnQg
ICAgICBganNvbjoicGFuZWxQb3J0ImAKKwlQYW5lbFBhdGggICAgc3RyaW5nICAgYGpzb246InBh
bmVsUGF0aCJgCisJUGFuZWxUTFMgICAgIGJvb2wgICAgIGBqc29uOiJwYW5lbFRscyJgCit9CisK
K2NvbnN0IGxlZ2FjeURlZmF1bHRDTiA9ICJ3d3cuYmluZy5jb20iCisKK2Z1bmMgZmlsZUV4aXN0
cyhwIHN0cmluZykgYm9vbCB7CisJc3QsIGVyciA6PSBvcy5TdGF0KHApCisJcmV0dXJuIGVyciA9
PSBuaWwgJiYgIXN0LklzRGlyKCkKK30KKworLy8gcmVwbGFjZW1lbnRQYWlyIHJldHVybnMgYSBm
cmVzaCBjZXJ0aWZpY2F0ZSB1bmRlciA8ZGIgZm9sZGVyPi9jZXJ0cy9pbXBvcnRlZC0qCisvLyBm
b3IgYSByZWZlcmVuY2VkIHBhaXIgdGhhdCBpcyBtaXNzaW5nIG9uIGRpc2suIFRoZSBwYW5lbCBj
YW5ub3Qgd3JpdGUgb3V0c2lkZQorLy8gaXRzIG93biBmb2xkZXJzIChzeXN0ZW1kIHNhbmRib3gp
LCBzbyB0aGUgaW5ib3VuZCBpcyByZXBvaW50ZWQgaW5zdGVhZCBvZiB0aGUKKy8vIG9sZCBwYXRo
IChlLmcuIC9yb290L3lna2trY2EpIGJlaW5nIHJlY3JlYXRlZC4gUGFpcnMgYXJlIGdlbmVyYXRl
ZCBvbmNlLgorZnVuYyByZXBsYWNlbWVudFBhaXIoY2FjaGUgbWFwW3N0cmluZ11bMl1zdHJpbmcs
IHJlcG9ydCAqTGVnYWN5SW1wb3J0UmVwb3J0LCBjZiwga2YsIGNuIHN0cmluZykgKHN0cmluZywg
c3RyaW5nLCBib29sKSB7CisJa2V5IDo9IGNmICsgIlx4MDAiICsga2YKKwlpZiBnb3QsIG9rIDo9
IGNhY2hlW2tleV07IG9rIHsKKwkJcmV0dXJuIGdvdFswXSwgZ290WzFdLCB0cnVlCisJfQorCWlm
IGNuID09ICIiIHsKKwkJY24gPSBsZWdhY3lEZWZhdWx0Q04KKwl9CisJb3V0LCBlcnIgOj0gbmV3
U2VsZlNpZ25lZChjbikKKwlpZiBlcnIgIT0gbmlsIHsKKwkJbG9nZ2VyLldhcm5pbmdmKCJsZWdh
Y3kgaW1wb3J0OiBjZXJ0aWZpY2F0ZSBmb3IgJXMgZmFpbGVkOiAldiIsIGNmLCBlcnIpCisJCXJl
dHVybiAiIiwgIiIsIGZhbHNlCisJfQorCXN1bSA6PSBzaGEyNTYuU3VtMjU2KFtdYnl0ZShrZXkp
KQorCWRpciA6PSBmaWxlcGF0aC5Kb2luKGNvbmZpZy5HZXREQkZvbGRlclBhdGgoKSwgImNlcnRz
IiwgImltcG9ydGVkLSIraGV4LkVuY29kZVRvU3RyaW5nKHN1bVs6XSlbOjEyXSkKKwlvdXQuQ2Vy
dEZpbGUgPSBmaWxlcGF0aC5Kb2luKGRpciwgImZ1bGxjaGFpbi5wZW0iKQorCW91dC5LZXlGaWxl
ID0gZmlsZXBhdGguSm9pbihkaXIsICJwcml2a2V5LnBlbSIpCisJaWYgZXJyIDo9IHdyaXRlQ2Vy
dFBhaXIob3V0KTsgZXJyICE9IG5pbCB7CisJCWxvZ2dlci5XYXJuaW5nZigibGVnYWN5IGltcG9y
dDogd3JpdGluZyBjZXJ0aWZpY2F0ZSBmb3IgJXMgZmFpbGVkOiAldiIsIGNmLCBlcnIpCisJCXJl
dHVybiAiIiwgIiIsIGZhbHNlCisJfQorCWNhY2hlW2tleV0gPSBbMl1zdHJpbmd7b3V0LkNlcnRG
aWxlLCBvdXQuS2V5RmlsZX0KKwlyZXBvcnQuQ2VydHNDcmVhdGVkID0gYXBwZW5kKHJlcG9ydC5D
ZXJ0c0NyZWF0ZWQsIGNmKyIgLT4gIitvdXQuQ2VydEZpbGUrIiAoQ049IitjbisiKSIpCisJcmV0
dXJuIG91dC5DZXJ0RmlsZSwgb3V0LktleUZpbGUsIHRydWUKK30KKworZnVuYyBhc01hcCh2IGFu
eSkgbWFwW3N0cmluZ11hbnkgeworCW0sIF8gOj0gdi4obWFwW3N0cmluZ11hbnkpCisJcmV0dXJu
IG0KK30KKworZnVuYyBzZXR0aW5nVmFsdWUoa2V5IHN0cmluZykgc3RyaW5nIHsKKwl2YXIgcm93
IG1vZGVsLlNldHRpbmcKKwlpZiBlcnIgOj0gZGF0YWJhc2UuR2V0REIoKS5Nb2RlbCgmbW9kZWwu
U2V0dGluZ3t9KS5XaGVyZSgia2V5ID0gPyIsIGtleSkuRmlyc3QoJnJvdykuRXJyb3I7IGVyciAh
PSBuaWwgeworCQlyZXR1cm4gIiIKKwl9CisJcmV0dXJuIHJvdy5WYWx1ZQorfQorCitmdW5jIHNl
dFNldHRpbmdWYWx1ZShrZXksIHZhbHVlIHN0cmluZykgeworCWRiIDo9IGRhdGFiYXNlLkdldERC
KCkKKwlyZXMgOj0gZGIuTW9kZWwoJm1vZGVsLlNldHRpbmd7fSkuV2hlcmUoImtleSA9ID8iLCBr
ZXkpLlVwZGF0ZSgidmFsdWUiLCB2YWx1ZSkKKwlpZiByZXMuRXJyb3IgPT0gbmlsICYmIHJlcy5S
b3dzQWZmZWN0ZWQgPT0gMCB7CisJCWRiLkNyZWF0ZSgmbW9kZWwuU2V0dGluZ3tLZXk6IGtleSwg
VmFsdWU6IHZhbHVlfSkKKwl9Cit9CisKKy8vIFJlcGFpckFmdGVySW1wb3J0IG1ha2VzIGFuIGlt
cG9ydGVkICh0eXBpY2FsbHkgMi54KSBkYXRhYmFzZSB1c2FibGUgb24gdGhpcworLy8gbWFjaGlu
ZTogY2VydGlmaWNhdGUgZmlsZXMgdGhlIGluYm91bmRzIG9yIHRoZSBwYW5lbCByZWZlcmVuY2Ug
YnV0IHRoYXQgZG8gbm90CisvLyBleGlzdCBoZXJlIGFyZSByZXBsYWNlZCB3aXRoIHNlbGYtc2ln
bmVkIG9uZXMgKENOID0gdGhlIGluYm91bmQncyBTTkkpLCBhbmQgdGhlCisvLyBpbmJvdW5kLCBw
YW5lbCBhbmQgc3Vic2NyaXB0aW9uIHBvcnRzIGFyZSBhbGxvd2VkIGluIHRoZSBob3N0IGZpcmV3
YWxsLgorZnVuYyAocyAqUmVsYXlTZXJ2aWNlKSBSZXBhaXJBZnRlckltcG9ydCgpICgqTGVnYWN5
SW1wb3J0UmVwb3J0LCBlcnJvcikgeworCWRiIDo9IGRhdGFiYXNlLkdldERCKCkKKwlyZXBvcnQg
Oj0gJkxlZ2FjeUltcG9ydFJlcG9ydHtDZXJ0c0NyZWF0ZWQ6IFtdc3RyaW5ne30sIFBvcnRzT3Bl
bmVkOiBbXXN0cmluZ3t9fQorCWNhY2hlIDo9IG1hcFtzdHJpbmddWzJdc3RyaW5ne30KKworCXZh
ciBpbmJvdW5kcyBbXW1vZGVsLkluYm91bmQKKwlpZiBlcnIgOj0gZGIuTW9kZWwoJm1vZGVsLklu
Ym91bmR7fSkuRmluZCgmaW5ib3VuZHMpLkVycm9yOyBlcnIgIT0gbmlsIHsKKwkJcmV0dXJuIG5p
bCwgZXJyCisJfQorCXJlcG9ydC5JbmJvdW5kcyA9IGxlbihpbmJvdW5kcykKKworCWZvciBfLCBp
YiA6PSByYW5nZSBpbmJvdW5kcyB7CisJCXVwZGF0ZXMgOj0gbWFwW3N0cmluZ11hbnl7fQorCisJ
CXZhciBzdHJlYW0gbWFwW3N0cmluZ11hbnkKKwkJaWYganNvbi5Vbm1hcnNoYWwoW11ieXRlKGli
LlN0cmVhbVNldHRpbmdzKSwgJnN0cmVhbSkgPT0gbmlsICYmIHN0cmVhbSAhPSBuaWwgeworCQkJ
dGxzIDo9IGFzTWFwKHN0cmVhbVsidGxzU2V0dGluZ3MiXSkKKwkJCXNuaSwgXyA6PSB0bHNbInNl
cnZlck5hbWUiXS4oc3RyaW5nKQorCQkJY2hhbmdlZCA6PSBmYWxzZQorCQkJY2VydHMsIF8gOj0g
dGxzWyJjZXJ0aWZpY2F0ZXMiXS4oW11hbnkpCisJCQlmb3IgXywgaXRlbSA6PSByYW5nZSBjZXJ0
cyB7CisJCQkJYyA6PSBhc01hcChpdGVtKQorCQkJCWlmIGMgPT0gbmlsIHsKKwkJCQkJY29udGlu
dWUKKwkJCQl9CisJCQkJY2YsIF8gOj0gY1siY2VydGlmaWNhdGVGaWxlIl0uKHN0cmluZykKKwkJ
CQlrZiwgXyA6PSBjWyJrZXlGaWxlIl0uKHN0cmluZykKKwkJCQlpZiBjZiA9PSAiIiB8fCBrZiA9
PSAiIiB8fCAoZmlsZUV4aXN0cyhjZikgJiYgZmlsZUV4aXN0cyhrZikpIHsKKwkJCQkJY29udGlu
dWUKKwkJCQl9CisJCQkJaWYgaW5saW5lLCBfIDo9IGNbImNlcnRpZmljYXRlIl0uKFtdYW55KTsg
bGVuKGlubGluZSkgPiAwICYmIGNbInVzZUZpbGUiXSA9PSBmYWxzZSB7CisJCQkJCWNvbnRpbnVl
CisJCQkJfQorCQkJCWlmIG5jZiwgbmtmLCBvayA6PSByZXBsYWNlbWVudFBhaXIoY2FjaGUsIHJl
cG9ydCwgY2YsIGtmLCBzbmkpOyBvayB7CisJCQkJCWNbImNlcnRpZmljYXRlRmlsZSJdLCBjWyJr
ZXlGaWxlIl0gPSBuY2YsIG5rZgorCQkJCQljaGFuZ2VkID0gdHJ1ZQorCQkJCX0KKwkJCX0KKwkJ
CWlmIGNoYW5nZWQgeworCQkJCWlmIGIsIGVyciA6PSBqc29uLk1hcnNoYWxJbmRlbnQoc3RyZWFt
LCAiIiwgIiAgIik7IGVyciA9PSBuaWwgeworCQkJCQl1cGRhdGVzWyJzdHJlYW1fc2V0dGluZ3Mi
XSA9IHN0cmluZyhiKQorCQkJCX0KKwkJCX0KKwkJfQorCisJCWlmIGliLlByb3RvY29sID09IG1v
ZGVsLlRVSUMgeworCQkJdmFyIHNldHRpbmdzIG1hcFtzdHJpbmddYW55CisJCQlpZiBqc29uLlVu
bWFyc2hhbChbXWJ5dGUoaWIuU2V0dGluZ3MpLCAmc2V0dGluZ3MpID09IG5pbCAmJiBzZXR0aW5n
cyAhPSBuaWwgeworCQkJCXNydiA6PSBhc01hcChzZXR0aW5nc1sic2VydmVyIl0pCisJCQkJaWYg
c3J2ID09IG5pbCB7CisJCQkJCXNydiA9IHNldHRpbmdzCisJCQkJfQorCQkJCWNmLCBfIDo9IHNy
dlsiY2VydGlmaWNhdGUiXS4oc3RyaW5nKQorCQkJCWtmLCBfIDo9IHNydlsicHJpdmF0ZV9rZXki
XS4oc3RyaW5nKQorCQkJCXNuaSwgXyA6PSBzcnZbInNuaSJdLihzdHJpbmcpCisJCQkJaWYgY2Yg
IT0gIiIgJiYga2YgIT0gIiIgJiYgIShmaWxlRXhpc3RzKGNmKSAmJiBmaWxlRXhpc3RzKGtmKSkg
eworCQkJCQlpZiBuY2YsIG5rZiwgb2sgOj0gcmVwbGFjZW1lbnRQYWlyKGNhY2hlLCByZXBvcnQs
IGNmLCBrZiwgc25pKTsgb2sgeworCQkJCQkJc3J2WyJjZXJ0aWZpY2F0ZSJdLCBzcnZbInByaXZh
dGVfa2V5Il0gPSBuY2YsIG5rZgorCQkJCQkJaWYgYiwgZXJyIDo9IGpzb24uTWFyc2hhbEluZGVu
dChzZXR0aW5ncywgIiIsICIgICIpOyBlcnIgPT0gbmlsIHsKKwkJCQkJCQl1cGRhdGVzWyJzZXR0
aW5ncyJdID0gc3RyaW5nKGIpCisJCQkJCQl9CisJCQkJCX0KKwkJCQl9CisJCQl9CisJCX0KKwor
CQlpZiBsZW4odXBkYXRlcykgPiAwIHsKKwkJCWlmIGVyciA6PSBkYi5Nb2RlbCgmbW9kZWwuSW5i
b3VuZHt9KS5XaGVyZSgiaWQgPSA/IiwgaWIuSWQpLlVwZGF0ZXModXBkYXRlcykuRXJyb3I7IGVy
ciAhPSBuaWwgeworCQkJCWxvZ2dlci5XYXJuaW5nZigibGVnYWN5IGltcG9ydDogdXBkYXRpbmcg
aW5ib3VuZCAlZCBmYWlsZWQ6ICV2IiwgaWIuSWQsIGVycikKKwkJCX0KKwkJfQorCQlpZiBpYi5F
bmFibGUgJiYgaWIuTm9kZUlEID09IG5pbCB7CisJCQlyZXBvcnQuUG9ydHNPcGVuZWQgPSBhcHBl
bmQocmVwb3J0LlBvcnRzT3BlbmVkLCBPcGVuRmlyZXdhbGxQb3J0KGliLkxpc3RlbiwgaWIuUG9y
dCwgc3RyaW5nKGliLlByb3RvY29sKSkuLi4pCisJCX0KKwl9CisKKwkvLyBQYW5lbCBhbmQgc3Vi
c2NyaXB0aW9uIGNlcnRpZmljYXRlcyB0aGF0IHBvaW50IGF0IGZpbGVzIHRoaXMgbWFjaGluZSBs
YWNrcy4KKwlmb3IgXywgcGFpciA6PSByYW5nZSBbXVsyXXN0cmluZ3t7IndlYkNlcnRGaWxlIiwg
IndlYktleUZpbGUifSwgeyJzdWJDZXJ0RmlsZSIsICJzdWJLZXlGaWxlIn19IHsKKwkJY2YsIGtm
IDo9IHNldHRpbmdWYWx1ZShwYWlyWzBdKSwgc2V0dGluZ1ZhbHVlKHBhaXJbMV0pCisJCWlmIGNm
ID09ICIiIHx8IGtmID09ICIiIHx8IChmaWxlRXhpc3RzKGNmKSAmJiBmaWxlRXhpc3RzKGtmKSkg
eworCQkJY29udGludWUKKwkJfQorCQljbiA6PSBzZXR0aW5nVmFsdWUoIndlYkRvbWFpbiIpCisJ
CWlmIG5ldC5QYXJzZUlQKGNuKSAhPSBuaWwgeworCQkJY24gPSAiIgorCQl9CisJCWlmIG5jZiwg
bmtmLCBvayA6PSByZXBsYWNlbWVudFBhaXIoY2FjaGUsIHJlcG9ydCwgY2YsIGtmLCBjbik7IG9r
IHsKKwkJCXNldFNldHRpbmdWYWx1ZShwYWlyWzBdLCBuY2YpCisJCQlzZXRTZXR0aW5nVmFsdWUo
cGFpclsxXSwgbmtmKQorCQl9CisJfQorCisJcmVwb3J0LlBhbmVsUG9ydCwgXyA9IHN0cmNvbnYu
QXRvaShzZXR0aW5nVmFsdWUoIndlYlBvcnQiKSkKKwlpZiByZXBvcnQuUGFuZWxQb3J0ID09IDAg
eworCQlyZXBvcnQuUGFuZWxQb3J0ID0gMjA1MworCX0KKwlyZXBvcnQuUGFuZWxQYXRoID0gc2V0
dGluZ1ZhbHVlKCJ3ZWJCYXNlUGF0aCIpCisJaWYgcmVwb3J0LlBhbmVsUGF0aCA9PSAiIiB7CisJ
CXJlcG9ydC5QYW5lbFBhdGggPSAiLyIKKwl9CisJaWYgIXN0cmluZ3MuSGFzUHJlZml4KHJlcG9y
dC5QYW5lbFBhdGgsICIvIikgeworCQlyZXBvcnQuUGFuZWxQYXRoID0gIi8iICsgcmVwb3J0LlBh
bmVsUGF0aAorCX0KKwlpZiAhc3RyaW5ncy5IYXNTdWZmaXgocmVwb3J0LlBhbmVsUGF0aCwgIi8i
KSB7CisJCXJlcG9ydC5QYW5lbFBhdGggKz0gIi8iCisJfQorCXJlcG9ydC5QYW5lbFRMUyA9IHNl
dHRpbmdWYWx1ZSgid2ViQ2VydEZpbGUiKSAhPSAiIiAmJiBmaWxlRXhpc3RzKHNldHRpbmdWYWx1
ZSgid2ViQ2VydEZpbGUiKSkKKwlyZXBvcnQuUG9ydHNPcGVuZWQgPSBhcHBlbmQocmVwb3J0LlBv
cnRzT3BlbmVkLCBPcGVuRmlyZXdhbGxQb3J0KCIiLCByZXBvcnQuUGFuZWxQb3J0LCAidGNwIiku
Li4pCisJaWYgc2V0dGluZ1ZhbHVlKCJzdWJFbmFibGUiKSAhPSAiZmFsc2UiIHsKKwkJaWYgcCwg
ZXJyIDo9IHN0cmNvbnYuQXRvaShzZXR0aW5nVmFsdWUoInN1YlBvcnQiKSk7IGVyciA9PSBuaWwg
eworCQkJcmVwb3J0LlBvcnRzT3BlbmVkID0gYXBwZW5kKHJlcG9ydC5Qb3J0c09wZW5lZCwgT3Bl
bkZpcmV3YWxsUG9ydCgiIiwgcCwgInRjcCIpLi4uKQorCQl9CisJfQorCWxvZ2dlci5JbmZvZigi
bGVnYWN5IGltcG9ydDogJWQgaW5ib3VuZHMsICVkIGNlcnRpZmljYXRlcyBjcmVhdGVkLCAlZCBm
aXJld2FsbCBydWxlcyIsCisJCXJlcG9ydC5JbmJvdW5kcywgbGVuKHJlcG9ydC5DZXJ0c0NyZWF0
ZWQpLCBsZW4ocmVwb3J0LlBvcnRzT3BlbmVkKSkKKwlyZXR1cm4gcmVwb3J0LCBuaWwKK30KZGlm
ZiAtLWdpdCBhL2ludGVybmFsL3dlYi9zZXJ2aWNlL3BhbmVsL3Nwb25zb3IuZ28gYi9pbnRlcm5h
bC93ZWIvc2VydmljZS9wYW5lbC9zcG9uc29yLmdvCmluZGV4IDBkZjFkNDYuLjhlNzk3MjkgMTAw
NjQ0Ci0tLSBhL2ludGVybmFsL3dlYi9zZXJ2aWNlL3BhbmVsL3Nwb25zb3IuZ28KKysrIGIvaW50
ZXJuYWwvd2ViL3NlcnZpY2UvcGFuZWwvc3BvbnNvci5nbwpAQCAtNTksNiArNTksOSBAQCB0eXBl
IHNwb25zb3JMb2dvIHN0cnVjdCB7CiAJcmV0cnlBdCAgICAgdGltZS5UaW1lCiB9CiAKKy8vIHNw
b25zb3JzRGlzYWJsZWQgdHVybnMgb2ZmIHRoZSByZW1vdGUgc3BvbnNvciBhZHMgKHgtdWkta2l0
IGJ1aWxkKS4KK3ZhciBzcG9uc29yc0Rpc2FibGVkID0gdHJ1ZQorCiB2YXIgKAogCXNwb25zb3Jz
VVJMICAgICA9ICJodHRwczovL3Jhdy5naXRodWJ1c2VyY29udGVudC5jb20vTUhTYW5hZWkvc3Bv
bnNvcnMvcmVmcy9oZWFkcy9tYWluLzNYL3Nwb25zb3JzLmpzb24iCiAJc3BvbnNvckxvZ29CYXNl
ID0gImh0dHBzOi8vcmF3LmdpdGh1YnVzZXJjb250ZW50LmNvbS9NSFNhbmFlaS9zcG9uc29ycy9y
ZWZzL2hlYWRzL21haW4vM1gvbG9nb3MvIgpAQCAtODAsNiArODMsMTAgQEAgdmFyICgKIC8vIEdl
dFNwb25zb3JzIHJldHVybnMgdGhlIGN1cnJlbnRseSBhY3RpdmUgc3BvbnNvcnMuIFRoZSByZW1v
dGUgZmlsZSBpcyBjYWNoZWQsIGJ1dCB0aGUKIC8vIHdpbmRvdyBpcyByZS1jaGVja2VkIG9uIGV2
ZXJ5IGNhbGwgc28gYSBzbG90IHN0YXJ0cyBleGFjdGx5IGF0IEZyb20gYW5kIGVuZHMgYXQgVW50
aWwuCiBmdW5jIChzICpQYW5lbFNlcnZpY2UpIEdldFNwb25zb3JzKCkgKCpTcG9uc29yTGlzdCwg
ZXJyb3IpIHsKKwkvLyB4LXVpLWtpdDogc3BvbnNvciBhZHMgYXJlIGRpc2FibGVkOyBub3RoaW5n
IGlzIGZldGNoZWQgb3Igc2hvd24uCisJaWYgc3BvbnNvcnNEaXNhYmxlZCB7CisJCXJldHVybiAm
U3BvbnNvckxpc3R7U3BvbnNvcnM6IFtdU3BvbnNvcnt9fSwgbmlsCisJfQogCXJhdywgZXJyIDo9
IGNhY2hlZFNwb25zb3JzKCkKIAlpZiBlcnIgIT0gbmlsIHsKIAkJcmV0dXJuIG5pbCwgZXJyCkBA
IC0xMTAsNiArMTE3LDkgQEAgZnVuYyBjYWNoZWRTcG9uc29ycygpICgqU3BvbnNvckxpc3QsIGVy
cm9yKSB7CiAKIC8vIEdldFNwb25zb3JMb2dvIHJldHVybnMgdGhlIGltYWdlIGJ5dGVzIGZvciBh
IGxvZ28gb2YgYSBjdXJyZW50bHkgYWN0aXZlIHNwb25zb3IuCiBmdW5jIChzICpQYW5lbFNlcnZp
Y2UpIEdldFNwb25zb3JMb2dvKG5hbWUgc3RyaW5nKSAoW11ieXRlLCBzdHJpbmcsIGVycm9yKSB7
CisJaWYgc3BvbnNvcnNEaXNhYmxlZCB7CisJCXJldHVybiBuaWwsICIiLCBFcnJTcG9uc29yTG9n
b1Vua25vd24KKwl9CiAJLy8gVmFsaWRhdGVkIGhlcmUsIG5vdCBvbmx5IHZpYSBsaXN0IG1lbWJl
cnNoaXAsIHNvIG5hbWUgY2FuIG5ldmVyIGNhcnJ5IGEgcGF0aCBvciBVUkwuCiAJaWYgIXNwb25z
b3JMb2dvUmUuTWF0Y2hTdHJpbmcobmFtZSkgewogCQlyZXR1cm4gbmlsLCAiIiwgRXJyU3BvbnNv
ckxvZ29Vbmtub3duCmRpZmYgLS1naXQgYS9pbnRlcm5hbC93ZWIvc2VydmljZS9wYW5lbC9zcG9u
c29yX2tpdF90ZXN0LmdvIGIvaW50ZXJuYWwvd2ViL3NlcnZpY2UvcGFuZWwvc3BvbnNvcl9raXRf
dGVzdC5nbwpuZXcgZmlsZSBtb2RlIDEwMDY0NAppbmRleCAwMDAwMDAwLi4zOGIzNmRiCi0tLSAv
ZGV2L251bGwKKysrIGIvaW50ZXJuYWwvd2ViL3NlcnZpY2UvcGFuZWwvc3BvbnNvcl9raXRfdGVz
dC5nbwpAQCAtMCwwICsxLDQgQEAKK3BhY2thZ2UgcGFuZWwKKworLy8gVGhlIHVwc3RyZWFtIHNw
b25zb3IgdGVzdHMgZXhlcmNpc2UgdGhlIGZldGNoIHBhdGgsIHdoaWNoIHgtdWkta2l0IGRpc2Fi
bGVzLgorZnVuYyBpbml0KCkgeyBzcG9uc29yc0Rpc2FibGVkID0gZmFsc2UgfQpkaWZmIC0tZ2l0
IGEvaW50ZXJuYWwvd2ViL3NlcnZpY2UvcmVsYXkuZ28gYi9pbnRlcm5hbC93ZWIvc2VydmljZS9y
ZWxheS5nbwpuZXcgZmlsZSBtb2RlIDEwMDY0NAppbmRleCAwMDAwMDAwLi45MDEwNjZiCi0tLSAv
ZGV2L251bGwKKysrIGIvaW50ZXJuYWwvd2ViL3NlcnZpY2UvcmVsYXkuZ28KQEAgLTAsMCArMSwy
NjYgQEAKK3BhY2thZ2Ugc2VydmljZQorCitpbXBvcnQgKAorCSJjb250ZXh0IgorCSJjcnlwdG8v
ZWNkc2EiCisJImNyeXB0by9lbGxpcHRpYyIKKwkiY3J5cHRvL3JhbmQiCisJImNyeXB0by9zaGEy
NTYiCisJImNyeXB0by90bHMiCisJImNyeXB0by94NTA5IgorCSJjcnlwdG8veDUwOS9wa2l4Igor
CSJlbmNvZGluZy9oZXgiCisJImVuY29kaW5nL3BlbSIKKwkiZXJyb3JzIgorCSJmbXQiCisJIm1h
dGgvYmlnIgorCW1yYW5kICJtYXRoL3JhbmQvdjIiCisJIm5ldCIKKwkib3MiCisJIm9zL2V4ZWMi
CisJInBhdGgvZmlsZXBhdGgiCisJInN0cmNvbnYiCisJInN0cmluZ3MiCisJInRpbWUiCisKKwki
Z2l0aHViLmNvbS9taHNhbmFlaS8zeC11aS92My9pbnRlcm5hbC9jb25maWciCisJImdpdGh1Yi5j
b20vbWhzYW5hZWkvM3gtdWkvdjMvaW50ZXJuYWwvbG9nZ2VyIgorCSJnaXRodWIuY29tL21oc2Fu
YWVpLzN4LXVpL3YzL2ludGVybmFsL3V0aWwvbmV0c2FmZSIKKykKKworLy8gUmVsYXlTZXJ2aWNl
IGJhY2tzIHRoZSBvbmUtY2xpY2sgcmVsYXkgYW5kIHByb3RvY29sLXRlbXBsYXRlIHRvb2xzOiBy
ZW1vdGUKKy8vIGNlcnRpZmljYXRlIGNoZWNrcywgc2VsZi1zaWduZWQgY2VydGlmaWNhdGVzLCBm
cmVlIHBvcnRzIGFuZCBmaXJld2FsbCBydWxlcy4KK3R5cGUgUmVsYXlTZXJ2aWNlIHN0cnVjdHt9
CisKKy8vIFBlZXJDZXJ0SW5mbyBkZXNjcmliZXMgdGhlIFRMUyBjZXJ0aWZpY2F0ZSBhIHJlbW90
ZSBzZXJ2ZXIgcHJlc2VudHMgZm9yIGFuIFNOSS4KK3R5cGUgUGVlckNlcnRJbmZvIHN0cnVjdCB7
CisJU2hhMjU2ICAgIHN0cmluZyBganNvbjoic2hhMjU2ImAKKwlTdWJqZWN0ICAgc3RyaW5nIGBq
c29uOiJzdWJqZWN0ImAKKwlJc3N1ZXIgICAgc3RyaW5nIGBqc29uOiJpc3N1ZXIiYAorCUROU05h
bWVzICBzdHJpbmcgYGpzb246ImRuc05hbWVzImAKKwlOb3RBZnRlciAgaW50NjQgIGBqc29uOiJu
b3RBZnRlciJgCisJVmFsaWQgICAgIGJvb2wgICBganNvbjoidmFsaWQiYAorCVZlcmlmeUVyciBz
dHJpbmcgYGpzb246InZlcmlmeUVyciJgCit9CisKKy8vIEZldGNoUGVlckNlcnQgaGFuZHNoYWtl
cyAod2l0aG91dCB2ZXJpZmljYXRpb24pIHdpdGggYWRkcmVzczpwb3J0IHVzaW5nCisvLyBzZXJ2
ZXJOYW1lIGFzIFNOSSwgYW5kIHJlcG9ydHMgdGhlIGxlYWYgaGFzaCBwbHVzIHdoZXRoZXIgdGhl
IGNoYWluIGlzIHRydXN0ZWQKKy8vIGZvciB0aGF0IG5hbWUuIEEgdHJ1c3RlZCBjZXJ0aWZpY2F0
ZSBuZWVkcyBubyBwaW4sIHNvIGl0IHN1cnZpdmVzIHJlbmV3YWxzLgorZnVuYyAocyAqUmVsYXlT
ZXJ2aWNlKSBGZXRjaFBlZXJDZXJ0KGFkZHJlc3Mgc3RyaW5nLCBwb3J0IGludCwgc2VydmVyTmFt
ZSBzdHJpbmcsIGFscG4gW11zdHJpbmcpICgqUGVlckNlcnRJbmZvLCBlcnJvcikgeworCWFkZHJl
c3MgPSBzdHJpbmdzLlRyaW1TcGFjZShhZGRyZXNzKQorCWlmIGFkZHJlc3MgPT0gIiIgfHwgcG9y
dCA8PSAwIHx8IHBvcnQgPiA2NTUzNSB7CisJCXJldHVybiBuaWwsIGVycm9ycy5OZXcoImludmFs
aWQgYWRkcmVzcyBvciBwb3J0IikKKwl9CisJc25pIDo9IHN0cmluZ3MuVHJpbVNwYWNlKHNlcnZl
ck5hbWUpCisJaWYgc25pID09ICIiICYmIG5ldC5QYXJzZUlQKGFkZHJlc3MpID09IG5pbCB7CisJ
CXNuaSA9IGFkZHJlc3MKKwl9CisJdmFyIHByb3RvcyBbXXN0cmluZworCWZvciBfLCBwIDo9IHJh
bmdlIGFscG4geworCQlwID0gc3RyaW5ncy5UcmltU3BhY2UocCkKKwkJaWYgcCAhPSAiIiAmJiBw
ICE9ICJoMyIgeworCQkJcHJvdG9zID0gYXBwZW5kKHByb3RvcywgcCkKKwkJfQorCX0KKwljdHgs
IGNhbmNlbCA6PSBjb250ZXh0LldpdGhUaW1lb3V0KG5ldHNhZmUuQ29udGV4dFdpdGhBbGxvd1By
aXZhdGUoY29udGV4dC5CYWNrZ3JvdW5kKCksIGZhbHNlKSwgMTAqdGltZS5TZWNvbmQpCisJZGVm
ZXIgY2FuY2VsKCkKKwlyYXcsIGVyciA6PSBuZXRzYWZlLlNTUkZHdWFyZGVkRGlhbENvbnRleHQo
Y3R4LCAidGNwIiwgbmV0LkpvaW5Ib3N0UG9ydChhZGRyZXNzLCBzdHJjb252Lkl0b2EocG9ydCkp
KQorCWlmIGVyciAhPSBuaWwgeworCQlyZXR1cm4gbmlsLCBmbXQuRXJyb3JmKCJkaWFsICVzOiVk
IGZhaWxlZDogJXciLCBhZGRyZXNzLCBwb3J0LCBlcnIpCisJfQorCWRlZmVyIHJhdy5DbG9zZSgp
CisJXyA9IHJhdy5TZXREZWFkbGluZSh0aW1lLk5vdygpLkFkZCgxMCAqIHRpbWUuU2Vjb25kKSkK
Kwljb25uIDo9IHRscy5DbGllbnQocmF3LCAmdGxzLkNvbmZpZ3tTZXJ2ZXJOYW1lOiBzbmksIElu
c2VjdXJlU2tpcFZlcmlmeTogdHJ1ZSwgTmV4dFByb3RvczogcHJvdG9zfSkKKwlpZiBlcnIgOj0g
Y29ubi5IYW5kc2hha2VDb250ZXh0KGN0eCk7IGVyciAhPSBuaWwgeworCQlyZXR1cm4gbmlsLCBm
bXQuRXJyb3JmKCJ0bHMgaGFuZHNoYWtlIHdpdGggJXM6JWQgZmFpbGVkOiAldyIsIGFkZHJlc3Ms
IHBvcnQsIGVycikKKwl9CisJY2VydHMgOj0gY29ubi5Db25uZWN0aW9uU3RhdGUoKS5QZWVyQ2Vy
dGlmaWNhdGVzCisJaWYgbGVuKGNlcnRzKSA9PSAwIHsKKwkJcmV0dXJuIG5pbCwgZXJyb3JzLk5l
dygic2VydmVyIHNlbnQgbm8gY2VydGlmaWNhdGUiKQorCX0KKwlsZWFmIDo9IGNlcnRzWzBdCisJ
c3VtIDo9IHNoYTI1Ni5TdW0yNTYobGVhZi5SYXcpCisJaW5mbyA6PSAmUGVlckNlcnRJbmZvewor
CQlTaGEyNTY6ICAgaGV4LkVuY29kZVRvU3RyaW5nKHN1bVs6XSksCisJCVN1YmplY3Q6ICBsZWFm
LlN1YmplY3QuQ29tbW9uTmFtZSwKKwkJSXNzdWVyOiAgIGxlYWYuSXNzdWVyLkNvbW1vbk5hbWUs
CisJCUROU05hbWVzOiBzdHJpbmdzLkpvaW4obGVhZi5ETlNOYW1lcywgIiwiKSwKKwkJTm90QWZ0
ZXI6IGxlYWYuTm90QWZ0ZXIuVW5peE1pbGxpKCksCisJfQorCW9wdHMgOj0geDUwOS5WZXJpZnlP
cHRpb25ze0ROU05hbWU6IHNuaSwgSW50ZXJtZWRpYXRlczogeDUwOS5OZXdDZXJ0UG9vbCgpfQor
CWZvciBfLCBjIDo9IHJhbmdlIGNlcnRzWzE6XSB7CisJCW9wdHMuSW50ZXJtZWRpYXRlcy5BZGRD
ZXJ0KGMpCisJfQorCWlmIF8sIGVyciA6PSBsZWFmLlZlcmlmeShvcHRzKTsgZXJyID09IG5pbCB7
CisJCWluZm8uVmFsaWQgPSB0cnVlCisJfSBlbHNlIHsKKwkJaW5mby5WZXJpZnlFcnIgPSBlcnIu
RXJyb3IoKQorCX0KKwlyZXR1cm4gaW5mbywgbmlsCit9CisKKy8vIFNlbGZTaWduZWRDZXJ0IGlz
IGEgZ2VuZXJhdGVkIGNlcnRpZmljYXRlIGZvciBUTFMgaW5ib3VuZHMgd2l0aG91dCBhIHJlYWwg
ZG9tYWluLgorLy8gQ2VydEZpbGUvS2V5RmlsZSBob2xkIHRoZSBzYW1lIG1hdGVyaWFsIG9uIGRp
c2sgZm9yIGZpbGUtb25seSBjb25zdW1lcnMgKFRVSUMpLgordHlwZSBTZWxmU2lnbmVkQ2VydCBz
dHJ1Y3QgeworCUNlcnQgICAgIHN0cmluZyBganNvbjoiY2VydCJgCisJS2V5ICAgICAgc3RyaW5n
IGBqc29uOiJrZXkiYAorCVNoYTI1NiAgIHN0cmluZyBganNvbjoic2hhMjU2ImAKKwlDZXJ0Rmls
ZSBzdHJpbmcgYGpzb246ImNlcnRGaWxlImAKKwlLZXlGaWxlICBzdHJpbmcgYGpzb246ImtleUZp
bGUiYAorfQorCisvLyBHZW5TZWxmU2lnbmVkQ2VydCBjcmVhdGVzIGEgMTAteWVhciBFQ0RTQSBQ
LTI1NiBjZXJ0aWZpY2F0ZSBmb3Igc2VydmVyTmFtZQorLy8gYW5kIGFsc28gd3JpdGVzIGl0IHVu
ZGVyIDxkYiBmb2xkZXI+L2NlcnRzL3NlbGZzaWduZWQtPGlkPi8uCitmdW5jIChzICpSZWxheVNl
cnZpY2UpIEdlblNlbGZTaWduZWRDZXJ0KHNlcnZlck5hbWUgc3RyaW5nKSAoKlNlbGZTaWduZWRD
ZXJ0LCBlcnJvcikgeworCXNlcnZlck5hbWUgPSBzdHJpbmdzLlRyaW1TcGFjZShzZXJ2ZXJOYW1l
KQorCWlmIHNlcnZlck5hbWUgPT0gIiIgfHwgc3RyaW5ncy5Db250YWluc0FueShzZXJ2ZXJOYW1l
LCAiL1xcIFx0IikgeworCQlyZXR1cm4gbmlsLCBlcnJvcnMuTmV3KCJpbnZhbGlkIHNlcnZlciBu
YW1lIikKKwl9CisJb3V0LCBlcnIgOj0gbmV3U2VsZlNpZ25lZChzZXJ2ZXJOYW1lKQorCWlmIGVy
ciAhPSBuaWwgeworCQlyZXR1cm4gbmlsLCBlcnIKKwl9CisJZGlyIDo9IGZpbGVwYXRoLkpvaW4o
Y29uZmlnLkdldERCRm9sZGVyUGF0aCgpLCAiY2VydHMiLCAic2VsZnNpZ25lZC0iK291dC5TaGEy
NTZbOjEyXSkKKwlvdXQuQ2VydEZpbGUgPSBmaWxlcGF0aC5Kb2luKGRpciwgImZ1bGxjaGFpbi5w
ZW0iKQorCW91dC5LZXlGaWxlID0gZmlsZXBhdGguSm9pbihkaXIsICJwcml2a2V5LnBlbSIpCisJ
aWYgZXJyIDo9IHdyaXRlQ2VydFBhaXIob3V0KTsgZXJyICE9IG5pbCB7CisJCXJldHVybiBuaWws
IGVycgorCX0KKwlyZXR1cm4gb3V0LCBuaWwKK30KKworLy8gd3JpdGVDZXJ0UGFpciBzdG9yZXMg
dGhlIFBFTXMgYXQgb3V0LkNlcnRGaWxlIC8gb3V0LktleUZpbGUgKGtleSAwNjAwKS4KK2Z1bmMg
d3JpdGVDZXJ0UGFpcihvdXQgKlNlbGZTaWduZWRDZXJ0KSBlcnJvciB7CisJZm9yIF8sIGRpciA6
PSByYW5nZSBbXXN0cmluZ3tmaWxlcGF0aC5EaXIob3V0LkNlcnRGaWxlKSwgZmlsZXBhdGguRGly
KG91dC5LZXlGaWxlKX0geworCQlpZiBlcnIgOj0gb3MuTWtkaXJBbGwoZGlyLCAwbzcwMCk7IGVy
ciAhPSBuaWwgeworCQkJcmV0dXJuIGZtdC5FcnJvcmYoImNyZWF0ZSBjZXJ0IGRpcjogJXciLCBl
cnIpCisJCX0KKwl9CisJaWYgZXJyIDo9IG9zLldyaXRlRmlsZShvdXQuQ2VydEZpbGUsIFtdYnl0
ZShvdXQuQ2VydCsiXG4iKSwgMG82NDQpOyBlcnIgIT0gbmlsIHsKKwkJcmV0dXJuIGVycgorCX0K
KwlyZXR1cm4gb3MuV3JpdGVGaWxlKG91dC5LZXlGaWxlLCBbXWJ5dGUob3V0LktleSsiXG4iKSwg
MG82MDApCit9CisKKy8vIG5ld1NlbGZTaWduZWQgYnVpbGRzIHRoZSBjZXJ0aWZpY2F0ZSBpbiBt
ZW1vcnk7IGZpbGUgcGF0aHMgYXJlIGxlZnQgZW1wdHkuCitmdW5jIG5ld1NlbGZTaWduZWQoc2Vy
dmVyTmFtZSBzdHJpbmcpICgqU2VsZlNpZ25lZENlcnQsIGVycm9yKSB7CisJcHJpdiwgZXJyIDo9
IGVjZHNhLkdlbmVyYXRlS2V5KGVsbGlwdGljLlAyNTYoKSwgcmFuZC5SZWFkZXIpCisJaWYgZXJy
ICE9IG5pbCB7CisJCXJldHVybiBuaWwsIGVycgorCX0KKwlzZXJpYWwsIGVyciA6PSByYW5kLklu
dChyYW5kLlJlYWRlciwgbmV3KGJpZy5JbnQpLkxzaChiaWcuTmV3SW50KDEpLCAxMjApKQorCWlm
IGVyciAhPSBuaWwgeworCQlyZXR1cm4gbmlsLCBlcnIKKwl9CisJbm93IDo9IHRpbWUuTm93KCkK
Kwl0bXBsIDo9ICZ4NTA5LkNlcnRpZmljYXRleworCQlTZXJpYWxOdW1iZXI6ICAgICAgICAgIHNl
cmlhbCwKKwkJU3ViamVjdDogICAgICAgICAgICAgICBwa2l4Lk5hbWV7Q29tbW9uTmFtZTogc2Vy
dmVyTmFtZX0sCisJCU5vdEJlZm9yZTogICAgICAgICAgICAgbm93LkFkZCgtMjQgKiB0aW1lLkhv
dXIpLAorCQlOb3RBZnRlcjogICAgICAgICAgICAgIG5vdy5BZGREYXRlKDEwLCAwLCAwKSwKKwkJ
S2V5VXNhZ2U6ICAgICAgICAgICAgICB4NTA5LktleVVzYWdlRGlnaXRhbFNpZ25hdHVyZSwKKwkJ
RXh0S2V5VXNhZ2U6ICAgICAgICAgICBbXXg1MDkuRXh0S2V5VXNhZ2V7eDUwOS5FeHRLZXlVc2Fn
ZVNlcnZlckF1dGh9LAorCQlCYXNpY0NvbnN0cmFpbnRzVmFsaWQ6IHRydWUsCisJfQorCWlmIGlw
IDo9IG5ldC5QYXJzZUlQKHNlcnZlck5hbWUpOyBpcCAhPSBuaWwgeworCQl0bXBsLklQQWRkcmVz
c2VzID0gW11uZXQuSVB7aXB9CisJfSBlbHNlIHsKKwkJdG1wbC5ETlNOYW1lcyA9IFtdc3RyaW5n
e3NlcnZlck5hbWV9CisJfQorCWRlciwgZXJyIDo9IHg1MDkuQ3JlYXRlQ2VydGlmaWNhdGUocmFu
ZC5SZWFkZXIsIHRtcGwsIHRtcGwsICZwcml2LlB1YmxpY0tleSwgcHJpdikKKwlpZiBlcnIgIT0g
bmlsIHsKKwkJcmV0dXJuIG5pbCwgZXJyCisJfQorCWtleURlciwgZXJyIDo9IHg1MDkuTWFyc2hh
bEVDUHJpdmF0ZUtleShwcml2KQorCWlmIGVyciAhPSBuaWwgeworCQlyZXR1cm4gbmlsLCBlcnIK
Kwl9CisJc3VtIDo9IHNoYTI1Ni5TdW0yNTYoZGVyKQorCXJldHVybiAmU2VsZlNpZ25lZENlcnR7
CisJCUNlcnQ6ICAgc3RyaW5ncy5UcmltU3BhY2Uoc3RyaW5nKHBlbS5FbmNvZGVUb01lbW9yeSgm
cGVtLkJsb2Nre1R5cGU6ICJDRVJUSUZJQ0FURSIsIEJ5dGVzOiBkZXJ9KSkpLAorCQlLZXk6ICAg
IHN0cmluZ3MuVHJpbVNwYWNlKHN0cmluZyhwZW0uRW5jb2RlVG9NZW1vcnkoJnBlbS5CbG9ja3tU
eXBlOiAiRUMgUFJJVkFURSBLRVkiLCBCeXRlczoga2V5RGVyfSkpKSwKKwkJU2hhMjU2OiBoZXgu
RW5jb2RlVG9TdHJpbmcoc3VtWzpdKSwKKwl9LCBuaWwKK30KKworLy8gRnJlZVBvcnRzIHJldHVy
bnMgdXAgdG8gbiByYW5kb20gcG9ydHMgaW4gWzIwMDAwLCA2MDAwMF0gdGhhdCBhcmUgZnJlZSBm
b3IKKy8vIGJvdGggVENQIGFuZCBVRFAgcmlnaHQgbm93IGFuZCBub3QgbGlzdGVkIGluIGV4Y2x1
ZGUuCitmdW5jIChzICpSZWxheVNlcnZpY2UpIEZyZWVQb3J0cyhuIGludCwgZXhjbHVkZSBtYXBb
aW50XWJvb2wpIFtdaW50IHsKKwlpZiBuIDwgMSB7CisJCW4gPSAxCisJfQorCWlmIG4gPiAxMCB7
CisJCW4gPSAxMAorCX0KKwlwb3J0cyA6PSBtYWtlKFtdaW50LCAwLCBuKQorCXRyaWVkIDo9IG1h
cFtpbnRdYm9vbHt9CisJZm9yIGF0dGVtcHRzIDo9IDA7IGxlbihwb3J0cykgPCBuICYmIGF0dGVt
cHRzIDwgNTAwOyBhdHRlbXB0cysrIHsKKwkJcCA6PSAyMDAwMCArIG1yYW5kLkludE4oNDAwMDEp
CisJCWlmIHRyaWVkW3BdIHx8IGV4Y2x1ZGVbcF0geworCQkJY29udGludWUKKwkJfQorCQl0cmll
ZFtwXSA9IHRydWUKKwkJbCwgZXJyIDo9IG5ldC5MaXN0ZW4oInRjcCIsICI6IitzdHJjb252Lkl0
b2EocCkpCisJCWlmIGVyciAhPSBuaWwgeworCQkJY29udGludWUKKwkJfQorCQlsLkNsb3NlKCkK
KwkJdSwgZXJyIDo9IG5ldC5MaXN0ZW5QYWNrZXQoInVkcCIsICI6IitzdHJjb252Lkl0b2EocCkp
CisJCWlmIGVyciAhPSBuaWwgeworCQkJY29udGludWUKKwkJfQorCQl1LkNsb3NlKCkKKwkJcG9y
dHMgPSBhcHBlbmQocG9ydHMsIHApCisJfQorCXJldHVybiBwb3J0cworfQorCisvLyBPcGVuRmly
ZXdhbGxQb3J0IGFsbG93cyBhbiBpbmJvdW5kIHBvcnQgaW4gdGhlIGhvc3QgZmlyZXdhbGwgKHVm
dywgd2hpY2ggdGhlCisvLyBCVC9hYVBhbmVsIGZpcmV3YWxsIGRyaXZlcyBvbiBEZWJpYW4vVWJ1
bnR1LCBvciBmaXJld2FsbGQpLiBCZXN0IGVmZm9ydDogaXQKKy8vIGRvZXMgbm90aGluZyB3aXRo
b3V0IGFuIGFjdGl2ZSBmaXJld2FsbCBvciBmb3IgbG9vcGJhY2stb25seSBpbmJvdW5kcy4KKy8v
IFVEUC1iYXNlZCBwcm90b2NvbHMgKEh5c3RlcmlhMiwgVFVJQywgV2lyZUd1YXJkLi4uKSBhbHNv
IGdldCB0aGUgVURQIHJ1bGUuCitmdW5jIE9wZW5GaXJld2FsbFBvcnQobGlzdGVuIHN0cmluZywg
cG9ydCBpbnQsIHByb3RvY29sIHN0cmluZykgW11zdHJpbmcgeworCXZhciBvcGVuZWQgW11zdHJp
bmcKKwlpZiBwb3J0IDw9IDAgfHwgcG9ydCA+IDY1NTM1IHsKKwkJcmV0dXJuIG5pbAorCX0KKwlp
ZiBpcCA6PSBuZXQuUGFyc2VJUChzdHJpbmdzLlRyaW1TcGFjZShsaXN0ZW4pKTsgaXAgIT0gbmls
ICYmIGlwLklzTG9vcGJhY2soKSB7CisJCXJldHVybiBuaWwKKwl9CisJcHJvdG9zIDo9IFtdc3Ry
aW5neyJ0Y3AifQorCXN3aXRjaCBzdHJpbmdzLlRvTG93ZXIocHJvdG9jb2wpIHsKKwljYXNlICJo
eXN0ZXJpYSIsICJ0dWljIiwgIndpcmVndWFyZCIsICJhbW5lemlhd2ciLCAibWFzcXVlIjoKKwkJ
cHJvdG9zID0gW11zdHJpbmd7InVkcCJ9CisJY2FzZSAic2hhZG93c29ja3MiLCAibWl4ZWQiLCAi
dHVubmVsIjoKKwkJcHJvdG9zID0gW11zdHJpbmd7InRjcCIsICJ1ZHAifQorCX0KKwlwIDo9IHN0
cmNvbnYuSXRvYShwb3J0KQorCWlmIHVmdywgZXJyIDo9IGV4ZWMuTG9va1BhdGgoInVmdyIpOyBl
cnIgPT0gbmlsIHsKKwkJaWYgb3V0LCBlcnIgOj0gZXhlYy5Db21tYW5kKHVmdywgInN0YXR1cyIp
Lk91dHB1dCgpOyBlcnIgPT0gbmlsICYmIHN0cmluZ3MuQ29udGFpbnMoc3RyaW5nKG91dCksICJT
dGF0dXM6IGFjdGl2ZSIpIHsKKwkJCWZvciBfLCBwcm90byA6PSByYW5nZSBwcm90b3MgeworCQkJ
CWlmIG91dCwgZXJyIDo9IGV4ZWMuQ29tbWFuZCh1ZncsICJhbGxvdyIsIHArIi8iK3Byb3RvKS5D
b21iaW5lZE91dHB1dCgpOyBlcnIgIT0gbmlsIHsKKwkJCQkJbG9nZ2VyLldhcm5pbmdmKCJmaXJl
d2FsbDogdWZ3IGFsbG93ICVzLyVzIGZhaWxlZDogJXYgJXMiLCBwLCBwcm90bywgZXJyLCBzdHJp
bmdzLlRyaW1TcGFjZShzdHJpbmcob3V0KSkpCisJCQkJfSBlbHNlIHsKKwkJCQkJb3BlbmVkID0g
YXBwZW5kKG9wZW5lZCwgcCsiLyIrcHJvdG8pCisJCQkJCWxvZ2dlci5JbmZvZigiZmlyZXdhbGw6
IHVmdyBhbGxvd2VkICVzLyVzIiwgcCwgcHJvdG8pCisJCQkJfQorCQkJfQorCQl9CisJfQorCWlm
IGZ3LCBlcnIgOj0gZXhlYy5Mb29rUGF0aCgiZmlyZXdhbGwtY21kIik7IGVyciA9PSBuaWwgJiYg
ZXhlYy5Db21tYW5kKGZ3LCAiLS1zdGF0ZSIpLlJ1bigpID09IG5pbCB7CisJCWNoYW5nZWQgOj0g
ZmFsc2UKKwkJZm9yIF8sIHByb3RvIDo9IHJhbmdlIHByb3RvcyB7CisJCQlpZiBvdXQsIGVyciA6
PSBleGVjLkNvbW1hbmQoZncsICItLXBlcm1hbmVudCIsICItLWFkZC1wb3J0PSIrcCsiLyIrcHJv
dG8pLkNvbWJpbmVkT3V0cHV0KCk7IGVyciAhPSBuaWwgeworCQkJCWxvZ2dlci5XYXJuaW5nZigi
ZmlyZXdhbGw6IGZpcmV3YWxsZCBhZGQtcG9ydCAlcy8lcyBmYWlsZWQ6ICV2ICVzIiwgcCwgcHJv
dG8sIGVyciwgc3RyaW5ncy5UcmltU3BhY2Uoc3RyaW5nKG91dCkpKQorCQkJfSBlbHNlIHsKKwkJ
CQljaGFuZ2VkID0gdHJ1ZQorCQkJCW9wZW5lZCA9IGFwcGVuZChvcGVuZWQsIHArIi8iK3Byb3Rv
KQorCQkJCWxvZ2dlci5JbmZvZigiZmlyZXdhbGw6IGZpcmV3YWxsZCBhbGxvd2VkICVzLyVzIiwg
cCwgcHJvdG8pCisJCQl9CisJCX0KKwkJaWYgY2hhbmdlZCB7CisJCQlfID0gZXhlYy5Db21tYW5k
KGZ3LCAiLS1yZWxvYWQiKS5SdW4oKQorCQl9CisJfQorCXJldHVybiBvcGVuZWQKK30KZGlmZiAt
LWdpdCBhL2ludGVybmFsL3dlYi90cmFuc2xhdGlvbi9lbi1VUy5qc29uIGIvaW50ZXJuYWwvd2Vi
L3RyYW5zbGF0aW9uL2VuLVVTLmpzb24KaW5kZXggMzhhM2M2Ny4uODlmMWI0NyAxMDA2NDQKLS0t
IGEvaW50ZXJuYWwvd2ViL3RyYW5zbGF0aW9uL2VuLVVTLmpzb24KKysrIGIvaW50ZXJuYWwvd2Vi
L3RyYW5zbGF0aW9uL2VuLVVTLmpzb24KQEAgLTI5Miw3ICsyOTIsMzggQEAKICAgICAgICJpbXBv
cnRLZWVwSG9zdFNldHRpbmdzIjogIktlZXAgdGhpcyBtYWNoaW5lJ3Mgc2V0dGluZ3MiLAogICAg
ICAgImltcG9ydEtlZXBIb3N0U2V0dGluZ3NEZXNjIjogIktlZXBzIHRoaXMgcGFuZWwncyBsaXN0
ZW4gYWRkcmVzc2VzLCBwb3J0cywgYmFzZSBwYXRoLCBjZXJ0aWZpY2F0ZXMgYW5kIG5vZGUgaWRl
bnRpdHkgaW5zdGVhZCBvZiB0YWtpbmcgdGhlbSBmcm9tIHRoZSB1cGxvYWRlZCBmaWxlLiIsCiAg
ICAgICAibG9nTGluZXMiOiAiTnVtYmVyIG9mIGxpbmVzIiwKLSAgICAgICJ0aW1lUmFuZ2UiOiAi
VGltZSByYW5nZSIKKyAgICAgICJ0aW1lUmFuZ2UiOiAiVGltZSByYW5nZSIsCisgICAgICAibGVn
YWN5SW1wb3J0IjogIkltcG9ydCBmcm9tIG9sZGVyIHBhbmVsICgyLngpIiwKKyAgICAgICJsZWdh
Y3lJbXBvcnREZXNjIjogIlVwbG9hZCB4LXVpLmRiIGZyb20gYW4gb2xkZXIgM3gtdWkveC11aSBw
YW5lbC4gRGF0YSBpcyBtaWdyYXRlZCwgdGhlIG9sZCBwYW5lbCBwb3J0LCBwYXRoIGFuZCBsb2dp
bnMgYXJlIHVzZWQsIG1pc3NpbmcgY2VydGlmaWNhdGUgZmlsZXMgYXJlIHJlY3JlYXRlZCAobmFt
ZWQgYWZ0ZXIgZWFjaCBub2RlJ3MgU05JKSBhbmQgYWxsIG5vZGUgcG9ydHMgYXJlIG9wZW5lZC4g
QWZ0ZXJ3YXJkcyB5b3UgYXJlIHRha2VuIHRvIHRoZSBvbGQgcGFuZWwgYWRkcmVzcy4iLAorICAg
ICAgImxlZ2FjeUltcG9ydERvbmUiOiAiSW1wb3J0ZWQge2luYm91bmRzfSBpbmJvdW5kcywgcmVj
cmVhdGVkIHtjZXJ0c30gY2VydGlmaWNhdGVzLCBvcGVuZWQge3BvcnRzfSBwb3J0cy4gUmVzdGFy
dGluZywgdGhlbiBvcGVuaW5nIHt1cmx9IOKApiIsCisgICAgICAia2l0RG9tYWluIjogeworICAg
ICAgICAidGl0bGUiOiAiUGFuZWwgZG9tYWluIC8gY2VydGlmaWNhdGUiLAorICAgICAgICAiY3Vy
cmVudCI6ICJDdXJyZW50IGRvbWFpbiIsCisgICAgICAgICJub25lIjogIk5vdCBzZXQiLAorICAg
ICAgICAiY2VydCI6ICJDZXJ0aWZpY2F0ZSIsCisgICAgICAgICJjZXJ0VHJ1c3RlZCI6ICJUcnVz
dGVkICh7aXNzdWVyfSkiLAorICAgICAgICAiY2VydFNlbGYiOiAiU2VsZi1zaWduZWQiLAorICAg
ICAgICAiY2VydE1pc3NpbmciOiAiTm9uZSIsCisgICAgICAgICJleHBpcmVzIjogImV4cGlyZXMg
e2RhdGV9IiwKKyAgICAgICAgInNlcnZlcklwIjogIlNlcnZlciBJUCIsCisgICAgICAgICJ1bmF2
YWlsYWJsZSI6ICJUaGUgeC11aS1raXQgZG9tYWluIHNlcnZpY2UgaXMgbm90IGluc3RhbGxlZC4g
UnVuIG9uY2Ugb24gdGhlIHNlcnZlcjogeC11aS1raXQgZW5hYmxlLXdlYi1kb21haW4iLAorICAg
ICAgICAibmV3RG9tYWluIjogIk5ldyBkb21haW4iLAorICAgICAgICAicGxhY2Vob2xkZXIiOiAi
ZS5nLiBwYW5lbC5leGFtcGxlLmNvbSIsCisgICAgICAgICJjaGVjayI6ICJDaGVjayBETlMiLAor
ICAgICAgICAibWF0Y2giOiAie2RvbWFpbn0gcG9pbnRzIHRvIHRoaXMgc2VydmVyICh7aXB9KS4g
UmVhZHkgdG8gaXNzdWUgYSBjZXJ0aWZpY2F0ZS4iLAorICAgICAgICAibWlzbWF0Y2giOiAie2Rv
bWFpbn0gcG9pbnRzIHRvIHtyZXNvbHZlZH0sIG5vdCB0aGlzIHNlcnZlciAoe2lwfSkuIEFkZCBh
biBBIHJlY29yZCB3aXRoIHZhbHVlIHtpcH0gYW5kIGNoZWNrIGFnYWluIGluIGEgZmV3IG1pbnV0
ZXMuIiwKKyAgICAgICAgInVucmVzb2x2ZWQiOiAie2RvbWFpbn0gZG9lcyBub3QgcmVzb2x2ZSB5
ZXQuIEFkZCBhbiBBIHJlY29yZCB3aXRoIHZhbHVlIHtpcH0gYW5kIGNoZWNrIGFnYWluIGluIGEg
ZmV3IG1pbnV0ZXMuIiwKKyAgICAgICAgImFwcGx5IjogIklzc3VlIGNlcnRpZmljYXRlIGFuZCBz
d2l0Y2giLAorICAgICAgICAiYXBwbHlIaW50IjogIklzc3VlcyBhIExldCdzIEVuY3J5cHQgY2Vy
dGlmaWNhdGUgKGF1dG8tcmVuZXdlZCkgZm9yIHRoZSBuZXcgZG9tYWluLCB0aGVuIHJlc3RhcnRz
IHRoZSBwYW5lbCAofjEwIHMpLiBQb3J0IDgwIG11c3QgYmUgb3BlbiBpbiB0aGUgcHJvdmlkZXIg
ZmlyZXdhbGwuIiwKKyAgICAgICAgInF1ZXVlZCI6ICJTdWJtaXR0ZWQsIHdhaXRpbmcgZm9yIHRo
ZSBzZXJ2ZXLigKYiLAorICAgICAgICAicnVubmluZyI6ICJJc3N1aW5nIGEgY2VydGlmaWNhdGUg
Zm9yIHtkb21haW59ICgzMCBzIOKAkyAyIG1pbinigKYiLAorICAgICAgICAib2siOiAiU3dpdGNo
ZWQgdG8ge2RvbWFpbn0uIE5ldyBwYW5lbCBhZGRyZXNzOiIsCisgICAgICAgICJmYWlsIjogIkZh
aWxlZDoge21zZ30iLAorICAgICAgICAibG9nIjogIkxvZyIsCisgICAgICAgICJvcGVuIjogIk9w
ZW4gbmV3IGFkZHJlc3MiLAorICAgICAgICAibm90ZSI6ICJOb2RlcyB0aGF0IHVzZSB0aGlzIGNl
cnRpZmljYXRlIHN3aXRjaCB0byB0aGUgbmV3IG9uZSB0b287IGNsaWVudHMgdGhhdCBza2lwIGNl
cnRpZmljYXRlIHZlcmlmaWNhdGlvbiBrZWVwIHdvcmtpbmcuIFVwZGF0ZSB0aGUgc2VydmVyIGFk
ZHJlc3MgaW4gY2xpZW50cyB0byB0aGUgbmV3IGRvbWFpbiB5b3Vyc2VsZi4iCisgICAgICB9LAor
ICAgICAgImtpdERvbWFpbkJ0biI6ICJEb21haW4iCiAgICAgfSwKICAgICAiaW5ib3VuZHMiOiB7
CiAgICAgICAidG90YWxEb3duVXAiOiAiVG90YWwgU2VudC9SZWNlaXZlZCIsCkBAIC03ODUsNyAr
ODE2LDI3IEBACiAgICAgICAgICJwZWVyTnVtYmVyIjogIlBlZXIge259IiwKICAgICAgICAgInBl
ZXJOdW1iZXJDb25maWciOiAiUGVlciB7bn0gY29uZmlnIgogICAgICAgfSwKLSAgICAgICJzbmlm
ZmluZ0Rlc3RPdmVycmlkZSI6ICJEZXN0aW5hdGlvbiBvdmVycmlkZSIKKyAgICAgICJzbmlmZmlu
Z0Rlc3RPdmVycmlkZSI6ICJEZXN0aW5hdGlvbiBvdmVycmlkZSIsCisgICAgICAidHBsIjogewor
ICAgICAgICAidGl0bGUiOiAiUHJvdG9jb2wgVGVtcGxhdGVzIiwKKyAgICAgICAgInRlbXBsYXRl
IjogIlRlbXBsYXRlIiwKKyAgICAgICAgImFsbCI6ICJBbGwgcHJvdG9jb2xzIiwKKyAgICAgICAg
InNlbGZTaWduZWQiOiAic2VsZi1zaWduZWQiLAorICAgICAgICAidW5zdXBwb3J0ZWQiOiAibm90
IHN1cHBvcnRlZCBieSB0aGlzIHBhbmVsIiwKKyAgICAgICAgInJlbWFyayI6ICJSZW1hcmsgcHJl
Zml4IiwKKyAgICAgICAgInJhbmRvbVBvcnQiOiAiUGljayBuZXcgZnJlZSBwb3J0cyIsCisgICAg
ICAgICJwb3J0VXNlZCI6ICJQb3J0IGFscmVhZHkgaW4gdXNlIiwKKyAgICAgICAgInJlYWxpdHlU
YXJnZXQiOiAiUmVhbGl0eSB0YXJnZXQiLAorICAgICAgICAic2NhbiI6ICJTY2FuIiwKKyAgICAg
ICAgInNjYW5CZXN0IjogIkJlc3QgcmVhY2hhYmxlIHRhcmdldCIsCisgICAgICAgICJzY2FuRmFp
bGVkIjogIk5vIHJlYWNoYWJsZSBSZWFsaXR5IHRhcmdldCBmb3VuZCBhdXRvbWF0aWNhbGx5OyBl
bnRlciBvbmUgYXMgaG9zdDo0NDMuIiwKKyAgICAgICAgImNlcnRTbmkiOiAiQ2VydGlmaWNhdGUg
ZG9tYWluIChTTkkpIiwKKyAgICAgICAgImFueXRsc0hpbnQiOiAiQW55VExTIGlzIGEgc2luZy1i
b3ggcHJvdG9jb2w7IHRoaXMgcGFuZWwncyBjb3JlcyBjYW5ub3Qgc2VydmUgaXQgYXMgYW4gaW5i
b3VuZC4iLAorICAgICAgICAiZmlyZXdhbGwiOiAiUG9ydHMgYXJlIG9wZW5lZCBpbiB1ZncvZmly
ZXdhbGxkIGF1dG9tYXRpY2FsbHkuIEFsc28gYWxsb3cgdGhlbSBpbiB0aGUgY2xvdWQgc2VjdXJp
dHkgZ3JvdXA6IiwKKyAgICAgICAgInNlbGZTaWduZWRIaW50IjogIlNlbGYtc2lnbmVkIGNlcnRp
ZmljYXRlczogVHJvamFuL0h5c3RlcmlhMiBsaW5rcyBjYXJyeSB0aGUgY2VydGlmaWNhdGUgZmlu
Z2VycHJpbnQgKHBjcy9waW5TSEEyNTYpIGZvciBjdXJyZW50IGNsaWVudHM7IFRVSUMgbGlua3Mg
c2tpcCB2ZXJpZmljYXRpb24uIE9sZGVyIGNsaWVudHMgbWF5IG5lZWQgY2VydGlmaWNhdGUgdmVy
aWZpY2F0aW9uIHR1cm5lZCBvZmYgbWFudWFsbHkuIiwKKyAgICAgICAgImNyZWF0ZSI6ICJDcmVh
dGUiLAorICAgICAgICAiZG9uZSI6ICJJbmJvdW5kcyBjcmVhdGVkOiB7Y291bnR9IgorICAgICAg
fQogICAgIH0sCiAgICAgImNsaWVudHMiOiB7CiAgICAgICAidGFiQmFzaWNzIjogIkJhc2ljcyIs
CkBAIC0yNDkyLDcgKzI1NDMsMzIgQEAKICAgICAgICJkZWZhdWx0T3V0Ym91bmREZXNjIjogIlRy
YWZmaWMgdGhhdCBkb2VzIG5vdCBtYXRjaCBhbnkgcm91dGluZyBydWxlIHVzZXMgdGhpcyBvdXRi
b3VuZCAoWHJheSB1c2VzIHRoZSBmaXJzdCBvdXRib3VuZCBpbiB0aGUgbGlzdCkuIiwKICAgICAg
ICJyb3V0aW5nU2NyaXB0IjogIlJvdXRpbmcgU2NyaXB0IiwKICAgICAgICJyb3V0aW5nU2NyaXB0
RGVzYyI6ICJQYXRoIHRvIGEgLmx1YSBmaWxlIGRlZmluaW5nIEhhbmRsZVJvdXRlLCBhYnNvbHV0
ZSBvciByZWxhdGl2ZSB0byB0aGUgWHJheSBiaW4gZm9sZGVyLiBUaGUgc2NyaXB0IHRoZW4gcGlj
a3MgZXZlcnkgcm91dGUgYW5kIFhyYXkgaWdub3JlcyBhbGwgcm91dGluZyBydWxlcywgdGhlIHBh
bmVsJ3MgYXBpIHJ1bGUgaW5jbHVkZWQ6IHNlbmQgdGhlIGFwaSBpbmJvdW5kIHRvIHRoZSBhcGkg
b3V0Ym91bmQgb3IgdHJhZmZpYyBzdGF0cyBhbmQgbGl2ZSBjbGllbnQgY2hhbmdlcyBzdG9wLiBY
cmF5IHdpbGwgbm90IHN0YXJ0IGlmIHRoZSBmaWxlIGlzIG1pc3Npbmcgb3IgaW52YWxpZC4iLAot
ICAgICAgInJvdXRpbmdTY3JpcHRBY3RpdmUiOiAiQSByb3V0aW5nIHNjcmlwdCBpcyBzZXQgdW5k
ZXIge3NlY3Rpb259LCBzbyBYcmF5IGlnbm9yZXMgdGhlc2UgcnVsZXMuIgorICAgICAgInJvdXRp
bmdTY3JpcHRBY3RpdmUiOiAiQSByb3V0aW5nIHNjcmlwdCBpcyBzZXQgdW5kZXIge3NlY3Rpb259
LCBzbyBYcmF5IGlnbm9yZXMgdGhlc2UgcnVsZXMuIiwKKyAgICAgICJyZWxheSI6IHsKKyAgICAg
ICAgInRpdGxlIjogIk9uZS1jbGljayBSZWxheSIsCisgICAgICAgICJhZGQiOiAiQWRkIFJlbGF5
IiwKKyAgICAgICAgImRlc2MiOiAiUGFzdGUgdGhlIGxhbmRpbmcgbm9kZSdzIHNoYXJlIGxpbmsg
YW5kIGNob29zZSB3aGljaCBpbmJvdW5kcyBvbiB0aGlzIHNlcnZlciBmb3J3YXJkIHRvIGl0LiBB
biBvdXRib3VuZCBhbmQgYSByb3V0aW5nIHJ1bGUgYXJlIGNyZWF0ZWQsIHNhdmVkLCBhbmQgWHJh
eSByZXN0YXJ0cy4iLAorICAgICAgICAibGluayI6ICJMYW5kaW5nIGxpbmsiLAorICAgICAgICAi
YmFkTGluayI6ICJVbnJlY29nbml6ZWQgbGluayIsCisgICAgICAgICJjZXJ0IjogIkNlcnRpZmlj
YXRlIiwKKyAgICAgICAgImluc2VjdXJlSGludCI6ICJUaGlzIGxpbmsgc2tpcHMgY2VydGlmaWNh
dGUgdmVyaWZpY2F0aW9uIChhbGxvd0luc2VjdXJlKSwgd2hpY2ggWHJheSBubyBsb25nZXIgc3Vw
cG9ydHMuIFRoZSBjZXJ0aWZpY2F0ZSB3YXMgY2hlY2tlZDogYSB0cnVzdGVkIG9uZSBpcyB2ZXJp
ZmllZCBub3JtYWxseSwgb3RoZXJ3aXNlIGl0cyBTSEEyNTYgZmluZ2VycHJpbnQgaXMgcGlubmVk
LiIsCisgICAgICAgICJpbnNlY3VyZVVkcEhpbnQiOiAiVGhpcyBVRFAgbGluayBza2lwcyBjZXJ0
aWZpY2F0ZSB2ZXJpZmljYXRpb24sIHdoaWNoIFhyYXkgbm8gbG9uZ2VyIHN1cHBvcnRzLCBhbmQg
aXRzIGNlcnRpZmljYXRlIGNhbm5vdCBiZSBmZXRjaGVkIG92ZXIgVENQLiBQYXN0ZSB0aGUgc2Vy
dmVyIGNlcnRpZmljYXRlJ3MgU0hBMjU2IGZpbmdlcnByaW50IGJlbG93LiIsCisgICAgICAgICJm
ZXRjaENlcnQiOiAiQ2hlY2sgY2VydGlmaWNhdGUiLAorICAgICAgICAiY2VydFZhbGlkIjogIlRy
dXN0ZWQgY2VydGlmaWNhdGUiLAorICAgICAgICAiY2VydFBpbm5lZCI6ICJGaW5nZXJwcmludCBw
aW5uZWQiLAorICAgICAgICAiY2VydEV4cGlyZSI6ICJleHBpcmVzIiwKKyAgICAgICAgInBpblBs
YWNlaG9sZGVyIjogIkNlcnRpZmljYXRlIFNIQTI1NiBmaW5nZXJwcmludCAoZW1wdHkgPSBub3Jt
YWwgdmVyaWZpY2F0aW9uKSIsCisgICAgICAgICJkdXBUYWciOiAiVGhpcyB0YWcgYWxyZWFkeSBl
eGlzdHMiLAorICAgICAgICAiaW5ib3VuZHMiOiAiUmVsYXkgaW5ib3VuZHMiLAorICAgICAgICAi
aW5ib3VuZHNIaW50IjogIkluYm91bmRzIHRoYXQgZm9yd2FyZCB0byB0aGUgbGFuZGluZyBub2Rl
IiwKKyAgICAgICAgInJlcGxhY2VIaW50IjogIk1vdmVkIGZyb206IiwKKyAgICAgICAgInRlc3Qi
OiAiVGVzdCIsCisgICAgICAgICJ0ZXN0Tm93IjogIlRlc3Qgbm93IiwKKyAgICAgICAgImZhaWwi
OiAiRmFpbGVkIiwKKyAgICAgICAgImNvbmZpZ1JlamVjdGVkIjogIlhyYXkgcmVqZWN0cyB0aGlz
IG91dGJvdW5kLCBzbyBub3RoaW5nIHdhcyBzYXZlZCAoc2F2aW5nIGl0IHdvdWxkIHN0b3AgWHJh
eSkuIFNlZSB0aGUgZXJyb3IgYmVsb3cuIiwKKyAgICAgICAgImFkZGVkQnV0RmFpbGVkIjogIlJl
bGF5IGFkZGVkLCBidXQgdGhlIGxhbmRpbmcgbm9kZSBpcyBub3QgcmVhY2hhYmxlIHlldC4gQ2hl
Y2sgdGhlIHRlc3QgcmVzdWx0LiIsCisgICAgICAgICJhZGRlZCI6ICJSZWxheSBhZGRlZCIKKyAg
ICAgIH0KICAgICB9LAogICAgICJzcG9uc29ycyI6IHsKICAgICAgICJ0aXRsZSI6ICJTcG9uc29y
cyIsCmRpZmYgLS1naXQgYS9pbnRlcm5hbC93ZWIvdHJhbnNsYXRpb24vemgtQ04uanNvbiBiL2lu
dGVybmFsL3dlYi90cmFuc2xhdGlvbi96aC1DTi5qc29uCmluZGV4IDBlZjYwMjguLjRhYTg5ZmIg
MTAwNjQ0Ci0tLSBhL2ludGVybmFsL3dlYi90cmFuc2xhdGlvbi96aC1DTi5qc29uCisrKyBiL2lu
dGVybmFsL3dlYi90cmFuc2xhdGlvbi96aC1DTi5qc29uCkBAIC0yOTIsNyArMjkyLDM4IEBACiAg
ICAgICAiaW1wb3J0S2VlcEhvc3RTZXR0aW5ncyI6ICLkv53nlZnmnKzmnLrorr7nva4iLAogICAg
ICAgImltcG9ydEtlZXBIb3N0U2V0dGluZ3NEZXNjIjogIuS/neeVmeacrOmdouadv+eahOebkeWQ
rOWcsOWdgOOAgeerr+WPo+OAgeWfuuehgOi3r+W+hOOAgeivgeS5puWSjOiKgueCuei6q+S7ve+8
jOiAjOS4jeaYr+S9v+eUqOS4iuS8oOaWh+S7tuS4reeahOWAvOOAgiIsCiAgICAgICAibG9nTGlu
ZXMiOiAi6KGM5pWwIiwKLSAgICAgICJ0aW1lUmFuZ2UiOiAi5pe26Ze06IyD5Zu0IgorICAgICAg
InRpbWVSYW5nZSI6ICLml7bpl7TojIPlm7QiLAorICAgICAgImxlZ2FjeUltcG9ydCI6ICLogIHn
iYjmnKzlr7zlhaXvvIgyLngg6Z2i5p2/55qEIHgtdWkuZGLvvIkiLAorICAgICAgImxlZ2FjeUlt
cG9ydERlc2MiOiAi5LiK5Lyg6ICB54mIIDN4LXVpIC8geC11aSDpnaLmnb/nmoQgeC11aS5kYu+8
muiHquWKqOi/geenu+aVsOaNru+8jOS9v+eUqOiAgemdouadv+eahOerr+WPo+OAgei3r+W+hOWS
jOi0puWPt+Wvhuegge+8jOihpem9kOe8uuWkseeahOivgeS5pu+8iOWQjeensOeUqOiKgueCueea
hCBTTknvvInvvIzlubbmlL7ooYzmiYDmnInoioLngrnnq6/lj6PjgILlrozmiJDlkI7oh6rliqjo
t7PovazliLDogIHpnaLmnb/lnLDlnYDjgIIiLAorICAgICAgImxlZ2FjeUltcG9ydERvbmUiOiAi
5bey5a+85YWlIHtpbmJvdW5kc30g5Liq5YWl56uZ77yM6KGl6b2QIHtjZXJ0c30g5byg6K+B5Lmm
77yM5pS+6KGMIHtwb3J0c30g5Liq56uv5Y+j44CC6Z2i5p2/6YeN5ZCv5Lit77yM56iN5ZCO6Lez
6L2s5YiwIHt1cmx9IOKApiIsCisgICAgICAia2l0RG9tYWluIjogeworICAgICAgICAidGl0bGUi
OiAi6Z2i5p2/5Z+f5ZCNIC8g6K+B5LmmIiwKKyAgICAgICAgImN1cnJlbnQiOiAi5b2T5YmN5Z+f
5ZCNIiwKKyAgICAgICAgIm5vbmUiOiAi5pyq6K6+572uIiwKKyAgICAgICAgImNlcnQiOiAi6K+B
5LmmIiwKKyAgICAgICAgImNlcnRUcnVzdGVkIjogIuato+W8j+ivgeS5pu+8iHtpc3N1ZXJ977yJ
IiwKKyAgICAgICAgImNlcnRTZWxmIjogIuiHquetvuivgeS5piIsCisgICAgICAgICJjZXJ0TWlz
c2luZyI6ICLmsqHmnInor4HkuaYiLAorICAgICAgICAiZXhwaXJlcyI6ICLliLDmnJ8ge2RhdGV9
IiwKKyAgICAgICAgInNlcnZlcklwIjogIuacrOacuiBJUCIsCisgICAgICAgICJ1bmF2YWlsYWJs
ZSI6ICLmsqHmnInmo4DmtYvliLAgeC11aS1raXQg55qE5Z+f5ZCN5pyN5Yqh44CC6K+35Zyo5pyN
5Yqh5Zmo5LiK6L+Q6KGM5LiA5qyh77yaeC11aS1raXQgZW5hYmxlLXdlYi1kb21haW4iLAorICAg
ICAgICAibmV3RG9tYWluIjogIuaWsOWfn+WQjSIsCisgICAgICAgICJwbGFjZWhvbGRlciI6ICLk
vovlpoIgcGFuZWwuZXhhbXBsZS5jb20iLAorICAgICAgICAiY2hlY2siOiAi5qOA5p+l6Kej5p6Q
IiwKKyAgICAgICAgIm1hdGNoIjogIntkb21haW59IOW3suino+aekOWIsOacrOacuiB7aXB977yM
5Y+v5Lul55Sz6K+36K+B5Lmm44CCIiwKKyAgICAgICAgIm1pc21hdGNoIjogIntkb21haW59IOin
o+aekOWIsCB7cmVzb2x2ZWR977yM5LiN5piv5pys5py6IHtpcH3jgILor7flhYjliLDln5/lkI3l
kI7lj7Dmt7vliqAgQSDorrDlvZXvvJrkuLvmnLrorrDlvZXloavln5/lkI3liY3nvIDvvIzorrDl
vZXlgLzloasge2lwfe+8jOetieWHoOWIhumSn+WGjeajgOafpeOAgiIsCisgICAgICAgICJ1bnJl
c29sdmVkIjogIntkb21haW59IOi/mOayoeacieino+aekOOAguivt+WFiOWIsOWfn+WQjeWQjuWP
sOa3u+WKoCBBIOiusOW9le+8jOiusOW9leWAvOWhq+acrOacuiBJUCB7aXB977yM562J5Yeg5YiG
6ZKf5YaN5qOA5p+l44CCIiwKKyAgICAgICAgImFwcGx5IjogIueUs+ivt+ivgeS5puW5tuWIh+aN
oiIsCisgICAgICAgICJhcHBseUhpbnQiOiAi5Lya55SoIExldCdzIEVuY3J5cHQg5Li65paw5Z+f
5ZCN55Sz6K+35q2j5byP6K+B5Lmm77yI6Ieq5Yqo57ut5pyf77yJ77yM6Z2i5p2/6ZqP5ZCO6YeN
5ZCv57qmIDEwIOenkuOAgumcgOimgeS6keacjeWKoeWVhuWuieWFqOe7hOaUvuihjCA4MCDnq6/l
j6PjgIIiLAorICAgICAgICAicXVldWVkIjogIuW3suaPkOS6pO+8jOetieW+heacjeWKoeWZqOWk
hOeQhuKApiIsCisgICAgICAgICJydW5uaW5nIjogIuato+WcqOS4uiB7ZG9tYWlufSDnlLPor7fo
r4HkuabvvIjnuqYgMzAg56eSfjIg5YiG6ZKf77yJ4oCmIiwKKyAgICAgICAgIm9rIjogIuW3suWI
h+aNouWIsCB7ZG9tYWlufeOAguaWsOeahOeuoeeQhuWcsOWdgO+8miIsCisgICAgICAgICJmYWls
IjogIuayoeacieaIkOWKn++8mnttc2d9IiwKKyAgICAgICAgImxvZyI6ICLor6bnu4bml6Xlv5ci
LAorICAgICAgICAib3BlbiI6ICLmiZPlvIDmlrDlnLDlnYAiLAorICAgICAgICAibm90ZSI6ICLk
vb/nlKjov5nlvKDor4HkuabnmoToioLngrnkuZ/kvJrkuIDotbfmjaLmiJDmlrDor4HkuabvvIzl
rqLmiLfnq6/lvIDkuobjgIzlhYHorrjkuI3lronlhajjgI3nmoTkuI3lj5flvbHlk43vvJvlrqLm
iLfnq6/ph4zloavnmoTmnI3liqHlmajlnLDlnYDpnIDopoHkvaDoh6rlt7HmlLnmiJDmlrDln5/l
kI3jgIIiCisgICAgICB9LAorICAgICAgImtpdERvbWFpbkJ0biI6ICLln5/lkI3or4HkuaYiCiAg
ICAgfSwKICAgICAiaW5ib3VuZHMiOiB7CiAgICAgICAidG90YWxEb3duVXAiOiAi5oC75LiK5Lyg
IC8g5LiL6L29IiwKQEAgLTc4NSw3ICs4MTYsMjcgQEAKICAgICAgICAgInBlZXJOdW1iZXJDb25m
aWciOiAiUGVlciB7bn0g6YWN572uIgogICAgICAgfSwKICAgICAgICJzbmlmZmluZ0Rlc3RPdmVy
cmlkZSI6ICLnm67moIfopobnm5YiLAotICAgICAgImFkdmFuY2VkVGl0bGUiOiAi6auY57qn6K6+
572uIgorICAgICAgImFkdmFuY2VkVGl0bGUiOiAi6auY57qn6K6+572uIiwKKyAgICAgICJ0cGwi
OiB7CisgICAgICAgICJ0aXRsZSI6ICLkuIDplK7ljY/orq7mqKHmnb8iLAorICAgICAgICAidGVt
cGxhdGUiOiAi5qih5p2/IiwKKyAgICAgICAgImFsbCI6ICLlhajpg6jljY/orq4iLAorICAgICAg
ICAic2VsZlNpZ25lZCI6ICLoh6rnrb7or4HkuaYiLAorICAgICAgICAidW5zdXBwb3J0ZWQiOiAi
5pys6Z2i5p2/5LiN5pSv5oyBIiwKKyAgICAgICAgInJlbWFyayI6ICLlpIfms6jliY3nvIAiLAor
ICAgICAgICAicmFuZG9tUG9ydCI6ICLph43mlrDpmo/mnLrnqbrpl7Lnq6/lj6MiLAorICAgICAg
ICAicG9ydFVzZWQiOiAi56uv5Y+j5bey6KKr5Y2g55SoIiwKKyAgICAgICAgInJlYWxpdHlUYXJn
ZXQiOiAiUmVhbGl0eSDnm67moIfnvZHnq5kiLAorICAgICAgICAic2NhbiI6ICLmiavmj48iLAor
ICAgICAgICAic2NhbkJlc3QiOiAi5pyA5L2z5Y+v55So55uu5qCHIiwKKyAgICAgICAgInNjYW5G
YWlsZWQiOiAi5rKh5pyJ6Ieq5Yqo5om+5Yiw5Y+v55So55qEIFJlYWxpdHkg55uu5qCH77yM6K+3
5omL5Yqo5aGr5YaZ77yM5qC85byPIOWfn+WQjTo0NDPjgIIiLAorICAgICAgICAiY2VydFNuaSI6
ICLor4Hkuabln5/lkI3vvIhTTknvvIkiLAorICAgICAgICAiYW55dGxzSGludCI6ICJBbnlUTFMg
5pivIHNpbmctYm94IOeahOWNj+iuru+8jOacrOmdouadv+eahOWGheaguOS4jeiDveaKiuWug+W9
k+WFpeermeS9v+eUqOOAgiIsCisgICAgICAgICJmaXJld2FsbCI6ICLkvJroh6rliqjlnKggdWZ3
L2ZpcmV3YWxsZCDmlL7ooYznq6/lj6PjgILkupHmnI3liqHllYblronlhajnu4Tov5jpnIDmiYvl
iqjmlL7ooYzvvJoiLAorICAgICAgICAic2VsZlNpZ25lZEhpbnQiOiAi6Ieq562+6K+B5Lmm77ya
VHJvamFuIC8gSHlzdGVyaWEyIOeahOWIhuS6q+mTvuaOpeW4puacieivgeS5puaMh+e6ue+8iHBj
cyAvIHBpblNIQTI1Nu+8ie+8jOaWsOeJiOWuouaIt+err+WPr+ebtOaOpeS9v+eUqO+8m1RVSUMg
6ZO+5o6l5Lya6Lez6L+H6K+B5Lmm6aqM6K+B44CC5pen5a6i5oi356uv5Y+v6IO96ZyA6KaB5omL
5Yqo5byA5ZCv44CM6Lez6L+H6K+B5Lmm6aqM6K+B44CN44CCIiwKKyAgICAgICAgImNyZWF0ZSI6
ICLkuIDplK7liJvlu7oiLAorICAgICAgICAiZG9uZSI6ICLlt7LliJvlu7oge2NvdW50fSDkuKrl
haXnq5kiCisgICAgICB9CiAgICAgfSwKICAgICAiY2xpZW50cyI6IHsKICAgICAgICJ0YWJCYXNp
Y3MiOiAi5Z+65pysIiwKQEAgLTIzNzEsNyArMjQyMiwzMiBAQAogICAgICAgImRlZmF1bHRPdXRi
b3VuZERlc2MiOiAi5pyq5Yy56YWN5Lu75L2V6Lev55Sx6KeE5YiZ55qE5rWB6YeP6LWw5q2k5Ye6
56uZ77yI5YiX6KGo5Lit55qE56ys5LiA5Liq5Ye656uZ77yJ44CCIiwKICAgICAgICJyb3V0aW5n
U2NyaXB0IjogIui3r+eUseiEmuacrCIsCiAgICAgICAicm91dGluZ1NjcmlwdERlc2MiOiAi5a6a
5LmJ5LqGIEhhbmRsZVJvdXRlIOeahCAubHVhIOaWh+S7tui3r+W+hO+8jOWPr+S4uue7neWvuei3
r+W+hOaIluebuOWvueS6jiBYcmF5IGJpbiDnm67lvZXnmoTot6/lvoTjgILorr7nva7lkI7nlLHo
hJrmnKzpgInmi6nmiYDmnInot6/nlLHvvIxYcmF5IOS8muW/veeVpeWFqOmDqOi3r+eUseinhOWI
me+8jOWMheaLrOmdouadv+eahCBhcGkg6KeE5YiZ77ya6K+35oqKIGFwaSDlhaXnq5not6/nlLHl
iLAgYXBpIOWHuuerme+8jOWQpuWImea1gemHj+e7n+iuoeWSjOWuouaIt+err+WPmOabtOeahOWu
nuaXtueUn+aViOmDveS8muWBnOatouOAguaWh+S7tuS4jeWtmOWcqOaIluaXoOaViOaXtiBYcmF5
IOaXoOazleWQr+WKqOOAgiIsCi0gICAgICAicm91dGluZ1NjcmlwdEFjdGl2ZSI6ICLlt7LlnKji
gJx7c2VjdGlvbn3igJ3kuK3orr7nva7ot6/nlLHohJrmnKzvvIzlm6DmraQgWHJheSDkvJrlv73n
laXov5nkupvop4TliJnjgIIiCisgICAgICAicm91dGluZ1NjcmlwdEFjdGl2ZSI6ICLlt7LlnKji
gJx7c2VjdGlvbn3igJ3kuK3orr7nva7ot6/nlLHohJrmnKzvvIzlm6DmraQgWHJheSDkvJrlv73n
laXov5nkupvop4TliJnjgIIiLAorICAgICAgInJlbGF5IjogeworICAgICAgICAidGl0bGUiOiAi
5LiA6ZSu5Lit6L2sIiwKKyAgICAgICAgImFkZCI6ICLmt7vliqDkuK3ovawiLAorICAgICAgICAi
ZGVzYyI6ICLnspjotLTokL3lnLDmnLrnmoTliIbkuqvpk77mjqXvvIzpgInmi6nmnKzmnLrlk6rk
upvlhaXnq5novazlj5Hov4fljrvjgILkvJroh6rliqjliJvlu7rlh7rnq5nlkozot6/nlLHop4Tl
iJnvvIzkv53lrZjlubbph43lkK8gWHJheeOAgiIsCisgICAgICAgICJsaW5rIjogIuiQveWcsOac
uumTvuaOpSIsCisgICAgICAgICJiYWRMaW5rIjogIuaXoOazleivhuWIq+eahOmTvuaOpSIsCisg
ICAgICAgICJjZXJ0IjogIuivgeS5piIsCisgICAgICAgICJpbnNlY3VyZUhpbnQiOiAi6L+Z5Liq
6ZO+5o6l6KaB5rGC6Lez6L+H6K+B5Lmm6aqM6K+B77yIYWxsb3dJbnNlY3VyZe+8ie+8jOaWsOeJ
iCBYcmF5IOW3suS4jeaUr+aMgeOAguW3suiHquWKqOajgOafpeivgeS5pu+8muivgeS5puacieaV
iOWwseato+W4uOmqjOivge+8jOaXoOaViOWImeaUueeUqOivgeS5puaMh+e6ueWbuuWumuOAgiIs
CisgICAgICAgICJpbnNlY3VyZVVkcEhpbnQiOiAi6L+Z5LiqIFVEUCDpk77mjqXopoHmsYLot7Po
v4for4Hkuabpqozor4HvvIzmlrDniYggWHJheSDlt7LkuI3mlK/mjIHvvIzogIzkuJQgVURQIOWN
j+iuruaXoOazleiHquWKqOivu+WPluivgeS5puOAguivt+WcqOS4i+aWueeymOi0tOiQveWcsOac
uuivgeS5pueahCBTSEEyNTYg5oyH57q544CCIiwKKyAgICAgICAgImZldGNoQ2VydCI6ICLmo4Dm
n6Xor4HkuaYiLAorICAgICAgICAiY2VydFZhbGlkIjogIuivgeS5puacieaViCIsCisgICAgICAg
ICJjZXJ0UGlubmVkIjogIuW3suWbuuWumuaMh+e6uSIsCisgICAgICAgICJjZXJ0RXhwaXJlIjog
IuWIsOacnyIsCisgICAgICAgICJwaW5QbGFjZWhvbGRlciI6ICLor4HkuaYgU0hBMjU2IOaMh+e6
ue+8iOeVmeepuiA9IOato+W4uOmqjOivgeivgeS5pu+8iSIsCisgICAgICAgICJkdXBUYWciOiAi
6K+l5qCH562+5bey5a2Y5ZyoIiwKKyAgICAgICAgImluYm91bmRzIjogIuS4rei9rOWFpeermSIs
CisgICAgICAgICJpbmJvdW5kc0hpbnQiOiAi6YCJ5oup6KaB6L2s5Y+R5Yiw6JC95Zyw5py655qE
5YWl56uZIiwKKyAgICAgICAgInJlcGxhY2VIaW50IjogIuWwhuS7juWOn+S4rei9rOaUuei1sOaW
sOiQveWcsO+8miIsCisgICAgICAgICJ0ZXN0IjogIua1i+ivlSIsCisgICAgICAgICJ0ZXN0Tm93
IjogIueri+WNs+a1i+ivlSIsCisgICAgICAgICJmYWlsIjogIuWksei0pSIsCisgICAgICAgICJj
b25maWdSZWplY3RlZCI6ICJYcmF5IOS4jeaOpeWPl+i/meS4quWHuuermemFjee9ru+8jOW3sumY
u+atouS/neWtmO+8iOWQpuWImeS8muWvvOiHtCBYcmF5IOaXoOazleWQr+WKqO+8ieOAgumUmeiv
r+ingeS4i+aWueOAgiIsCisgICAgICAgICJhZGRlZEJ1dEZhaWxlZCI6ICLkuK3ovazlt7Lmt7vl
iqDvvIzkvYbmmoLml7bov57kuI3pgJrokL3lnLDmnLrvvIzor7fmn6XnnIvmtYvor5Xnu5Pmnpzj
gIIiLAorICAgICAgICAiYWRkZWQiOiAi5Lit6L2s5bey5re75YqgIgorICAgICAgfQogICAgIH0s
CiAgICAgImhvc3RzIjogewogICAgICAgImFkZEhvc3QiOiAi5re75Yqg5Li75py6IiwKZGlmZiAt
LWdpdCBhL2ludGVybmFsL3dlYi90cmFuc2xhdGlvbi96aC1UVy5qc29uIGIvaW50ZXJuYWwvd2Vi
L3RyYW5zbGF0aW9uL3poLVRXLmpzb24KaW5kZXggZTc3YjM3YS4uOGNiODVkNSAxMDA2NDQKLS0t
IGEvaW50ZXJuYWwvd2ViL3RyYW5zbGF0aW9uL3poLVRXLmpzb24KKysrIGIvaW50ZXJuYWwvd2Vi
L3RyYW5zbGF0aW9uL3poLVRXLmpzb24KQEAgLTI5Miw3ICsyOTIsMzggQEAKICAgICAgICJpbXBv
cnRLZWVwSG9zdFNldHRpbmdzIjogIuS/neeVmeacrOapn+ioreWumiIsCiAgICAgICAiaW1wb3J0
S2VlcEhvc3RTZXR0aW5nc0Rlc2MiOiAi5L+d55WZ5pys6Z2i5p2/55qE55uj6IG95L2N5Z2A44CB
6YCj5o6l5Z+g44CB5Z+656SO6Lev5b6R44CB5oaR6K2J6IiH56+A6bue6Lqr5YiG77yM6ICM5LiN
5piv5L2/55So5LiK5YKz5qqU5qGI5Lit55qE5YC844CCIiwKICAgICAgICJsb2dMaW5lcyI6ICLo
oYzmlbgiLAotICAgICAgInRpbWVSYW5nZSI6ICLmmYLplpPnr4TlnI0iCisgICAgICAidGltZVJh
bmdlIjogIuaZgumWk+evhOWcjSIsCisgICAgICAibGVnYWN5SW1wb3J0IjogIuiIiueJiOacrOWM
r+WFpe+8iDIueCDpnaLmnb/nmoQgeC11aS5kYu+8iSIsCisgICAgICAibGVnYWN5SW1wb3J0RGVz
YyI6ICLkuIrlgrPoiIrniYggM3gtdWkgLyB4LXVpIOmdouadv+eahCB4LXVpLmRi77ya6Ieq5YuV
6YG356e76LOH5paZ77yM5L2/55So6IiK6Z2i5p2/55qE5Z+g44CB6Lev5b6R5ZKM5biz6Jmf5a+G
56K877yM6KOc6b2K57y65aSx55qE5oaR6K2J77yI5ZCN56ix55So56+A6bue55qEIFNOSe+8ie+8
jOS4puaUvuihjOaJgOacieevgOm7nuWfoOOAguWujOaIkOW+jOiHquWLlei3s+i9ieWIsOiIiumd
ouadv+S9jeWdgOOAgiIsCisgICAgICAibGVnYWN5SW1wb3J0RG9uZSI6ICLlt7LljK/lhaUge2lu
Ym91bmRzfSDlgIvlhaXnq5nvvIzoo5zpvYoge2NlcnRzfSDlvLXmhpHorYnvvIzmlL7ooYwge3Bv
cnRzfSDlgIvln6DjgILpnaLmnb/ph43llZ/kuK3vvIznqI3lvozot7PovYnliLAge3VybH0g4oCm
IiwKKyAgICAgICJraXREb21haW4iOiB7CisgICAgICAgICJ0aXRsZSI6ICLpnaLmnb/ln5/lkI0g
LyDorYnmm7giLAorICAgICAgICAiY3VycmVudCI6ICLlvZPliY3ln5/lkI0iLAorICAgICAgICAi
bm9uZSI6ICLmnKroqK3nva4iLAorICAgICAgICAiY2VydCI6ICLorYnmm7giLAorICAgICAgICAi
Y2VydFRydXN0ZWQiOiAi5q2j5byP6K2J5pu477yIe2lzc3Vlcn3vvIkiLAorICAgICAgICAiY2Vy
dFNlbGYiOiAi6Ieq57C96K2J5pu4IiwKKyAgICAgICAgImNlcnRNaXNzaW5nIjogIuaykuacieit
ieabuCIsCisgICAgICAgICJleHBpcmVzIjogIuWIsOacnyB7ZGF0ZX0iLAorICAgICAgICAic2Vy
dmVySXAiOiAi5pys5qmfIElQIiwKKyAgICAgICAgInVuYXZhaWxhYmxlIjogIuaykuacieaqoua4
rOWIsCB4LXVpLWtpdCDnmoTln5/lkI3mnI3li5njgILoq4vlnKjmnI3li5nlmajkuIrpgYvooYzk
uIDmrKHvvJp4LXVpLWtpdCBlbmFibGUtd2ViLWRvbWFpbiIsCisgICAgICAgICJuZXdEb21haW4i
OiAi5paw5Z+f5ZCNIiwKKyAgICAgICAgInBsYWNlaG9sZGVyIjogIuS+i+WmgiBwYW5lbC5leGFt
cGxlLmNvbSIsCisgICAgICAgICJjaGVjayI6ICLmqqLmn6Xop6PmnpAiLAorICAgICAgICAibWF0
Y2giOiAie2RvbWFpbn0g5bey6Kej5p6Q5Yiw5pys5qmfIHtpcH3vvIzlj6/ku6XnlLPoq4vorYnm
m7jjgIIiLAorICAgICAgICAibWlzbWF0Y2giOiAie2RvbWFpbn0g6Kej5p6Q5YiwIHtyZXNvbHZl
ZH3vvIzkuI3mmK/mnKzmqZ8ge2lwfeOAguiri+WFiOWIsOWfn+WQjeW+jOWPsOa3u+WKoCBBIOio
mOmMhO+8muS4u+apn+iomOmMhOWhq+Wfn+WQjeWJjee2tO+8jOiomOmMhOWAvOWhqyB7aXB977yM
562J5bm+5YiG6ZCY5YaN5qqi5p+l44CCIiwKKyAgICAgICAgInVucmVzb2x2ZWQiOiAie2RvbWFp
bn0g6YKE5rKS5pyJ6Kej5p6Q44CC6KuL5YWI5Yiw5Z+f5ZCN5b6M5Y+w5re75YqgIEEg6KiY6YyE
77yM6KiY6YyE5YC85aGr5pys5qmfIElQIHtpcH3vvIznrYnlub7liIbpkJjlho3mqqLmn6XjgIIi
LAorICAgICAgICAiYXBwbHkiOiAi55Sz6KuL6K2J5pu45bm25YiH5o+bIiwKKyAgICAgICAgImFw
cGx5SGludCI6ICLkvJrnlKggTGV0J3MgRW5jcnlwdCDngrrmlrDln5/lkI3nlLPoq4vmraPlvI/o
rYnmm7jvvIjoh6rli5XnuozmnJ/vvInvvIzpnaLmnb/pmo/lvozph43llZ/ntIQgMTAg56eS44CC
6ZyA6KaB6Zuy5pyN5YuZ5ZWG5a6J5YWo57WE5pS+6KGMIDgwIOerr+WPo+OAgiIsCisgICAgICAg
ICJxdWV1ZWQiOiAi5bey5o+Q5Lqk77yM562J5b6F5pyN5YuZ5Zmo6JmV55CG4oCmIiwKKyAgICAg
ICAgInJ1bm5pbmciOiAi5q2j5Zyo54K6IHtkb21haW59IOeUs+iri+itieabuO+8iOe0hCAzMCDn
p5J+MiDliIbpkJjvvInigKYiLAorICAgICAgICAib2siOiAi5bey5YiH5o+b5YiwIHtkb21haW59
44CC5paw55qE566h55CG5Zyw5Z2A77yaIiwKKyAgICAgICAgImZhaWwiOiAi5rKS5pyJ5oiQ5Yqf
77yae21zZ30iLAorICAgICAgICAibG9nIjogIuips+e0sOaXpeiqjCIsCisgICAgICAgICJvcGVu
IjogIuaJk+mWi+aWsOWcsOWdgCIsCisgICAgICAgICJub3RlIjogIuS9v+eUqOmAmeW8teitieab
uOeahOevgOm7nuS5n+acg+S4gOi1t+aPm+aIkOaWsOitieabuO+8jOWuouaItuerr+mWi+S6huOA
jOWFgeioseS4jeWuieWFqOOAjeeahOS4jeWPl+W9semfv++8m+WuouaItuerr+ijoeWhq+eahOS8
uuacjeWZqOWcsOWdgOmcgOimgeS9oOiHquW3seaUueaIkOaWsOWfn+WQjeOAgiIKKyAgICAgIH0s
CisgICAgICAia2l0RG9tYWluQnRuIjogIuWfn+WQjeitieabuCIKICAgICB9LAogICAgICJpbmJv
dW5kcyI6IHsKICAgICAgICJ0b3RhbERvd25VcCI6ICLnuL3kuIrlgrMgLyDkuIvovIkiLApAQCAt
Nzg1LDcgKzgxNiwyNyBAQAogICAgICAgICAicGVlck51bWJlckNvbmZpZyI6ICJQZWVyIHtufSDo
qK3lrpoiCiAgICAgICB9LAogICAgICAgInNuaWZmaW5nRGVzdE92ZXJyaWRlIjogIuebruaomeim
huWvqyIsCi0gICAgICAiYWR2YW5jZWRUaXRsZSI6ICLpgLLpmo7oqK3lrpoiCisgICAgICAiYWR2
YW5jZWRUaXRsZSI6ICLpgLLpmo7oqK3lrpoiLAorICAgICAgInRwbCI6IHsKKyAgICAgICAgInRp
dGxlIjogIuS4gOmNteWNlOitsOaooeadvyIsCisgICAgICAgICJ0ZW1wbGF0ZSI6ICLmqKHmnb8i
LAorICAgICAgICAiYWxsIjogIuWFqOmDqOWNlOitsCIsCisgICAgICAgICJzZWxmU2lnbmVkIjog
IuiHquewveaGkeitiSIsCisgICAgICAgICJ1bnN1cHBvcnRlZCI6ICLmnKzpnaLmnb/kuI3mlK/m
j7QiLAorICAgICAgICAicmVtYXJrIjogIuWCmeiou+WJjee2tCIsCisgICAgICAgICJyYW5kb21Q
b3J0IjogIumHjeaWsOmaqOapn+epuumWkuWfoCIsCisgICAgICAgICJwb3J0VXNlZCI6ICLln6Dl
t7LooqvkvZTnlKgiLAorICAgICAgICAicmVhbGl0eVRhcmdldCI6ICJSZWFsaXR5IOebruaomee2
suermSIsCisgICAgICAgICJzY2FuIjogIuaOg+aPjyIsCisgICAgICAgICJzY2FuQmVzdCI6ICLm
nIDkvbPlj6/nlKjnm67mqJkiLAorICAgICAgICAic2NhbkZhaWxlZCI6ICLmspLmnInoh6rli5Xm
ib7liLDlj6/nlKjnmoQgUmVhbGl0eSDnm67mqJnvvIzoq4vmiYvli5Xloavlr6vvvIzmoLzlvI8g
57ay5Z+fOjQ0M+OAgiIsCisgICAgICAgICJjZXJ0U25pIjogIuaGkeitiee2suWfn++8iFNOSe+8
iSIsCisgICAgICAgICJhbnl0bHNIaW50IjogIkFueVRMUyDmmK8gc2luZy1ib3gg55qE5Y2U6K2w
77yM5pys6Z2i5p2/55qE5qC45b+D5LiN6IO95oqK5a6D55W25YWl56uZ5L2/55So44CCIiwKKyAg
ICAgICAgImZpcmV3YWxsIjogIuacg+iHquWLleWcqCB1ZncvZmlyZXdhbGxkIOaUvuihjOWfoOOA
gumbsuerr+acjeWLmeWVhuWuieWFqOe1hOmChOmcgOaJi+WLleaUvuihjO+8miIsCisgICAgICAg
ICJzZWxmU2lnbmVkSGludCI6ICLoh6rnsL3mhpHorYnvvJpUcm9qYW4gLyBIeXN0ZXJpYTIg55qE
5YiG5Lqr6YCj57WQ5bi25pyJ5oaR6K2J5oyH57SL77yIcGNzIC8gcGluU0hBMjU277yJ77yM5paw
54mI5a6i5oi256uv5Y+v55u05o6l5L2/55So77ybVFVJQyDpgKPntZDmnIPot7PpgY7mhpHorYnp
qZforYnjgILoiIrlrqLmiLbnq6/lj6/og73pnIDopoHmiYvli5XplovllZ/jgIzot7PpgY7mhpHo
rYnpqZforYnjgI3jgIIiLAorICAgICAgICAiY3JlYXRlIjogIuS4gOmNteW7uueriyIsCisgICAg
ICAgICJkb25lIjogIuW3suW7uueriyB7Y291bnR9IOWAi+WFpeermSIKKyAgICAgIH0KICAgICB9
LAogICAgICJjbGllbnRzIjogewogICAgICAgInRhYkJhc2ljcyI6ICLln7rmnKwiLApAQCAtMjM3
MSw3ICsyNDIyLDMyIEBACiAgICAgICAiZGVmYXVsdE91dGJvdW5kRGVzYyI6ICLmnKrnrKblkIjk
u7vkvZXot6/nlLHopo/liYfnmoTmtYHph4/otbDmraTlh7rnq5nvvIjmuIXllq7kuK3nmoTnrKzk
uIDlgIvlh7rnq5nvvInjgIIiLAogICAgICAgInJvdXRpbmdTY3JpcHQiOiAi6Lev55Sx6IWz5pys
IiwKICAgICAgICJyb3V0aW5nU2NyaXB0RGVzYyI6ICLlrprnvqnkuoYgSGFuZGxlUm91dGUg55qE
IC5sdWEg5qqU5qGI6Lev5b6R77yM5Y+v54K657WV5bCN6Lev5b6R5oiW55u45bCN5pa8IFhyYXkg
YmluIOizh+aWmeWkvueahOi3r+W+keOAguioreWumuW+jOeUseiFs+acrOmBuOaTh+aJgOaciei3
r+eUse+8jFhyYXkg5pyD5b+955Wl5YWo6YOo6Lev55Sx6KaP5YmH77yM5YyF5ous6Z2i5p2/55qE
IGFwaSDopo/liYfvvJroq4vlsIcgYXBpIOWFpeermei3r+eUseWIsCBhcGkg5Ye656uZ77yM5ZCm
5YmH5rWB6YeP57Wx6KiI6IiH55So5oi256uv6K6K5pu055qE5Y2z5pmC5aWX55So6YO95pyD5YGc
5q2i44CC5qqU5qGI5LiN5a2Y5Zyo5oiW54Sh5pWI5pmCIFhyYXkg54Sh5rOV5ZWf5YuV44CCIiwK
LSAgICAgICJyb3V0aW5nU2NyaXB0QWN0aXZlIjogIuW3suWcqOOAjHtzZWN0aW9ufeOAjeS4reio
reWumui3r+eUseiFs+acrO+8jOWboOatpCBYcmF5IOacg+W/veeVpemAmeS6m+imj+WJh+OAgiIK
KyAgICAgICJyb3V0aW5nU2NyaXB0QWN0aXZlIjogIuW3suWcqOOAjHtzZWN0aW9ufeOAjeS4reio
reWumui3r+eUseiFs+acrO+8jOWboOatpCBYcmF5IOacg+W/veeVpemAmeS6m+imj+WJh+OAgiIs
CisgICAgICAicmVsYXkiOiB7CisgICAgICAgICJ0aXRsZSI6ICLkuIDpjbXkuK3ovYkiLAorICAg
ICAgICAiYWRkIjogIuaWsOWinuS4rei9iSIsCisgICAgICAgICJkZXNjIjogIuiyvOS4iuiQveWc
sOapn+eahOWIhuS6q+mAo+e1kO+8jOmBuOaTh+acrOapn+WTquS6m+WFpeermei9ieeZvOmBjuWO
u+OAguacg+iHquWLleW7uueri+WHuuermeWSjOi3r+eUseimj+WJh++8jOWEsuWtmOS4pumHjeWV
nyBYcmF544CCIiwKKyAgICAgICAgImxpbmsiOiAi6JC95Zyw5qmf6YCj57WQIiwKKyAgICAgICAg
ImJhZExpbmsiOiAi54Sh5rOV6K2Y5Yil55qE6YCj57WQIiwKKyAgICAgICAgImNlcnQiOiAi5oaR
6K2JIiwKKyAgICAgICAgImluc2VjdXJlSGludCI6ICLpgJnlgIvpgKPntZDopoHmsYLot7PpgY7m
hpHorYnpqZforYnvvIhhbGxvd0luc2VjdXJl77yJ77yM5paw54mIIFhyYXkg5bey5LiN5pSv5o+0
44CC5bey6Ieq5YuV5qqi5p+l5oaR6K2J77ya5oaR6K2J5pyJ5pWI5bCx5q2j5bi46amX6K2J77yM
54Sh5pWI5YmH5pS555So5oaR6K2J5oyH57SL5Zu65a6a44CCIiwKKyAgICAgICAgImluc2VjdXJl
VWRwSGludCI6ICLpgJnlgIsgVURQIOmAo+e1kOimgeaxgui3s+mBjuaGkeitiempl+itie+8jOaW
sOeJiCBYcmF5IOW3suS4jeaUr+aPtO+8jOiAjOS4lCBVRFAg5Y2U6K2w54Sh5rOV6Ieq5YuV6K6A
5Y+W5oaR6K2J44CC6KuL5Zyo5LiL5pa56LK85LiK6JC95Zyw5qmf5oaR6K2J55qEIFNIQTI1NiDm
jIfntIvjgIIiLAorICAgICAgICAiZmV0Y2hDZXJ0IjogIuaqouafpeaGkeitiSIsCisgICAgICAg
ICJjZXJ0VmFsaWQiOiAi5oaR6K2J5pyJ5pWIIiwKKyAgICAgICAgImNlcnRQaW5uZWQiOiAi5bey
5Zu65a6a5oyH57SLIiwKKyAgICAgICAgImNlcnRFeHBpcmUiOiAi5Yiw5pyfIiwKKyAgICAgICAg
InBpblBsYWNlaG9sZGVyIjogIuaGkeitiSBTSEEyNTYg5oyH57SL77yI55WZ56m6ID0g5q2j5bi4
6amX6K2J5oaR6K2J77yJIiwKKyAgICAgICAgImR1cFRhZyI6ICLoqbLmqJnnsaTlt7LlrZjlnKgi
LAorICAgICAgICAiaW5ib3VuZHMiOiAi5Lit6L2J5YWl56uZIiwKKyAgICAgICAgImluYm91bmRz
SGludCI6ICLpgbjmk4fopoHovYnnmbzliLDokL3lnLDmqZ/nmoTlhaXnq5kiLAorICAgICAgICAi
cmVwbGFjZUhpbnQiOiAi5bCH5b6e5Y6f5Lit6L2J5pS56LWw5paw6JC95Zyw77yaIiwKKyAgICAg
ICAgInRlc3QiOiAi5ris6KmmIiwKKyAgICAgICAgInRlc3ROb3ciOiAi56uL5Y2z5ris6KmmIiwK
KyAgICAgICAgImZhaWwiOiAi5aSx5pWXIiwKKyAgICAgICAgImNvbmZpZ1JlamVjdGVkIjogIlhy
YXkg5LiN5o6l5Y+X6YCZ5YCL5Ye656uZ6Kit5a6a77yM5bey6Zi75q2i5YSy5a2Y77yI5ZCm5YmH
5pyD5bCO6Ie0IFhyYXkg54Sh5rOV5ZWf5YuV77yJ44CC6Yyv6Kqk6KaL5LiL5pa544CCIiwKKyAg
ICAgICAgImFkZGVkQnV0RmFpbGVkIjogIuS4rei9ieW3suaWsOWinu+8jOS9huaaq+aZgumAo+S4
jemAmuiQveWcsOapn++8jOiri+afpeeci+a4rOippue1kOaenOOAgiIsCisgICAgICAgICJhZGRl
ZCI6ICLkuK3ovYnlt7LmlrDlop4iCisgICAgICB9CiAgICAgfSwKICAgICAiaG9zdHMiOiB7CiAg
ICAgICAiYWRkSG9zdCI6ICLmlrDlop4gSG9zdCIsCmRpZmYgLS1naXQgYS9tYWluLmdvIGIvbWFp
bi5nbwppbmRleCBhMmZiZGNlLi5jNzE4NTExIDEwMDY0NAotLS0gYS9tYWluLmdvCisrKyBiL21h
aW4uZ28KQEAgLTEzNiw3ICsxMzYsOSBAQCBmdW5jIHJ1bldlYlNlcnZlcigpIHsKIAlnbG9iYWwu
U2V0U3ViU2VydmVyKHN1YlNlcnZlcikKIAllcnIgPSBzdWJTZXJ2ZXIuU3RhcnQoKQogCWlmIGVy
ciAhPSBuaWwgewotCQlsb2cuRmF0YWxmKCJFcnJvciBzdGFydGluZyBzdWIgc2VydmVyOiAldiIs
IGVycikKKwkJLy8gQSBidXN5IHN1YnNjcmlwdGlvbiBwb3J0IChlLmcuIHRha2VuIGJ5IGFub3Ro
ZXIgcGFuZWwpIG11c3Qgbm90IHRha2UgdGhlCisJCS8vIHdob2xlIHBhbmVsIGRvd247IHN1YnNj
cmlwdGlvbnMgc3RheSBvZmYgdW50aWwgdGhlIHBvcnQgaXMgY2hhbmdlZC4KKwkJbG9nLlByaW50
ZigiRXJyb3Igc3RhcnRpbmcgc3ViIHNlcnZlciAocGFuZWwga2VlcHMgcnVubmluZyk6ICV2Iiwg
ZXJyKQogCX0KIAogCXNpZ0NoIDo9IG1ha2UoY2hhbiBvcy5TaWduYWwsIDgpCkBAIC0xOTgsOSAr
MjAwLDEwIEBAIGZ1bmMgcnVuV2ViU2VydmVyKCkgewogCQkJZ2xvYmFsLlNldFN1YlNlcnZlcihz
dWJTZXJ2ZXIpCiAJCQllcnIgPSBzdWJTZXJ2ZXIuU3RhcnQoKQogCQkJaWYgZXJyICE9IG5pbCB7
Ci0JCQkJbG9nLkZhdGFsZigiRXJyb3IgcmVzdGFydGluZyBzdWIgc2VydmVyOiAldiIsIGVycikK
KwkJCQlsb2cuUHJpbnRmKCJFcnJvciByZXN0YXJ0aW5nIHN1YiBzZXJ2ZXIgKHBhbmVsIGtlZXBz
IHJ1bm5pbmcpOiAldiIsIGVycikKKwkJCX0gZWxzZSB7CisJCQkJbG9nLlByaW50bG4oIlN1YiBz
ZXJ2ZXIgcmVzdGFydGVkIHN1Y2Nlc3NmdWxseS4iKQogCQkJfQotCQkJbG9nLlByaW50bG4oIlN1
YiBzZXJ2ZXIgcmVzdGFydGVkIHN1Y2Nlc3NmdWxseS4iKQogCQljYXNlIHN5cy5TSUdVU1IxOgog
CQkJbG9nZ2VyLkluZm8oIlJlY2VpdmVkIFVTUjEgc2lnbmFsLCByZXN0YXJ0aW5nIHhyYXktY29y
ZS4uLiIpCiAJCQllcnIgOj0gc2VydmVyLlJlc3RhcnRYcmF5KCkK
PATCH_EOF
  git apply relay-feature.patch
  echo "    补丁已应用"
  # Fetch the Go modules while npm works: downloads overlap the front-end build.
  go mod download >/tmp/x-ui-kit-gomod.log 2>&1 &
  local GOMOD_PID=$!
  (
    cd frontend
    export NODE_OPTIONS="--max-old-space-size=2048"
    # Ignore any mirror set in ~/.npmrc: mirrors can lag behind the locked versions.
    export npm_config_registry="https://registry.npmjs.org/"
    npm ci --no-audit --no-fund --loglevel=error --registry=https://registry.npmjs.org/ \
      || npm ci --no-audit --no-fund --loglevel=error --registry=https://registry.npmjs.org/
    npm run build
  )
  [ -f internal/web/dist/index.html ] || { red "前端编译没有产出 internal/web/dist，已停止。"; exit 1; }
  wait "$GOMOD_PID" || true
  go build -trimpath -ldflags "-w -s" -o x-ui-relay .
  ./x-ui-relay -v >/dev/null
  green "    编译成功"
  cd /root


}

cmd_upgrade() {
  banner "开始升级"
  command -v systemctl >/dev/null || { red "本脚本需要 systemd"; exit 1; }
  [ -x "$XUI_DIR/x-ui" ] || { red "这台机器还没有装 x-ui，请用：x-ui-kit install"; exit 1; }
  detect_arch
  green "==> 1/3 准备新版程序"
  install_self
  obtain_binary
  green "==> 2/3 替换程序（数据库、端口、账号、节点都不动），开启 BBR"
  enable_bbr
  systemctl stop x-ui
  cp -f "$XUI_DIR/x-ui" "$XUI_DIR/x-ui.kit-old"
  install -m 755 "$NEW_BIN" "$XUI_DIR/x-ui"
  write_dropin
  cmd_enable_web_domain
  green "==> 3/3 启动面板"
  systemctl start x-ui
  if ! wait_running; then
    red "新程序没有正常启动，已换回原来的程序。最近日志："
    journalctl -u x-ui -n 30 --no-pager || true
    systemctl stop x-ui 2>/dev/null || true
    install -m 755 "$XUI_DIR/x-ui.kit-old" "$XUI_DIR/x-ui"
    systemctl start x-ui || true
    exit 1
  fi
  panel_settings
  banner "升级完成 ✔"
  green "升级完成。管理地址：$(panel_scheme)://$(panel_host):${PANEL_PORT}/${PANEL_PATH}/"
  yellow "  * 浏览器按 Ctrl+F5 强制刷新，面板首页会多出「域名证书」按钮"
}

cmd_install() {
  banner "开始安装"
  local BACKUP_FILE="${1:-}" RESTORE_KIND=""
  if [ -n "$BACKUP_FILE" ]; then
    [ -f "$BACKUP_FILE" ] || { red "找不到备份文件：$BACKUP_FILE"; exit 1; }
    BACKUP_FILE="$(readlink -f "$BACKUP_FILE")"
    if [ "$(head -c 15 "$BACKUP_FILE")" = "SQLite format 3" ]; then
      RESTORE_KIND=db
    elif tar -tzf "$BACKUP_FILE" 2>/dev/null | grep -q '^etc/x-ui/x-ui.db$'; then
      RESTORE_KIND=tar
    else
      red "无法识别：$BACKUP_FILE 既不是 x-ui-kit 备份（.tar.gz），也不是 x-ui.db 数据库"; exit 1
    fi
  fi
  command -v systemctl >/dev/null || { red "本脚本需要 systemd"; exit 1; }
  detect_arch

  if [ -z "$BACKUP_FILE" ] && { [ -e "$XUI_DIR/x-ui" ] || [ -e "$DB_FILE" ]; }; then
    yellow "检测到这台机器已经装过 x-ui。继续会沿用现有数据库，但面板端口、路径、账号密码会重新随机生成。"
    yellow "（只想换成新版程序、保留一切，请用：x-ui-kit upgrade）"
    read -rp "继续吗？[y/N] " ans
    [[ "$ans" =~ ^[Yy]$ ]] || exit 1
  fi
  local def_domain=""
  if [ "$RESTORE_KIND" = tar ]; then
    def_domain=$(tar -xOzf "$BACKUP_FILE" root/ygkkkca/ca.log 2>/dev/null | head -n1 | tr -d '[:space:]' || true)
    if [ "$DOMAIN_SET" = 0 ] && [ -n "$def_domain" ]; then CERT_DOMAIN="$def_domain"; fi
  fi
  ask_domain "$CERT_DOMAIN"
  if [ -n "$BACKUP_FILE" ]; then
    green "==> 将安装 3x-ui ${XUI_VER} 并恢复备份：$BACKUP_FILE（域名：$CERT_DOMAIN）"
  else
    if [ "$CERT_DOMAIN" = none ]; then
      green "==> 将全新安装 3x-ui ${XUI_VER}（不使用域名，IP 访问）"
    else
      green "==> 将全新安装 3x-ui ${XUI_VER}（域名：$CERT_DOMAIN）"
    fi
  fi

  green "==> 1/5 准备程序"
  install_self
  obtain_binary

  # ------------------------------------------------------------ official install
  green "==> 2/5 用官方安装脚本安装 ${XUI_VER}（不申请证书，不占 80/443）"
  local PANEL_USER PANEL_PASS NEW_PORT NEW_PATH
  PANEL_USER=$(rand_str 10); PANEL_PASS=$(rand_str 16); NEW_PATH=$(rand_str 18)
  NEW_PORT=$(pick_free_port)
  curl -fsSL --retry 3 -o /root/x-ui-v3-install.sh "https://raw.githubusercontent.com/MHSanaei/3x-ui/${XUI_VER}/install.sh"
  XUI_NONINTERACTIVE=1 XUI_SSL_MODE=none XUI_DB_TYPE=sqlite \
    XUI_USERNAME="$PANEL_USER" XUI_PASSWORD="$PANEL_PASS" \
    XUI_PANEL_PORT="$NEW_PORT" XUI_WEB_BASE_PATH="$NEW_PATH" \
    bash /root/x-ui-v3-install.sh "$XUI_VER" </dev/null || {
    [ -x "$XUI_DIR/x-ui" ] && [ -f /etc/systemd/system/x-ui.service ] || { red "官方安装脚本失败，面板没有装上。"; exit 1; }
    yellow "    官方脚本的附加步骤报错，但面板本体已安装，继续。"
  }

  green "==> 3/5 换上带新功能的程序，开启 BBR"
  enable_bbr
  systemctl stop x-ui
  install -m 755 "$NEW_BIN" "$XUI_DIR/x-ui"
  write_dropin
  cmd_enable_web_domain

  if [ -n "$BACKUP_FILE" ]; then
    green "==> 4/5 恢复备份（数据库、证书、面板设置）"
    rm -f "$DB_FILE" "$DB_FILE-wal" "$DB_FILE-shm"
    if [ "$RESTORE_KIND" = db ]; then
      mkdir -p "$DB_DIR"
      install -m 600 "$BACKUP_FILE" "$DB_FILE"
      python3 "$HELPER" count >/dev/null || { red "数据库无法读取"; exit 1; }
      echo "    已导入数据库：$(python3 "$HELPER" count) 个入站"
    else
      tar -xzf "$BACKUP_FILE" -C /
      echo "    已恢复：$(tar -tzf "$BACKUP_FILE" | grep -v '/$' | wc -l) 个文件"
    fi
    # Older (2.x) databases: same step the official upgrade path runs (schema,
    # seeders, client traffic records). Idempotent on current databases.
    echo "    迁移数据库到 ${XUI_VER} 格式…"
    if "$XUI_DIR/x-ui" migrate >/tmp/x-ui-kit-migrate.log 2>&1; then
      echo "    数据库迁移完成"
    else
      red "    数据库迁移失败，日志：/tmp/x-ui-kit-migrate.log"
      tail -n 20 /tmp/x-ui-kit-migrate.log || true
      exit 1
    fi
  else
    green "==> 4/5 设置随机账号密码"
    "$XUI_DIR/x-ui" setting -username "$PANEL_USER" -password "$PANEL_PASS" \
      -port "$NEW_PORT" -webBasePath "$NEW_PATH" >/dev/null
    local SUB_PORT
    SUB_PORT=$(pick_free_port "$NEW_PORT")
    python3 "$HELPER" setsetting subPort "$SUB_PORT"
  fi
  # Old configs reference /root/ygkkkca by path: put the domain certificate there
  # (Let's Encrypt when the domain points here), then fill in any other missing file.
  if [ -n "$CERT_DOMAIN" ] && [ "$CERT_DOMAIN" != none ]; then
    green "    处理域名证书：$CERT_DOMAIN"
    cmd_cert "$CERT_DOMAIN"
    if [ -z "$BACKUP_FILE" ]; then
      "$XUI_DIR/x-ui" setting -webCert "$LEGACY_CERT_DIR/cert.crt" -webCertKey "$LEGACY_CERT_DIR/private.key" >/dev/null 2>&1 || true
    fi
  elif [ ! -f "$LEGACY_CERT_DIR/cert.crt" ] || [ ! -f "$LEGACY_CERT_DIR/private.key" ]; then
    self_signed_domain_cert "$DEFAULT_CN"
  fi
  cmd_fixcerts

  green "==> 5/5 启动面板并放行端口"
  systemctl enable x-ui >/dev/null 2>&1 || true
  systemctl restart x-ui
  if ! wait_running; then
    red "x-ui 没有正常启动。最近日志："
    journalctl -u x-ui -n 40 --no-pager || true
    exit 1
  fi
  cmd_openports

  panel_settings
  local URL="$(panel_scheme)://$(panel_host):${PANEL_PORT}/${PANEL_PATH}/"
  banner "安装完成 ✔"
  green "══════════════════════════════════════════════════════"
  echo  "  管理地址: ${URL}"
  if [ -n "$BACKUP_FILE" ]; then
    echo  "  用户名:   $(python3 "$HELPER" user 2>/dev/null || true)"
    if [ -f /root/x-ui-login.txt ] && [ "$RESTORE_KIND" = tar ]; then
      echo  "  账号密码: 和备份时一样（下面是备份里保存的记录）"
      sed 's/^/    /' /root/x-ui-login.txt
    else
      echo  "  密码:     和原来一样（数据库里只存加密后的密码，忘了的话运行 x-ui-kit resetlogin 重新生成）"
    fi
  else
    echo  "  用户名:   ${PANEL_USER}"
    echo  "  密码:     ${PANEL_PASS}"
    umask 077
    printf '管理地址: %s\n用户名:   %s\n密码:     %s\n' "$URL" "$PANEL_USER" "$PANEL_PASS" > /root/x-ui-login.txt
  fi
  green "══════════════════════════════════════════════════════"
  if [ "$(panel_scheme)" = https ]; then
    yellow "  * 面板用的是自签证书，浏览器会提示「不安全」，点「高级 → 继续访问」即可"
  fi
  yellow "  * 登录信息在 /root/x-ui-login.txt；以后随时运行 x-ui-kit info 查看"
  yellow "  * 想换域名：面板首页「域名证书」里输入新域名，一键申请证书并切换"
  yellow "  * 云服务商安全组需放行面板端口 ${PANEL_PORT} 和各节点端口"
  yellow "  * 记得定期运行 x-ui-kit backup，并把备份文件下载到自己电脑"
  yellow "  * 不要点面板里的「更新面板」：会被换回官方原版，新功能会消失"
}

ARGS=()
while [ $# -gt 0 ]; do
  case "$1" in
    --domain) CERT_DOMAIN=$(printf '%s' "${2:-}" | tr 'A-Z' 'a-z'); DOMAIN_SET=1; shift 2 ;;
    --domain=*) CERT_DOMAIN=$(printf '%s' "${1#--domain=}" | tr 'A-Z' 'a-z'); DOMAIN_SET=1; shift ;;
    --bin) BIN_ARG="${2:-}"; shift 2 ;;
    --bin=*) BIN_ARG="${1#--bin=}"; shift ;;
    *) ARGS+=("$1"); shift ;;
  esac
done
set -- "${ARGS[@]+"${ARGS[@]}"}"

case "${1:-}" in
  install) shift; cmd_install "${1:-}" ;;
  upgrade) cmd_upgrade ;;
  enable-web-domain) cmd_enable_web_domain ;;
  web-domain) cmd_web_domain ;;
  cert) shift; write_helper; cmd_cert "$(printf '%s' "${1:-$CERT_DOMAIN}" | tr 'A-Z' 'a-z')"; systemctl restart x-ui 2>/dev/null || true ;;
  backup) cmd_backup ;;
  fixcerts) cmd_fixcerts; systemctl restart x-ui 2>/dev/null || true ;;
  openports) cmd_openports ;;
  resetlogin) cmd_resetlogin ;;
  info) cmd_info ;;
  bbr) enable_bbr ;;
  *)
    banner
    sed -n '2,17p' "$0" | sed 's/^# \{0,1\}//' 2>/dev/null || true
    ;;
esac
