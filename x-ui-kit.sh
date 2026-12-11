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
#   x-ui-kit menu        安装中文的 x-ui 管理菜单（install / upgrade 会自动安装）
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
KIT_VER="2026.12.11.6"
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
        # acme.sh installs into $HOME, which systemd services (the web-domain helper) do not set.
        (cd /root && HOME=/root curl -fsSL https://get.acme.sh | HOME=/root sh -s email="admin@${domain#*.}") >/tmp/x-ui-kit-acme-install.log 2>&1 || true
      fi
      if [ ! -x "$acme" ]; then
        yellow "    证书工具 acme.sh 安装失败（详情：/tmp/x-ui-kit-acme-install.log）"
        tail -n 15 /tmp/x-ui-kit-acme-install.log 2>/dev/null || true
      fi
      if [ -x "$acme" ]; then
        export HOME=/root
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
Environment=HOME=/root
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
  elif grep -q "acme.sh 安装失败" "$log"; then
    msg="证书工具 acme.sh 安装失败：服务器可能访问不了 get.acme.sh / GitHub，请看下面的详细日志"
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

# Replace the official English `x-ui` menu with the GODUCK Chinese one.
install_menu() {
  local tmp=/tmp/x-ui-kit-menu.sh
  base64 -d > "$tmp" <<'MENU_EOF'
IyEvYmluL2Jhc2gKCnJlZD0nXDAzM1swOzMxbScKZ3JlZW49J1wwMzNbMDszMm0nCmJsdWU9J1ww
MzNbMDszNG0nCnllbGxvdz0nXDAzM1swOzMzbScKcGxhaW49J1wwMzNbMG0nCgojQWRkIHNvbWUg
YmFzaWMgZnVuY3Rpb24gaGVyZQpmdW5jdGlvbiBMT0dEKCkgewogICAgZWNobyAtZSAiJHt5ZWxs
b3d9W0RFR10gJCogJHtwbGFpbn0iCn0KCmZ1bmN0aW9uIExPR0UoKSB7CiAgICBlY2hvIC1lICIk
e3JlZH1bRVJSXSAkKiAke3BsYWlufSIKfQoKZnVuY3Rpb24gTE9HSSgpIHsKICAgIGVjaG8gLWUg
IiR7Z3JlZW59W0lORl0gJCogJHtwbGFpbn0iCn0KCiMgUG9ydCBoZWxwZXJzOiBkZXRlY3QgbGlz
dGVuZXIgYW5kIG93bmluZyBwcm9jZXNzIChiZXN0IGVmZm9ydCkKaXNfcG9ydF9pbl91c2UoKSB7
CiAgICBsb2NhbCBwb3J0PSIkMSIKICAgIGlmIGNvbW1hbmQgLXYgc3MgPiAvZGV2L251bGwgMj4m
MTsgdGhlbgogICAgICAgIHNzIC1sdG4gMj4gL2Rldi9udWxsIHwgYXdrIC12IHA9Ijoke3BvcnR9
JCIgJyQ0IH4gcCB7ZXhpdCAwfSBFTkQge2V4aXQgMX0nCiAgICAgICAgcmV0dXJuCiAgICBmaQog
ICAgaWYgY29tbWFuZCAtdiBuZXRzdGF0ID4gL2Rldi9udWxsIDI+JjE7IHRoZW4KICAgICAgICBu
ZXRzdGF0IC1sbnQgMj4gL2Rldi9udWxsIHwgYXdrIC12IHA9Ijoke3BvcnR9ICIgJyQ0IH4gcCB7
ZXhpdCAwfSBFTkQge2V4aXQgMX0nCiAgICAgICAgcmV0dXJuCiAgICBmaQogICAgaWYgY29tbWFu
ZCAtdiBsc29mID4gL2Rldi9udWxsIDI+JjE7IHRoZW4KICAgICAgICBsc29mIC1uUCAtaVRDUDok
e3BvcnR9IC1zVENQOkxJU1RFTiA+IC9kZXYvbnVsbCAyPiYxICYmIHJldHVybiAwCiAgICBmaQog
ICAgcmV0dXJuIDEKfQoKIyBTaW1wbGUgaGVscGVycyBmb3IgZG9tYWluL0lQIHZhbGlkYXRpb24K
aXNfaXB2NCgpIHsKICAgIFtbICIkMSIgPX4gXihbMC05XXsxLDN9XC4pezN9WzAtOV17MSwzfSQg
XV0gJiYgcmV0dXJuIDAgfHwgcmV0dXJuIDEKfQppc19pcHY2KCkgewogICAgW1sgIiQxIiA9fiA6
IF1dICYmIHJldHVybiAwIHx8IHJldHVybiAxCn0KaXNfaXAoKSB7CiAgICBpc19pcHY0ICIkMSIg
fHwgaXNfaXB2NiAiJDEiCn0KaXNfZG9tYWluKCkgewogICAgW1sgIiQxIiA9fiBeKFtBLVphLXow
LTldKC0qW0EtWmEtejAtOV0pKlwuKSsoeG4tLVthLXowLTldezIsfXxbQS1aYS16XXsyLH0pJCBd
XSAmJiByZXR1cm4gMCB8fCByZXR1cm4gMQp9CgojIGFjbWUuc2gncyBzdGFuZGFsb25lIHNlcnZl
ciBiaW5kcyBJUHY0IGJ5IGRlZmF1bHQ7IC0tbGlzdGVuLXY2IG1ha2VzIGl0CiMgdjYtb25seSwg
d2hpY2ggYnJlYWtzIEhUVFAtMDEgdmFsaWRhdGlvbiB3aGVuIHRoZSBkb21haW4ncyBBIHJlY29y
ZCBwb2ludHMKIyBhdCB0aGlzIGhvc3QncyBJUHY0ICgjNDk5NCkuIE9ubHkgZm9yY2UgSVB2NiB3
aGVuIHRoZSBob3N0IGhhcyBubyBnbG9iYWwKIyBJUHY0IGFkZHJlc3MgYXQgYWxsLgphY21lX2xp
c3Rlbl9mbGFnKCkgewogICAgaWYgaXAgLTQgYWRkciBzaG93IHNjb3BlIGdsb2JhbCAyPiAvZGV2
L251bGwgfCBncmVwIC1xICJpbmV0ICI7IHRoZW4KICAgICAgICBlY2hvICIiCiAgICBlbHNlCiAg
ICAgICAgZWNobyAiLS1saXN0ZW4tdjYiCiAgICBmaQp9CgojIGNoZWNrIHJvb3QKW1sgJEVVSUQg
LW5lIDAgXV0gJiYgTE9HRSAi6ZSZ6K+v77ya6K+355SoIHJvb3Qg55So5oi36L+Q6KGM5q2k6ISa
5pys77yBXG4iICYmIGV4aXQgMQoKIyBDaGVjayBPUyBhbmQgc2V0IHJlbGVhc2UgdmFyaWFibGUK
aWYgW1sgLWYgL2V0Yy9vcy1yZWxlYXNlIF1dOyB0aGVuCiAgICBzb3VyY2UgL2V0Yy9vcy1yZWxl
YXNlCiAgICByZWxlYXNlPSRJRAplbGlmIFtbIC1mIC91c3IvbGliL29zLXJlbGVhc2UgXV07IHRo
ZW4KICAgIHNvdXJjZSAvdXNyL2xpYi9vcy1yZWxlYXNlCiAgICByZWxlYXNlPSRJRAplbHNlCiAg
ICBlY2hvICLml6Dms5Xor4bliKvns7vnu5/nsbvlnovvvIzor7fogZTns7vkvZzogIXvvIEiID4m
MgogICAgZXhpdCAxCmZpCmVjaG8gIuezu+e7n+eJiOacrO+8miRyZWxlYXNlIgoKb3NfdmVyc2lv
bj0iIgpvc192ZXJzaW9uPSQoZ3JlcCAiXlZFUlNJT05fSUQiIC9ldGMvb3MtcmVsZWFzZSB8IGN1
dCAtZCAnPScgLWYyIHwgdHIgLWQgJyInIHwgdHIgLWQgJy4nKQoKcnVubmluZ19pbl9kb2NrZXI9
ImZhbHNlIgppZiBbWyAtZiAvLmRvY2tlcmVudiBdXSB8fCBbWyAiJHtYVUlfSU5fRE9DS0VSfSIg
PT0gInRydWUiIF1dOyB0aGVuCiAgICBydW5uaW5nX2luX2RvY2tlcj0idHJ1ZSIKZmkKCiMgRGVj
bGFyZSBWYXJpYWJsZXMKaWYgW1sgIiR7cnVubmluZ19pbl9kb2NrZXJ9IiA9PSAidHJ1ZSIgXV07
IHRoZW4KICAgIHh1aV9mb2xkZXI9IiR7WFVJX01BSU5fRk9MREVSOj0vYXBwfSIKZWxzZQogICAg
eHVpX2ZvbGRlcj0iJHtYVUlfTUFJTl9GT0xERVI6PS91c3IvbG9jYWwveC11aX0iCmZpCnh1aV9z
ZXJ2aWNlPSIke1hVSV9TRVJWSUNFOj0vZXRjL3N5c3RlbWQvc3lzdGVtfSIKbG9nX2ZvbGRlcj0i
JHtYVUlfTE9HX0ZPTERFUjo9L3Zhci9sb2cveC11aX0iCm1rZGlyIC1wICIke2xvZ19mb2xkZXJ9
IgppcGxpbWl0X2xvZ19wYXRoPSIke2xvZ19mb2xkZXJ9LzN4aXBsLmxvZyIKaXBsaW1pdF9iYW5u
ZWRfbG9nX3BhdGg9IiR7bG9nX2ZvbGRlcn0vM3hpcGwtYmFubmVkLmxvZyIKCmNvbmZpcm0oKSB7
CiAgICBpZiBbWyAkIyAtZ3QgMSBdXTsgdGhlbgogICAgICAgIGVjaG8gJiYgcmVhZCAtcnAgIiQx
77yI6buY6K6kICQy77yJ77yaIiB0ZW1wCiAgICAgICAgaWYgW1sgIiR7dGVtcH0iID09ICIiIF1d
OyB0aGVuCiAgICAgICAgICAgIHRlbXA9JDIKICAgICAgICBmaQogICAgZWxzZQogICAgICAgIHJl
YWQgLXJwICIkMSBbeS9uXTogIiB0ZW1wCiAgICBmaQogICAgaWYgW1sgIiR7dGVtcH0iID09ICJ5
IiB8fCAiJHt0ZW1wfSIgPT0gIlkiIF1dOyB0aGVuCiAgICAgICAgcmV0dXJuIDAKICAgIGVsc2UK
ICAgICAgICByZXR1cm4gMQogICAgZmkKfQoKY29uZmlybV9yZXN0YXJ0KCkgewogICAgY29uZmly
bSAi6YeN5ZCv6Z2i5p2/77yf5rOo5oSP77ya6YeN5ZCv6Z2i5p2/5Lya5ZCM5pe26YeN5ZCvIHhy
YXkiICJ5IgogICAgaWYgW1sgJD8gPT0gMCBdXTsgdGhlbgogICAgICAgIHJlc3RhcnQKICAgIGVs
c2UKICAgICAgICBzaG93X21lbnUKICAgIGZpCn0KCmJlZm9yZV9zaG93X21lbnUoKSB7CiAgICBl
Y2hvICYmIGVjaG8gLW4gLWUgIiR7eWVsbG93feaMieWbnui9pui/lOWbnuS4u+iPnOWNle+8miR7
cGxhaW59IiAmJiByZWFkIC1yIHRlbXAKICAgIHNob3dfbWVudQp9CgppbnN0YWxsKCkgewogICAg
YmFzaCA8KGN1cmwgLUxzIGh0dHBzOi8vcmF3LmdpdGh1YnVzZXJjb250ZW50LmNvbS9NSFNhbmFl
aS8zeC11aS9tYWluL2luc3RhbGwuc2gpCiAgICBpZiBbWyAkPyA9PSAwIF1dOyB0aGVuCiAgICAg
ICAgaWYgW1sgJCMgPT0gMCBdXTsgdGhlbgogICAgICAgICAgICBzdGFydAogICAgICAgIGVsc2UK
ICAgICAgICAgICAgc3RhcnQgMAogICAgICAgIGZpCiAgICBmaQp9Cgp1cGRhdGUoKSB7CiAgICBj
b25maXJtICLmraTlip/og73kvJrmioogeC11aSDlhajpg6jnu4Tku7bmm7TmlrDliLDmnIDmlrDn
iYjvvIzmlbDmja7kuI3kvJrkuKLlpLHjgILmmK/lkKbnu6fnu63vvJ8iICJ5IgogICAgaWYgW1sg
JD8gIT0gMCBdXTsgdGhlbgogICAgICAgIExPR0UgIkNhbmNlbGxlZCIKICAgICAgICBpZiBbWyAk
IyA9PSAwIF1dOyB0aGVuCiAgICAgICAgICAgIGJlZm9yZV9zaG93X21lbnUKICAgICAgICBmaQog
ICAgICAgIHJldHVybiAwCiAgICBmaQogICAgYmFzaCA8KGN1cmwgLUxzIGh0dHBzOi8vcmF3Lmdp
dGh1YnVzZXJjb250ZW50LmNvbS9NSFNhbmFlaS8zeC11aS9tYWluL3VwZGF0ZS5zaCkKICAgIGlm
IFtbICQ/ID09IDAgXV07IHRoZW4KICAgICAgICBMT0dJICLmm7TmlrDlrozmiJDvvIzpnaLmnb/l
t7Loh6rliqjph43lkK8gIgogICAgICAgIGJlZm9yZV9zaG93X21lbnUKICAgIGZpCn0KCnVwZGF0
ZV9kZXYoKSB7CiAgICBjb25maXJtICLov5nkvJrmioogeC11aSDmm7TmlrDliLDlrpjmlrnlvIDl
j5HniYjvvIjkuI3mmK/nqLPlrprniYjvvInvvIzmlbDmja7kvJrkv53nlZnjgILmmK/lkKbnu6fn
u63vvJ8iICJ5IgogICAgaWYgW1sgJD8gIT0gMCBdXTsgdGhlbgogICAgICAgIExPR0UgIkNhbmNl
bGxlZCIKICAgICAgICBpZiBbWyAkIyA9PSAwIF1dOyB0aGVuCiAgICAgICAgICAgIGJlZm9yZV9z
aG93X21lbnUKICAgICAgICBmaQogICAgICAgIHJldHVybiAwCiAgICBmaQogICAgIyBYVUlfVVBE
QVRFX1RBRyB0ZWxscyB1cGRhdGUuc2ggdG8gaW5zdGFsbCB0aGUgZGV2LWxhdGVzdCBwcmUtcmVs
ZWFzZQogICAgIyBpbnN0ZWFkIG9mIHRoZSBsYXRlc3Qgc3RhYmxlIHRhZy4KICAgIFhVSV9VUERB
VEVfVEFHPSJkZXYtbGF0ZXN0IiBiYXNoIDwoY3VybCAtTHMgaHR0cHM6Ly9yYXcuZ2l0aHVidXNl
cmNvbnRlbnQuY29tL01IU2FuYWVpLzN4LXVpL21haW4vdXBkYXRlLnNoKQogICAgaWYgW1sgJD8g
PT0gMCBdXTsgdGhlbgogICAgICAgIExPR0kgIuW8gOWPkeeJiOabtOaWsOWujOaIkO+8jOmdouad
v+W3suiHquWKqOmHjeWQryAiCiAgICAgICAgYmVmb3JlX3Nob3dfbWVudQogICAgZmkKfQoKcmVw
bGFjZV94dWlfc2NyaXB0KCkgewogICAgbG9jYWwgdXJsPSIkMSIKICAgIGxvY2FsIHVzZV9pZl9t
b2RpZmllZF9zaW5jZT0iJDIiCiAgICBsb2NhbCB0ZW1wX2ZpbGU9Ii91c3IvYmluL3gtdWktdGVt
cC4kJCIKCiAgICBybSAtZiAiJHRlbXBfZmlsZSIKICAgIGlmIFtbICIkdXNlX2lmX21vZGlmaWVk
X3NpbmNlIiA9PSAidHJ1ZSIgXV07IHRoZW4KICAgICAgICBjdXJsIC1mTFJvICIkdGVtcF9maWxl
IiAteiAvdXNyL2Jpbi94LXVpICIkdXJsIgogICAgZWxzZQogICAgICAgIGN1cmwgLWZMUm8gIiR0
ZW1wX2ZpbGUiICIkdXJsIgogICAgZmkKICAgIGlmIFtbICQ/ICE9IDAgXV07IHRoZW4KICAgICAg
ICBybSAtZiAiJHRlbXBfZmlsZSIKICAgICAgICByZXR1cm4gMQogICAgZmkKCiAgICBpZiBbWyAh
IC1zICIkdGVtcF9maWxlIiBdXTsgdGhlbgogICAgICAgIHJtIC1mICIkdGVtcF9maWxlIgogICAg
ICAgICMgLXogYWJvdmUgbWVhbnMgIm5vdCBtb2RpZmllZCBzaW5jZSAvdXNyL2Jpbi94LXVpIiBy
YXRoZXIgdGhhbiBhCiAgICAgICAgIyByZWFsIGZhaWx1cmUsIHNvIGFuIGVtcHR5IGRvd25sb2Fk
IGhlcmUgaXMgc3VjY2Vzcywgbm90IGFuIGVycm9yLgogICAgICAgIFtbICIkdXNlX2lmX21vZGlm
aWVkX3NpbmNlIiA9PSAidHJ1ZSIgXV0gJiYgcmV0dXJuIDAKICAgICAgICByZXR1cm4gMQogICAg
ZmkKCiAgICBtdiAtZiAiJHRlbXBfZmlsZSIgL3Vzci9iaW4veC11aQogICAgaWYgW1sgJD8gIT0g
MCBdXTsgdGhlbgogICAgICAgIHJtIC1mICIkdGVtcF9maWxlIgogICAgICAgIHJldHVybiAxCiAg
ICBmaQogICAgIyBUaGUgbW92ZSBhbHJlYWR5IGxhbmRlZCB0aGUgbmV3IHNjcmlwdDsgYSB0cmFu
c2llbnQgY2htb2QgZmFpbHVyZSBoZXJlCiAgICAjIHNob3VsZG4ndCBtYWtlIGNhbGxlcnMgdGhp
bmsgdGhlIHdob2xlIHJlcGxhY2UgZmFpbGVkLgogICAgY2htb2QgK3ggL3Vzci9iaW4veC11aQog
ICAgcmV0dXJuIDAKfQoKIyBUaGUgbWVudSBtdXN0IG1hdGNoIHRoZSBpbnN0YWxsZWQgcGFuZWws
IHNvIHVwZGF0ZSBpdCBmcm9tIHRoYXQgcmVsZWFzZSdzCiMgdGFnOyBmYWxsIGJhY2sgdG8gbWFp
biBvbmx5IHdoZW4gbm8gc2NyaXB0IGlzIHB1Ymxpc2hlZCBmb3IgdGhlIHZlcnNpb24uCmluc3Rh
bGxlZF9zY3JpcHRfdXJsKCkgewogICAgbG9jYWwgdmVyCiAgICB2ZXI9JCgiJHt4dWlfZm9sZGVy
fS94LXVpIiAtdiAyPiAvZGV2L251bGwgfCB0ciAtZCAnWzpzcGFjZTpdJykKICAgIGlmIFtbICIk
dmVyIiA9fiBeWzAtOV0rXC5bMC05XStcLlswLTldKyQgXV0gJiYgY3VybCAtZnNJTCAtbyAvZGV2
L251bGwgImh0dHBzOi8vcmF3LmdpdGh1YnVzZXJjb250ZW50LmNvbS9NSFNhbmFlaS8zeC11aS92
JHt2ZXJ9L3gtdWkuc2giOyB0aGVuCiAgICAgICAgZWNobyAiaHR0cHM6Ly9yYXcuZ2l0aHVidXNl
cmNvbnRlbnQuY29tL01IU2FuYWVpLzN4LXVpL3Yke3Zlcn0veC11aS5zaCIKICAgIGVsc2UKICAg
ICAgICBlY2hvIC1lICIke3llbGxvd33lvZPliY3niYjmnKzvvIgke3Zlcjot5pyq55+lfe+8ieay
oeacieWvueW6lOeahOiPnOWNleiEmuacrO+8jOaUueeUqCBtYWluIOWIhuaUryR7cGxhaW59IiA+
JjIKICAgICAgICBlY2hvICJodHRwczovL3Jhdy5naXRodWJ1c2VyY29udGVudC5jb20vTUhTYW5h
ZWkvM3gtdWkvbWFpbi94LXVpLnNoIgogICAgZmkKfQoKdXBkYXRlX21lbnUoKSB7CiAgICBlY2hv
IC1lICIke3llbGxvd33mraPlnKjmm7TmlrDoj5zljZUke3BsYWlufSIKICAgIGNvbmZpcm0gIuat
pOWKn+iDveS8muaKiuiPnOWNleabtOaWsOWIsOacgOaWsOeJiOacrOOAgiIgInkiCiAgICBpZiBb
WyAkPyAhPSAwIF1dOyB0aGVuCiAgICAgICAgTE9HRSAiQ2FuY2VsbGVkIgogICAgICAgIGlmIFtb
ICQjID09IDAgXV07IHRoZW4KICAgICAgICAgICAgYmVmb3JlX3Nob3dfbWVudQogICAgICAgIGZp
CiAgICAgICAgcmV0dXJuIDAKICAgIGZpCgogICAgaWYgcmVwbGFjZV94dWlfc2NyaXB0ICIkKGlu
c3RhbGxlZF9zY3JpcHRfdXJsKSIgImZhbHNlIjsgdGhlbgogICAgICAgIGNobW9kICt4ICR7eHVp
X2ZvbGRlcn0veC11aS5zaAogICAgICAgIGVjaG8gLWUgIiR7Z3JlZW595pu05paw5oiQ5Yqf77yM
6Z2i5p2/5bey6Ieq5Yqo6YeN5ZCv44CCJHtwbGFpbn0iCiAgICAgICAgZXhpdCAwCiAgICBlbHNl
CiAgICAgICAgZWNobyAtZSAiJHtyZWR96I+c5Y2V5pu05paw5aSx6LSl44CCJHtwbGFpbn0iCiAg
ICAgICAgcmV0dXJuIDEKICAgIGZpCn0KCmxlZ2FjeV92ZXJzaW9uKCkgewogICAgZWNobyAtbiAi
6K+36L6T5YWl6Z2i5p2/54mI5pys5Y+377yI5L6L5aaCIDIuNC4w77yJ77yaIgogICAgcmVhZCAt
ciB0YWdfdmVyc2lvbgoKICAgIGlmIFsgLXogIiR0YWdfdmVyc2lvbiIgXTsgdGhlbgogICAgICAg
IGVjaG8gIueJiOacrOWPt+S4jeiDveS4uuepuu+8jOW3sumAgOWHuuOAgiIKICAgICAgICBleGl0
IDEKICAgIGZpCiAgICAjIFVzZSB0aGUgZW50ZXJlZCBwYW5lbCB2ZXJzaW9uIGluIHRoZSBkb3du
bG9hZCBsaW5rCiAgICBpbnN0YWxsX2NvbW1hbmQ9ImJhc2ggPChjdXJsIC1McyAiaHR0cHM6Ly9y
YXcuZ2l0aHVidXNlcmNvbnRlbnQuY29tL21oc2FuYWVpLzN4LXVpL3YkdGFnX3ZlcnNpb24vaW5z
dGFsbC5zaCIpIHYkdGFnX3ZlcnNpb24iCgogICAgZWNobyAi5q2j5Zyo5LiL6L295bm25a6J6KOF
6Z2i5p2/54mI5pysICR0YWdfdmVyc2lvbiAuLi4iCiAgICBldmFsICRpbnN0YWxsX2NvbW1hbmQK
fQoKIyBGdW5jdGlvbiB0byBoYW5kbGUgdGhlIGRlbGV0aW9uIG9mIHRoZSBzY3JpcHQgZmlsZQpk
ZWxldGVfc2NyaXB0KCkgewogICAgcm0gIiQwIiAjIFJlbW92ZSB0aGUgc2NyaXB0IGZpbGUgaXRz
ZWxmCiAgICBleGl0IDEKfQoKeHVpX2Vudl9maWxlX3BhdGgoKSB7CiAgICBjYXNlICIke3JlbGVh
c2V9IiBpbgogICAgICAgIHVidW50dSB8IGRlYmlhbiB8IGFybWJpYW4pCiAgICAgICAgICAgIGVj
aG8gIi9ldGMvZGVmYXVsdC94LXVpIgogICAgICAgICAgICA7OwogICAgICAgIGFyY2ggfCBtYW5q
YXJvIHwgcGFyY2ggfCBhbHBpbmUpCiAgICAgICAgICAgIGVjaG8gIi9ldGMvY29uZi5kL3gtdWki
CiAgICAgICAgICAgIDs7CiAgICAgICAgKikKICAgICAgICAgICAgZWNobyAiL2V0Yy9zeXNjb25m
aWcveC11aSIKICAgICAgICAgICAgOzsKICAgIGVzYWMKfQoKdW5pbnN0YWxsKCkgewogICAgY29u
ZmlybSAi56Gu5a6a6KaB5Y246L296Z2i5p2/5ZCX77yfeHJheSDkuZ/kvJrkuIDotbfljbjovb3v
vIEiICJuIgogICAgaWYgW1sgJD8gIT0gMCBdXTsgdGhlbgogICAgICAgIGlmIFtbICQjID09IDAg
XV07IHRoZW4KICAgICAgICAgICAgc2hvd19tZW51CiAgICAgICAgZmkKICAgICAgICByZXR1cm4g
MAogICAgZmkKCiAgICBpZiBbWyAkcmVsZWFzZSA9PSAiYWxwaW5lIiBdXTsgdGhlbgogICAgICAg
IHJjLXNlcnZpY2UgeC11aSBzdG9wCiAgICAgICAgcmMtdXBkYXRlIGRlbCB4LXVpCiAgICAgICAg
cm0gL2V0Yy9pbml0LmQveC11aSAtZgogICAgZWxzZQogICAgICAgIHN5c3RlbWN0bCBzdG9wIHgt
dWkKICAgICAgICBzeXN0ZW1jdGwgZGlzYWJsZSB4LXVpCiAgICAgICAgcm0gJHt4dWlfc2Vydmlj
ZX0veC11aS5zZXJ2aWNlIC1mCiAgICAgICAgIyBUaGUgc2FuZGJveCBkcm9wLWluIGdlbmVyYXRl
ZCBieSBpbnN0YWxsLnNoL3VwZGF0ZS5zaCBsaXZlcyBiZXNpZGUgdGhlCiAgICAgICAgIyB1bml0
OyBsZWF2aW5nIGl0IGJlaGluZCB3b3VsZCBrZWVwIGFuIGVtcHR5IHgtdWkuc2VydmljZS5kIGFy
b3VuZCBhbmQKICAgICAgICAjIHNpbGVudGx5IHJlLWFwcGx5IG9uIGEgbGF0ZXIgaW5zdGFsbCBv
ZiBhbm90aGVyIHVuaXQgb2YgdGhlIHNhbWUgbmFtZS4KICAgICAgICAjIExvY2FsIGRyb3AtaW5z
IHRoZSBvcGVyYXRvciBhZGRlZCBnbyB3aXRoIGl0LCB3aGljaCBpcyB3aGF0IGFuCiAgICAgICAg
IyB1bmluc3RhbGwgaXMgZXhwZWN0ZWQgdG8gZG8uCiAgICAgICAgcm0gLXJmIC0tICIke3h1aV9z
ZXJ2aWNlfS94LXVpLnNlcnZpY2UuZCIKICAgICAgICBzeXN0ZW1jdGwgZGFlbW9uLXJlbG9hZAog
ICAgICAgIHN5c3RlbWN0bCByZXNldC1mYWlsZWQKICAgIGZpCgogICAgbG9jYWwgcGFuZWxfdXNl
ZF9wb3N0Z3Jlcz0iZmFsc2UiCiAgICBsb2NhbCBkYl9lbnZfZmlsZQogICAgZGJfZW52X2ZpbGU9
IiQoeHVpX2Vudl9maWxlX3BhdGgpIgogICAgaWYgW1sgLXIgIiRkYl9lbnZfZmlsZSIgXV0gJiYg
Z3JlcCAtcSAnXlhVSV9EQl9UWVBFPXBvc3RncmVzJyAiJGRiX2Vudl9maWxlIjsgdGhlbgogICAg
ICAgIHBhbmVsX3VzZWRfcG9zdGdyZXM9InRydWUiCiAgICBmaQoKICAgIHJtIC9ldGMveC11aS8g
LXJmCiAgICBybSAke3h1aV9mb2xkZXJ9LyAtcmYKICAgIHJtIC1mICIkZGJfZW52X2ZpbGUiCgog
ICAgaWYgW1sgIiRwYW5lbF91c2VkX3Bvc3RncmVzIiA9PSAidHJ1ZSIgXV0gJiYgcG9zdGdyZXNx
bF9pbnN0YWxsZWQ7IHRoZW4KICAgICAgICBwdXJnZV9wb3N0Z3Jlc3FsCiAgICBmaQoKICAgIGVj
aG8gIiIKICAgIGVjaG8gLWUgIuWNuOi9veaIkOWKn+OAglxuIgogICAgZWNobyAi5aaC6ZyA6YeN
5paw5a6J6KOF6Z2i5p2/77yM5Y+v5Lul5L2/55So5LiL6Z2i55qE5ZG95Luk77yaIgogICAgZWNo
byAtZSAiJHtncmVlbn1iYXNoIDwoY3VybCAtTHMgaHR0cHM6Ly9yYXcuZ2l0aHVidXNlcmNvbnRl
bnQuY29tL21oc2FuYWVpLzN4LXVpL21hc3Rlci9pbnN0YWxsLnNoKSR7cGxhaW59IgogICAgZWNo
byAiIgogICAgIyBUcmFwIHRoZSBTSUdURVJNIHNpZ25hbAogICAgdHJhcCBkZWxldGVfc2NyaXB0
IFNJR1RFUk0KICAgIGRlbGV0ZV9zY3JpcHQKfQoKcmVzZXRfdXNlcigpIHsKICAgIGNvbmZpcm0g
IuehruWumuimgemHjee9rumdouadv+eahOeUqOaIt+WQjeWSjOWvhueggeWQl++8nyIgIm4iCiAg
ICBpZiBbWyAkPyAhPSAwIF1dOyB0aGVuCiAgICAgICAgaWYgW1sgJCMgPT0gMCBdXTsgdGhlbgog
ICAgICAgICAgICBzaG93X21lbnUKICAgICAgICBmaQogICAgICAgIHJldHVybiAwCiAgICBmaQoK
ICAgIHJlYWQgLXJwICLor7forr7nva7nmbvlvZXnlKjmiLflkI3vvIjnm7TmjqXlm57ovaYgPSDp
mo/mnLrnlJ/miJDvvInvvJoiIGNvbmZpZ19hY2NvdW50CiAgICBbWyAteiAkY29uZmlnX2FjY291
bnQgXV0gJiYgY29uZmlnX2FjY291bnQ9JChnZW5fcmFuZG9tX3N0cmluZyAxMCkKICAgIHJlYWQg
LXJwICLor7forr7nva7nmbvlvZXlr4bnoIHvvIjnm7TmjqXlm57ovaYgPSDpmo/mnLrnlJ/miJDv
vInvvJoiIGNvbmZpZ19wYXNzd29yZAogICAgW1sgLXogJGNvbmZpZ19wYXNzd29yZCBdXSAmJiBj
b25maWdfcGFzc3dvcmQ9JChnZW5fcmFuZG9tX3N0cmluZyAxOCkKCiAgICByZWFkIC1ycCAi5piv
5ZCm5YWz6Zet5b2T5YmN55qE5Lik5q2l6aqM6K+B77yfKHkvbinvvJoiIHR3b0ZhY3RvckNvbmZp
cm0KICAgIGlmIFtbICR0d29GYWN0b3JDb25maXJtICE9ICJ5IiAmJiAkdHdvRmFjdG9yQ29uZmly
bSAhPSAiWSIgXV07IHRoZW4KICAgICAgICAke3h1aV9mb2xkZXJ9L3gtdWkgc2V0dGluZyAtdXNl
cm5hbWUgIiR7Y29uZmlnX2FjY291bnR9IiAtcGFzc3dvcmQgIiR7Y29uZmlnX3Bhc3N3b3JkfSIg
PiAvZGV2L251bGwgMj4mMQogICAgZWxzZQogICAgICAgICR7eHVpX2ZvbGRlcn0veC11aSBzZXR0
aW5nIC11c2VybmFtZSAiJHtjb25maWdfYWNjb3VudH0iIC1wYXNzd29yZCAiJHtjb25maWdfcGFz
c3dvcmR9IiAtcmVzZXRUd29GYWN0b3I9dHJ1ZSA+IC9kZXYvbnVsbCAyPiYxCiAgICAgICAgZWNo
byAtZSAi5Lik5q2l6aqM6K+B5bey5YWz6Zet44CCIgogICAgZmkKCiAgICBlY2hvIC1lICLpnaLm
nb/nmbvlvZXnlKjmiLflkI3lt7Lph43nva7kuLrvvJoke2dyZWVufSAke2NvbmZpZ19hY2NvdW50
fSAke3BsYWlufSIKICAgIGVjaG8gLWUgIumdouadv+eZu+W9leWvhueggeW3sumHjee9ruS4uu+8
miR7Z3JlZW59ICR7Y29uZmlnX3Bhc3N3b3JkfSAke3BsYWlufSIKICAgIGVjaG8gLWUgIiR7Z3Jl
ZW59IOivt+S9v+eUqOaWsOeahOeUqOaIt+WQjeWSjOWvhueggeeZu+W9lemdouadv++8jOW5tueJ
ouiusOWug+S7rO+8gSAke3BsYWlufSIKICAgIGNvbmZpcm1fcmVzdGFydAp9CgpnZW5fcmFuZG9t
X3N0cmluZygpIHsKICAgIGxvY2FsIGxlbmd0aD0iJDEiCiAgICBvcGVuc3NsIHJhbmQgLWJhc2U2
NCAkKChsZW5ndGggKiAyKSkgXAogICAgICAgIHwgdHIgLWRjICdhLXpBLVowLTknIFwKICAgICAg
ICB8IGhlYWQgLWMgIiRsZW5ndGgiCn0KCnJlc2V0X3dlYmJhc2VwYXRoKCkgewogICAgZWNobyAt
ZSAiJHt5ZWxsb3d96YeN572u6Z2i5p2/6K6/6Zeu6Lev5b6EJHtwbGFpbn0iCgogICAgcmVhZCAt
cnAgIuehruWumuimgemHjee9rumdouadv+iuv+mXrui3r+W+hOWQl++8nyh5L24p77yaIiBjb25m
aXJtCiAgICBpZiBbWyAkY29uZmlybSAhPSAieSIgJiYgJGNvbmZpcm0gIT0gIlkiIF1dOyB0aGVu
CiAgICAgICAgZWNobyAtZSAiJHt5ZWxsb3d95bey5Y+W5raI44CCJHtwbGFpbn0iCiAgICAgICAg
cmV0dXJuCiAgICBmaQoKICAgIGNvbmZpZ193ZWJCYXNlUGF0aD0kKGdlbl9yYW5kb21fc3RyaW5n
IDE4KQoKICAgICMgQXBwbHkgdGhlIG5ldyB3ZWIgYmFzZSBwYXRoIHNldHRpbmcKICAgICR7eHVp
X2ZvbGRlcn0veC11aSBzZXR0aW5nIC13ZWJCYXNlUGF0aCAiJHtjb25maWdfd2ViQmFzZVBhdGh9
IiA+IC9kZXYvbnVsbCAyPiYxCgogICAgZWNobyAtZSAi6Z2i5p2/6K6/6Zeu6Lev5b6E5bey6YeN
572u5Li677yaJHtncmVlbn0ke2NvbmZpZ193ZWJCYXNlUGF0aH0ke3BsYWlufSIKICAgIGVjaG8g
LWUgIiR7Z3JlZW596K+35L2/55So5paw55qE6K6/6Zeu6Lev5b6E5omT5byA6Z2i5p2/44CCJHtw
bGFpbn0iCiAgICByZXN0YXJ0Cn0KCnJlc2V0X2NvbmZpZygpIHsKICAgIGNvbmZpcm0gIuehruWu
muimgemHjee9rumdouadv+eahOWFqOmDqOiuvue9ruWQl++8n+i0puWPt+aVsOaNruS4jeS8muS4
ouWkse+8jOeUqOaIt+WQjeWSjOWvhueggeS4jeWPmCIgIm4iCiAgICBpZiBbWyAkPyAhPSAwIF1d
OyB0aGVuCiAgICAgICAgaWYgW1sgJCMgPT0gMCBdXTsgdGhlbgogICAgICAgICAgICBzaG93X21l
bnUKICAgICAgICBmaQogICAgICAgIHJldHVybiAwCiAgICBmaQogICAgJHt4dWlfZm9sZGVyfS94
LXVpIHNldHRpbmcgLXJlc2V0CiAgICBlY2hvIC1lICLpnaLmnb/orr7nva7lt7Llhajpg6jmgaLl
pI3pu5jorqTjgIIiCiAgICByZXN0YXJ0Cn0KCmNoZWNrX2NvbmZpZygpIHsKICAgIGxvY2FsIGlu
Zm89JCgke3h1aV9mb2xkZXJ9L3gtdWkgc2V0dGluZyAtc2hvdyB0cnVlKQogICAgaWYgW1sgJD8g
IT0gMCBdXTsgdGhlbgogICAgICAgIExPR0UgIuivu+WPluW9k+WJjeiuvue9ruWHuumUme+8jOiv
t+afpeeci+aXpeW/lyIKICAgICAgICBzaG93X21lbnUKICAgICAgICByZXR1cm4KICAgIGZpCiAg
ICBMT0dJICIke2luZm99IgoKICAgIGxvY2FsIGRiX2Vudl9maWxlCiAgICBkYl9lbnZfZmlsZT0i
JCh4dWlfZW52X2ZpbGVfcGF0aCkiCiAgICBpZiBbWyAtciAiJGRiX2Vudl9maWxlIiBdXSAmJiBn
cmVwIC1xICdeWFVJX0RCX1RZUEU9cG9zdGdyZXMnICIkZGJfZW52X2ZpbGUiOyB0aGVuCiAgICAg
ICAgbG9jYWwgZHNuCiAgICAgICAgZHNuPSIkKGdyZXAgLUUgJ15YVUlfREJfRFNOPScgIiRkYl9l
bnZfZmlsZSIgfCBoZWFkIC0xIHwgY3V0IC1kPSAtZjItKSIKICAgICAgICBsb2NhbCBkc25fc2Fm
ZQogICAgICAgIGRzbl9zYWZlPSIkKGVjaG8gIiRkc24iIHwgc2VkIC1FICdzfCg6Ly9bXjovQF0r
OilbXkBdK0B8XDEqKioqQHwnKSIKICAgICAgICBlY2hvIC1lICIke2dyZWVufURhdGFiYXNlOiBQ
b3N0Z3JlU1FMIOKAlCAke2Rzbl9zYWZlfSR7cGxhaW59IgogICAgZWxzZQogICAgICAgIGVjaG8g
LWUgIiR7Z3JlZW59RGF0YWJhc2U6IFNRTGl0ZSAoL2V0Yy94LXVpL3gtdWkuZGIpJHtwbGFpbn0i
CiAgICBmaQoKICAgIGxvY2FsIGV4aXN0aW5nX3dlYkJhc2VQYXRoPSQoZWNobyAiJGluZm8iIHwg
Z3JlcCAtRW8gJ3dlYkJhc2VQYXRoOiAuKycgfCBhd2sgJ3twcmludCAkMn0nKQogICAgbG9jYWwg
ZXhpc3RpbmdfcG9ydD0kKGVjaG8gIiRpbmZvIiB8IGdyZXAgLUVvICdwb3J0OiAuKycgfCBhd2sg
J3twcmludCAkMn0nKQogICAgbG9jYWwgZXhpc3RpbmdfY2VydD0kKCR7eHVpX2ZvbGRlcn0veC11
aSBzZXR0aW5nIC1nZXRDZXJ0IHRydWUgfCBncmVwICdjZXJ0OicgfCBhd2sgLUYnOiAnICd7cHJp
bnQgJDJ9JyB8IHRyIC1kICdbOnNwYWNlOl0nKQogICAgbG9jYWwgVVJMX2xpc3RzPSgKICAgICAg
ICAiaHR0cHM6Ly9hcGk0LmlwaWZ5Lm9yZyIKICAgICAgICAiaHR0cHM6Ly9pcHY0LmljYW5oYXpp
cC5jb20iCiAgICAgICAgImh0dHBzOi8vdjQuYXBpLmlwaW5mby5pby9pcCIKICAgICAgICAiaHR0
cHM6Ly9pcHY0Lm15ZXh0ZXJuYWxpcC5jb20vcmF3IgogICAgICAgICJodHRwczovLzQuaWRlbnQu
bWUiCiAgICAgICAgImh0dHBzOi8vY2hlY2staG9zdC5uZXQvaXAiCiAgICApCiAgICBsb2NhbCBz
ZXJ2ZXJfaXA9IiIKICAgIGZvciBpcF9hZGRyZXNzIGluICIke1VSTF9saXN0c1tAXX0iOyBkbwog
ICAgICAgIGxvY2FsIHJlc3BvbnNlPSQoY3VybCAtcyAtdyAiXG4le2h0dHBfY29kZX0iIC0tbWF4
LXRpbWUgMyAiJHtpcF9hZGRyZXNzfSIgMj4gL2Rldi9udWxsKQogICAgICAgIGxvY2FsIGh0dHBf
Y29kZT0kKGVjaG8gIiRyZXNwb25zZSIgfCB0YWlsIC1uMSkKICAgICAgICBsb2NhbCBpcF9yZXN1
bHQ9JChlY2hvICIkcmVzcG9uc2UiIHwgaGVhZCAtbi0xIHwgdHIgLWQgJ1s6c3BhY2U6XSInKQog
ICAgICAgIGlmIFtbICIke2h0dHBfY29kZX0iID09ICIyMDAiICYmICIke2lwX3Jlc3VsdH0iID1+
IF5bMC05XStcLlswLTldK1wuWzAtOV0rXC5bMC05XSskIF1dOyB0aGVuCiAgICAgICAgICAgIHNl
cnZlcl9pcD0iJHtpcF9yZXN1bHR9IgogICAgICAgICAgICBicmVhawogICAgICAgIGZpCiAgICBk
b25lCgogICAgaWYgW1sgLXogIiRzZXJ2ZXJfaXAiIF1dOyB0aGVuCiAgICAgICAgZWNobyAtZSAi
JHt5ZWxsb3d95peg5rOV6Ieq5Yqo6I635Y+W5pyN5Yqh5ZmoIElQ44CCJHtwbGFpbn0iCiAgICAg
ICAgd2hpbGUgW1sgLXogIiRzZXJ2ZXJfaXAiIF1dOyBkbwogICAgICAgICAgICByZWFkIC1ycCAi
6K+36L6T5YWl5pyN5Yqh5Zmo55qE5YWs572RIElQdjQg5Zyw5Z2A77yaIiBzZXJ2ZXJfaXAKICAg
ICAgICAgICAgc2VydmVyX2lwPSIke3NlcnZlcl9pcC8vIC99IgogICAgICAgICAgICBpZiBbWyAh
ICIkc2VydmVyX2lwIiA9fiBeWzAtOV0rXC5bMC05XStcLlswLTldK1wuWzAtOV0rJCBdXTsgdGhl
bgogICAgICAgICAgICAgICAgZWNobyAtZSAiJHtyZWR9SVB2NCDlnLDlnYDmoLzlvI/kuI3lr7nv
vIzor7fph43mlrDovpPlhaXjgIIke3BsYWlufSIKICAgICAgICAgICAgICAgIHNlcnZlcl9pcD0i
IgogICAgICAgICAgICBmaQogICAgICAgIGRvbmUKICAgIGZpCgogICAgaWYgW1sgLW4gIiRleGlz
dGluZ19jZXJ0IiBdXTsgdGhlbgogICAgICAgIGxvY2FsIGRvbWFpbj0kKGJhc2VuYW1lICIkKGRp
cm5hbWUgIiRleGlzdGluZ19jZXJ0IikiKQogICAgICAgICMgVGhlIGNlcnQgZm9sZGVyIG5hbWUg
aXMgb25seSB0aGUgY2VydGlmaWNhdGUncyBmaXJzdCBkb21haW4uIEEKICAgICAgICAjIG11bHRp
ZG9tYWluIChTQU4pIGNlcnRpZmljYXRlIG1heSBiZSBzZXJ2ZWQgdW5kZXIgYW55IG5hbWUgaXQg
Y292ZXJzLAogICAgICAgICMgc28gcmVhZCB0aGUgcmVhbCBuYW1lcyBmcm9tIHRoZSBjZXJ0aWZp
Y2F0ZSBpdHNlbGYgKCM1MDcwKS4KICAgICAgICBsb2NhbCBjZXJ0X3NhbnM9IiIKICAgICAgICBp
ZiBbWyAtZiAiJGV4aXN0aW5nX2NlcnQiIF1dICYmIGNvbW1hbmQgLXYgb3BlbnNzbCA+IC9kZXYv
bnVsbCAyPiYxOyB0aGVuCiAgICAgICAgICAgIGNlcnRfc2Fucz0kKG9wZW5zc2wgeDUwOSAtaW4g
IiRleGlzdGluZ19jZXJ0IiAtbm9vdXQgLWV4dCBzdWJqZWN0QWx0TmFtZSAyPiAvZGV2L251bGwg
XAogICAgICAgICAgICAgICAgfCBncmVwIC1FbyAnRE5TOlteLFs6c3BhY2U6XV0rJyB8IGN1dCAt
ZDogLWYyKQogICAgICAgICAgICBpZiBbWyAtbiAiJGNlcnRfc2FucyIgXV0gJiYgISBlY2hvICIk
Y2VydF9zYW5zIiB8IGdyZXAgLXF4ICIkZG9tYWluIjsgdGhlbgogICAgICAgICAgICAgICAgZG9t
YWluPSQoZWNobyAiJGNlcnRfc2FucyIgfCBoZWFkIC1uMSkKICAgICAgICAgICAgZmkKICAgICAg
ICBmaQoKICAgICAgICBpZiBbWyAiJGRvbWFpbiIgPX4gXlthLXpBLVowLTkuLV0rXC5bYS16QS1a
XXsyLH0kIF1dOyB0aGVuCiAgICAgICAgICAgIGVjaG8gLWUgIiR7Z3JlZW596K6/6Zeu5Zyw5Z2A
77yaaHR0cHM6Ly8ke2RvbWFpbn06JHtleGlzdGluZ19wb3J0fSR7ZXhpc3Rpbmdfd2ViQmFzZVBh
dGh9JHtwbGFpbn0iCiAgICAgICAgZWxzZQogICAgICAgICAgICBlY2hvIC1lICIke2dyZWVufeiu
v+mXruWcsOWdgO+8mmh0dHBzOi8vJHtzZXJ2ZXJfaXB9OiR7ZXhpc3RpbmdfcG9ydH0ke2V4aXN0
aW5nX3dlYkJhc2VQYXRofSR7cGxhaW59IgogICAgICAgIGZpCiAgICAgICAgaWYgW1sgLW4gIiRj
ZXJ0X3NhbnMiICYmICQoZWNobyAiJGNlcnRfc2FucyIgfCB3YyAtbCkgLWd0IDEgXV07IHRoZW4K
ICAgICAgICAgICAgZWNobyAtZSAiJHt5ZWxsb3d96K+B5Lmm5ZCM5pe25YyF5ZCr77yaJHtwbGFp
bn0gJChlY2hvICIkY2VydF9zYW5zIiB8IGdyZXAgLXZ4ICIkZG9tYWluIiB8IHRyICdcbicgJyAn
KSIKICAgICAgICBmaQogICAgZWxzZQogICAgICAgIGVjaG8gLWUgIiR7cmVkfeKaoCDorablkYrv
vJrov5jmsqHmnInphY3nva4gU1NMIOivgeS5pu+8gSR7cGxhaW59IgogICAgICAgIGVjaG8gLWUg
IiR7eWVsbG93feWPr+S7peS4uuacjeWKoeWZqCBJUCDnlLPor7cgTGV0J3MgRW5jcnlwdCDor4Hk
uabvvIjmnInmlYjmnJ/nuqYgNiDlpKnvvIzoh6rliqjnu63mnJ/vvInjgIIke3BsYWlufSIKICAg
ICAgICByZWFkIC1ycCAi546w5Zyo5Li6IElQIOeUs+ivtyBTU0wg6K+B5Lmm5ZCX77yfW3kvTl3v
vJoiIGdlbl9zc2wKICAgICAgICBpZiBbWyAiJGdlbl9zc2wiID09ICJ5IiB8fCAiJGdlbl9zc2wi
ID09ICJZIiBdXTsgdGhlbgogICAgICAgICAgICBzdG9wIDAgPiAvZGV2L251bGwgMj4mMQogICAg
ICAgICAgICBzc2xfY2VydF9pc3N1ZV9mb3JfaXAKICAgICAgICAgICAgaWYgW1sgJD8gLWVxIDAg
XV07IHRoZW4KICAgICAgICAgICAgICAgIGVjaG8gLWUgIiR7Z3JlZW596K6/6Zeu5Zyw5Z2A77ya
aHR0cHM6Ly8ke3NlcnZlcl9pcH06JHtleGlzdGluZ19wb3J0fSR7ZXhpc3Rpbmdfd2ViQmFzZVBh
dGh9JHtwbGFpbn0iCiAgICAgICAgICAgICAgICAjIHNzbF9jZXJ0X2lzc3VlX2Zvcl9pcCBhbHJl
YWR5IHJlc3RhcnRzIHRoZSBwYW5lbCwgYnV0IGVuc3VyZSBpdCdzIHJ1bm5pbmcKICAgICAgICAg
ICAgICAgIHN0YXJ0IDAgPiAvZGV2L251bGwgMj4mMQogICAgICAgICAgICBlbHNlCiAgICAgICAg
ICAgICAgICBMT0dFICJJUCDor4HkuabphY3nva7lpLHotKXjgIIiCiAgICAgICAgICAgICAgICBl
Y2hvIC1lICIke3llbGxvd33lj6/ku6XpgJrov4fkuLvoj5zljZXnrKwgMjAg6aG577yIU1NMIOiv
geS5pueuoeeQhu+8iemHjeivleOAgiR7cGxhaW59IgogICAgICAgICAgICAgICAgc3RhcnQgMCA+
IC9kZXYvbnVsbCAyPiYxCiAgICAgICAgICAgIGZpCiAgICAgICAgZWxzZQogICAgICAgICAgICBl
Y2hvIC1lICIke3llbGxvd33orr/pl67lnLDlnYDvvJpodHRwOi8vJHtzZXJ2ZXJfaXB9OiR7ZXhp
c3RpbmdfcG9ydH0ke2V4aXN0aW5nX3dlYkJhc2VQYXRofSR7cGxhaW59IgogICAgICAgICAgICBl
Y2hvIC1lICIke3llbGxvd33kuLrkuoblronlhajvvIzor7fpgJrov4fkuLvoj5zljZXnrKwgMjAg
6aG577yIU1NMIOivgeS5pueuoeeQhu+8iemFjee9ruivgeS5piR7cGxhaW59IgogICAgICAgIGZp
CiAgICBmaQp9CgpzZXRfcG9ydCgpIHsKICAgIGVjaG8gLW4gIuivt+i+k+WFpeerr+WPo+WPtyBb
MS02NTUzNV3vvJoiCiAgICByZWFkIC1yIHBvcnQKICAgIGlmIFtbIC16ICIke3BvcnR9IiBdXTsg
dGhlbgogICAgICAgIExPR0QgIkNhbmNlbGxlZCIKICAgICAgICBiZWZvcmVfc2hvd19tZW51CiAg
ICBlbHNlCiAgICAgICAgJHt4dWlfZm9sZGVyfS94LXVpIHNldHRpbmcgLXBvcnQgJHtwb3J0fQog
ICAgICAgIGVjaG8gLWUgIuerr+WPo+W3suiuvue9ru+8jOivt+eri+WNs+mHjeWQr+mdouadv++8
jOW5tuS9v+eUqOaWsOerr+WPoyAke2dyZWVufSR7cG9ydH0ke3BsYWlufSDorr/pl67pnaLmnb8i
CiAgICAgICAgY29uZmlybV9yZXN0YXJ0CiAgICBmaQp9CgpzdGFydCgpIHsKICAgIGNoZWNrX3N0
YXR1cwogICAgaWYgW1sgJD8gPT0gMCBdXTsgdGhlbgogICAgICAgIGVjaG8gIiIKICAgICAgICBM
T0dJICLpnaLmnb/lt7LlnKjov5DooYzvvIzml6DpnIDlho3mrKHlkK/liqjvvJvlpoLpnIDph43l
kK/or7fpgInmi6njgIzph43lkK/jgI0iCiAgICBlbHNlCiAgICAgICAgaWYgW1sgIiR7cnVubmlu
Z19pbl9kb2NrZXJ9IiA9PSAidHJ1ZSIgXV07IHRoZW4KICAgICAgICAgICAgTE9HRSAi5a655Zmo
5YaF55qE6Z2i5p2/6L+b56iL5rKh5pyJ6L+Q6KGM44CCIgogICAgICAgICAgICBMT0dJICJEb2Nr
ZXIg5Lit6Z2i5p2/5piv5a655Zmo55qE5Li76L+b56iL77yM6K+36YeN5ZCv5a655Zmo77yaIgog
ICAgICAgICAgICBMT0dJICIgIGRvY2tlciByZXN0YXJ0IDxjb250YWluZXJfbmFtZT4iCiAgICAg
ICAgICAgIGlmIFtbICQjID09IDAgXV07IHRoZW4KICAgICAgICAgICAgICAgIGJlZm9yZV9zaG93
X21lbnUKICAgICAgICAgICAgZmkKICAgICAgICAgICAgcmV0dXJuIDAKICAgICAgICBmaQogICAg
ICAgIGlmIFtbICRyZWxlYXNlID09ICJhbHBpbmUiIF1dOyB0aGVuCiAgICAgICAgICAgIHJjLXNl
cnZpY2UgeC11aSBzdGFydAogICAgICAgIGVsc2UKICAgICAgICAgICAgc3lzdGVtY3RsIHN0YXJ0
IHgtdWkKICAgICAgICBmaQogICAgICAgIHNsZWVwIDIKICAgICAgICBjaGVja19zdGF0dXMKICAg
ICAgICBpZiBbWyAkPyA9PSAwIF1dOyB0aGVuCiAgICAgICAgICAgIExPR0kgIngtdWkg5ZCv5Yqo
5oiQ5YqfIgogICAgICAgIGVsc2UKICAgICAgICAgICAgTE9HRSAi6Z2i5p2/5ZCv5Yqo5aSx6LSl
77yM5Y+v6IO95piv5ZCv5Yqo6LaF6L+H5LqG5Lik56eS77yM6K+356iN5ZCO5p+l55yL5pel5b+X
IgogICAgICAgIGZpCiAgICBmaQoKICAgIGlmIFtbICQjID09IDAgXV07IHRoZW4KICAgICAgICBi
ZWZvcmVfc2hvd19tZW51CiAgICBmaQp9CgpzdG9wKCkgewogICAgY2hlY2tfc3RhdHVzCiAgICBp
ZiBbWyAkPyA9PSAxIF1dOyB0aGVuCiAgICAgICAgZWNobyAiIgogICAgICAgIExPR0kgIumdouad
v+W3suWBnOatou+8jOaXoOmcgOWGjeasoeWBnOatou+8gSIKICAgIGVsc2UKICAgICAgICBpZiBb
WyAiJHtydW5uaW5nX2luX2RvY2tlcn0iID09ICJ0cnVlIiBdXTsgdGhlbgogICAgICAgICAgICBM
T0dJICJEb2NrZXIg5Lit6Z2i5p2/5L2c5Li65a655Zmo55qE5Li76L+b56iL6L+Q6KGM44CCIgog
ICAgICAgICAgICBMT0dJICLlpoLpnIDlgZzmraLvvIzor7flnKjlrr/kuLvmnLrkuIrlgZzmraLl
rrnlmajvvJoiCiAgICAgICAgICAgIExPR0kgIiAgZG9ja2VyIHN0b3AgPGNvbnRhaW5lcl9uYW1l
PiIKICAgICAgICAgICAgaWYgW1sgJCMgPT0gMCBdXTsgdGhlbgogICAgICAgICAgICAgICAgYmVm
b3JlX3Nob3dfbWVudQogICAgICAgICAgICBmaQogICAgICAgICAgICByZXR1cm4gMAogICAgICAg
IGZpCiAgICAgICAgaWYgW1sgJHJlbGVhc2UgPT0gImFscGluZSIgXV07IHRoZW4KICAgICAgICAg
ICAgcmMtc2VydmljZSB4LXVpIHN0b3AKICAgICAgICBlbHNlCiAgICAgICAgICAgIHN5c3RlbWN0
bCBzdG9wIHgtdWkKICAgICAgICBmaQogICAgICAgIHNsZWVwIDIKICAgICAgICBjaGVja19zdGF0
dXMKICAgICAgICBpZiBbWyAkPyA9PSAxIF1dOyB0aGVuCiAgICAgICAgICAgIExPR0kgIngtdWkg
5ZKMIHhyYXkg5bey5oiQ5Yqf5YGc5q2iIgogICAgICAgIGVsc2UKICAgICAgICAgICAgTE9HRSAi
6Z2i5p2/5YGc5q2i5aSx6LSl77yM5Y+v6IO95piv5YGc5q2i6LaF6L+H5LqG5Lik56eS77yM6K+3
56iN5ZCO5p+l55yL5pel5b+XIgogICAgICAgIGZpCiAgICBmaQoKICAgIGlmIFtbICQjID09IDAg
XV07IHRoZW4KICAgICAgICBiZWZvcmVfc2hvd19tZW51CiAgICBmaQp9CgpyZXN0YXJ0KCkgewog
ICAgaWYgW1sgIiR7cnVubmluZ19pbl9kb2NrZXJ9IiA9PSAidHJ1ZSIgXV07IHRoZW4KICAgICAg
ICBpZiBzaWduYWxfeHVpIEhVUDsgdGhlbgogICAgICAgICAgICBzbGVlcCAxCiAgICAgICAgICAg
IHNpZ25hbF94dWkgVVNSMQogICAgICAgICAgICBMT0dJICLlt7LlkJHpnaLmnb/lkowgeHJheSDl
j5HpgIHph43lkK/kv6Hlj7fjgIIiCiAgICAgICAgZWxzZQogICAgICAgICAgICBMT0dFICLmib7k
uI3liLDmraPlnKjov5DooYznmoTpnaLmnb/ov5vnqIvjgIIiCiAgICAgICAgZmkKICAgICAgICBz
bGVlcCAyCiAgICAgICAgY2hlY2tfc3RhdHVzCiAgICAgICAgaWYgW1sgJD8gPT0gMCBdXTsgdGhl
bgogICAgICAgICAgICBMT0dJICJ4LXVpIOWSjCB4cmF5IOmHjeWQr+aIkOWKnyIKICAgICAgICBl
bHNlCiAgICAgICAgICAgIExPR0UgIumdouadv+mHjeWQr+Wksei0pe+8jOivt+eojeWQjuafpeec
i+aXpeW/lyIKICAgICAgICBmaQogICAgICAgIGlmIFtbICQjID09IDAgXV07IHRoZW4KICAgICAg
ICAgICAgYmVmb3JlX3Nob3dfbWVudQogICAgICAgIGZpCiAgICAgICAgcmV0dXJuIDAKICAgIGZp
CiAgICBpZiBbWyAkcmVsZWFzZSA9PSAiYWxwaW5lIiBdXTsgdGhlbgogICAgICAgIHJjLXNlcnZp
Y2UgeC11aSByZXN0YXJ0CiAgICBlbHNlCiAgICAgICAgc3lzdGVtY3RsIHJlc3RhcnQgeC11aQog
ICAgZmkKICAgIHNsZWVwIDIKICAgIGNoZWNrX3N0YXR1cwogICAgaWYgW1sgJD8gPT0gMCBdXTsg
dGhlbgogICAgICAgIExPR0kgIngtdWkg5ZKMIHhyYXkg6YeN5ZCv5oiQ5YqfIgogICAgZWxzZQog
ICAgICAgIExPR0UgIumdouadv+mHjeWQr+Wksei0pe+8jOWPr+iDveaYr+WQr+WKqOi2hei/h+S6
huS4pOenku+8jOivt+eojeWQjuafpeeci+aXpeW/lyIKICAgIGZpCiAgICBpZiBbWyAkIyA9PSAw
IF1dOyB0aGVuCiAgICAgICAgYmVmb3JlX3Nob3dfbWVudQogICAgZmkKfQoKcmVzdGFydF94cmF5
KCkgewogICAgaWYgW1sgIiR7cnVubmluZ19pbl9kb2NrZXJ9IiA9PSAidHJ1ZSIgXV07IHRoZW4K
ICAgICAgICBpZiBzaWduYWxfeHVpIFVTUjE7IHRoZW4KICAgICAgICAgICAgTE9HSSAi5bey5ZCR
IHhyYXkg5Y+R6YCB6YeN5ZCv5L+h5Y+377yM6K+35p+l55yL5pel5b+X56Gu6K6k5piv5ZCm6YeN
5ZCv5oiQ5YqfIgogICAgICAgIGVsc2UKICAgICAgICAgICAgTE9HRSAi5om+5LiN5Yiw5q2j5Zyo
6L+Q6KGM55qE6Z2i5p2/6L+b56iL44CCIgogICAgICAgIGZpCiAgICAgICAgc2xlZXAgMgogICAg
ICAgIHNob3dfeHJheV9zdGF0dXMKICAgICAgICBpZiBbWyAkIyA9PSAwIF1dOyB0aGVuCiAgICAg
ICAgICAgIGJlZm9yZV9zaG93X21lbnUKICAgICAgICBmaQogICAgICAgIHJldHVybiAwCiAgICBm
aQogICAgaWYgW1sgJHJlbGVhc2UgPT0gImFscGluZSIgXV07IHRoZW4KICAgICAgICByYy1zZXJ2
aWNlIHgtdWkgcmVsb2FkCiAgICBlbHNlCiAgICAgICAgc3lzdGVtY3RsIHJlbG9hZCB4LXVpCiAg
ICBmaQogICAgTE9HSSAi5bey5ZCRIHhyYXkg5Y+R6YCB6YeN5ZCv5L+h5Y+377yM6K+35p+l55yL
5pel5b+X56Gu6K6k5piv5ZCm6YeN5ZCv5oiQ5YqfIgogICAgc2xlZXAgMgogICAgc2hvd194cmF5
X3N0YXR1cwogICAgaWYgW1sgJCMgPT0gMCBdXTsgdGhlbgogICAgICAgIGJlZm9yZV9zaG93X21l
bnUKICAgIGZpCn0KCnN0YXR1cygpIHsKICAgIGlmIFtbICIke3J1bm5pbmdfaW5fZG9ja2VyfSIg
PT0gInRydWUiIF1dOyB0aGVuCiAgICAgICAgc2hvd19zdGF0dXMKICAgICAgICBpZiBbWyAkIyA9
PSAwIF1dOyB0aGVuCiAgICAgICAgICAgIGJlZm9yZV9zaG93X21lbnUKICAgICAgICBmaQogICAg
ICAgIHJldHVybiAwCiAgICBmaQogICAgaWYgW1sgJHJlbGVhc2UgPT0gImFscGluZSIgXV07IHRo
ZW4KICAgICAgICByYy1zZXJ2aWNlIHgtdWkgc3RhdHVzCiAgICBlbHNlCiAgICAgICAgc3lzdGVt
Y3RsIHN0YXR1cyB4LXVpIC1sCiAgICBmaQogICAgaWYgW1sgJCMgPT0gMCBdXTsgdGhlbgogICAg
ICAgIGJlZm9yZV9zaG93X21lbnUKICAgIGZpCn0KCmVuYWJsZSgpIHsKICAgIGlmIFtbICIke3J1
bm5pbmdfaW5fZG9ja2VyfSIgPT0gInRydWUiIF1dOyB0aGVuCiAgICAgICAgTE9HSSAi5byA5py6
6Ieq5ZCv55SxIERvY2tlciDnmoTph43lkK/nrZbnlaXmjqfliLbvvIjkvovlpoIgZG9ja2VyLWNv
bXBvc2UueW1sIOmHjOeahCAncmVzdGFydDogdW5sZXNzLXN0b3BwZWQn77yJ44CCIgogICAgICAg
IExPR0kgIuWuueWZqOWGheayoeacieWPr+iuvue9rueahOacjeWKoeOAgiIKICAgICAgICBpZiBb
WyAkIyA9PSAwIF1dOyB0aGVuCiAgICAgICAgICAgIGJlZm9yZV9zaG93X21lbnUKICAgICAgICBm
aQogICAgICAgIHJldHVybiAwCiAgICBmaQogICAgaWYgW1sgJHJlbGVhc2UgPT0gImFscGluZSIg
XV07IHRoZW4KICAgICAgICByYy11cGRhdGUgYWRkIHgtdWkgZGVmYXVsdAogICAgZWxzZQogICAg
ICAgIHN5c3RlbWN0bCBlbmFibGUgeC11aQogICAgZmkKICAgIGlmIFtbICQ/ID09IDAgXV07IHRo
ZW4KICAgICAgICBMT0dJICLlt7Lorr7nva4geC11aSDlvIDmnLroh6rlkK8iCiAgICBlbHNlCiAg
ICAgICAgTE9HRSAi6K6+572uIHgtdWkg5byA5py66Ieq5ZCv5aSx6LSlIgogICAgZmkKCiAgICBp
ZiBbWyAkIyA9PSAwIF1dOyB0aGVuCiAgICAgICAgYmVmb3JlX3Nob3dfbWVudQogICAgZmkKfQoK
ZGlzYWJsZSgpIHsKICAgIGlmIFtbICIke3J1bm5pbmdfaW5fZG9ja2VyfSIgPT0gInRydWUiIF1d
OyB0aGVuCiAgICAgICAgTE9HSSAi5byA5py66Ieq5ZCv55SxIERvY2tlciDnmoTph43lkK/nrZbn
laXmjqfliLbvvIjkvovlpoIgZG9ja2VyLWNvbXBvc2UueW1sIOmHjOeahCAncmVzdGFydDogdW5s
ZXNzLXN0b3BwZWQn77yJ44CCIgogICAgICAgIExPR0kgIuWcqOWuv+S4u+acuuS4iuaKiuWuueWZ
qOiuvue9ruS4uiAncmVzdGFydDogbm8nIOWNs+WPr+WFs+mXreiHquWQr+OAgiIKICAgICAgICBp
ZiBbWyAkIyA9PSAwIF1dOyB0aGVuCiAgICAgICAgICAgIGJlZm9yZV9zaG93X21lbnUKICAgICAg
ICBmaQogICAgICAgIHJldHVybiAwCiAgICBmaQogICAgaWYgW1sgJHJlbGVhc2UgPT0gImFscGlu
ZSIgXV07IHRoZW4KICAgICAgICByYy11cGRhdGUgZGVsIHgtdWkKICAgIGVsc2UKICAgICAgICBz
eXN0ZW1jdGwgZGlzYWJsZSB4LXVpCiAgICBmaQogICAgaWYgW1sgJD8gPT0gMCBdXTsgdGhlbgog
ICAgICAgIExPR0kgIuW3suWPlua2iCB4LXVpIOW8gOacuuiHquWQryIKICAgIGVsc2UKICAgICAg
ICBMT0dFICLlj5bmtoggeC11aSDlvIDmnLroh6rlkK/lpLHotKUiCiAgICBmaQoKICAgIGlmIFtb
ICQjID09IDAgXV07IHRoZW4KICAgICAgICBiZWZvcmVfc2hvd19tZW51CiAgICBmaQp9CgpzaG93
X2xvZygpIHsKICAgIGlmIFtbICRyZWxlYXNlID09ICJhbHBpbmUiIF1dOyB0aGVuCiAgICAgICAg
ZWNobyAtZSAiJHtncmVlbn1cdDEuJHtwbGFpbn0g6LCD6K+V5pel5b+XIgogICAgICAgIGVjaG8g
LWUgIiR7Z3JlZW59XHQwLiR7cGxhaW59IOi/lOWbnuS4u+iPnOWNlSIKICAgICAgICByZWFkIC1y
cCAi6K+36YCJ5oup77yaIiBjaG9pY2UKCiAgICAgICAgY2FzZSAiJGNob2ljZSIgaW4KICAgICAg
ICAgICAgMCkKICAgICAgICAgICAgICAgIHNob3dfbWVudQogICAgICAgICAgICAgICAgOzsKICAg
ICAgICAgICAgMSkKICAgICAgICAgICAgICAgIGdyZXAgLUYgJ3gtdWlbJyAvdmFyL2xvZy9tZXNz
YWdlcwogICAgICAgICAgICAgICAgaWYgW1sgJCMgPT0gMCBdXTsgdGhlbgogICAgICAgICAgICAg
ICAgICAgIGJlZm9yZV9zaG93X21lbnUKICAgICAgICAgICAgICAgIGZpCiAgICAgICAgICAgICAg
ICA7OwogICAgICAgICAgICAqKQogICAgICAgICAgICAgICAgZWNobyAtZSAiJHtyZWR96YCJ6aG5
5peg5pWI77yM6K+36L6T5YWl5q2j56Gu55qE5pWw5a2X44CCJHtwbGFpbn1cbiIKICAgICAgICAg
ICAgICAgIHNob3dfbG9nCiAgICAgICAgICAgICAgICA7OwogICAgICAgIGVzYWMKICAgIGVsc2UK
ICAgICAgICBlY2hvIC1lICIke2dyZWVufVx0MS4ke3BsYWlufSDosIPor5Xml6Xlv5ciCiAgICAg
ICAgZWNobyAtZSAiJHtncmVlbn1cdDIuJHtwbGFpbn0g5riF56m65YWo6YOo5pel5b+XIgogICAg
ICAgIGVjaG8gLWUgIiR7Z3JlZW59XHQwLiR7cGxhaW59IOi/lOWbnuS4u+iPnOWNlSIKICAgICAg
ICByZWFkIC1ycCAi6K+36YCJ5oup77yaIiBjaG9pY2UKCiAgICAgICAgY2FzZSAiJGNob2ljZSIg
aW4KICAgICAgICAgICAgMCkKICAgICAgICAgICAgICAgIHNob3dfbWVudQogICAgICAgICAgICAg
ICAgOzsKICAgICAgICAgICAgMSkKICAgICAgICAgICAgICAgIGpvdXJuYWxjdGwgLXUgeC11aSAt
ZSAtLW5vLXBhZ2VyIC1mIC1wIGRlYnVnCiAgICAgICAgICAgICAgICBpZiBbWyAkIyA9PSAwIF1d
OyB0aGVuCiAgICAgICAgICAgICAgICAgICAgYmVmb3JlX3Nob3dfbWVudQogICAgICAgICAgICAg
ICAgZmkKICAgICAgICAgICAgICAgIDs7CiAgICAgICAgICAgIDIpCiAgICAgICAgICAgICAgICBz
dWRvIGpvdXJuYWxjdGwgLS1yb3RhdGUKICAgICAgICAgICAgICAgIHN1ZG8gam91cm5hbGN0bCAt
LXZhY3V1bS10aW1lPTFzCiAgICAgICAgICAgICAgICBlY2hvICLml6Xlv5flt7Llhajpg6jmuIXn
qbrjgIIiCiAgICAgICAgICAgICAgICByZXN0YXJ0CiAgICAgICAgICAgICAgICA7OwogICAgICAg
ICAgICAqKQogICAgICAgICAgICAgICAgZWNobyAtZSAiJHtyZWR96YCJ6aG55peg5pWI77yM6K+3
6L6T5YWl5q2j56Gu55qE5pWw5a2X44CCJHtwbGFpbn1cbiIKICAgICAgICAgICAgICAgIHNob3df
bG9nCiAgICAgICAgICAgICAgICA7OwogICAgICAgIGVzYWMKICAgIGZpCn0KCmJicl9tZW51KCkg
ewogICAgZWNobyAtZSAiJHtncmVlbn1cdDEuJHtwbGFpbn0g5byA5ZCvIEJCUiIKICAgIGVjaG8g
LWUgIiR7Z3JlZW59XHQyLiR7cGxhaW59IOWFs+mXrSBCQlIiCiAgICBlY2hvIC1lICIke2dyZWVu
fVx0MC4ke3BsYWlufSDov5Tlm57kuLvoj5zljZUiCiAgICByZWFkIC1ycCAi6K+36YCJ5oup77ya
IiBjaG9pY2UKICAgIGNhc2UgIiRjaG9pY2UiIGluCiAgICAgICAgMCkKICAgICAgICAgICAgc2hv
d19tZW51CiAgICAgICAgICAgIDs7CiAgICAgICAgMSkKICAgICAgICAgICAgZW5hYmxlX2Jicgog
ICAgICAgICAgICBiYnJfbWVudQogICAgICAgICAgICA7OwogICAgICAgIDIpCiAgICAgICAgICAg
IGRpc2FibGVfYmJyCiAgICAgICAgICAgIGJicl9tZW51CiAgICAgICAgICAgIDs7CiAgICAgICAg
KikKICAgICAgICAgICAgZWNobyAtZSAiJHtyZWR96YCJ6aG55peg5pWI77yM6K+36L6T5YWl5q2j
56Gu55qE5pWw5a2X44CCJHtwbGFpbn1cbiIKICAgICAgICAgICAgYmJyX21lbnUKICAgICAgICAg
ICAgOzsKICAgIGVzYWMKfQoKZGlzYWJsZV9iYnIoKSB7CgogICAgaWYgW1sgJChzeXNjdGwgLW4g
bmV0LmlwdjQudGNwX2Nvbmdlc3Rpb25fY29udHJvbCkgIT0gImJiciIgXV0gfHwgW1sgISAkKHN5
c2N0bCAtbiBuZXQuY29yZS5kZWZhdWx0X3FkaXNjKSA9fiBeKGZxfGNha2UpJCBdXTsgdGhlbgog
ICAgICAgIGVjaG8gLWUgIiR7eWVsbG93fUJCUiDnm67liY3msqHmnInlvIDlkK/jgIIke3BsYWlu
fSIKICAgICAgICBiZWZvcmVfc2hvd19tZW51CiAgICBmaQoKICAgIGlmIFsgLWYgIi9ldGMvc3lz
Y3RsLmQvOTktYmJyLXgtdWkuY29uZiIgXTsgdGhlbgogICAgICAgIG9sZF9zZXR0aW5ncz0kKGhl
YWQgLTEgL2V0Yy9zeXNjdGwuZC85OS1iYnIteC11aS5jb25mIHwgdHIgLWQgJyMnKQogICAgICAg
ICMgc3lzY3RsIC13IGFscmVhZHkgcmVzdG9yZXMgdGhlIGxpdmUgdmFsdWVzLCBzbyBubyBgc3lz
Y3RsIC0tc3lzdGVtYAogICAgICAgICMgYWZ0ZXJ3YXJkcyDigJQgaXQgd291bGQgcmUtYXBwbHkg
ZXZlcnkgc3lzY3RsIGZpbGUgb24gdGhlIGhvc3QgYW5kCiAgICAgICAgIyBzdXJmYWNlIHVucmVs
YXRlZCBlcnJvcnMgZnJvbSB0aGUgZGlzdHJvJ3Mgb3duIGRlZmF1bHRzIChzZWUgaXNzdWUgIzUx
NjApCiAgICAgICAgc3lzY3RsIC13IG5ldC5jb3JlLmRlZmF1bHRfcWRpc2M9IiR7b2xkX3NldHRp
bmdzJToqfSIKICAgICAgICBzeXNjdGwgLXcgbmV0LmlwdjQudGNwX2Nvbmdlc3Rpb25fY29udHJv
bD0iJHtvbGRfc2V0dGluZ3MjKjp9IgogICAgICAgIHJtIC9ldGMvc3lzY3RsLmQvOTktYmJyLXgt
dWkuY29uZgogICAgZWxzZQogICAgICAgICMgUmVwbGFjZSBCQlIgd2l0aCBDVUJJQyBjb25maWd1
cmF0aW9ucwogICAgICAgIGlmIFsgLWYgIi9ldGMvc3lzY3RsLmNvbmYiIF07IHRoZW4KICAgICAg
ICAgICAgc2VkIC1pICdzL25ldC5jb3JlLmRlZmF1bHRfcWRpc2M9ZnEvbmV0LmNvcmUuZGVmYXVs
dF9xZGlzYz1wZmlmb19mYXN0LycgL2V0Yy9zeXNjdGwuY29uZgogICAgICAgICAgICBzZWQgLWkg
J3MvbmV0LmlwdjQudGNwX2Nvbmdlc3Rpb25fY29udHJvbD1iYnIvbmV0LmlwdjQudGNwX2Nvbmdl
c3Rpb25fY29udHJvbD1jdWJpYy8nIC9ldGMvc3lzY3RsLmNvbmYKICAgICAgICAgICAgc3lzY3Rs
IC1wCiAgICAgICAgZmkKICAgIGZpCgogICAgaWYgW1sgJChzeXNjdGwgLW4gbmV0LmlwdjQudGNw
X2Nvbmdlc3Rpb25fY29udHJvbCkgIT0gImJiciIgXV07IHRoZW4KICAgICAgICBlY2hvIC1lICIk
e2dyZWVufeW3suaKiiBCQlIg5o2i5ZueIENVQklD44CCJHtwbGFpbn0iCiAgICBlbHNlCiAgICAg
ICAgZWNobyAtZSAiJHtyZWR95o2i5ZueIENVQklDIOWksei0pe+8jOivt+ajgOafpeezu+e7n+mF
jee9ruOAgiR7cGxhaW59IgogICAgZmkKfQoKZW5hYmxlX2JicigpIHsKICAgIGlmIFtbICQoc3lz
Y3RsIC1uIG5ldC5pcHY0LnRjcF9jb25nZXN0aW9uX2NvbnRyb2wpID09ICJiYnIiIF1dICYmIFtb
ICQoc3lzY3RsIC1uIG5ldC5jb3JlLmRlZmF1bHRfcWRpc2MpID1+IF4oZnF8Y2FrZSkkIF1dOyB0
aGVuCiAgICAgICAgZWNobyAtZSAiJHtncmVlbn1CQlIg5bey57uP5piv5byA5ZCv54q25oCB77yB
JHtwbGFpbn0iCiAgICAgICAgYmVmb3JlX3Nob3dfbWVudQogICAgZmkKCiAgICAjIEVuYWJsZSBC
QlIKICAgIGlmIFsgLWQgIi9ldGMvc3lzY3RsLmQvIiBdOyB0aGVuCiAgICAgICAgewogICAgICAg
ICAgICBlY2hvICIjJChzeXNjdGwgLW4gbmV0LmNvcmUuZGVmYXVsdF9xZGlzYyk6JChzeXNjdGwg
LW4gbmV0LmlwdjQudGNwX2Nvbmdlc3Rpb25fY29udHJvbCkiCiAgICAgICAgICAgIGVjaG8gIm5l
dC5jb3JlLmRlZmF1bHRfcWRpc2MgPSBmcSIKICAgICAgICAgICAgZWNobyAibmV0LmlwdjQudGNw
X2Nvbmdlc3Rpb25fY29udHJvbCA9IGJiciIKICAgICAgICB9ID4gIi9ldGMvc3lzY3RsLmQvOTkt
YmJyLXgtdWkuY29uZiIKICAgICAgICBpZiBbIC1mICIvZXRjL3N5c2N0bC5jb25mIiBdOyB0aGVu
CiAgICAgICAgICAgICMgQmFja3VwIG9sZCBzZXR0aW5ncyBmcm9tIHN5c2N0bC5jb25mLCBpZiBh
bnkKICAgICAgICAgICAgc2VkIC1pICdzL15uZXQuY29yZS5kZWZhdWx0X3FkaXNjLyMgJi8nIC9l
dGMvc3lzY3RsLmNvbmYKICAgICAgICAgICAgc2VkIC1pICdzL15uZXQuaXB2NC50Y3BfY29uZ2Vz
dGlvbl9jb250cm9sLyMgJi8nIC9ldGMvc3lzY3RsLmNvbmYKICAgICAgICBmaQogICAgICAgICMg
QXBwbHkgb25seSBvdXIgY29uZmlnIGZpbGU7IGBzeXNjdGwgLS1zeXN0ZW1gIHdvdWxkIHJlLWFw
cGx5IGV2ZXJ5CiAgICAgICAgIyBzeXNjdGwgZmlsZSBvbiB0aGUgaG9zdCBhbmQgc3VyZmFjZSB1
bnJlbGF0ZWQgZXJyb3JzIGZyb20gdGhlIGRpc3RybydzCiAgICAgICAgIyBvd24gZGVmYXVsdHMg
KHNlZSBpc3N1ZSAjNTE2MCkKICAgICAgICBzeXNjdGwgLXAgL2V0Yy9zeXNjdGwuZC85OS1iYnIt
eC11aS5jb25mCiAgICBlbHNlCiAgICAgICAgc2VkIC1pICcvbmV0LmNvcmUuZGVmYXVsdF9xZGlz
Yy9kJyAvZXRjL3N5c2N0bC5jb25mCiAgICAgICAgc2VkIC1pICcvbmV0LmlwdjQudGNwX2Nvbmdl
c3Rpb25fY29udHJvbC9kJyAvZXRjL3N5c2N0bC5jb25mCiAgICAgICAgZWNobyAibmV0LmNvcmUu
ZGVmYXVsdF9xZGlzYz1mcSIgfCB0ZWUgLWEgL2V0Yy9zeXNjdGwuY29uZgogICAgICAgIGVjaG8g
Im5ldC5pcHY0LnRjcF9jb25nZXN0aW9uX2NvbnRyb2w9YmJyIiB8IHRlZSAtYSAvZXRjL3N5c2N0
bC5jb25mCiAgICAgICAgc3lzY3RsIC1wCiAgICBmaQoKICAgICMgVmVyaWZ5IHRoYXQgQkJSIGlz
IGVuYWJsZWQKICAgIGlmIFtbICQoc3lzY3RsIC1uIG5ldC5pcHY0LnRjcF9jb25nZXN0aW9uX2Nv
bnRyb2wpID09ICJiYnIiIF1dOyB0aGVuCiAgICAgICAgZWNobyAtZSAiJHtncmVlbn1CQlIg5byA
5ZCv5oiQ5Yqf44CCJHtwbGFpbn0iCiAgICBlbHNlCiAgICAgICAgZWNobyAtZSAiJHtyZWR9QkJS
IOW8gOWQr+Wksei0pe+8jOivt+ajgOafpeezu+e7n+mFjee9ruOAgiR7cGxhaW59IgogICAgZmkK
fQoKdXBkYXRlX3NoZWxsKCkgewogICAgaWYgcmVwbGFjZV94dWlfc2NyaXB0ICIkKGluc3RhbGxl
ZF9zY3JpcHRfdXJsKSIgInRydWUiOyB0aGVuCiAgICAgICAgTE9HSSAi6ISa5pys5pu05paw5oiQ
5Yqf77yM6K+36YeN5paw6L+Q6KGMIgogICAgICAgIGJlZm9yZV9zaG93X21lbnUKICAgIGVsc2UK
ICAgICAgICBlY2hvICIiCiAgICAgICAgTE9HRSAi6ISa5pys5LiL6L295aSx6LSl77yM6K+35qOA
5p+l5pyN5Yqh5Zmo6IO95ZCm6K6/6ZeuIEdpdEh1YiIKICAgICAgICBiZWZvcmVfc2hvd19tZW51
CiAgICBmaQp9Cgp4dWlfcGlkKCkgewogICAgcHMgLWVmIDI+IC9kZXYvbnVsbCB8IGdyZXAgLUYg
IiR7eHVpX2ZvbGRlcn0veC11aSIgfCBncmVwIC12IGdyZXAgfCBhd2sgJ05SPT0xIHtwcmludCAk
MX0nCn0KCnNpZ25hbF94dWkoKSB7CiAgICBsb2NhbCBzaWc9IiQxIiBwaWQKICAgIHBpZD0iJCh4
dWlfcGlkKSIKICAgIGlmIFtbIC16ICIke3BpZH0iIF1dOyB0aGVuCiAgICAgICAgcmV0dXJuIDEK
ICAgIGZpCiAgICBraWxsIC0iJHtzaWd9IiAiJHtwaWR9IiAyPiAvZGV2L251bGwKfQoKIyAwOiBy
dW5uaW5nLCAxOiBub3QgcnVubmluZywgMjogbm90IGluc3RhbGxlZApjaGVja19zdGF0dXMoKSB7
CiAgICBpZiBbWyAiJHtydW5uaW5nX2luX2RvY2tlcn0iID09ICJ0cnVlIiBdXTsgdGhlbgogICAg
ICAgIGlmIFtbICEgLXggIiR7eHVpX2ZvbGRlcn0veC11aSIgXV07IHRoZW4KICAgICAgICAgICAg
cmV0dXJuIDIKICAgICAgICBmaQogICAgICAgIGlmIFtbIC1uICIkKHh1aV9waWQpIiBdXTsgdGhl
bgogICAgICAgICAgICByZXR1cm4gMAogICAgICAgIGVsc2UKICAgICAgICAgICAgcmV0dXJuIDEK
ICAgICAgICBmaQogICAgZmkKICAgIGlmIFtbICRyZWxlYXNlID09ICJhbHBpbmUiIF1dOyB0aGVu
CiAgICAgICAgaWYgW1sgISAtZiAvZXRjL2luaXQuZC94LXVpIF1dOyB0aGVuCiAgICAgICAgICAg
IHJldHVybiAyCiAgICAgICAgZmkKICAgICAgICBpZiBbWyAkKHJjLXNlcnZpY2UgeC11aSBzdGF0
dXMgfCBncmVwIC1GICdzdGF0dXM6IHN0YXJ0ZWQnIC1jKSA9PSAxIF1dOyB0aGVuCiAgICAgICAg
ICAgIHJldHVybiAwCiAgICAgICAgZWxzZQogICAgICAgICAgICByZXR1cm4gMQogICAgICAgIGZp
CiAgICBlbHNlCiAgICAgICAgaWYgW1sgISAtZiAke3h1aV9zZXJ2aWNlfS94LXVpLnNlcnZpY2Ug
XV07IHRoZW4KICAgICAgICAgICAgcmV0dXJuIDIKICAgICAgICBmaQogICAgICAgIHRlbXA9JChz
eXN0ZW1jdGwgc2hvdyAtLXByb3BlcnR5PVN1YlN0YXRlIHgtdWkpCiAgICAgICAgdGVtcD0ke3Rl
bXAjU3ViU3RhdGU9fQogICAgICAgIGlmIFtbICIke3RlbXB9IiA9PSAicnVubmluZyIgXV07IHRo
ZW4KICAgICAgICAgICAgcmV0dXJuIDAKICAgICAgICBlbHNlCiAgICAgICAgICAgIHJldHVybiAx
CiAgICAgICAgZmkKICAgIGZpCn0KCmNoZWNrX2VuYWJsZWQoKSB7CiAgICBpZiBbWyAkcmVsZWFz
ZSA9PSAiYWxwaW5lIiBdXTsgdGhlbgogICAgICAgIGlmIFtbICQocmMtdXBkYXRlIHNob3cgfCBn
cmVwIC1GICd4LXVpJyB8IGdyZXAgZGVmYXVsdCAtYykgPT0gMSBdXTsgdGhlbgogICAgICAgICAg
ICByZXR1cm4gMAogICAgICAgIGVsc2UKICAgICAgICAgICAgcmV0dXJuIDEKICAgICAgICBmaQog
ICAgZWxzZQogICAgICAgIHRlbXA9JChzeXN0ZW1jdGwgaXMtZW5hYmxlZCB4LXVpKQogICAgICAg
IGlmIFtbICIke3RlbXB9IiA9PSAiZW5hYmxlZCIgXV07IHRoZW4KICAgICAgICAgICAgcmV0dXJu
IDAKICAgICAgICBlbHNlCiAgICAgICAgICAgIHJldHVybiAxCiAgICAgICAgZmkKICAgIGZpCn0K
CmNoZWNrX3VuaW5zdGFsbCgpIHsKICAgIGNoZWNrX3N0YXR1cwogICAgaWYgW1sgJD8gIT0gMiBd
XTsgdGhlbgogICAgICAgIGVjaG8gIiIKICAgICAgICBMT0dFICLpnaLmnb/lt7Llronoo4XvvIzo
r7fli7/ph43lpI3lronoo4UiCiAgICAgICAgaWYgW1sgJCMgPT0gMCBdXTsgdGhlbgogICAgICAg
ICAgICBiZWZvcmVfc2hvd19tZW51CiAgICAgICAgZmkKICAgICAgICByZXR1cm4gMQogICAgZWxz
ZQogICAgICAgIHJldHVybiAwCiAgICBmaQp9CgpjaGVja19pbnN0YWxsKCkgewogICAgY2hlY2tf
c3RhdHVzCiAgICBpZiBbWyAkPyA9PSAyIF1dOyB0aGVuCiAgICAgICAgZWNobyAiIgogICAgICAg
IExPR0UgIuivt+WFiOWuieijhemdouadvyIKICAgICAgICBpZiBbWyAkIyA9PSAwIF1dOyB0aGVu
CiAgICAgICAgICAgIGJlZm9yZV9zaG93X21lbnUKICAgICAgICBmaQogICAgICAgIHJldHVybiAx
CiAgICBlbHNlCiAgICAgICAgcmV0dXJuIDAKICAgIGZpCn0KCnNob3dfc3RhdHVzKCkgewogICAg
Y2hlY2tfc3RhdHVzCiAgICBjYXNlICQ/IGluCiAgICAgICAgMCkKICAgICAgICAgICAgZWNobyAt
ZSAi6Z2i5p2/54q25oCB77yaJHtncmVlbn3ov5DooYzkuK0ke3BsYWlufSIKICAgICAgICAgICAg
c2hvd19lbmFibGVfc3RhdHVzCiAgICAgICAgICAgIDs7CiAgICAgICAgMSkKICAgICAgICAgICAg
ZWNobyAtZSAi6Z2i5p2/54q25oCB77yaJHt5ZWxsb3d95pyq6L+Q6KGMJHtwbGFpbn0iCiAgICAg
ICAgICAgIHNob3dfZW5hYmxlX3N0YXR1cwogICAgICAgICAgICA7OwogICAgICAgIDIpCiAgICAg
ICAgICAgIGVjaG8gLWUgIumdouadv+eKtuaAge+8miR7cmVkfeacquWuieijhSR7cGxhaW59Igog
ICAgICAgICAgICA7OwogICAgZXNhYwogICAgc2hvd194cmF5X3N0YXR1cwogICAgc2hvd19tdHBy
b3RvX3N0YXR1cwp9CgpzaG93X2VuYWJsZV9zdGF0dXMoKSB7CiAgICBpZiBbWyAiJHtydW5uaW5n
X2luX2RvY2tlcn0iID09ICJ0cnVlIiBdXTsgdGhlbgogICAgICAgIGVjaG8gLWUgIuW8gOacuuiH
quWQr++8miR7Z3JlZW5955SxIERvY2tlciDnrqHnkIYke3BsYWlufSIKICAgICAgICByZXR1cm4K
ICAgIGZpCiAgICBjaGVja19lbmFibGVkCiAgICBpZiBbWyAkPyA9PSAwIF1dOyB0aGVuCiAgICAg
ICAgZWNobyAtZSAi5byA5py66Ieq5ZCv77yaJHtncmVlbn3mmK8ke3BsYWlufSIKICAgIGVsc2UK
ICAgICAgICBlY2hvIC1lICLlvIDmnLroh6rlkK/vvJoke3JlZH3lkKYke3BsYWlufSIKICAgIGZp
Cn0KCmNoZWNrX3hyYXlfc3RhdHVzKCkgewogICAgY291bnQ9JChwcyAtZWYgfCBncmVwICJ4cmF5
LWxpbnV4IiB8IGdyZXAgLXYgImdyZXAiIHwgd2MgLWwpCiAgICBpZiBbWyBjb3VudCAtbmUgMCBd
XTsgdGhlbgogICAgICAgIHJldHVybiAwCiAgICBlbHNlCiAgICAgICAgcmV0dXJuIDEKICAgIGZp
Cn0KCnNob3dfeHJheV9zdGF0dXMoKSB7CiAgICBjaGVja194cmF5X3N0YXR1cwogICAgaWYgW1sg
JD8gPT0gMCBdXTsgdGhlbgogICAgICAgIGVjaG8gLWUgInhyYXkg54q25oCB77yaJHtncmVlbn3o
v5DooYzkuK0ke3BsYWlufSIKICAgIGVsc2UKICAgICAgICBlY2hvIC1lICJ4cmF5IOeKtuaAge+8
miR7cmVkfeacqui/kOihjCR7cGxhaW59IgogICAgZmkKfQoKIyBzaG93X210cHJvdG9fc3RhdHVz
IHJlcG9ydHMgZWFjaCBtdHByb3RvIGluYm91bmQncyBtdGcgc2lkZWNhciAob25lIHByb2Nlc3Mg
cGVyCiMgaW5ib3VuZCwgcnVuIG91dHNpZGUgeHJheSkuIFNpbGVudCB3aGVuIG5vIG10cHJvdG8g
aW5ib3VuZCBpcyBjb25maWd1cmVkLgpzaG93X210cHJvdG9fc3RhdHVzKCkgewogICAgbG9jYWwg
Y2ZnX2Rpcj0iJHt4dWlfZm9sZGVyfS9iaW4vbXRwcm90byIKICAgIGxvY2FsIGNmZ3M9KCkKICAg
IGlmIFtbIC1kICIke2NmZ19kaXJ9IiBdXTsgdGhlbgogICAgICAgIGZvciBmIGluICIke2NmZ19k
aXJ9Ii9tdGctKi50b21sOyBkbwogICAgICAgICAgICBbWyAtZSAiJGYiIF1dICYmIGNmZ3MrPSgi
JGYiKQogICAgICAgIGRvbmUKICAgIGZpCiAgICBbWyAkeyNjZmdzW0BdfSAtZXEgMCBdXSAmJiBy
ZXR1cm4KCiAgICBsb2NhbCBydW5uaW5nCiAgICBydW5uaW5nPSQocHMgLWVmIHwgZ3JlcCAibXRn
LWxpbnV4IiB8IGdyZXAgLXYgImdyZXAiIHwgZ3JlcCAtb0UgJ210Zy1bMC05XStcLnRvbWwnKQog
ICAgZm9yIGYgaW4gIiR7Y2Znc1tAXX0iOyBkbwogICAgICAgIGxvY2FsIG5hbWUgaWQgYmluZAog
ICAgICAgIG5hbWU9JChiYXNlbmFtZSAiJGYiKQogICAgICAgIGlkPSQoZWNobyAiJHtuYW1lfSIg
fCBzZWQgLUUgJ3MvbXRnLShbMC05XSspXC50b21sL1wxLycpCiAgICAgICAgYmluZD0kKGdyZXAg
LUUgJ15bWzpzcGFjZTpdXSpiaW5kLXRvJyAiJGYiIHwgaGVhZCAtMSB8IGN1dCAtZCciJyAtZjIp
CiAgICAgICAgaWYgZWNobyAiJHtydW5uaW5nfSIgfCBncmVwIC1xeCAiJHtuYW1lfSI7IHRoZW4K
ICAgICAgICAgICAgZWNobyAtZSAibXRwcm90byBpbmJvdW5kICR7aWR9ICgke2JpbmR9KTogJHtn
cmVlbn3ov5DooYzkuK0ke3BsYWlufSIKICAgICAgICBlbHNlCiAgICAgICAgICAgIGVjaG8gLWUg
Im10cHJvdG8gaW5ib3VuZCAke2lkfSAoJHtiaW5kfSk6ICR7cmVkfeacqui/kOihjCR7cGxhaW59
IgogICAgICAgIGZpCiAgICBkb25lCn0KCmZpcmV3YWxsX21lbnUoKSB7CiAgICBlY2hvIC1lICIk
e2dyZWVufVx0MS4ke3BsYWlufSAke2dyZWVufeWuieijhSR7cGxhaW59IOmYsueBq+WimSIKICAg
IGVjaG8gLWUgIiR7Z3JlZW59XHQyLiR7cGxhaW59IOerr+WPo+WIl+ihqO+8iOW4pue8luWPt++8
iSIKICAgIGVjaG8gLWUgIiR7Z3JlZW59XHQzLiR7cGxhaW59ICR7Z3JlZW595pS+6KGMJHtwbGFp
bn0g56uv5Y+jIgogICAgZWNobyAtZSAiJHtncmVlbn1cdDQuJHtwbGFpbn0gJHtyZWR95Yig6Zmk
JHtwbGFpbn0g5bey5pS+6KGM55qE56uv5Y+jIgogICAgZWNobyAtZSAiJHtncmVlbn1cdDUuJHtw
bGFpbn0gJHtncmVlbn3lkK/nlKgke3BsYWlufSDpmLLngavlopkiCiAgICBlY2hvIC1lICIke2dy
ZWVufVx0Ni4ke3BsYWlufSAke3JlZH3lhbPpl60ke3BsYWlufSDpmLLngavlopkiCiAgICBlY2hv
IC1lICIke2dyZWVufVx0Ny4ke3BsYWlufSDpmLLngavlopnnirbmgIEiCiAgICBlY2hvIC1lICIk
e2dyZWVufVx0MC4ke3BsYWlufSDov5Tlm57kuLvoj5zljZUiCiAgICByZWFkIC1ycCAi6K+36YCJ
5oup77yaIiBjaG9pY2UKICAgIGNhc2UgIiRjaG9pY2UiIGluCiAgICAgICAgMCkKICAgICAgICAg
ICAgc2hvd19tZW51CiAgICAgICAgICAgIDs7CiAgICAgICAgMSkKICAgICAgICAgICAgaW5zdGFs
bF9maXJld2FsbAogICAgICAgICAgICBmaXJld2FsbF9tZW51CiAgICAgICAgICAgIDs7CiAgICAg
ICAgMikKICAgICAgICAgICAgdWZ3IHN0YXR1cyBudW1iZXJlZAogICAgICAgICAgICBmaXJld2Fs
bF9tZW51CiAgICAgICAgICAgIDs7CiAgICAgICAgMykKICAgICAgICAgICAgb3Blbl9wb3J0cwog
ICAgICAgICAgICBmaXJld2FsbF9tZW51CiAgICAgICAgICAgIDs7CiAgICAgICAgNCkKICAgICAg
ICAgICAgZGVsZXRlX3BvcnRzCiAgICAgICAgICAgIGZpcmV3YWxsX21lbnUKICAgICAgICAgICAg
OzsKICAgICAgICA1KQogICAgICAgICAgICB1ZncgZW5hYmxlCiAgICAgICAgICAgIGZpcmV3YWxs
X21lbnUKICAgICAgICAgICAgOzsKICAgICAgICA2KQogICAgICAgICAgICB1ZncgZGlzYWJsZQog
ICAgICAgICAgICBmaXJld2FsbF9tZW51CiAgICAgICAgICAgIDs7CiAgICAgICAgNykKICAgICAg
ICAgICAgdWZ3IHN0YXR1cyB2ZXJib3NlCiAgICAgICAgICAgIGZpcmV3YWxsX21lbnUKICAgICAg
ICAgICAgOzsKICAgICAgICAqKQogICAgICAgICAgICBlY2hvIC1lICIke3JlZH3pgInpobnml6Dm
lYjvvIzor7fovpPlhaXmraPnoa7nmoTmlbDlrZfjgIIke3BsYWlufVxuIgogICAgICAgICAgICBm
aXJld2FsbF9tZW51CiAgICAgICAgICAgIDs7CiAgICBlc2FjCn0KCmluc3RhbGxfZmlyZXdhbGwo
KSB7CiAgICBpZiAhIGNvbW1hbmQgLXYgdWZ3ICY+IC9kZXYvbnVsbDsgdGhlbgogICAgICAgIGVj
aG8gInVmdyDpmLLngavlopnmnKrlronoo4XvvIzmraPlnKjlronoo4UuLi4iCiAgICAgICAgYXB0
LWdldCB1cGRhdGUKICAgICAgICBhcHQtZ2V0IGluc3RhbGwgLXkgdWZ3CiAgICBlbHNlCiAgICAg
ICAgZWNobyAidWZ3IOmYsueBq+WimeW3suWuieijhSIKICAgIGZpCgogICAgIyBDaGVjayBpZiB0
aGUgZmlyZXdhbGwgaXMgaW5hY3RpdmUKICAgIGlmIHVmdyBzdGF0dXMgfCBncmVwIC1xICJTdGF0
dXM6IGFjdGl2ZSI7IHRoZW4KICAgICAgICBlY2hvICLpmLLngavlopnlt7Lnu4/mmK/lkK/nlKjn
irbmgIEiCiAgICBlbHNlCiAgICAgICAgZWNobyAi5q2j5Zyo5ZCv55So6Ziy54Gr5aKZLi4uIgog
ICAgICAgICMgT3BlbiB0aGUgbmVjZXNzYXJ5IHBvcnRzCiAgICAgICAgdWZ3IGFsbG93IHNzaAog
ICAgICAgIHVmdyBhbGxvdyBodHRwCiAgICAgICAgdWZ3IGFsbG93IGh0dHBzCiAgICAgICAgdWZ3
IGFsbG93IDIwNTMvdGNwICN3ZWJQb3J0CiAgICAgICAgdWZ3IGFsbG93IDIwOTYvdGNwICNzdWJw
b3J0CgogICAgICAgICMgRW5hYmxlIHRoZSBmaXJld2FsbAogICAgICAgIHVmdyAtLWZvcmNlIGVu
YWJsZQogICAgZmkKfQoKb3Blbl9wb3J0cygpIHsKICAgICMgUHJvbXB0IHRoZSB1c2VyIHRvIGVu
dGVyIHRoZSBwb3J0cyB0aGV5IHdhbnQgdG8gb3BlbgogICAgcmVhZCAtcnAgIuivt+i+k+WFpeim
geaUvuihjOeahOerr+WPo++8iOS+i+WmgiA4MCw0NDMsMjA1M++8jOaIluiMg+WbtCA0MDAtNTAw
77yJ77yaIiBwb3J0cwoKICAgICMgQ2hlY2sgaWYgdGhlIGlucHV0IGlzIHZhbGlkCiAgICBpZiAh
IFtbICRwb3J0cyA9fiBeKFswLTldK3xbMC05XSstWzAtOV0rKSgsKFswLTldK3xbMC05XSstWzAt
OV0rKSkqJCBdXTsgdGhlbgogICAgICAgIGVjaG8gIumUmeivr++8mui+k+WFpeaXoOaViOOAguiv
t+i+k+WFpeeUqOmAl+WPt+WIhumalOeahOerr+WPo+aIluerr+WPo+iMg+WbtO+8iOS+i+WmgiA4
MCw0NDMsMjA1MyDmiJYgNDAwLTUwMO+8ieOAgiIgPiYyCiAgICAgICAgZXhpdCAxCiAgICBmaQoK
ICAgICMgT3BlbiB0aGUgc3BlY2lmaWVkIHBvcnRzIHVzaW5nIHVmdwogICAgSUZTPScsJyByZWFk
IC1yYSBQT1JUX0xJU1QgPDw8ICIkcG9ydHMiCiAgICBmb3IgcG9ydCBpbiAiJHtQT1JUX0xJU1Rb
QF19IjsgZG8KICAgICAgICBpZiBbWyAkcG9ydCA9PSAqLSogXV07IHRoZW4KICAgICAgICAgICAg
IyBTcGxpdCB0aGUgcmFuZ2UgaW50byBzdGFydCBhbmQgZW5kIHBvcnRzCiAgICAgICAgICAgIHN0
YXJ0X3BvcnQ9JChlY2hvICRwb3J0IHwgY3V0IC1kJy0nIC1mMSkKICAgICAgICAgICAgZW5kX3Bv
cnQ9JChlY2hvICRwb3J0IHwgY3V0IC1kJy0nIC1mMikKICAgICAgICAgICAgIyBPcGVuIHRoZSBw
b3J0IHJhbmdlCiAgICAgICAgICAgIHVmdyBhbGxvdyAkc3RhcnRfcG9ydDokZW5kX3BvcnQvdGNw
CiAgICAgICAgICAgIHVmdyBhbGxvdyAkc3RhcnRfcG9ydDokZW5kX3BvcnQvdWRwCiAgICAgICAg
ZWxzZQogICAgICAgICAgICAjIE9wZW4gdGhlIHNpbmdsZSBwb3J0CiAgICAgICAgICAgIHVmdyBh
bGxvdyAiJHBvcnQiCiAgICAgICAgZmkKICAgIGRvbmUKCiAgICAjIENvbmZpcm0gdGhhdCB0aGUg
cG9ydHMgYXJlIG9wZW5lZAogICAgZWNobyAi5bey5pS+6KGM5Lul5LiL56uv5Y+j77yaIgogICAg
Zm9yIHBvcnQgaW4gIiR7UE9SVF9MSVNUW0BdfSI7IGRvCiAgICAgICAgaWYgW1sgJHBvcnQgPT0g
Ki0qIF1dOyB0aGVuCiAgICAgICAgICAgIHN0YXJ0X3BvcnQ9JChlY2hvICRwb3J0IHwgY3V0IC1k
Jy0nIC1mMSkKICAgICAgICAgICAgZW5kX3BvcnQ9JChlY2hvICRwb3J0IHwgY3V0IC1kJy0nIC1m
MikKICAgICAgICAgICAgIyBDaGVjayBpZiB0aGUgcG9ydCByYW5nZSBoYXMgYmVlbiBzdWNjZXNz
ZnVsbHkgb3BlbmVkCiAgICAgICAgICAgICh1Zncgc3RhdHVzIHwgZ3JlcCAtcSAiJHN0YXJ0X3Bv
cnQ6JGVuZF9wb3J0IikgJiYgZWNobyAiJHN0YXJ0X3BvcnQtJGVuZF9wb3J0IgogICAgICAgIGVs
c2UKICAgICAgICAgICAgIyBDaGVjayBpZiB0aGUgaW5kaXZpZHVhbCBwb3J0IGhhcyBiZWVuIHN1
Y2Nlc3NmdWxseSBvcGVuZWQKICAgICAgICAgICAgKHVmdyBzdGF0dXMgfCBncmVwIC1xICIkcG9y
dCIpICYmIGVjaG8gIiRwb3J0IgogICAgICAgIGZpCiAgICBkb25lCn0KCmRlbGV0ZV9wb3J0cygp
IHsKICAgICMgRGlzcGxheSBjdXJyZW50IHJ1bGVzIHdpdGggbnVtYmVycwogICAgZWNobyAi5b2T
5YmN55qEIFVGVyDop4TliJnvvJoiCiAgICB1Zncgc3RhdHVzIG51bWJlcmVkCgogICAgIyBBc2sg
dGhlIHVzZXIgaG93IHRoZXkgd2FudCB0byBkZWxldGUgcnVsZXMKICAgIGVjaG8gIuaMieWTquen
jeaWueW8j+WIoOmZpOinhOWIme+8miIKICAgIGVjaG8gIjEpIOinhOWImee8luWPtyIKICAgIGVj
aG8gIjIpIOerr+WPoyIKICAgIHJlYWQgLXJwICLor7fpgInmi6nvvIgxIOaIliAy77yJ77yaIiBj
aG9pY2UKCiAgICBpZiBbWyAkY2hvaWNlIC1lcSAxIF1dOyB0aGVuCiAgICAgICAgIyBEZWxldGlu
ZyBieSBydWxlIG51bWJlcnMKICAgICAgICByZWFkIC1ycCAi6K+36L6T5YWl6KaB5Yig6Zmk55qE
6KeE5YiZ57yW5Y+377yIMSwgMiDnrYnvvInvvJoiIHJ1bGVfbnVtYmVycwoKICAgICAgICAjIFZh
bGlkYXRlIHRoZSBpbnB1dAogICAgICAgIGlmICEgW1sgJHJ1bGVfbnVtYmVycyA9fiBeKFswLTld
KykoLFswLTldKykqJCBdXTsgdGhlbgogICAgICAgICAgICBlY2hvICLplJnor6/vvJrovpPlhaXm
l6DmlYjvvIzor7fovpPlhaXnlKjpgJflj7fliIbpmpTnmoTop4TliJnnvJblj7fjgIIiID4mMgog
ICAgICAgICAgICBleGl0IDEKICAgICAgICBmaQoKICAgICAgICAjIFNwbGl0IG51bWJlcnMgaW50
byBhbiBhcnJheQogICAgICAgIElGUz0nLCcgcmVhZCAtcmEgUlVMRV9OVU1CRVJTIDw8PCAiJHJ1
bGVfbnVtYmVycyIKICAgICAgICBmb3IgcnVsZV9udW1iZXIgaW4gIiR7UlVMRV9OVU1CRVJTW0Bd
fSI7IGRvCiAgICAgICAgICAgICMgRGVsZXRlIHRoZSBydWxlIGJ5IG51bWJlcgogICAgICAgICAg
ICB1ZncgZGVsZXRlICIkcnVsZV9udW1iZXIiIHx8IGVjaG8gIuWIoOmZpOinhOWImSAkcnVsZV9u
dW1iZXIg5aSx6LSlIgogICAgICAgIGRvbmUKCiAgICAgICAgZWNobyAi5bey5Yig6Zmk5omA6YCJ
6KeE5YiZ44CCIgoKICAgIGVsaWYgW1sgJGNob2ljZSAtZXEgMiBdXTsgdGhlbgogICAgICAgICMg
RGVsZXRpbmcgYnkgcG9ydHMKICAgICAgICByZWFkIC1ycCAi6K+36L6T5YWl6KaB5Yig6Zmk55qE
56uv5Y+j77yI5L6L5aaCIDgwLDQ0MywyMDUz77yM5oiW6IyD5Zu0IDQwMC01MDDvvInvvJoiIHBv
cnRzCgogICAgICAgICMgVmFsaWRhdGUgdGhlIGlucHV0CiAgICAgICAgaWYgISBbWyAkcG9ydHMg
PX4gXihbMC05XSt8WzAtOV0rLVswLTldKykoLChbMC05XSt8WzAtOV0rLVswLTldKykpKiQgXV07
IHRoZW4KICAgICAgICAgICAgZWNobyAi6ZSZ6K+v77ya6L6T5YWl5peg5pWI44CC6K+36L6T5YWl
55So6YCX5Y+35YiG6ZqU55qE56uv5Y+j5oiW56uv5Y+j6IyD5Zu077yI5L6L5aaCIDgwLDQ0Mywy
MDUzIOaIliA0MDAtNTAw77yJ44CCIiA+JjIKICAgICAgICAgICAgZXhpdCAxCiAgICAgICAgZmkK
CiAgICAgICAgIyBTcGxpdCBwb3J0cyBpbnRvIGFuIGFycmF5CiAgICAgICAgSUZTPScsJyByZWFk
IC1yYSBQT1JUX0xJU1QgPDw8ICIkcG9ydHMiCiAgICAgICAgZm9yIHBvcnQgaW4gIiR7UE9SVF9M
SVNUW0BdfSI7IGRvCiAgICAgICAgICAgIGlmIFtbICRwb3J0ID09ICotKiBdXTsgdGhlbgogICAg
ICAgICAgICAgICAgIyBTcGxpdCB0aGUgcG9ydCByYW5nZQogICAgICAgICAgICAgICAgc3RhcnRf
cG9ydD0kKGVjaG8gJHBvcnQgfCBjdXQgLWQnLScgLWYxKQogICAgICAgICAgICAgICAgZW5kX3Bv
cnQ9JChlY2hvICRwb3J0IHwgY3V0IC1kJy0nIC1mMikKICAgICAgICAgICAgICAgICMgRGVsZXRl
IHRoZSBwb3J0IHJhbmdlCiAgICAgICAgICAgICAgICB1ZncgZGVsZXRlIGFsbG93ICRzdGFydF9w
b3J0OiRlbmRfcG9ydC90Y3AKICAgICAgICAgICAgICAgIHVmdyBkZWxldGUgYWxsb3cgJHN0YXJ0
X3BvcnQ6JGVuZF9wb3J0L3VkcAogICAgICAgICAgICBlbHNlCiAgICAgICAgICAgICAgICAjIERl
bGV0ZSBhIHNpbmdsZSBwb3J0CiAgICAgICAgICAgICAgICB1ZncgZGVsZXRlIGFsbG93ICIkcG9y
dCIKICAgICAgICAgICAgZmkKICAgICAgICBkb25lCgogICAgICAgICMgQ29uZmlybWF0aW9uIG9m
IGRlbGV0aW9uCiAgICAgICAgZWNobyAi5bey5Yig6Zmk5Lul5LiL56uv5Y+j77yaIgogICAgICAg
IGZvciBwb3J0IGluICIke1BPUlRfTElTVFtAXX0iOyBkbwogICAgICAgICAgICBpZiBbWyAkcG9y
dCA9PSAqLSogXV07IHRoZW4KICAgICAgICAgICAgICAgIHN0YXJ0X3BvcnQ9JChlY2hvICRwb3J0
IHwgY3V0IC1kJy0nIC1mMSkKICAgICAgICAgICAgICAgIGVuZF9wb3J0PSQoZWNobyAkcG9ydCB8
IGN1dCAtZCctJyAtZjIpCiAgICAgICAgICAgICAgICAjIENoZWNrIGlmIHRoZSBwb3J0IHJhbmdl
IGhhcyBiZWVuIGRlbGV0ZWQKICAgICAgICAgICAgICAgICh1Zncgc3RhdHVzIHwgZ3JlcCAtcSAi
JHN0YXJ0X3BvcnQ6JGVuZF9wb3J0IikgfHwgZWNobyAiJHN0YXJ0X3BvcnQtJGVuZF9wb3J0Igog
ICAgICAgICAgICBlbHNlCiAgICAgICAgICAgICAgICAjIENoZWNrIGlmIHRoZSBpbmRpdmlkdWFs
IHBvcnQgaGFzIGJlZW4gZGVsZXRlZAogICAgICAgICAgICAgICAgKHVmdyBzdGF0dXMgfCBncmVw
IC1xICIkcG9ydCIpIHx8IGVjaG8gIiRwb3J0IgogICAgICAgICAgICBmaQogICAgICAgIGRvbmUK
ICAgIGVsc2UKICAgICAgICBlY2hvICIke3JlZH3plJnor6/vvJoke3BsYWlufSDpgInmi6nml6Dm
lYjvvIzor7fovpPlhaUgMSDmiJYgMuOAgiIgPiYyCiAgICAgICAgZXhpdCAxCiAgICBmaQp9Cgp1
cGRhdGVfYWxsX2dlb2ZpbGVzKCkgewogICAgbG9jYWwgZmFpbGVkPTAKICAgIHVwZGF0ZV9nZW9m
aWxlcyAibWFpbiIgfHwgZmFpbGVkPTEKICAgIHVwZGF0ZV9nZW9maWxlcyAiSVIiIHx8IGZhaWxl
ZD0xCiAgICB1cGRhdGVfZ2VvZmlsZXMgIlJVIiB8fCBmYWlsZWQ9MQogICAgcmV0dXJuICRmYWls
ZWQKfQoKdXBkYXRlX2dlb2ZpbGVzKCkgewogICAgY2FzZSAiJHsxfSIgaW4KICAgICAgICAibWFp
biIpCiAgICAgICAgICAgIGRhdF9maWxlcz0oZ2VvaXAgZ2Vvc2l0ZSkKICAgICAgICAgICAgZGF0
X3NvdXJjZT0iTG95YWxzb2xkaWVyL3YycmF5LXJ1bGVzLWRhdCIKICAgICAgICAgICAgOzsKICAg
ICAgICAiSVIiKQogICAgICAgICAgICBkYXRfZmlsZXM9KGdlb2lwX0lSIGdlb3NpdGVfSVIpCiAg
ICAgICAgICAgIGRhdF9zb3VyY2U9ImNob2NvbGF0ZTR1L0lyYW4tdjJyYXktcnVsZXMiCiAgICAg
ICAgICAgIDs7CiAgICAgICAgIlJVIikKICAgICAgICAgICAgZGF0X2ZpbGVzPShnZW9pcF9SVSBn
ZW9zaXRlX1JVKQogICAgICAgICAgICBkYXRfc291cmNlPSJydW5ldGZyZWVkb20vcnVzc2lhLXYy
cmF5LXJ1bGVzLWRhdCIKICAgICAgICAgICAgOzsKICAgICAgICAqKQogICAgICAgICAgICBlY2hv
IC1lICIke3JlZH11cGRhdGVfZ2VvZmlsZXPvvJrmnKrnn6XnmoTmlbDmja7pm4YgJyR7MX0nJHtw
bGFpbn0iCiAgICAgICAgICAgIHJldHVybiAxCiAgICAgICAgICAgIDs7CiAgICBlc2FjCiAgICBs
b2NhbCBmYWlsZWQ9MCBodHRwX2NvZGUKICAgIGZvciBkYXQgaW4gIiR7ZGF0X2ZpbGVzW0BdfSI7
IGRvCiAgICAgICAgIyBSZW1vdmUgc3VmZml4IGZvciByZW1vdGUgZmlsZW5hbWUgKGUuZy4sIGdl
b2lwX0lSIC0+IGdlb2lwKQogICAgICAgIHJlbW90ZV9maWxlPSIke2RhdCUlXyp9IgogICAgICAg
IGxvY2FsIGRlc3Q9IiR7eHVpX2ZvbGRlcn0vYmluLyR7ZGF0fS5kYXQiCiAgICAgICAgbG9jYWwg
dGVtcF9maWxlPSIke2Rlc3R9LnRtcC4kJCIKICAgICAgICBybSAtZiAiJHRlbXBfZmlsZSIKICAg
ICAgICAjIC16IChhZ2FpbnN0IHRoZSBsaXZlIGZpbGUsIG5vdCB0aGUgdGVtcCBmaWxlKSBza2lw
cyB0aGUgZG93bmxvYWQKICAgICAgICAjIChzZXJ2ZXIgYW5zd2VycyAzMDQpIHdoZW4gdGhlIGxv
Y2FsIGNvcHkgaXMgYWxyZWFkeSBjdXJyZW50LgogICAgICAgIGh0dHBfY29kZT0kKGN1cmwgLXNT
ZkxSbyAiJHRlbXBfZmlsZSIgLXogIiRkZXN0IiAtdyAnJXtodHRwX2NvZGV9JyBcCiAgICAgICAg
ICAgIGh0dHBzOi8vZ2l0aHViLmNvbS8ke2RhdF9zb3VyY2V9L3JlbGVhc2VzL2xhdGVzdC9kb3du
bG9hZC8ke3JlbW90ZV9maWxlfS5kYXQpCiAgICAgICAgaWYgW1sgJD8gLW5lIDAgXV07IHRoZW4K
ICAgICAgICAgICAgZWNobyAtZSAiJHtyZWR9JHtkYXR9LmRhdO+8muS4i+i9veWksei0pSR7cGxh
aW59IgogICAgICAgICAgICBybSAtZiAiJHRlbXBfZmlsZSIKICAgICAgICAgICAgZmFpbGVkPTEK
ICAgICAgICBlbGlmIFtbICIkaHR0cF9jb2RlIiA9PSAiMzA0IiBdXTsgdGhlbgogICAgICAgICAg
ICBlY2hvIC1lICIke2RhdH0uZGF077ya5bey5piv5pyA5pawIgogICAgICAgICAgICBybSAtZiAi
JHRlbXBfZmlsZSIKICAgICAgICBlbGlmIFtbICEgLXMgIiR0ZW1wX2ZpbGUiIF1dOyB0aGVuCiAg
ICAgICAgICAgIGVjaG8gLWUgIiR7cmVkfSR7ZGF0fS5kYXTvvJrkuIvovb3nmoTmlofku7bmmK/n
qbrnmoQke3BsYWlufSIKICAgICAgICAgICAgcm0gLWYgIiR0ZW1wX2ZpbGUiCiAgICAgICAgICAg
IGZhaWxlZD0xCiAgICAgICAgZWxzZQogICAgICAgICAgICBtdiAtZiAiJHRlbXBfZmlsZSIgIiRk
ZXN0IgogICAgICAgICAgICBpZiBbWyAkPyAtbmUgMCBdXTsgdGhlbgogICAgICAgICAgICAgICAg
ZWNobyAtZSAiJHtyZWR9JHtkYXR9LmRhdO+8muWuieijheWksei0pSR7cGxhaW59IgogICAgICAg
ICAgICAgICAgcm0gLWYgIiR0ZW1wX2ZpbGUiCiAgICAgICAgICAgICAgICBmYWlsZWQ9MQogICAg
ICAgICAgICBlbHNlCiAgICAgICAgICAgICAgICBlY2hvIC1lICIke2dyZWVufSR7ZGF0fS5kYXQ6
IHVwZGF0ZWQke3BsYWlufSIKICAgICAgICAgICAgICAgIGdlb191cGRhdGVkPTEKICAgICAgICAg
ICAgZmkKICAgICAgICBmaQogICAgZG9uZQogICAgcmV0dXJuICRmYWlsZWQKfQoKcnVuX2dlb191
cGRhdGUoKSB7CiAgICBsb2NhbCBuYW1lPSIkMSIKICAgIHNoaWZ0CiAgICBnZW9fdXBkYXRlZD0w
CiAgICAiJEAiCiAgICBpZiBbWyAkPyAtbmUgMCBdXTsgdGhlbgogICAgICAgIGVjaG8gLWUgIiR7
cmVkfVNvbWUgJHtuYW1lfSDmsqHog73lhajpg6jmm7TmlrDvvIzor7fmn6XnnIvkuIrpnaLnmoTp
lJnor6/jgIIke3BsYWlufSIKICAgIGVsaWYgW1sgJGdlb191cGRhdGVkIC1lcSAxIF1dOyB0aGVu
CiAgICAgICAgZWNobyAtZSAiJHtncmVlbn0ke25hbWV9IOW3suabtOaWsOaIkOWKn++8gSR7cGxh
aW59IgogICAgICAgIHJlc3RhcnQKICAgIGVsc2UKICAgICAgICBlY2hvIC1lICIke2dyZWVufSR7
bmFtZX0g5bey5piv5pyA5paw77yM5peg6ZyA6YeN5ZCv44CCJHtwbGFpbn0iCiAgICBmaQp9Cgp1
cGRhdGVfZ2VvKCkgewogICAgZWNobyAtZSAiJHtncmVlbn1cdDEuJHtwbGFpbn0gTG95YWxzb2xk
aWVyIChnZW9pcC5kYXQsIGdlb3NpdGUuZGF0KSIKICAgIGVjaG8gLWUgIiR7Z3JlZW59XHQyLiR7
cGxhaW59IGNob2NvbGF0ZTR1IChnZW9pcF9JUi5kYXQsIGdlb3NpdGVfSVIuZGF0KSIKICAgIGVj
aG8gLWUgIiR7Z3JlZW59XHQzLiR7cGxhaW59IHJ1bmV0ZnJlZWRvbSAoZ2VvaXBfUlUuZGF0LCBn
ZW9zaXRlX1JVLmRhdCkiCiAgICBlY2hvIC1lICIke2dyZWVufVx0NC4ke3BsYWlufSDlhajpg6gi
CiAgICBlY2hvIC1lICIke2dyZWVufVx0MC4ke3BsYWlufSDov5Tlm57kuLvoj5zljZUiCiAgICBy
ZWFkIC1ycCAi6K+36YCJ5oup77yaIiBjaG9pY2UKCiAgICBjYXNlICIkY2hvaWNlIiBpbgogICAg
ICAgIDApCiAgICAgICAgICAgIHNob3dfbWVudQogICAgICAgICAgICA7OwogICAgICAgIDEpCiAg
ICAgICAgICAgIHJ1bl9nZW9fdXBkYXRlICJMb3lhbHNvbGRpZXIgZGF0YXNldHMiIHVwZGF0ZV9n
ZW9maWxlcyAibWFpbiIKICAgICAgICAgICAgOzsKICAgICAgICAyKQogICAgICAgICAgICBydW5f
Z2VvX3VwZGF0ZSAiY2hvY29sYXRlNHUgZGF0YXNldHMiIHVwZGF0ZV9nZW9maWxlcyAiSVIiCiAg
ICAgICAgICAgIDs7CiAgICAgICAgMykKICAgICAgICAgICAgcnVuX2dlb191cGRhdGUgInJ1bmV0
ZnJlZWRvbSBkYXRhc2V0cyIgdXBkYXRlX2dlb2ZpbGVzICJSVSIKICAgICAgICAgICAgOzsKICAg
ICAgICA0KQogICAgICAgICAgICBydW5fZ2VvX3VwZGF0ZSAiZ2VvIGZpbGVzIiB1cGRhdGVfYWxs
X2dlb2ZpbGVzCiAgICAgICAgICAgIDs7CiAgICAgICAgKikKICAgICAgICAgICAgZWNobyAtZSAi
JHtyZWR96YCJ6aG55peg5pWI77yM6K+36L6T5YWl5q2j56Gu55qE5pWw5a2X44CCJHtwbGFpbn1c
biIKICAgICAgICAgICAgdXBkYXRlX2dlbwogICAgICAgICAgICA7OwogICAgZXNhYwoKICAgIGJl
Zm9yZV9zaG93X21lbnUKfQoKaW5zdGFsbF9hY21lKCkgewogICAgIyBDaGVjayBpZiBhY21lLnNo
IGlzIGFscmVhZHkgaW5zdGFsbGVkCiAgICBpZiBjb21tYW5kIC12IH4vLmFjbWUuc2gvYWNtZS5z
aCAmPiAvZGV2L251bGw7IHRoZW4KICAgICAgICBMT0dJICJhY21lLnNoIOW3suWuieijheOAgiIK
ICAgICAgICByZXR1cm4gMAogICAgZmkKCiAgICBMT0dJICLmraPlnKjlronoo4UgYWNtZS5zaC4u
LiIKICAgIGNkIH4gfHwgcmV0dXJuIDEgIyBFbnN1cmUgeW91IGNhbiBjaGFuZ2UgdG8gdGhlIGhv
bWUgZGlyZWN0b3J5CgogICAgY3VybCAtcyBodHRwczovL2dldC5hY21lLnNoIHwgc2gKICAgIGlm
IFsgJD8gLW5lIDAgXTsgdGhlbgogICAgICAgIExPR0UgImFjbWUuc2gg5a6J6KOF5aSx6LSl44CC
IgogICAgICAgIHJldHVybiAxCiAgICBlbHNlCiAgICAgICAgTE9HSSAiYWNtZS5zaCDlronoo4Xm
iJDlip/jgIIiCiAgICBmaQoKICAgIHJldHVybiAwCn0KCnNzbF9jZXJ0X2lzc3VlX21haW4oKSB7
CiAgICBlY2hvIC1lICIke2dyZWVufVx0MS4ke3BsYWlufSDnlLPor7cgU1NMIOivgeS5pu+8iOWf
n+WQje+8iSIKICAgIGVjaG8gLWUgIiR7Z3JlZW59XHQyLiR7cGxhaW59IOWQiumUgOW5tuWIoOmZ
pCIKICAgIGVjaG8gLWUgIiR7Z3JlZW59XHQzLiR7cGxhaW59IOW8uuWItue7reacnyIKICAgIGVj
aG8gLWUgIiR7Z3JlZW59XHQ0LiR7cGxhaW59IOafpeeci+W3suacieWfn+WQjSIKICAgIGVjaG8g
LWUgIiR7Z3JlZW59XHQ1LiR7cGxhaW59IOiuvue9rumdouadv+S9v+eUqOeahOivgeS5pui3r+W+
hCIKICAgIGVjaG8gLWUgIiR7Z3JlZW59XHQ2LiR7cGxhaW59IOS4uiBJUCDnlLPor7cgU1NMIOiv
geS5pu+8iDYg5aSp5pyJ5pWI77yM6Ieq5Yqo57ut5pyf77yJIgogICAgZWNobyAtZSAiJHtncmVl
bn1cdDAuJHtwbGFpbn0g6L+U5Zue5Li76I+c5Y2VIgoKICAgIHJlYWQgLXJwICLor7fpgInmi6nv
vJoiIGNob2ljZQogICAgY2FzZSAiJGNob2ljZSIgaW4KICAgICAgICAwKQogICAgICAgICAgICBz
aG93X21lbnUKICAgICAgICAgICAgOzsKICAgICAgICAxKQogICAgICAgICAgICBzc2xfY2VydF9p
c3N1ZQogICAgICAgICAgICBzc2xfY2VydF9pc3N1ZV9tYWluCiAgICAgICAgICAgIDs7CiAgICAg
ICAgMikKICAgICAgICAgICAgbG9jYWwgZG9tYWlucz0kKGZpbmQgL3Jvb3QvY2VydC8gLW1pbmRl
cHRoIDEgLW1heGRlcHRoIDEgLXR5cGUgZCAtZXhlYyBiYXNlbmFtZSB7fSBcOyAyPiAvZGV2L251
bGwpCiAgICAgICAgICAgIGlmIFsgLXogIiRkb21haW5zIiBdOyB0aGVuCiAgICAgICAgICAgICAg
ICBlY2hvICLmsqHmnInlj6/lkIrplIDnmoTor4HkuabjgIIiCiAgICAgICAgICAgIGVsc2UKICAg
ICAgICAgICAgICAgIGVjaG8gIuW3suacieWfn+WQje+8miIKICAgICAgICAgICAgICAgIGVjaG8g
IiRkb21haW5zIgogICAgICAgICAgICAgICAgcmVhZCAtcnAgIuivt+i+k+WFpeimgeWQiumUgOW5
tuWIoOmZpOivgeS5pueahOWfn+WQje+8miIgZG9tYWluCiAgICAgICAgICAgICAgICBpZiBlY2hv
ICIkZG9tYWlucyIgfCBncmVwIC1xdyAiJGRvbWFpbiI7IHRoZW4KICAgICAgICAgICAgICAgICAg
ICAjIFRoZSBJUC1jZXJ0IGZsb3cgKG9wdGlvbiA2KSBzdG9yZXMgZmlsZXMgdW5kZXIgL3Jvb3Qv
Y2VydC9pcCwgYnV0IGFjbWUuc2gKICAgICAgICAgICAgICAgICAgICAjIHRyYWNrcyB0aGUgY2Vy
dCB1bmRlciB0aGUgYWN0dWFsIElQIGFkZHJlc3MoZXMpLiBSZXNvbHZlIHRob3NlIHNvIHJlbmV3
YWwKICAgICAgICAgICAgICAgICAgICAjIHN0YXRlIGlzIHRvcm4gZG93biB0b287IG90aGVyd2lz
ZSB0aGUgYWNtZS5zaCBjcm9uIHJlLWNyZWF0ZXMgdGhlIGRlbGV0ZWQgY2VydC4KICAgICAgICAg
ICAgICAgICAgICBsb2NhbCBhY21lX2lkcz0iJHtkb21haW59IgogICAgICAgICAgICAgICAgICAg
IGlmIFtbICIke2RvbWFpbn0iID09ICJpcCIgXV07IHRoZW4KICAgICAgICAgICAgICAgICAgICAg
ICAgYWNtZV9pZHM9JCh+Ly5hY21lLnNoL2FjbWUuc2ggLS1saXN0IDI+IC9kZXYvbnVsbCB8IGF3
ayAnTlI+MSB7cHJpbnQgJDF9JyB8IGdyZXAgLUUgJ14oWzAtOV17MSwzfVwuKXszfVswLTldezEs
M30kfDonKQogICAgICAgICAgICAgICAgICAgIGZpCiAgICAgICAgICAgICAgICAgICAgZm9yIGlk
IGluICR7YWNtZV9pZHN9OyBkbwogICAgICAgICAgICAgICAgICAgICAgICAjIEJlc3QtZWZmb3J0
IHJldm9rZSBhdCB0aGUgQ0EsIHRoZW4gZHJvcCBhY21lLnNoIHJlbmV3YWwgdHJhY2tpbmcuCiAg
ICAgICAgICAgICAgICAgICAgICAgIH4vLmFjbWUuc2gvYWNtZS5zaCAtLXJldm9rZSAtZCAiJHtp
ZH0iIDI+IC9kZXYvbnVsbAogICAgICAgICAgICAgICAgICAgICAgICB+Ly5hY21lLnNoL2FjbWUu
c2ggLS1yZW1vdmUgLWQgIiR7aWR9IiAyPiAvZGV2L251bGwKICAgICAgICAgICAgICAgICAgICAg
ICAgIyAtLXJlbW92ZSBsZWF2ZXMgdGhlIGNlcnQgZmlsZXMgb24gZGlzaywgc28gZGVsZXRlIHRo
ZSBzdGF0ZSBkaXJzIChSU0EgKyBFQ0MpLgogICAgICAgICAgICAgICAgICAgICAgICBybSAtcmYg
fi8uYWNtZS5zaC8iJHtpZH0iIH4vLmFjbWUuc2gvIiR7aWR9X2VjYyIKICAgICAgICAgICAgICAg
ICAgICBkb25lCiAgICAgICAgICAgICAgICAgICAgIyBEZWxldGUgdGhlIGxvY2FsIGNlcnRpZmlj
YXRlIGZpbGVzIGZvciB0aGlzIGRvbWFpbi4KICAgICAgICAgICAgICAgICAgICBybSAtcmYgIi9y
b290L2NlcnQvJHtkb21haW59IgogICAgICAgICAgICAgICAgICAgIExPR0kgIuW3suWQiumUgOW5
tuWIoOmZpOWfn+WQjeivgeS5pu+8miR7ZG9tYWlufSIKCiAgICAgICAgICAgICAgICAgICAgIyBJ
ZiB0aGUgcGFuZWwgY3VycmVudGx5IHNlcnZlcyB0aGlzIGRvbWFpbidzIGNlcnQsIGNsZWFyIHRo
ZSBzdG9yZWQgcGF0aHMKICAgICAgICAgICAgICAgICAgICAjIHNvIGl0IHN0b3BzIGxvYWRpbmcg
dGhlIG5vdy1kZWxldGVkIGZpbGVzLCB0aGVuIHJlc3RhcnQuCiAgICAgICAgICAgICAgICAgICAg
bG9jYWwgZXhpc3RpbmdfY2VydD0kKCR7eHVpX2ZvbGRlcn0veC11aSBzZXR0aW5nIC1nZXRDZXJ0
IHRydWUgfCBncmVwICdjZXJ0OicgfCBhd2sgLUYnOiAnICd7cHJpbnQgJDJ9JyB8IHRyIC1kICdb
OnNwYWNlOl0nKQogICAgICAgICAgICAgICAgICAgIGlmIFtbICIke2V4aXN0aW5nX2NlcnR9IiA9
PSAiL3Jvb3QvY2VydC8ke2RvbWFpbn0vIiogXV07IHRoZW4KICAgICAgICAgICAgICAgICAgICAg
ICAgJHt4dWlfZm9sZGVyfS94LXVpIGNlcnQgLXJlc2V0CiAgICAgICAgICAgICAgICAgICAgICAg
IExPR0kgIuW3sua4hemZpOmdouadv+S4reW8leeUqCAke2RvbWFpbn0g55qE6K+B5Lmm6Lev5b6E
77yM5q2j5Zyo6YeN5ZCv6Z2i5p2/44CCIgogICAgICAgICAgICAgICAgICAgICAgICByZXN0YXJ0
CiAgICAgICAgICAgICAgICAgICAgZmkKICAgICAgICAgICAgICAgIGVsc2UKICAgICAgICAgICAg
ICAgICAgICBlY2hvICLovpPlhaXnmoTln5/lkI3ml6DmlYjjgIIiCiAgICAgICAgICAgICAgICBm
aQogICAgICAgICAgICBmaQogICAgICAgICAgICBzc2xfY2VydF9pc3N1ZV9tYWluCiAgICAgICAg
ICAgIDs7CiAgICAgICAgMykKICAgICAgICAgICAgbG9jYWwgZG9tYWlucz0kKGZpbmQgL3Jvb3Qv
Y2VydC8gLW1pbmRlcHRoIDEgLW1heGRlcHRoIDEgLXR5cGUgZCAtZXhlYyBiYXNlbmFtZSB7fSBc
OyAyPiAvZGV2L251bGwpCiAgICAgICAgICAgIGlmIFsgLXogIiRkb21haW5zIiBdOyB0aGVuCiAg
ICAgICAgICAgICAgICBlY2hvICLmsqHmnInlj6/nu63mnJ/nmoTor4HkuabjgIIiCiAgICAgICAg
ICAgIGVsc2UKICAgICAgICAgICAgICAgIGVjaG8gIuW3suacieWfn+WQje+8miIKICAgICAgICAg
ICAgICAgIGVjaG8gIiRkb21haW5zIgogICAgICAgICAgICAgICAgcmVhZCAtcnAgIuivt+i+k+WF
peimgee7reacn+ivgeS5pueahOWfn+WQje+8miIgZG9tYWluCiAgICAgICAgICAgICAgICBpZiBl
Y2hvICIkZG9tYWlucyIgfCBncmVwIC1xdyAiJGRvbWFpbiI7IHRoZW4KICAgICAgICAgICAgICAg
ICAgICB+Ly5hY21lLnNoL2FjbWUuc2ggLS1yZW5ldyAtZCAke2RvbWFpbn0gLS1mb3JjZQogICAg
ICAgICAgICAgICAgICAgIExPR0kgIuW3suW8uuWItue7reacn+Wfn+WQjeivgeS5pu+8miRkb21h
aW4iCiAgICAgICAgICAgICAgICBlbHNlCiAgICAgICAgICAgICAgICAgICAgZWNobyAi6L6T5YWl
55qE5Z+f5ZCN5peg5pWI44CCIgogICAgICAgICAgICAgICAgZmkKICAgICAgICAgICAgZmkKICAg
ICAgICAgICAgc3NsX2NlcnRfaXNzdWVfbWFpbgogICAgICAgICAgICA7OwogICAgICAgIDQpCiAg
ICAgICAgICAgIGxvY2FsIGRvbWFpbnM9JChmaW5kIC9yb290L2NlcnQvIC1taW5kZXB0aCAxIC1t
YXhkZXB0aCAxIC10eXBlIGQgLWV4ZWMgYmFzZW5hbWUge30gXDsgMj4gL2Rldi9udWxsKQogICAg
ICAgICAgICBpZiBbIC16ICIkZG9tYWlucyIgXTsgdGhlbgogICAgICAgICAgICAgICAgZWNobyAi
L3Jvb3QvY2VydCDkuIvmsqHmnInmib7liLDor4HkuabjgIIiCiAgICAgICAgICAgIGVsc2UKICAg
ICAgICAgICAgICAgIGVjaG8gIuW3suacieWfn+WQjeWPiuivgeS5pui3r+W+hO+8miIKICAgICAg
ICAgICAgICAgIGZvciBkb21haW4gaW4gJGRvbWFpbnM7IGRvCiAgICAgICAgICAgICAgICAgICAg
bG9jYWwgY2VydF9wYXRoPSIvcm9vdC9jZXJ0LyR7ZG9tYWlufS9mdWxsY2hhaW4ucGVtIgogICAg
ICAgICAgICAgICAgICAgIGxvY2FsIGtleV9wYXRoPSIvcm9vdC9jZXJ0LyR7ZG9tYWlufS9wcml2
a2V5LnBlbSIKICAgICAgICAgICAgICAgICAgICBpZiBbWyAtZiAiJHtjZXJ0X3BhdGh9IiAmJiAt
ZiAiJHtrZXlfcGF0aH0iIF1dOyB0aGVuCiAgICAgICAgICAgICAgICAgICAgICAgIGVjaG8gLWUg
IuWfn+WQje+8miR7ZG9tYWlufSIKICAgICAgICAgICAgICAgICAgICAgICAgZWNobyAtZSAiXHTo
r4Hkuabot6/lvoTvvJoke2NlcnRfcGF0aH0iCiAgICAgICAgICAgICAgICAgICAgICAgIGVjaG8g
LWUgIlx056eB6ZKl6Lev5b6E77yaJHtrZXlfcGF0aH0iCiAgICAgICAgICAgICAgICAgICAgZWxz
ZQogICAgICAgICAgICAgICAgICAgICAgICBlY2hvIC1lICLln5/lkI3vvJoke2RvbWFpbn0gLSDo
r4HkuabmiJbnp4HpkqXnvLrlpLHjgIIiCiAgICAgICAgICAgICAgICAgICAgZmkKICAgICAgICAg
ICAgICAgIGRvbmUKICAgICAgICAgICAgZmkKICAgICAgICAgICAgIyBUaGUgcGFuZWwncyBjb25m
aWd1cmVkIGNlcnRpZmljYXRlIG1heSBsaXZlIG91dHNpZGUgL3Jvb3QvY2VydAogICAgICAgICAg
ICAjIChlLmcuIGNlcnRib3QgdW5kZXIgL2V0Yy9sZXRzZW5jcnlwdCkg4oCUIHNob3cgaXQgdG9v
ICgjNTA3MCkuCiAgICAgICAgICAgIGxvY2FsIHBhbmVsX2NlcnQ9JCgke3h1aV9mb2xkZXJ9L3gt
dWkgc2V0dGluZyAtZ2V0Q2VydCB0cnVlIHwgZ3JlcCAnY2VydDonIHwgYXdrIC1GJzogJyAne3By
aW50ICQyfScgfCB0ciAtZCAnWzpzcGFjZTpdJykKICAgICAgICAgICAgaWYgW1sgLW4gIiR7cGFu
ZWxfY2VydH0iICYmICIke3BhbmVsX2NlcnR9IiAhPSAvcm9vdC9jZXJ0LyogXV07IHRoZW4KICAg
ICAgICAgICAgICAgIGVjaG8gLWUgIumdouadv+ivgeS5pu+8iOiHquWumuS5iei3r+W+hO+8ie+8
miR7cGFuZWxfY2VydH0iCiAgICAgICAgICAgICAgICBpZiBbWyAtZiAiJHtwYW5lbF9jZXJ0fSIg
XV0gJiYgY29tbWFuZCAtdiBvcGVuc3NsID4gL2Rldi9udWxsIDI+JjE7IHRoZW4KICAgICAgICAg
ICAgICAgICAgICBsb2NhbCBwYW5lbF9zYW5zPSQob3BlbnNzbCB4NTA5IC1pbiAiJHtwYW5lbF9j
ZXJ0fSIgLW5vb3V0IC1leHQgc3ViamVjdEFsdE5hbWUgMj4gL2Rldi9udWxsIFwKICAgICAgICAg
ICAgICAgICAgICAgICAgfCBncmVwIC1FbyAnRE5TOlteLFs6c3BhY2U6XV0rJyB8IGN1dCAtZDog
LWYyIHwgdHIgJ1xuJyAnICcpCiAgICAgICAgICAgICAgICAgICAgW1sgLW4gIiR7cGFuZWxfc2Fu
c30iIF1dICYmIGVjaG8gLWUgIlx0Q292ZXJzOiAke3BhbmVsX3NhbnN9IgogICAgICAgICAgICAg
ICAgZmkKICAgICAgICAgICAgZmkKICAgICAgICAgICAgc3NsX2NlcnRfaXNzdWVfbWFpbgogICAg
ICAgICAgICA7OwogICAgICAgIDUpCiAgICAgICAgICAgIGVjaG8gLWUgIiR7Z3JlZW59XHQxLiR7
cGxhaW59IOS9v+eUqCAvcm9vdC9jZXJ0IOS4i+eahOivgeS5piIKICAgICAgICAgICAgZWNobyAt
ZSAiJHtncmVlbn1cdDIuJHtwbGFpbn0g5omL5Yqo6L6T5YWl6K+B5Lmm5paH5Lu26Lev5b6E77yI
5L6L5aaCIGNlcnRib3TjgIEvZXRjL2xldHNlbmNyeXB0Ly4uLu+8iSIKICAgICAgICAgICAgcmVh
ZCAtcnAgIuivt+mAieaLqe+8miIgcGF0aENob2ljZQogICAgICAgICAgICBpZiBbWyAiJHBhdGhD
aG9pY2UiID09ICIyIiBdXTsgdGhlbgogICAgICAgICAgICAgICAgcmVhZCAtcnAgIuivgeS5puaW
h+S7tui3r+W+hO+8iGZ1bGxjaGFpbu+8ie+8miIgd2ViQ2VydEZpbGUKICAgICAgICAgICAgICAg
IHJlYWQgLXJwICLnp4HpkqXmlofku7bot6/lvoTvvJoiIHdlYktleUZpbGUKICAgICAgICAgICAg
ICAgIGlmIFtbIC1mICIke3dlYkNlcnRGaWxlfSIgJiYgLWYgIiR7d2ViS2V5RmlsZX0iIF1dOyB0
aGVuCiAgICAgICAgICAgICAgICAgICAgJHt4dWlfZm9sZGVyfS94LXVpIGNlcnQgLXdlYkNlcnQg
IiR3ZWJDZXJ0RmlsZSIgLXdlYkNlcnRLZXkgIiR3ZWJLZXlGaWxlIgogICAgICAgICAgICAgICAg
ICAgIGVjaG8gIumdouadv+ivgeS5pui3r+W+hOW3suiuvue9ru+8miIKICAgICAgICAgICAgICAg
ICAgICBlY2hvICIgIC0g6K+B5Lmm5paH5Lu277yaJHdlYkNlcnRGaWxlIgogICAgICAgICAgICAg
ICAgICAgIGVjaG8gIiAgLSDnp4HpkqXmlofku7bvvJokd2ViS2V5RmlsZSIKICAgICAgICAgICAg
ICAgICAgICByZXN0YXJ0CiAgICAgICAgICAgICAgICBlbHNlCiAgICAgICAgICAgICAgICAgICAg
ZWNobyAi5om+5LiN5Yiw6K+B5Lmm5oiW56eB6ZKl5paH5Lu244CCIgogICAgICAgICAgICAgICAg
ZmkKICAgICAgICAgICAgICAgIHNzbF9jZXJ0X2lzc3VlX21haW4KICAgICAgICAgICAgICAgIHJl
dHVybgogICAgICAgICAgICBmaQogICAgICAgICAgICBsb2NhbCBkb21haW5zPSQoZmluZCAvcm9v
dC9jZXJ0LyAtbWluZGVwdGggMSAtbWF4ZGVwdGggMSAtdHlwZSBkIC1leGVjIGJhc2VuYW1lIHt9
IFw7IDI+IC9kZXYvbnVsbCkKICAgICAgICAgICAgaWYgWyAteiAiJGRvbWFpbnMiIF07IHRoZW4K
ICAgICAgICAgICAgICAgIGVjaG8gIuayoeacieaJvuWIsOivgeS5puOAgiIKICAgICAgICAgICAg
ZWxzZQogICAgICAgICAgICAgICAgZWNobyAi5Y+v55So5Z+f5ZCN77yaIgogICAgICAgICAgICAg
ICAgZWNobyAiJGRvbWFpbnMiCiAgICAgICAgICAgICAgICByZWFkIC1ycCAi6K+36YCJ5oup6KaB
57uZ6Z2i5p2/5L2/55So55qE5Z+f5ZCN77yaIiBkb21haW4KCiAgICAgICAgICAgICAgICBpZiBl
Y2hvICIkZG9tYWlucyIgfCBncmVwIC1xdyAiJGRvbWFpbiI7IHRoZW4KICAgICAgICAgICAgICAg
ICAgICBsb2NhbCB3ZWJDZXJ0RmlsZT0iL3Jvb3QvY2VydC8ke2RvbWFpbn0vZnVsbGNoYWluLnBl
bSIKICAgICAgICAgICAgICAgICAgICBsb2NhbCB3ZWJLZXlGaWxlPSIvcm9vdC9jZXJ0LyR7ZG9t
YWlufS9wcml2a2V5LnBlbSIKCiAgICAgICAgICAgICAgICAgICAgaWYgW1sgLWYgIiR7d2ViQ2Vy
dEZpbGV9IiAmJiAtZiAiJHt3ZWJLZXlGaWxlfSIgXV07IHRoZW4KICAgICAgICAgICAgICAgICAg
ICAgICAgJHt4dWlfZm9sZGVyfS94LXVpIGNlcnQgLXdlYkNlcnQgIiR3ZWJDZXJ0RmlsZSIgLXdl
YkNlcnRLZXkgIiR3ZWJLZXlGaWxlIgogICAgICAgICAgICAgICAgICAgICAgICBlY2hvICLlt7Lk
uLrpnaLmnb/orr7nva7ln5/lkI3or4HkuabvvJokZG9tYWluIgogICAgICAgICAgICAgICAgICAg
ICAgICBlY2hvICIgIC0g6K+B5Lmm5paH5Lu277yaJHdlYkNlcnRGaWxlIgogICAgICAgICAgICAg
ICAgICAgICAgICBlY2hvICIgIC0g56eB6ZKl5paH5Lu277yaJHdlYktleUZpbGUiCiAgICAgICAg
ICAgICAgICAgICAgICAgICMgUmVnaXN0ZXIgdGhlIGFjbWUuc2ggaW5zdGFsbC1jZXJ0IGhvb2sg
c28gYXV0by1yZW5ld2FsIGNvcGllcyB0aGUKICAgICAgICAgICAgICAgICAgICAgICAgIyByZW5l
d2VkIGNlcnQgdG8gdGhlc2UgcGF0aHMgYW5kIHJlbG9hZHMgdGhlIHBhbmVsLiBXaXRob3V0IGl0
IGFjbWUuc2gKICAgICAgICAgICAgICAgICAgICAgICAgIyByZW5ld3MgYnV0IG5ldmVyIHVwZGF0
ZXMgL3Jvb3QvY2VydCwgc2lsZW50bHkgc2VydmluZyBhIHN0YWxlIGNlcnQuCiAgICAgICAgICAg
ICAgICAgICAgICAgIGlmIGNvbW1hbmQgLXYgfi8uYWNtZS5zaC9hY21lLnNoICY+IC9kZXYvbnVs
bCAmJiB+Ly5hY21lLnNoL2FjbWUuc2ggLS1saXN0IDI+IC9kZXYvbnVsbCB8IGF3ayAne3ByaW50
ICQxfScgfCBncmVwIC1GeHEgIiR7ZG9tYWlufSI7IHRoZW4KICAgICAgICAgICAgICAgICAgICAg
ICAgICAgIH4vLmFjbWUuc2gvYWNtZS5zaCAtLWluc3RhbGxjZXJ0IC0tZm9yY2UgLWQgIiR7ZG9t
YWlufSIgXAogICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgIC0ta2V5LWZpbGUgIiR7d2Vi
S2V5RmlsZX0iIFwKICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgICAtLWZ1bGxjaGFpbi1m
aWxlICIke3dlYkNlcnRGaWxlfSIgXAogICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgIC0t
cmVsb2FkY21kICJ4LXVpIHJlc3RhcnQiIDI+JjEgfHwgdHJ1ZQogICAgICAgICAgICAgICAgICAg
ICAgICAgICAgZWNobyAi5bey5Li6ICR7ZG9tYWlufSDorr7nva4gYWNtZS5zaCDoh6rliqjnu63m
nJ/jgIIiCiAgICAgICAgICAgICAgICAgICAgICAgIGZpCiAgICAgICAgICAgICAgICAgICAgICAg
IHJlc3RhcnQKICAgICAgICAgICAgICAgICAgICBlbHNlCiAgICAgICAgICAgICAgICAgICAgICAg
IGVjaG8gIuaJvuS4jeWIsOivpeWfn+WQjeeahOivgeS5puaIluengemSpe+8miRkb21haW4uIgog
ICAgICAgICAgICAgICAgICAgIGZpCiAgICAgICAgICAgICAgICBlbHNlCiAgICAgICAgICAgICAg
ICAgICAgZWNobyAi6L6T5YWl55qE5Z+f5ZCN5peg5pWI44CCIgogICAgICAgICAgICAgICAgZmkK
ICAgICAgICAgICAgZmkKICAgICAgICAgICAgc3NsX2NlcnRfaXNzdWVfbWFpbgogICAgICAgICAg
ICA7OwogICAgICAgIDYpCiAgICAgICAgICAgIGVjaG8gLWUgIiR7eWVsbG93feS4uiBJUCDlnLDl
nYDnlLPor7cgTGV0J3MgRW5jcnlwdCBTU0wg6K+B5LmmJHtwbGFpbn0iCiAgICAgICAgICAgIGVj
aG8gLWUgIuS8mueUqOefreacn+ivgeS5puaWueahiOS4uuacjeWKoeWZqCBJUCDnlLPor7for4Hk
uabjgIIiCiAgICAgICAgICAgIGVjaG8gLWUgIiR7eWVsbG93feivgeS5puacieaViOacn+e6piA2
IOWkqe+8jGFjbWUuc2gg5Lya5a6a5pe26Ieq5Yqo57ut5pyf44CCJHtwbGFpbn0iCiAgICAgICAg
ICAgIGVjaG8gLWUgIiR7eWVsbG93fTgwIOerr+WPo+W/hemhu+aUvuihjO+8jOW5tuiDveS7juWk
lue9keiuv+mXruOAgiR7cGxhaW59IgogICAgICAgICAgICBjb25maXJtICLmmK/lkKbnu6fnu63v
vJ8iICJ5IgogICAgICAgICAgICBpZiBbWyAkPyA9PSAwIF1dOyB0aGVuCiAgICAgICAgICAgICAg
ICBzc2xfY2VydF9pc3N1ZV9mb3JfaXAKICAgICAgICAgICAgZmkKICAgICAgICAgICAgc3NsX2Nl
cnRfaXNzdWVfbWFpbgogICAgICAgICAgICA7OwoKICAgICAgICAqKQogICAgICAgICAgICBlY2hv
IC1lICIke3JlZH3pgInpobnml6DmlYjvvIzor7fovpPlhaXmraPnoa7nmoTmlbDlrZfjgIIke3Bs
YWlufVxuIgogICAgICAgICAgICBzc2xfY2VydF9pc3N1ZV9tYWluCiAgICAgICAgICAgIDs7CiAg
ICBlc2FjCn0KCnNzbF9jZXJ0X2lzc3VlX2Zvcl9pcCgpIHsKICAgIExPR0kgIuW8gOWni+S4uuac
jeWKoeWZqCBJUCDoh6rliqjnlLPor7cgU1NMIOivgeS5pi4uLiIKICAgIExPR0kgIuS9v+eUqCBM
ZXQncyBFbmNyeXB0IOefreacn+ivgeS5pu+8iOe6piA2IOWkqe+8jOiHquWKqOe7reacn++8iSIK
CiAgICBsb2NhbCBleGlzdGluZ193ZWJCYXNlUGF0aD0kKCR7eHVpX2ZvbGRlcn0veC11aSBzZXR0
aW5nIC1zaG93IHRydWUgfCBncmVwIC1FbyAnd2ViQmFzZVBhdGg6IC4rJyB8IGF3ayAne3ByaW50
ICQyfScpCiAgICBsb2NhbCBleGlzdGluZ19wb3J0PSQoJHt4dWlfZm9sZGVyfS94LXVpIHNldHRp
bmcgLXNob3cgdHJ1ZSB8IGdyZXAgLUVvICdwb3J0OiAuKycgfCBhd2sgJ3twcmludCAkMn0nKQoK
ICAgICMgR2V0IHNlcnZlciBJUAogICAgbG9jYWwgVVJMX2xpc3RzPSgKICAgICAgICAiaHR0cHM6
Ly9hcGk0LmlwaWZ5Lm9yZyIKICAgICAgICAiaHR0cHM6Ly9pcHY0LmljYW5oYXppcC5jb20iCiAg
ICAgICAgImh0dHBzOi8vdjQuYXBpLmlwaW5mby5pby9pcCIKICAgICAgICAiaHR0cHM6Ly9pcHY0
Lm15ZXh0ZXJuYWxpcC5jb20vcmF3IgogICAgICAgICJodHRwczovLzQuaWRlbnQubWUiCiAgICAg
ICAgImh0dHBzOi8vY2hlY2staG9zdC5uZXQvaXAiCiAgICApCiAgICBsb2NhbCBzZXJ2ZXJfaXA9
IiIKICAgIGZvciBpcF9hZGRyZXNzIGluICIke1VSTF9saXN0c1tAXX0iOyBkbwogICAgICAgIGxv
Y2FsIHJlc3BvbnNlPSQoY3VybCAtcyAtdyAiXG4le2h0dHBfY29kZX0iIC0tbWF4LXRpbWUgMyAi
JHtpcF9hZGRyZXNzfSIgMj4gL2Rldi9udWxsKQogICAgICAgIGxvY2FsIGh0dHBfY29kZT0kKGVj
aG8gIiRyZXNwb25zZSIgfCB0YWlsIC1uMSkKICAgICAgICBsb2NhbCBpcF9yZXN1bHQ9JChlY2hv
ICIkcmVzcG9uc2UiIHwgaGVhZCAtbi0xIHwgdHIgLWQgJ1s6c3BhY2U6XSInKQogICAgICAgIGlm
IFtbICIke2h0dHBfY29kZX0iID09ICIyMDAiICYmICIke2lwX3Jlc3VsdH0iID1+IF5bMC05XStc
LlswLTldK1wuWzAtOV0rXC5bMC05XSskIF1dOyB0aGVuCiAgICAgICAgICAgIHNlcnZlcl9pcD0i
JHtpcF9yZXN1bHR9IgogICAgICAgICAgICBicmVhawogICAgICAgIGZpCiAgICBkb25lCgogICAg
aWYgW1sgLW4gIiRzZXJ2ZXJfaXAiIF1dOyB0aGVuCiAgICAgICAgTE9HSSAi5qOA5rWL5Yiw5pyN
5Yqh5ZmoIElQ77yaJHtzZXJ2ZXJfaXB9IgogICAgICAgIGlmICEgY29uZmlybSAiSXMgJHtzZXJ2
ZXJfaXB9IHRoZSBjb3JyZWN0IGluY29taW5nIHB1YmxpYyBJUHY0IGFkZHJlc3MgZm9yIHRoaXMg
c2VydmVyPyIgInkiOyB0aGVuCiAgICAgICAgICAgIHNlcnZlcl9pcD0iIgogICAgICAgIGZpCiAg
ICBlbHNlCiAgICAgICAgTE9HSSAi5peg5rOV6Ieq5Yqo6I635Y+W5pyN5Yqh5ZmoIElQ44CCIgog
ICAgZmkKCiAgICB3aGlsZSBbWyAteiAiJHNlcnZlcl9pcCIgXV07IGRvCiAgICAgICAgcmVhZCAt
cnAgIuivt+i+k+WFpeacjeWKoeWZqOeahOWFrOe9kSBJUHY0IOWcsOWdgO+8miIgc2VydmVyX2lw
CiAgICAgICAgc2VydmVyX2lwPSIke3NlcnZlcl9pcC8vIC99IgogICAgICAgIGlmIFtbICEgIiRz
ZXJ2ZXJfaXAiID1+IF5bMC05XStcLlswLTldK1wuWzAtOV0rXC5bMC05XSskIF1dOyB0aGVuCiAg
ICAgICAgICAgIExPR0UgIklQdjQg5Zyw5Z2A5qC85byP5LiN5a+577yM6K+36YeN5paw6L6T5YWl
44CCIgogICAgICAgICAgICBzZXJ2ZXJfaXA9IiIKICAgICAgICBmaQogICAgZG9uZQoKICAgIExP
R0kgIuato+WcqOS4uuacjeWKoeWZqCBJUCDnlLPor7for4HkuabvvJoke3NlcnZlcl9pcH0iCgog
ICAgIyBBc2sgZm9yIG9wdGlvbmFsIElQdjYKICAgIGxvY2FsIGlwdjZfYWRkcj0iIgogICAgcmVh
ZCAtcnAgIuaYr+WQpuWQjOaXtuWMheWQqyBJUHY2IOWcsOWdgO+8n++8iOebtOaOpeWbnui9pui3
s+i/h++8ie+8miIgaXB2Nl9hZGRyCiAgICBpcHY2X2FkZHI9IiR7aXB2Nl9hZGRyLy8gL30iICMg
VHJpbSB3aGl0ZXNwYWNlCgogICAgIyBjaGVjayBmb3IgYWNtZS5zaCBmaXJzdAogICAgaWYgISBj
b21tYW5kIC12IH4vLmFjbWUuc2gvYWNtZS5zaCAmPiAvZGV2L251bGw7IHRoZW4KICAgICAgICBM
T0dJICLmsqHmnInmib7liLAgYWNtZS5zaO+8jOato+WcqOWuieijhS4uLiIKICAgICAgICBpbnN0
YWxsX2FjbWUKICAgICAgICBpZiBbICQ/IC1uZSAwIF07IHRoZW4KICAgICAgICAgICAgTE9HRSAi
YWNtZS5zaCDlronoo4XlpLHotKUiCiAgICAgICAgICAgIHJldHVybiAxCiAgICAgICAgZmkKICAg
IGZpCgogICAgIyBpbnN0YWxsIHNvY2F0CiAgICBjYXNlICIke3JlbGVhc2V9IiBpbgogICAgICAg
IHVidW50dSB8IGRlYmlhbiB8IGFybWJpYW4pCiAgICAgICAgICAgIGFwdC1nZXQgdXBkYXRlID4g
L2Rldi9udWxsIDI+JjEgJiYgYXB0LWdldCBpbnN0YWxsIHNvY2F0IC15ID4gL2Rldi9udWxsIDI+
JjEKICAgICAgICAgICAgOzsKICAgICAgICBmZWRvcmEgfCBhbXpuIHwgdmlydHVvenpvIHwgcmhl
bCB8IGFsbWFsaW51eCB8IHJvY2t5IHwgb2wpCiAgICAgICAgICAgIGRuZiBtYWtlY2FjaGUgLXkg
PiAvZGV2L251bGwgMj4mMSAmJiBkbmYgLXkgaW5zdGFsbCBzb2NhdCA+IC9kZXYvbnVsbCAyPiYx
CiAgICAgICAgICAgIDs7CiAgICAgICAgY2VudG9zKQogICAgICAgICAgICBpZiBbWyAiJHtWRVJT
SU9OX0lEfSIgPX4gXjcgXV07IHRoZW4KICAgICAgICAgICAgICAgIHl1bSBtYWtlY2FjaGUgLXkg
PiAvZGV2L251bGwgMj4mMSAmJiB5dW0gLXkgaW5zdGFsbCBzb2NhdCA+IC9kZXYvbnVsbCAyPiYx
CiAgICAgICAgICAgIGVsc2UKICAgICAgICAgICAgICAgIGRuZiBtYWtlY2FjaGUgLXkgPiAvZGV2
L251bGwgMj4mMSAmJiBkbmYgLXkgaW5zdGFsbCBzb2NhdCA+IC9kZXYvbnVsbCAyPiYxCiAgICAg
ICAgICAgIGZpCiAgICAgICAgICAgIDs7CiAgICAgICAgYXJjaCB8IG1hbmphcm8gfCBwYXJjaCkK
ICAgICAgICAgICAgcGFjbWFuIC1TeSAtLW5vY29uZmlybSBzb2NhdCA+IC9kZXYvbnVsbCAyPiYx
CiAgICAgICAgICAgIDs7CiAgICAgICAgb3BlbnN1c2UtdHVtYmxld2VlZCB8IG9wZW5zdXNlLWxl
YXApCiAgICAgICAgICAgIHp5cHBlciByZWZyZXNoID4gL2Rldi9udWxsIDI+JjEgJiYgenlwcGVy
IC1xIGluc3RhbGwgLXkgc29jYXQgPiAvZGV2L251bGwgMj4mMQogICAgICAgICAgICA7OwogICAg
ICAgIGFscGluZSkKICAgICAgICAgICAgYXBrIGFkZCBzb2NhdCBjdXJsIG9wZW5zc2wgPiAvZGV2
L251bGwgMj4mMQogICAgICAgICAgICA7OwogICAgICAgICopCiAgICAgICAgICAgIExPR1cgIlVu
c3VwcG9ydGVkIE9TIGZvciBhdXRvbWF0aWMgc29jYXQgaW5zdGFsbGF0aW9uIgogICAgICAgICAg
ICA7OwogICAgZXNhYwoKICAgICMgQ3JlYXRlIGNlcnRpZmljYXRlIGRpcmVjdG9yeQogICAgY2Vy
dFBhdGg9Ii9yb290L2NlcnQvaXAiCiAgICBta2RpciAtcCAiJGNlcnRQYXRoIgoKICAgICMgQnVp
bGQgZG9tYWluIGFyZ3VtZW50cwogICAgbG9jYWwgZG9tYWluX2FyZ3M9Ii1kICR7c2VydmVyX2lw
fSIKICAgIGlmIFtbIC1uICIkaXB2Nl9hZGRyIiBdXSAmJiBpc19pcHY2ICIkaXB2Nl9hZGRyIjsg
dGhlbgogICAgICAgIGRvbWFpbl9hcmdzPSIke2RvbWFpbl9hcmdzfSAtZCAke2lwdjZfYWRkcn0i
CiAgICAgICAgTE9HSSAi5YyF5ZCrIElQdjYg5Zyw5Z2A77yaJHtpcHY2X2FkZHJ9IgogICAgZmkK
CiAgICAjIENob29zZSBwb3J0IGZvciBIVFRQLTAxIGxpc3RlbmVyIChkZWZhdWx0IDgwLCBhbGxv
dyBvdmVycmlkZSkKICAgIGxvY2FsIFdlYlBvcnQ9IiIKICAgIHJlYWQgLXJwICJBQ01FIOmqjOiv
geS9v+eUqOeahOerr+WPo++8iOm7mOiupCA4MO+8ie+8miIgV2ViUG9ydAogICAgV2ViUG9ydD0i
JHtXZWJQb3J0Oi04MH0iCiAgICBpZiAhIFtbICIke1dlYlBvcnR9IiA9fiBeWzAtOV0rJCBdXSB8
fCAoKFdlYlBvcnQgPCAxIHx8IFdlYlBvcnQgPiA2NTUzNSkpOyB0aGVuCiAgICAgICAgTE9HRSAi
56uv5Y+j5peg5pWI77yM5pS555SoIDgw44CCIgogICAgICAgIFdlYlBvcnQ9ODAKICAgIGZpCiAg
ICBMT0dJICJVc2luZyBwb3J0ICR7V2ViUG9ydH0gdG8gaXNzdWUgY2VydGlmaWNhdGUgZm9yIElQ
OiAke3NlcnZlcl9pcH0iCiAgICBpZiBbWyAiJHtXZWJQb3J0fSIgLW5lIDgwIF1dOyB0aGVuCiAg
ICAgICAgTE9HSSAi5o+Q56S677yaTGV0J3MgRW5jcnlwdCDku43kvJrorr/pl64gODAg56uv5Y+j
77yM6K+35oqK5aSW6YOoIDgwIOerr+WPo+i9rOWPkeWIsCAke1dlYlBvcnR944CCIgogICAgZmkK
CiAgICB3aGlsZSB0cnVlOyBkbwogICAgICAgIGlmIGlzX3BvcnRfaW5fdXNlICIke1dlYlBvcnR9
IjsgdGhlbgogICAgICAgICAgICBMT0dJICJQb3J0ICR7V2ViUG9ydH0g5q2j6KKr5Y2g55So44CC
IgoKICAgICAgICAgICAgbG9jYWwgYWx0X3BvcnQ9IiIKICAgICAgICAgICAgcmVhZCAtcnAgIuiv
t+i+k+WFpSBhY21lLnNoIOS9v+eUqOeahOWFtuS7luerr+WPo++8iOebtOaOpeWbnui9puaUvuW8
g++8ie+8miIgYWx0X3BvcnQKICAgICAgICAgICAgYWx0X3BvcnQ9IiR7YWx0X3BvcnQvLyAvfSIK
ICAgICAgICAgICAgaWYgW1sgLXogIiR7YWx0X3BvcnR9IiBdXTsgdGhlbgogICAgICAgICAgICAg
ICAgTE9HRSAiUG9ydCAke1dlYlBvcnR9IOiiq+WNoOeUqO+8jOaXoOazleeUs+ivt+ivgeS5puOA
giIKICAgICAgICAgICAgICAgIHJldHVybiAxCiAgICAgICAgICAgIGZpCiAgICAgICAgICAgIGlm
ICEgW1sgIiR7YWx0X3BvcnR9IiA9fiBeWzAtOV0rJCBdXSB8fCAoKGFsdF9wb3J0IDwgMSB8fCBh
bHRfcG9ydCA+IDY1NTM1KSk7IHRoZW4KICAgICAgICAgICAgICAgIExPR0UgIuerr+WPo+aXoOaV
iOOAgiIKICAgICAgICAgICAgICAgIHJldHVybiAxCiAgICAgICAgICAgIGZpCiAgICAgICAgICAg
IFdlYlBvcnQ9IiR7YWx0X3BvcnR9IgogICAgICAgICAgICBjb250aW51ZQogICAgICAgIGVsc2UK
ICAgICAgICAgICAgTE9HSSAiUG9ydCAke1dlYlBvcnR9IOepuumXsu+8jOWPr+eUqOS6jumqjOiv
geOAgiIKICAgICAgICAgICAgYnJlYWsKICAgICAgICBmaQogICAgZG9uZQoKICAgICMgUmVsb2Fk
IGNvbW1hbmQgLSByZXN0YXJ0cyBwYW5lbCBhZnRlciByZW5ld2FsCiAgICBsb2NhbCByZWxvYWRD
bWQ9InN5c3RlbWN0bCByZXN0YXJ0IHgtdWkgMj4vZGV2L251bGwgfHwgcmMtc2VydmljZSB4LXVp
IHJlc3RhcnQgMj4vZGV2L251bGwiCgogICAgIyBpc3N1ZSB0aGUgY2VydGlmaWNhdGUgZm9yIElQ
IHdpdGggc2hvcnRsaXZlZCBwcm9maWxlCiAgICB+Ly5hY21lLnNoL2FjbWUuc2ggLS1zZXQtZGVm
YXVsdC1jYSAtLXNlcnZlciBsZXRzZW5jcnlwdCAtLWZvcmNlCiAgICB+Ly5hY21lLnNoL2FjbWUu
c2ggLS1pc3N1ZSBcCiAgICAgICAgJHtkb21haW5fYXJnc30gXAogICAgICAgIC0tc3RhbmRhbG9u
ZSBcCiAgICAgICAgLS1zZXJ2ZXIgbGV0c2VuY3J5cHQgXAogICAgICAgIC0tY2VydGlmaWNhdGUt
cHJvZmlsZSBzaG9ydGxpdmVkIFwKICAgICAgICAtLWRheXMgNiBcCiAgICAgICAgLS1odHRwcG9y
dCAke1dlYlBvcnR9IFwKICAgICAgICAtLWZvcmNlCgogICAgaWYgWyAkPyAtbmUgMCBdOyB0aGVu
CiAgICAgICAgTE9HRSAiSVAg6K+B5Lmm55Sz6K+35aSx6LSl77yaJHtzZXJ2ZXJfaXB9IgogICAg
ICAgIExPR0UgIuivt+ehruiupOerr+WPoyAke1dlYlBvcnR9IOW3suaUvuihjO+8jOW5tuS4lOac
jeWKoeWZqOiDveS7juWklue9keiuv+mXriIKICAgICAgICAjIENsZWFudXAgYWNtZS5zaCBkYXRh
IGZvciBib3RoIElQdjQgYW5kIElQdjYgaWYgc3BlY2lmaWVkCiAgICAgICAgcm0gLXJmIH4vLmFj
bWUuc2gvJHtzZXJ2ZXJfaXB9IH4vLmFjbWUuc2gvJHtzZXJ2ZXJfaXB9X2VjYyAyPiAvZGV2L251
bGwKICAgICAgICBbWyAtbiAiJGlwdjZfYWRkciIgXV0gJiYgcm0gLXJmIH4vLmFjbWUuc2gvJHtp
cHY2X2FkZHJ9IH4vLmFjbWUuc2gvJHtpcHY2X2FkZHJ9X2VjYyAyPiAvZGV2L251bGwKICAgICAg
ICBybSAtcmYgJHtjZXJ0UGF0aH0gMj4gL2Rldi9udWxsCiAgICAgICAgcmV0dXJuIDEKICAgIGVs
c2UKICAgICAgICBMT0dJICJJUCDor4HkuabnlLPor7fmiJDlip/vvJoke3NlcnZlcl9pcH0iCiAg
ICBmaQoKICAgICMgSW5zdGFsbCB0aGUgY2VydGlmaWNhdGUKICAgICMgTm90ZTogYWNtZS5zaCBt
YXkgcmVwb3J0ICJSZWxvYWQgZXJyb3IiIGFuZCBleGl0IG5vbi16ZXJvIGlmIHJlbG9hZGNtZCBm
YWlscywKICAgICMgYnV0IHRoZSBjZXJ0IGZpbGVzIGFyZSBzdGlsbCBpbnN0YWxsZWQuIFdlIGNo
ZWNrIGZvciBmaWxlcyBpbnN0ZWFkIG9mIGV4aXQgY29kZS4KICAgIH4vLmFjbWUuc2gvYWNtZS5z
aCAtLWluc3RhbGxjZXJ0IC0tZm9yY2UgLWQgJHtzZXJ2ZXJfaXB9IFwKICAgICAgICAtLWtleS1m
aWxlICIke2NlcnRQYXRofS9wcml2a2V5LnBlbSIgXAogICAgICAgIC0tZnVsbGNoYWluLWZpbGUg
IiR7Y2VydFBhdGh9L2Z1bGxjaGFpbi5wZW0iIFwKICAgICAgICAtLXJlbG9hZGNtZCAiJHtyZWxv
YWRDbWR9IiAyPiYxIHx8IHRydWUKCiAgICAjIFZlcmlmeSBjZXJ0aWZpY2F0ZSBmaWxlcyBleGlz
dCAoZG9uJ3QgcmVseSBvbiBleGl0IGNvZGUgLSByZWxvYWRjbWQgZmFpbHVyZSBjYXVzZXMgbm9u
LXplcm8pCiAgICBpZiBbWyAhIC1mICIke2NlcnRQYXRofS9mdWxsY2hhaW4ucGVtIiB8fCAhIC1m
ICIke2NlcnRQYXRofS9wcml2a2V5LnBlbSIgXV07IHRoZW4KICAgICAgICBMT0dFICLlronoo4Xl
kI7mib7kuI3liLDor4Hkuabmlofku7YiCiAgICAgICAgIyBDbGVhbnVwIGFjbWUuc2ggZGF0YSBm
b3IgYm90aCBJUHY0IGFuZCBJUHY2IGlmIHNwZWNpZmllZAogICAgICAgIHJtIC1yZiB+Ly5hY21l
LnNoLyR7c2VydmVyX2lwfSB+Ly5hY21lLnNoLyR7c2VydmVyX2lwfV9lY2MgMj4gL2Rldi9udWxs
CiAgICAgICAgW1sgLW4gIiRpcHY2X2FkZHIiIF1dICYmIHJtIC1yZiB+Ly5hY21lLnNoLyR7aXB2
Nl9hZGRyfSB+Ly5hY21lLnNoLyR7aXB2Nl9hZGRyfV9lY2MgMj4gL2Rldi9udWxsCiAgICAgICAg
cm0gLXJmICR7Y2VydFBhdGh9IDI+IC9kZXYvbnVsbAogICAgICAgIHJldHVybiAxCiAgICBmaQoK
ICAgIExPR0kgIuivgeS5puaWh+S7tuWuieijheaIkOWKnyIKCiAgICAjIGVuYWJsZSBhdXRvLXJl
bmV3CiAgICB+Ly5hY21lLnNoL2FjbWUuc2ggLS11cGdyYWRlIC0tYXV0by11cGdyYWRlID4gL2Rl
di9udWxsIDI+JjEKICAgIGNobW9kIDYwMCAkY2VydFBhdGgvcHJpdmtleS5wZW0gMj4gL2Rldi9u
dWxsCiAgICBjaG1vZCA2NDQgJGNlcnRQYXRoL2Z1bGxjaGFpbi5wZW0gMj4gL2Rldi9udWxsCgog
ICAgIyBQcm9tcHQgdXNlciB0byBzZXQgcGFuZWwgcGF0aHMgYWZ0ZXIgc3VjY2Vzc2Z1bCBjZXJ0
aWZpY2F0ZSBpbnN0YWxsYXRpb24KICAgIGxvY2FsIHdlYkNlcnRGaWxlPSIke2NlcnRQYXRofS9m
dWxsY2hhaW4ucGVtIgogICAgbG9jYWwgd2ViS2V5RmlsZT0iJHtjZXJ0UGF0aH0vcHJpdmtleS5w
ZW0iCgogICAgcmVhZCAtcnAgIuaYr+WQpuiuqemdouadv+S9v+eUqOi/meW8oOivgeS5pu+8nyh5
L24p77yaIiBzZXRQYW5lbAogICAgaWYgW1sgIiRzZXRQYW5lbCIgPT0gInkiIHx8ICIkc2V0UGFu
ZWwiID09ICJZIiBdXTsgdGhlbgogICAgICAgIGlmIFtbIC1mICIkd2ViQ2VydEZpbGUiICYmIC1m
ICIkd2ViS2V5RmlsZSIgXV07IHRoZW4KICAgICAgICAgICAgJHt4dWlfZm9sZGVyfS94LXVpIGNl
cnQgLXdlYkNlcnQgIiR3ZWJDZXJ0RmlsZSIgLXdlYkNlcnRLZXkgIiR3ZWJLZXlGaWxlIgogICAg
ICAgICAgICBMT0dJICLlt7LkuLrpnaLmnb/orr7nva4gSVAg6K+B5Lmm77yaJHNlcnZlcl9pcCIK
ICAgICAgICAgICAgTE9HSSAiICAtIOivgeS5puaWh+S7tu+8miR3ZWJDZXJ0RmlsZSIKICAgICAg
ICAgICAgTE9HSSAiICAtIOengemSpeaWh+S7tu+8miR3ZWJLZXlGaWxlIgogICAgICAgICAgICBM
T0dJICIgIC0g5pyJ5pWI5pyf77ya57qmIDYg5aSp77yIYWNtZS5zaCDlrprml7boh6rliqjnu63m
nJ/vvIkiCiAgICAgICAgICAgIGVjaG8gLWUgIiR7Z3JlZW596K6/6Zeu5Zyw5Z2A77yaaHR0cHM6
Ly8ke3NlcnZlcl9pcH06JHtleGlzdGluZ19wb3J0fSR7ZXhpc3Rpbmdfd2ViQmFzZVBhdGh9JHtw
bGFpbn0iCiAgICAgICAgICAgIExPR0kgIumdouadv+WwhumHjeWQr+S7peWQr+eUqOivgeS5pi4u
LiIKICAgICAgICAgICAgcmVzdGFydAogICAgICAgIGVsc2UKICAgICAgICAgICAgTE9HRSAi6ZSZ
6K+v77ya5om+5LiN5Yiw6K+lIElQIOeahOivgeS5puaIluengemSpeaWh+S7tu+8miRzZXJ2ZXJf
aXAuIgogICAgICAgICAgICByZXR1cm4gMQogICAgICAgIGZpCiAgICBlbHNlCiAgICAgICAgTE9H
SSAi6Lez6L+H6Z2i5p2/6K+B5Lmm6K6+572u44CCIgogICAgZmkKCiAgICByZXR1cm4gMAp9Cgpz
c2xfY2VydF9pc3N1ZSgpIHsKICAgIGxvY2FsIGV4aXN0aW5nX3dlYkJhc2VQYXRoPSQoJHt4dWlf
Zm9sZGVyfS94LXVpIHNldHRpbmcgLXNob3cgdHJ1ZSB8IGdyZXAgLUVvICd3ZWJCYXNlUGF0aDog
LisnIHwgYXdrICd7cHJpbnQgJDJ9JykKICAgIGxvY2FsIGV4aXN0aW5nX3BvcnQ9JCgke3h1aV9m
b2xkZXJ9L3gtdWkgc2V0dGluZyAtc2hvdyB0cnVlIHwgZ3JlcCAtRW8gJ3BvcnQ6IC4rJyB8IGF3
ayAne3ByaW50ICQyfScpCiAgICAjIGNoZWNrIGZvciBhY21lLnNoIGZpcnN0CiAgICBpZiAhIGNv
bW1hbmQgLXYgfi8uYWNtZS5zaC9hY21lLnNoICY+IC9kZXYvbnVsbDsgdGhlbgogICAgICAgIGVj
aG8gIuayoeacieaJvuWIsCBhY21lLnNo77yM5bCG6Ieq5Yqo5a6J6KOFIgogICAgICAgIGluc3Rh
bGxfYWNtZQogICAgICAgIGlmIFsgJD8gLW5lIDAgXTsgdGhlbgogICAgICAgICAgICBMT0dFICJh
Y21lIOWuieijheWksei0pe+8jOivt+afpeeci+aXpeW/lyIKICAgICAgICAgICAgZXhpdCAxCiAg
ICAgICAgZmkKICAgIGZpCgogICAgIyBpbnN0YWxsIHNvY2F0CiAgICBjYXNlICIke3JlbGVhc2V9
IiBpbgogICAgICAgIHVidW50dSB8IGRlYmlhbiB8IGFybWJpYW4pCiAgICAgICAgICAgIGFwdC1n
ZXQgdXBkYXRlID4gL2Rldi9udWxsIDI+JjEgJiYgYXB0LWdldCBpbnN0YWxsIHNvY2F0IC15ID4g
L2Rldi9udWxsIDI+JjEKICAgICAgICAgICAgOzsKICAgICAgICBmZWRvcmEgfCBhbXpuIHwgdmly
dHVvenpvIHwgcmhlbCB8IGFsbWFsaW51eCB8IHJvY2t5IHwgb2wpCiAgICAgICAgICAgIGRuZiBt
YWtlY2FjaGUgLXkgPiAvZGV2L251bGwgMj4mMSAmJiBkbmYgLXkgaW5zdGFsbCBzb2NhdCA+IC9k
ZXYvbnVsbCAyPiYxCiAgICAgICAgICAgIDs7CiAgICAgICAgY2VudG9zKQogICAgICAgICAgICBp
ZiBbWyAiJHtWRVJTSU9OX0lEfSIgPX4gXjcgXV07IHRoZW4KICAgICAgICAgICAgICAgIHl1bSBt
YWtlY2FjaGUgLXkgPiAvZGV2L251bGwgMj4mMSAmJiB5dW0gLXkgaW5zdGFsbCBzb2NhdCA+IC9k
ZXYvbnVsbCAyPiYxCiAgICAgICAgICAgIGVsc2UKICAgICAgICAgICAgICAgIGRuZiBtYWtlY2Fj
aGUgLXkgPiAvZGV2L251bGwgMj4mMSAmJiBkbmYgLXkgaW5zdGFsbCBzb2NhdCA+IC9kZXYvbnVs
bCAyPiYxCiAgICAgICAgICAgIGZpCiAgICAgICAgICAgIDs7CiAgICAgICAgYXJjaCB8IG1hbmph
cm8gfCBwYXJjaCkKICAgICAgICAgICAgcGFjbWFuIC1TeSAtLW5vY29uZmlybSBzb2NhdCA+IC9k
ZXYvbnVsbCAyPiYxCiAgICAgICAgICAgIDs7CiAgICAgICAgb3BlbnN1c2UtdHVtYmxld2VlZCB8
IG9wZW5zdXNlLWxlYXApCiAgICAgICAgICAgIHp5cHBlciByZWZyZXNoID4gL2Rldi9udWxsIDI+
JjEgJiYgenlwcGVyIC1xIGluc3RhbGwgLXkgc29jYXQgPiAvZGV2L251bGwgMj4mMQogICAgICAg
ICAgICA7OwogICAgICAgIGFscGluZSkKICAgICAgICAgICAgYXBrIGFkZCBzb2NhdCBjdXJsIG9w
ZW5zc2wgPiAvZGV2L251bGwgMj4mMQogICAgICAgICAgICA7OwogICAgICAgICopCiAgICAgICAg
ICAgIExPR1cgIlVuc3VwcG9ydGVkIE9TIGZvciBhdXRvbWF0aWMgc29jYXQgaW5zdGFsbGF0aW9u
IgogICAgICAgICAgICA7OwogICAgZXNhYwogICAgaWYgWyAkPyAtbmUgMCBdOyB0aGVuCiAgICAg
ICAgTE9HRSAic29jYXQg5a6J6KOF5aSx6LSl77yM6K+35p+l55yL5pel5b+XIgogICAgICAgIGV4
aXQgMQogICAgZWxzZQogICAgICAgIExPR0kgInNvY2F0IOWuieijheaIkOWKny4uLiIKICAgIGZp
CgogICAgIyBnZXQgdGhlIGRvbWFpbiBoZXJlLCBhbmQgd2UgbmVlZCB0byB2ZXJpZnkgaXQKICAg
IGxvY2FsIGRvbWFpbj0iIgogICAgd2hpbGUgdHJ1ZTsgZG8KICAgICAgICByZWFkIC1ycCAi6K+3
6L6T5YWl5L2g55qE5Z+f5ZCN77yaIiBkb21haW4KICAgICAgICBkb21haW49IiR7ZG9tYWluLy8g
L30iICMgVHJpbSB3aGl0ZXNwYWNlCgogICAgICAgIGlmIFtbIC16ICIkZG9tYWluIiBdXTsgdGhl
bgogICAgICAgICAgICBMT0dFICLln5/lkI3kuI3og73kuLrnqbrvvIzor7fph43mlrDovpPlhaXj
gIIiCiAgICAgICAgICAgIGNvbnRpbnVlCiAgICAgICAgZmkKCiAgICAgICAgaWYgISBpc19kb21h
aW4gIiRkb21haW4iOyB0aGVuCiAgICAgICAgICAgIExPR0UgIuWfn+WQjeagvOW8j+S4jeWvue+8
miR7ZG9tYWlufe+8jOivt+i+k+WFpeato+ehrueahOWfn+WQjeOAgiIKICAgICAgICAgICAgY29u
dGludWUKICAgICAgICBmaQoKICAgICAgICBicmVhawogICAgZG9uZQogICAgTE9HRCAi5L2g55qE
5Z+f5ZCN5piv77yaJHtkb21haW5977yM5q2j5Zyo5qOA5p+lLi4uIgogICAgU1NMX0lTU1VFRF9E
T01BSU49IiR7ZG9tYWlufSIKCiAgICAjIGRldGVjdCBleGlzdGluZyBjZXJ0aWZpY2F0ZSBhbmQg
cmV1c2UgaXQgb25seSBpZiBpdHMgZmlsZXMgYXJlIGFjdHVhbGx5CiAgICAjIHByZXNlbnQgYW5k
IG5vbi1lbXB0eS4gYWNtZS5zaCBzdG9yZXMgRUNDIGNlcnRzIHVuZGVyICR7ZG9tYWlufV9lY2Mg
YW5kIFJTQQogICAgIyBjZXJ0cyB1bmRlciAke2RvbWFpbn07IGEgZmFpbGVkIGlzc3VhbmNlIGNh
biBsZWF2ZSBhIGRvbWFpbiBlbnRyeSBpbiAtLWxpc3QKICAgICMgd2l0aCBubyB1c2FibGUgY2Vy
dCBmaWxlcywgd2hpY2ggbXVzdCBub3QgYmUgcmV1c2VkIChpdCBwcm9kdWNlcyBhIDAtYnl0ZQog
ICAgIyBmdWxsY2hhaW4ucGVtKS4gQnJva2VuIHBhcnRpYWwgc3RhdGUgaXMgY2xlYW5lZCB1cCBz
byBpc3N1YW5jZSBjYW4gcHJvY2VlZC4KICAgIGxvY2FsIGNlcnRfZXhpc3RzPTAKICAgIGlmIH4v
LmFjbWUuc2gvYWNtZS5zaCAtLWxpc3QgMj4gL2Rldi9udWxsIHwgYXdrICd7cHJpbnQgJDF9JyB8
IGdyZXAgLUZ4cSAiJHtkb21haW59IjsgdGhlbgogICAgICAgIGxvY2FsIGFjbWVDZXJ0RGlyPSIi
CiAgICAgICAgaWYgW1sgLXMgfi8uYWNtZS5zaC8ke2RvbWFpbn1fZWNjL2Z1bGxjaGFpbi5jZXIg
JiYgLXMgfi8uYWNtZS5zaC8ke2RvbWFpbn1fZWNjLyR7ZG9tYWlufS5rZXkgXV07IHRoZW4KICAg
ICAgICAgICAgYWNtZUNlcnREaXI9fi8uYWNtZS5zaC8ke2RvbWFpbn1fZWNjCiAgICAgICAgZWxp
ZiBbWyAtcyB+Ly5hY21lLnNoLyR7ZG9tYWlufS9mdWxsY2hhaW4uY2VyICYmIC1zIH4vLmFjbWUu
c2gvJHtkb21haW59LyR7ZG9tYWlufS5rZXkgXV07IHRoZW4KICAgICAgICAgICAgYWNtZUNlcnRE
aXI9fi8uYWNtZS5zaC8ke2RvbWFpbn0KICAgICAgICBmaQogICAgICAgIGlmIFtbIC1uICIke2Fj
bWVDZXJ0RGlyfSIgXV07IHRoZW4KICAgICAgICAgICAgY2VydF9leGlzdHM9MQogICAgICAgICAg
ICBsb2NhbCBjZXJ0SW5mbz0kKH4vLmFjbWUuc2gvYWNtZS5zaCAtLWxpc3QgMj4gL2Rldi9udWxs
IHwgZ3JlcCAtRiAiJHtkb21haW59IikKICAgICAgICAgICAgTE9HSSAiJHtkb21haW59IOW3suac
ieivgeS5pu+8jOWwhuebtOaOpeS9v+eUqOOAgiIKICAgICAgICAgICAgW1sgLW4gIiR7Y2VydElu
Zm99IiBdXSAmJiBMT0dJICIke2NlcnRJbmZvfSIKICAgICAgICBlbHNlCiAgICAgICAgICAgIExP
R1cgIkZvdW5kIGluY29tcGxldGUgYWNtZS5zaCBzdGF0ZSBmb3IgJHtkb21haW59IChubyB2YWxp
ZCBjZXJ0aWZpY2F0ZSBmaWxlcyk7IGNsZWFuaW5nIGl0IHVwIGFuZCByZS1pc3N1aW5nLiIKICAg
ICAgICAgICAgcm0gLXJmIH4vLmFjbWUuc2gvJHtkb21haW59IH4vLmFjbWUuc2gvJHtkb21haW59
X2VjYwogICAgICAgIGZpCiAgICBmaQogICAgaWYgW1sgJHtjZXJ0X2V4aXN0c30gLWVxIDAgXV07
IHRoZW4KICAgICAgICBMT0dJICLln5/lkI3mo4Dmn6XpgJrov4fvvIzlj6/ku6XnlLPor7for4Hk
uaYuLi4iCiAgICBmaQoKICAgICMgY3JlYXRlIGEgZGlyZWN0b3J5IGZvciB0aGUgY2VydGlmaWNh
dGUKICAgIGNlcnRQYXRoPSIvcm9vdC9jZXJ0LyR7ZG9tYWlufSIKICAgIGlmIFsgISAtZCAiJGNl
cnRQYXRoIiBdOyB0aGVuCiAgICAgICAgbWtkaXIgLXAgIiRjZXJ0UGF0aCIKICAgIGVsc2UKICAg
ICAgICBybSAtcmYgIiRjZXJ0UGF0aCIKICAgICAgICBta2RpciAtcCAiJGNlcnRQYXRoIgogICAg
ZmkKCiAgICAjIGdldCB0aGUgcG9ydCBudW1iZXIgZm9yIHRoZSBzdGFuZGFsb25lIHNlcnZlcgog
ICAgbG9jYWwgV2ViUG9ydD04MAogICAgcmVhZCAtcnAgIuivt+mAieaLqeS9v+eUqOeahOerr+WP
o++8iOm7mOiupCA4MO+8ie+8miIgV2ViUG9ydAogICAgaWYgW1sgLXogJHtXZWJQb3J0fSBdXTsg
dGhlbgogICAgICAgIFdlYlBvcnQ9ODAKICAgIGVsaWYgW1sgISAke1dlYlBvcnR9ID1+IF5bMS05
XVswLTldKiQgfHwgJHtXZWJQb3J0fSAtZ3QgNjU1MzUgXV07IHRoZW4KICAgICAgICBMT0dFICLo
vpPlhaXnmoQgJHtXZWJQb3J0fSDml6DmlYjvvIzlsIbkvb/nlKjpu5jorqTnq6/lj6MgODDjgIIi
CiAgICAgICAgV2ViUG9ydD04MAogICAgZmkKICAgIExPR0kgIuWwhuS9v+eUqOerr+WPoyAke1dl
YlBvcnR9IOeUs+ivt+ivgeS5pu+8jOivt+ehruiupOivpeerr+WPo+W3suaUvuihjOOAgiIKCiAg
ICBpZiBbWyAke2NlcnRfZXhpc3RzfSAtZXEgMCBdXTsgdGhlbgogICAgICAgICMgaXNzdWUgdGhl
IGNlcnRpZmljYXRlCiAgICAgICAgfi8uYWNtZS5zaC9hY21lLnNoIC0tc2V0LWRlZmF1bHQtY2Eg
LS1zZXJ2ZXIgbGV0c2VuY3J5cHQgLS1mb3JjZQogICAgICAgIH4vLmFjbWUuc2gvYWNtZS5zaCAt
LWlzc3VlIC1kICR7ZG9tYWlufSAkKGFjbWVfbGlzdGVuX2ZsYWcpIC0tc3RhbmRhbG9uZSAtLWh0
dHBwb3J0ICR7V2ViUG9ydH0gLS1mb3JjZQogICAgICAgIGlmIFsgJD8gLW5lIDAgXTsgdGhlbgog
ICAgICAgICAgICBMT0dFICLor4HkuabnlLPor7flpLHotKXvvIzor7fmn6XnnIvml6Xlv5fjgIIi
CiAgICAgICAgICAgIHJtIC1yZiB+Ly5hY21lLnNoLyR7ZG9tYWlufSB+Ly5hY21lLnNoLyR7ZG9t
YWlufV9lY2MKICAgICAgICAgICAgZXhpdCAxCiAgICAgICAgZWxzZQogICAgICAgICAgICBMT0dF
ICLor4HkuabnlLPor7fmiJDlip/vvIzmraPlnKjlronoo4Xor4HkuaYuLi4iCiAgICAgICAgZmkK
ICAgIGVsc2UKICAgICAgICBMT0dJICLkvb/nlKjlt7LmnInor4HkuabvvIzmraPlnKjlronoo4Uu
Li4iCiAgICBmaQoKICAgIHJlbG9hZENtZD0ieC11aSByZXN0YXJ0IgoKICAgIExPR0kgIkFDTUUg
6buY6K6k55qEIC0tcmVsb2FkY21kIOaYr++8miR7eWVsbG93fXgtdWkgcmVzdGFydCIKICAgIExP
R0kgIuavj+asoeeUs+ivt+WSjOe7reacn+ivgeS5puWQjumDveS8muaJp+ihjOi/meadoeWRveS7
pOOAgiIKICAgIHJlYWQgLXJwICLmmK/lkKbkv67mlLkgQUNNRSDnmoQgLS1yZWxvYWRjbWTvvJ8o
eS9uKe+8miIgc2V0UmVsb2FkY21kCiAgICBpZiBbWyAiJHNldFJlbG9hZGNtZCIgPT0gInkiIHx8
ICIkc2V0UmVsb2FkY21kIiA9PSAiWSIgXV07IHRoZW4KICAgICAgICBlY2hvIC1lICJcbiR7Z3Jl
ZW59XHQxLiR7cGxhaW59IOmihOiuvu+8mnN5c3RlbWN0bCByZWxvYWQgbmdpbnggOyB4LXVpIHJl
c3RhcnQiCiAgICAgICAgZWNobyAtZSAiJHtncmVlbn1cdDIuJHtwbGFpbn0g6Ieq5bex6L6T5YWl
5ZG95LukIgogICAgICAgIGVjaG8gLWUgIiR7Z3JlZW59XHQwLiR7cGxhaW59IOS/neeVmem7mOiu
pOeahCByZWxvYWRjbWQiCiAgICAgICAgcmVhZCAtcnAgIuivt+mAieaLqe+8miIgY2hvaWNlCiAg
ICAgICAgY2FzZSAiJGNob2ljZSIgaW4KICAgICAgICAgICAgMSkKICAgICAgICAgICAgICAgIExP
R0kgInJlbG9hZGNtZCDorr7nva7kuLrvvJpzeXN0ZW1jdGwgcmVsb2FkIG5naW54IDsgeC11aSBy
ZXN0YXJ0IgogICAgICAgICAgICAgICAgcmVsb2FkQ21kPSJzeXN0ZW1jdGwgcmVsb2FkIG5naW54
IDsgeC11aSByZXN0YXJ0IgogICAgICAgICAgICAgICAgOzsKICAgICAgICAgICAgMikKICAgICAg
ICAgICAgICAgIExPR0QgIuW7uuiuruaKiiB4LXVpIHJlc3RhcnQg5pS+5Zyo5pyA5ZCO77yM6L+Z
5qC35YW25LuW5pyN5Yqh5Ye66ZSZ5pe25LiN5Lya5b2x5ZON5a6DIgogICAgICAgICAgICAgICAg
cmVhZCAtcnAgIuivt+i+k+WFpSByZWxvYWRjbWTvvIjkvovlpoIgc3lzdGVtY3RsIHJlbG9hZCBu
Z2lueCA7IHgtdWkgcmVzdGFydO+8ie+8miIgcmVsb2FkQ21kCiAgICAgICAgICAgICAgICBMT0dJ
ICLkvaDnmoQgcmVsb2FkY21kIOaYr++8miR7cmVsb2FkQ21kfSIKICAgICAgICAgICAgICAgIDs7
CiAgICAgICAgICAgICopCiAgICAgICAgICAgICAgICBMT0dJICLkv53nlZnpu5jorqTnmoQgcmVs
b2FkY21kIgogICAgICAgICAgICAgICAgOzsKICAgICAgICBlc2FjCiAgICBmaQoKICAgICMgaW5z
dGFsbCB0aGUgY2VydGlmaWNhdGUKICAgIGxvY2FsIGluc3RhbGxPdXRwdXQ9IiIKICAgIGluc3Rh
bGxPdXRwdXQ9JCh+Ly5hY21lLnNoL2FjbWUuc2ggLS1pbnN0YWxsY2VydCAtLWZvcmNlIC1kICR7
ZG9tYWlufSBcCiAgICAgICAgLS1rZXktZmlsZSAvcm9vdC9jZXJ0LyR7ZG9tYWlufS9wcml2a2V5
LnBlbSBcCiAgICAgICAgLS1mdWxsY2hhaW4tZmlsZSAvcm9vdC9jZXJ0LyR7ZG9tYWlufS9mdWxs
Y2hhaW4ucGVtIC0tcmVsb2FkY21kICIke3JlbG9hZENtZH0iIDI+JjEpCiAgICBsb2NhbCBpbnN0
YWxsUmM9JD8KICAgIGVjaG8gIiR7aW5zdGFsbE91dHB1dH0iCgogICAgbG9jYWwgaW5zdGFsbFdy
b3RlRmlsZXM9MAogICAgaWYgZWNobyAiJHtpbnN0YWxsT3V0cHV0fSIgfCBncmVwIC1xICJJbnN0
YWxsaW5nIGtleSB0bzoiICYmIGVjaG8gIiR7aW5zdGFsbE91dHB1dH0iIHwgZ3JlcCAtcSAiSW5z
dGFsbGluZyBmdWxsIGNoYWluIHRvOiI7IHRoZW4KICAgICAgICBpbnN0YWxsV3JvdGVGaWxlcz0x
CiAgICBmaQoKICAgIGlmIFtbIC1mICIvcm9vdC9jZXJ0LyR7ZG9tYWlufS9wcml2a2V5LnBlbSIg
JiYgLWYgIi9yb290L2NlcnQvJHtkb21haW59L2Z1bGxjaGFpbi5wZW0iICYmICgke2luc3RhbGxS
Y30gLWVxIDAgfHwgJHtpbnN0YWxsV3JvdGVGaWxlc30gLWVxIDEpIF1dOyB0aGVuCiAgICAgICAg
TE9HSSAi6K+B5Lmm5a6J6KOF5oiQ5Yqf77yM5q2j5Zyo5byA5ZCv6Ieq5Yqo57ut5pyfLi4uIgog
ICAgZWxzZQogICAgICAgIExPR0UgIuivgeS5puWuieijheWksei0pe+8jOW3sumAgOWHuuOAgiIK
ICAgICAgICBpZiBbWyAke2NlcnRfZXhpc3RzfSAtZXEgMCBdXTsgdGhlbgogICAgICAgICAgICBy
bSAtcmYgfi8uYWNtZS5zaC8ke2RvbWFpbn0gfi8uYWNtZS5zaC8ke2RvbWFpbn1fZWNjCiAgICAg
ICAgZmkKICAgICAgICBleGl0IDEKICAgIGZpCgogICAgIyBlbmFibGUgYXV0by1yZW5ldwogICAg
fi8uYWNtZS5zaC9hY21lLnNoIC0tdXBncmFkZSAtLWF1dG8tdXBncmFkZQogICAgaWYgWyAkPyAt
bmUgMCBdOyB0aGVuCiAgICAgICAgTE9HRSAi6Ieq5Yqo57ut5pyf6K6+572u5aSx6LSl77yM6K+B
5Lmm5L+h5oGv77yaIgogICAgICAgIGxzIC1sYWggY2VydC8qCiAgICAgICAgY2htb2QgNjAwICRj
ZXJ0UGF0aC9wcml2a2V5LnBlbQogICAgICAgIGNobW9kIDY0NCAkY2VydFBhdGgvZnVsbGNoYWlu
LnBlbQogICAgICAgIGV4aXQgMQogICAgZWxzZQogICAgICAgIExPR0kgIuiHquWKqOe7reacn+W3
suW8gOWQr++8jOivgeS5puS/oeaBr++8miIKICAgICAgICBscyAtbGFoIGNlcnQvKgogICAgICAg
IGNobW9kIDYwMCAkY2VydFBhdGgvcHJpdmtleS5wZW0KICAgICAgICBjaG1vZCA2NDQgJGNlcnRQ
YXRoL2Z1bGxjaGFpbi5wZW0KICAgIGZpCgogICAgIyBQcm9tcHQgdXNlciB0byBzZXQgcGFuZWwg
cGF0aHMgYWZ0ZXIgc3VjY2Vzc2Z1bCBjZXJ0aWZpY2F0ZSBpbnN0YWxsYXRpb24KICAgIHJlYWQg
LXJwICLmmK/lkKborqnpnaLmnb/kvb/nlKjov5nlvKDor4HkuabvvJ8oeS9uKe+8miIgc2V0UGFu
ZWwKICAgIGlmIFtbICIkc2V0UGFuZWwiID09ICJ5IiB8fCAiJHNldFBhbmVsIiA9PSAiWSIgXV07
IHRoZW4KICAgICAgICBsb2NhbCB3ZWJDZXJ0RmlsZT0iL3Jvb3QvY2VydC8ke2RvbWFpbn0vZnVs
bGNoYWluLnBlbSIKICAgICAgICBsb2NhbCB3ZWJLZXlGaWxlPSIvcm9vdC9jZXJ0LyR7ZG9tYWlu
fS9wcml2a2V5LnBlbSIKCiAgICAgICAgaWYgW1sgLWYgIiR3ZWJDZXJ0RmlsZSIgJiYgLWYgIiR3
ZWJLZXlGaWxlIiBdXTsgdGhlbgogICAgICAgICAgICAke3h1aV9mb2xkZXJ9L3gtdWkgY2VydCAt
d2ViQ2VydCAiJHdlYkNlcnRGaWxlIiAtd2ViQ2VydEtleSAiJHdlYktleUZpbGUiCiAgICAgICAg
ICAgIExPR0kgIuW3suS4uumdouadv+iuvue9ruWfn+WQjeivgeS5pu+8miRkb21haW4iCiAgICAg
ICAgICAgIExPR0kgIiAgLSDor4Hkuabmlofku7bvvJokd2ViQ2VydEZpbGUiCiAgICAgICAgICAg
IExPR0kgIiAgLSDnp4HpkqXmlofku7bvvJokd2ViS2V5RmlsZSIKICAgICAgICAgICAgZWNobyAt
ZSAiJHtncmVlbn3orr/pl67lnLDlnYDvvJpodHRwczovLyR7ZG9tYWlufToke2V4aXN0aW5nX3Bv
cnR9JHtleGlzdGluZ193ZWJCYXNlUGF0aH0ke3BsYWlufSIKICAgICAgICAgICAgcmVzdGFydAog
ICAgICAgIGVsc2UKICAgICAgICAgICAgTE9HRSAi6ZSZ6K+v77ya5om+5LiN5Yiw6K+l5Z+f5ZCN
55qE6K+B5Lmm5oiW56eB6ZKl5paH5Lu277yaJGRvbWFpbi4iCiAgICAgICAgZmkKICAgIGVsc2UK
ICAgICAgICBMT0dJICLot7Pov4fpnaLmnb/or4Hkuaborr7nva7jgIIiCiAgICBmaQp9Cgpzc2xf
Y2VydF9pc3N1ZV9DRigpIHsKICAgIGxvY2FsIGV4aXN0aW5nX3dlYkJhc2VQYXRoPSQoJHt4dWlf
Zm9sZGVyfS94LXVpIHNldHRpbmcgLXNob3cgdHJ1ZSB8IGdyZXAgLUVvICd3ZWJCYXNlUGF0aDog
LisnIHwgYXdrICd7cHJpbnQgJDJ9JykKICAgIGxvY2FsIGV4aXN0aW5nX3BvcnQ9JCgke3h1aV9m
b2xkZXJ9L3gtdWkgc2V0dGluZyAtc2hvdyB0cnVlIHwgZ3JlcCAtRW8gJ3BvcnQ6IC4rJyB8IGF3
ayAne3ByaW50ICQyfScpCiAgICBMT0dJICIqKioqKiog5L2/55So6K+05piOICoqKioqKiIKICAg
IExPR0kgIuaMieS7peS4i+atpemqpOaTjeS9nO+8miIKICAgIExPR0kgIjEuIOWHhuWkhyBDbG91
ZGZsYXJlIEFQSSBUb2tlbu+8iOaOqOiNkO+8jOadg+mZkCBab25lOkROUzpFZGl077yJ77yM5oiW
IEdsb2JhbCBBUEkgS2V5ICsg5rOo5YaM6YKu566x44CCIgogICAgTE9HSSAiMi4g5YeG5aSH5Z+f
5ZCN44CCIgogICAgTE9HSSAiMy4g6K+B5Lmm55Sz6K+35oiQ5Yqf5ZCO77yM5Lya6K+i6Zeu5piv
5ZCm6K6p6Z2i5p2/5L2/55So77yI5Y+v6YCJ77yJ44CCIgogICAgTE9HSSAiNC4g5a6J6KOF5ZCO
6K+B5Lmm5Lya6Ieq5Yqo57ut5pyf44CCIgoKICAgIGNvbmZpcm0gIuehruiupOS7peS4iuS/oeaB
r+W5tue7p+e7reWQl++8n1t5L25dIiAieSIKCiAgICBpZiBbICQ/IC1lcSAwIF07IHRoZW4KICAg
ICAgICAjIENoZWNrIGZvciBhY21lLnNoIGZpcnN0CiAgICAgICAgaWYgISBjb21tYW5kIC12IH4v
LmFjbWUuc2gvYWNtZS5zaCAmPiAvZGV2L251bGw7IHRoZW4KICAgICAgICAgICAgZWNobyAi5rKh
5pyJ5om+5YiwIGFjbWUuc2jvvIzlsIboh6rliqjlronoo4XjgIIiCiAgICAgICAgICAgIGluc3Rh
bGxfYWNtZQogICAgICAgICAgICBpZiBbICQ/IC1uZSAwIF07IHRoZW4KICAgICAgICAgICAgICAg
IExPR0UgImFjbWUg5a6J6KOF5aSx6LSl77yM6K+35p+l55yL5pel5b+X44CCIgogICAgICAgICAg
ICAgICAgZXhpdCAxCiAgICAgICAgICAgIGZpCiAgICAgICAgZmkKCiAgICAgICAgQ0ZfRG9tYWlu
PSIiCgogICAgICAgIExPR0QgIuivt+iuvue9ruWfn+WQje+8miIKICAgICAgICByZWFkIC1ycCAi
5Zyo6L+Z6YeM6L6T5YWl5Z+f5ZCN77yaIiBDRl9Eb21haW4KICAgICAgICBMT0dEICLln5/lkI3l
t7Lorr7nva7kuLrvvJoke0NGX0RvbWFpbn0iCgogICAgICAgICMgQ2xvdWRmbGFyZSBBUEkgY3Jl
ZGVudGlhbHM6IGFuIEFQSSBUb2tlbiAocmVjb21tZW5kZWQsIHNjb3BlZCB0byBhCiAgICAgICAg
IyBzaW5nbGUgem9uZSkgb3IgdGhlIGFjY291bnQtd2lkZSBHbG9iYWwgQVBJIEtleS4gYWNtZS5z
aCByZWFkcwogICAgICAgICMgQ0ZfVG9rZW4gZm9yIHRva2Vucywgb3IgQ0ZfS2V5ICsgQ0ZfRW1h
aWwgZm9yIHRoZSBHbG9iYWwgS2V5LgogICAgICAgIENGX0tleVR5cGU9IiIKICAgICAgICByZWFk
IC1ycCAi5L2/55SoIENsb3VkZmxhcmUgQVBJIFRva2VuIOi/mOaYryBHbG9iYWwgQVBJIEtlee+8
nyh0L2cpIFvpu5jorqQgdF3vvJoiIENGX0tleVR5cGUKICAgICAgICBDRl9LZXlUeXBlPSR7Q0Zf
S2V5VHlwZTotdH0KCiAgICAgICAgaWYgW1sgIiRDRl9LZXlUeXBlIiA9PSAiZyIgfHwgIiRDRl9L
ZXlUeXBlIiA9PSAiRyIgXV07IHRoZW4KICAgICAgICAgICAgQ0ZfR2xvYmFsS2V5PSIiCiAgICAg
ICAgICAgIENGX0FjY291bnRFbWFpbD0iIgogICAgICAgICAgICBMT0dEICLor7forr7nva4gR2xv
YmFsIEFQSSBLZXnvvJoiCiAgICAgICAgICAgIHJlYWQgLXJwICLlnKjov5nph4zovpPlhaUgS2V5
77yaIiBDRl9HbG9iYWxLZXkKICAgICAgICAgICAgTE9HRCAi6K+36K6+572u5rOo5YaM6YKu566x
77yaIgogICAgICAgICAgICByZWFkIC1ycCAi5Zyo6L+Z6YeM6L6T5YWl6YKu566x77yaIiBDRl9B
Y2NvdW50RW1haWwKICAgICAgICAgICAgZXhwb3J0IENGX0tleT0iJHtDRl9HbG9iYWxLZXl9Igog
ICAgICAgICAgICBleHBvcnQgQ0ZfRW1haWw9IiR7Q0ZfQWNjb3VudEVtYWlsfSIKICAgICAgICBl
bHNlCiAgICAgICAgICAgIENGX0FwaVRva2VuPSIiCiAgICAgICAgICAgIExPR0QgIuivt+iuvue9
riBBUEkgVG9rZW7vvJoiCiAgICAgICAgICAgIHJlYWQgLXJwICLlnKjov5nph4zovpPlhaUgVG9r
ZW7vvJoiIENGX0FwaVRva2VuCiAgICAgICAgICAgIGV4cG9ydCBDRl9Ub2tlbj0iJHtDRl9BcGlU
b2tlbn0iCiAgICAgICAgZmkKCiAgICAgICAgIyBTZXQgdGhlIGRlZmF1bHQgQ0EgdG8gTGV0J3Mg
RW5jcnlwdAogICAgICAgIH4vLmFjbWUuc2gvYWNtZS5zaCAtLXNldC1kZWZhdWx0LWNhIC0tc2Vy
dmVyIGxldHNlbmNyeXB0IC0tZm9yY2UKICAgICAgICBpZiBbICQ/IC1uZSAwIF07IHRoZW4KICAg
ICAgICAgICAgTE9HRSAi6K6+572u6buY6K6kIENB77yITGV0J3MgRW5jcnlwdO+8ieWksei0pe+8
jOiEmuacrOmAgOWHui4uLiIKICAgICAgICAgICAgZXhpdCAxCiAgICAgICAgZmkKCiAgICAgICAg
IyBJc3N1ZSB0aGUgY2VydGlmaWNhdGUgdXNpbmcgQ2xvdWRmbGFyZSBETlMKICAgICAgICB+Ly5h
Y21lLnNoL2FjbWUuc2ggLS1pc3N1ZSAtLWRucyBkbnNfY2YgLWQgJHtDRl9Eb21haW59IC1kICou
JHtDRl9Eb21haW59IC0tbG9nIC0tZm9yY2UKICAgICAgICBpZiBbICQ/IC1uZSAwIF07IHRoZW4K
ICAgICAgICAgICAgTE9HRSAi6K+B5Lmm55Sz6K+35aSx6LSl77yM6ISa5pys6YCA5Ye6Li4uIgog
ICAgICAgICAgICBleGl0IDEKICAgICAgICBlbHNlCiAgICAgICAgICAgIExPR0kgIuivgeS5pueU
s+ivt+aIkOWKn++8jOato+WcqOWuieijhS4uLiIKICAgICAgICBmaQoKICAgICAgICAjIEluc3Rh
bGwgdGhlIGNlcnRpZmljYXRlCiAgICAgICAgY2VydFBhdGg9Ii9yb290L2NlcnQvJHtDRl9Eb21h
aW59IgogICAgICAgIGlmIFsgLWQgIiRjZXJ0UGF0aCIgXTsgdGhlbgogICAgICAgICAgICBybSAt
cmYgJHtjZXJ0UGF0aH0KICAgICAgICBmaQoKICAgICAgICBta2RpciAtcCAke2NlcnRQYXRofQog
ICAgICAgIGlmIFsgJD8gLW5lIDAgXTsgdGhlbgogICAgICAgICAgICBMT0dFICLliJvlu7rnm67l
vZXlpLHotKXvvJoke2NlcnRQYXRofSIKICAgICAgICAgICAgZXhpdCAxCiAgICAgICAgZmkKCiAg
ICAgICAgcmVsb2FkQ21kPSJ4LXVpIHJlc3RhcnQiCgogICAgICAgIExPR0kgIkFDTUUg6buY6K6k
55qEIC0tcmVsb2FkY21kIOaYr++8miR7eWVsbG93fXgtdWkgcmVzdGFydCIKICAgICAgICBMT0dJ
ICLmr4/mrKHnlLPor7flkoznu63mnJ/or4HkuablkI7pg73kvJrmiafooYzov5nmnaHlkb3ku6Tj
gIIiCiAgICAgICAgcmVhZCAtcnAgIuaYr+WQpuS/ruaUuSBBQ01FIOeahCAtLXJlbG9hZGNtZO+8
nyh5L24p77yaIiBzZXRSZWxvYWRjbWQKICAgICAgICBpZiBbWyAiJHNldFJlbG9hZGNtZCIgPT0g
InkiIHx8ICIkc2V0UmVsb2FkY21kIiA9PSAiWSIgXV07IHRoZW4KICAgICAgICAgICAgZWNobyAt
ZSAiXG4ke2dyZWVufVx0MS4ke3BsYWlufSDpooTorr7vvJpzeXN0ZW1jdGwgcmVsb2FkIG5naW54
IDsgeC11aSByZXN0YXJ0IgogICAgICAgICAgICBlY2hvIC1lICIke2dyZWVufVx0Mi4ke3BsYWlu
fSDoh6rlt7HovpPlhaXlkb3ku6QiCiAgICAgICAgICAgIGVjaG8gLWUgIiR7Z3JlZW59XHQwLiR7
cGxhaW59IOS/neeVmem7mOiupOeahCByZWxvYWRjbWQiCiAgICAgICAgICAgIHJlYWQgLXJwICLo
r7fpgInmi6nvvJoiIGNob2ljZQogICAgICAgICAgICBjYXNlICIkY2hvaWNlIiBpbgogICAgICAg
ICAgICAgICAgMSkKICAgICAgICAgICAgICAgICAgICBMT0dJICJyZWxvYWRjbWQg6K6+572u5Li6
77yac3lzdGVtY3RsIHJlbG9hZCBuZ2lueCA7IHgtdWkgcmVzdGFydCIKICAgICAgICAgICAgICAg
ICAgICByZWxvYWRDbWQ9InN5c3RlbWN0bCByZWxvYWQgbmdpbnggOyB4LXVpIHJlc3RhcnQiCiAg
ICAgICAgICAgICAgICAgICAgOzsKICAgICAgICAgICAgICAgIDIpCiAgICAgICAgICAgICAgICAg
ICAgTE9HRCAi5bu66K6u5oqKIHgtdWkgcmVzdGFydCDmlL7lnKjmnIDlkI7vvIzov5nmoLflhbbk
u5bmnI3liqHlh7rplJnml7bkuI3kvJrlvbHlk43lroMiCiAgICAgICAgICAgICAgICAgICAgcmVh
ZCAtcnAgIuivt+i+k+WFpSByZWxvYWRjbWTvvIjkvovlpoIgc3lzdGVtY3RsIHJlbG9hZCBuZ2lu
eCA7IHgtdWkgcmVzdGFydO+8ie+8miIgcmVsb2FkQ21kCiAgICAgICAgICAgICAgICAgICAgTE9H
SSAi5L2g55qEIHJlbG9hZGNtZCDmmK/vvJoke3JlbG9hZENtZH0iCiAgICAgICAgICAgICAgICAg
ICAgOzsKICAgICAgICAgICAgICAgICopCiAgICAgICAgICAgICAgICAgICAgTE9HSSAi5L+d55WZ
6buY6K6k55qEIHJlbG9hZGNtZCIKICAgICAgICAgICAgICAgICAgICA7OwogICAgICAgICAgICBl
c2FjCiAgICAgICAgZmkKICAgICAgICB+Ly5hY21lLnNoL2FjbWUuc2ggLS1pbnN0YWxsY2VydCAt
LWZvcmNlIC1kICR7Q0ZfRG9tYWlufSAtZCAqLiR7Q0ZfRG9tYWlufSBcCiAgICAgICAgICAgIC0t
a2V5LWZpbGUgJHtjZXJ0UGF0aH0vcHJpdmtleS5wZW0gXAogICAgICAgICAgICAtLWZ1bGxjaGFp
bi1maWxlICR7Y2VydFBhdGh9L2Z1bGxjaGFpbi5wZW0gLS1yZWxvYWRjbWQgIiR7cmVsb2FkQ21k
fSIKCiAgICAgICAgaWYgWyAkPyAtbmUgMCBdOyB0aGVuCiAgICAgICAgICAgIExPR0UgIuivgeS5
puWuieijheWksei0pe+8jOiEmuacrOmAgOWHui4uLiIKICAgICAgICAgICAgZXhpdCAxCiAgICAg
ICAgZWxzZQogICAgICAgICAgICBMT0dJICLor4Hkuablronoo4XmiJDlip/vvIzmraPlnKjlvIDl
kK/oh6rliqjnu63mnJ8uLi4iCiAgICAgICAgZmkKCiAgICAgICAgIyBFbmFibGUgYXV0by11cGRh
dGUKICAgICAgICB+Ly5hY21lLnNoL2FjbWUuc2ggLS11cGdyYWRlIC0tYXV0by11cGdyYWRlCiAg
ICAgICAgaWYgWyAkPyAtbmUgMCBdOyB0aGVuCiAgICAgICAgICAgIExPR0UgIuiHquWKqOe7reac
n+iuvue9ruWksei0pe+8jOiEmuacrOmAgOWHui4uLiIKICAgICAgICAgICAgZXhpdCAxCiAgICAg
ICAgZWxzZQogICAgICAgICAgICBMT0dJICLor4Hkuablt7Llronoo4XlubblvIDlkK/oh6rliqjn
u63mnJ/vvIzor6bnu4bkv6Hmga/lpoLkuIvvvJoiCiAgICAgICAgICAgIGxzIC1sYWggJHtjZXJ0
UGF0aH0vKgogICAgICAgICAgICBjaG1vZCA2MDAgJHtjZXJ0UGF0aH0vcHJpdmtleS5wZW0KICAg
ICAgICAgICAgY2htb2QgNjQ0ICR7Y2VydFBhdGh9L2Z1bGxjaGFpbi5wZW0KICAgICAgICBmaQoK
ICAgICAgICAjIFByb21wdCB1c2VyIHRvIHNldCBwYW5lbCBwYXRocyBhZnRlciBzdWNjZXNzZnVs
IGNlcnRpZmljYXRlIGluc3RhbGxhdGlvbgogICAgICAgIHJlYWQgLXJwICLmmK/lkKborqnpnaLm
nb/kvb/nlKjov5nlvKDor4HkuabvvJ8oeS9uKe+8miIgc2V0UGFuZWwKICAgICAgICBpZiBbWyAi
JHNldFBhbmVsIiA9PSAieSIgfHwgIiRzZXRQYW5lbCIgPT0gIlkiIF1dOyB0aGVuCiAgICAgICAg
ICAgIGxvY2FsIHdlYkNlcnRGaWxlPSIke2NlcnRQYXRofS9mdWxsY2hhaW4ucGVtIgogICAgICAg
ICAgICBsb2NhbCB3ZWJLZXlGaWxlPSIke2NlcnRQYXRofS9wcml2a2V5LnBlbSIKCiAgICAgICAg
ICAgIGlmIFtbIC1mICIkd2ViQ2VydEZpbGUiICYmIC1mICIkd2ViS2V5RmlsZSIgXV07IHRoZW4K
ICAgICAgICAgICAgICAgICR7eHVpX2ZvbGRlcn0veC11aSBjZXJ0IC13ZWJDZXJ0ICIkd2ViQ2Vy
dEZpbGUiIC13ZWJDZXJ0S2V5ICIkd2ViS2V5RmlsZSIKICAgICAgICAgICAgICAgIExPR0kgIuW3
suS4uumdouadv+iuvue9ruWfn+WQjeivgeS5pu+8miRDRl9Eb21haW4iCiAgICAgICAgICAgICAg
ICBMT0dJICIgIC0g6K+B5Lmm5paH5Lu277yaJHdlYkNlcnRGaWxlIgogICAgICAgICAgICAgICAg
TE9HSSAiICAtIOengemSpeaWh+S7tu+8miR3ZWJLZXlGaWxlIgogICAgICAgICAgICAgICAgZWNo
byAtZSAiJHtncmVlbn3orr/pl67lnLDlnYDvvJpodHRwczovLyR7Q0ZfRG9tYWlufToke2V4aXN0
aW5nX3BvcnR9JHtleGlzdGluZ193ZWJCYXNlUGF0aH0ke3BsYWlufSIKICAgICAgICAgICAgICAg
IHJlc3RhcnQKICAgICAgICAgICAgZWxzZQogICAgICAgICAgICAgICAgTE9HRSAi6ZSZ6K+v77ya
5om+5LiN5Yiw6K+l5Z+f5ZCN55qE6K+B5Lmm5oiW56eB6ZKl5paH5Lu277yaJENGX0RvbWFpbi4i
CiAgICAgICAgICAgIGZpCiAgICAgICAgZWxzZQogICAgICAgICAgICBMT0dJICLot7Pov4fpnaLm
nb/or4Hkuaborr7nva7jgIIiCiAgICAgICAgZmkKICAgIGVsc2UKICAgICAgICBzaG93X21lbnUK
ICAgIGZpCn0KCnJ1bl9zcGVlZHRlc3QoKSB7CiAgICAjIENoZWNrIGlmIFNwZWVkdGVzdCBpcyBh
bHJlYWR5IGluc3RhbGxlZAogICAgaWYgISBjb21tYW5kIC12IHNwZWVkdGVzdCAmPiAvZGV2L251
bGw7IHRoZW4KICAgICAgICAjIElmIG5vdCBpbnN0YWxsZWQsIGRldGVybWluZSBpbnN0YWxsYXRp
b24gbWV0aG9kCiAgICAgICAgaWYgY29tbWFuZCAtdiBzbmFwICY+IC9kZXYvbnVsbDsgdGhlbgog
ICAgICAgICAgICAjIFVzZSBzbmFwIHRvIGluc3RhbGwgU3BlZWR0ZXN0CiAgICAgICAgICAgIGVj
aG8gIuato+WcqOeUqCBzbmFwIOWuieijhSBTcGVlZHRlc3QuLi4iCiAgICAgICAgICAgIHNuYXAg
aW5zdGFsbCBzcGVlZHRlc3QKICAgICAgICBlbHNlCiAgICAgICAgICAgICMgRmFsbGJhY2sgdG8g
dXNpbmcgcGFja2FnZSBtYW5hZ2VycwogICAgICAgICAgICBsb2NhbCBwa2dfbWFuYWdlcj0iIgog
ICAgICAgICAgICBsb2NhbCBzcGVlZHRlc3RfaW5zdGFsbF9zY3JpcHQ9IiIKCiAgICAgICAgICAg
IGlmIGNvbW1hbmQgLXYgZG5mICY+IC9kZXYvbnVsbDsgdGhlbgogICAgICAgICAgICAgICAgcGtn
X21hbmFnZXI9ImRuZiIKICAgICAgICAgICAgICAgIHNwZWVkdGVzdF9pbnN0YWxsX3NjcmlwdD0i
aHR0cHM6Ly9wYWNrYWdlY2xvdWQuaW8vaW5zdGFsbC9yZXBvc2l0b3JpZXMvb29rbGEvc3BlZWR0
ZXN0LWNsaS9zY3JpcHQucnBtLnNoIgogICAgICAgICAgICBlbGlmIGNvbW1hbmQgLXYgeXVtICY+
IC9kZXYvbnVsbDsgdGhlbgogICAgICAgICAgICAgICAgcGtnX21hbmFnZXI9Inl1bSIKICAgICAg
ICAgICAgICAgIHNwZWVkdGVzdF9pbnN0YWxsX3NjcmlwdD0iaHR0cHM6Ly9wYWNrYWdlY2xvdWQu
aW8vaW5zdGFsbC9yZXBvc2l0b3JpZXMvb29rbGEvc3BlZWR0ZXN0LWNsaS9zY3JpcHQucnBtLnNo
IgogICAgICAgICAgICBlbGlmIGNvbW1hbmQgLXYgYXB0LWdldCAmPiAvZGV2L251bGw7IHRoZW4K
ICAgICAgICAgICAgICAgIHBrZ19tYW5hZ2VyPSJhcHQtZ2V0IgogICAgICAgICAgICAgICAgc3Bl
ZWR0ZXN0X2luc3RhbGxfc2NyaXB0PSJodHRwczovL3BhY2thZ2VjbG91ZC5pby9pbnN0YWxsL3Jl
cG9zaXRvcmllcy9vb2tsYS9zcGVlZHRlc3QtY2xpL3NjcmlwdC5kZWIuc2giCiAgICAgICAgICAg
IGVsaWYgY29tbWFuZCAtdiBhcHQgJj4gL2Rldi9udWxsOyB0aGVuCiAgICAgICAgICAgICAgICBw
a2dfbWFuYWdlcj0iYXB0IgogICAgICAgICAgICAgICAgc3BlZWR0ZXN0X2luc3RhbGxfc2NyaXB0
PSJodHRwczovL3BhY2thZ2VjbG91ZC5pby9pbnN0YWxsL3JlcG9zaXRvcmllcy9vb2tsYS9zcGVl
ZHRlc3QtY2xpL3NjcmlwdC5kZWIuc2giCiAgICAgICAgICAgIGZpCgogICAgICAgICAgICBpZiBb
WyAteiAkcGtnX21hbmFnZXIgXV07IHRoZW4KICAgICAgICAgICAgICAgIGVjaG8gIumUmeivr++8
muaJvuS4jeWIsOWMheeuoeeQhuWZqO+8jOivt+aJi+WKqOWuieijhSBTcGVlZHRlc3TjgIIiCiAg
ICAgICAgICAgICAgICByZXR1cm4gMQogICAgICAgICAgICBlbHNlCiAgICAgICAgICAgICAgICBl
Y2hvICLmraPlnKjnlKggJHBrZ19tYW5hZ2VyIOWuieijhSBTcGVlZHRlc3QuLi4iCiAgICAgICAg
ICAgICAgICBjdXJsIC1zICRzcGVlZHRlc3RfaW5zdGFsbF9zY3JpcHQgfCBiYXNoCiAgICAgICAg
ICAgICAgICAkcGtnX21hbmFnZXIgaW5zdGFsbCAteSBzcGVlZHRlc3QKICAgICAgICAgICAgZmkK
ICAgICAgICBmaQogICAgZmkKCiAgICBzcGVlZHRlc3QKfQoKaXBfdmFsaWRhdGlvbigpIHsKICAg
IGlwdjZfcmVnZXg9Il4oKFswLTlhLWZBLUZdezEsNH06KXs3LDd9WzAtOWEtZkEtRl17MSw0fXwo
WzAtOWEtZkEtRl17MSw0fTopezEsN306fChbMC05YS1mQS1GXXsxLDR9Oil7MSw2fTpbMC05YS1m
QS1GXXsxLDR9fChbMC05YS1mQS1GXXsxLDR9Oil7MSw1fSg6WzAtOWEtZkEtRl17MSw0fSl7MSwy
fXwoWzAtOWEtZkEtRl17MSw0fTopezEsNH0oOlswLTlhLWZBLUZdezEsNH0pezEsM318KFswLTlh
LWZBLUZdezEsNH06KXsxLDN9KDpbMC05YS1mQS1GXXsxLDR9KXsxLDR9fChbMC05YS1mQS1GXXsx
LDR9Oil7MSwyfSg6WzAtOWEtZkEtRl17MSw0fSl7MSw1fXxbMC05YS1mQS1GXXsxLDR9OigoOlsw
LTlhLWZBLUZdezEsNH0pezEsNn0pfDooKDpbMC05YS1mQS1GXXsxLDR9KXsxLDd9fDopfGZlODA6
KDpbMC05YS1mQS1GXXswLDR9KXswLDR9JVswLTlhLXpBLVpdezEsfXw6OihmZmZmKDowezEsNH0p
ezAsMX06KXswLDF9KCgyNVswLTVdfCgyWzAtNF18MXswLDF9WzAtOV0pezAsMX1bMC05XSlcLil7
MywzfSgyNVswLTVdfCgyWzAtNF18MXswLDF9WzAtOV0pezAsMX1bMC05XSl8KFswLTlhLWZBLUZd
ezEsNH06KXsxLDR9OigoMjVbMC01XXwoMlswLTRdfDF7MCwxfVswLTldKXswLDF9WzAtOV0pXC4p
ezMsM30oMjVbMC01XXwoMlswLTRdfDF7MCwxfVswLTldKXswLDF9WzAtOV0pKSQiCiAgICBpcHY0
X3JlZ2V4PSJeKCgyNVswLTVdfDJbMC00XVswLTldfDFbMC05XVswLTldfFsxLTldWzAtOV0/fDAp
XC4pezN9KDI1WzAtNV18MlswLTRdWzAtOV18MVswLTldWzAtOV18WzEtOV1bMC05XT98MCkkIgp9
CgppcGxpbWl0X21haW4oKSB7CiAgICBlY2hvIC1lICJcbiR7Z3JlZW59XHQxLiR7cGxhaW59IOWu
ieijhSBGYWlsMmJhbiDlubbphY3nva4gSVAg6ZmQ5Yi2IgogICAgZWNobyAtZSAiJHtncmVlbn1c
dDIuJHtwbGFpbn0g5L+u5pS55bCB56aB5pe26ZW/IgogICAgZWNobyAtZSAiJHtncmVlbn1cdDMu
JHtwbGFpbn0g6Kej5bCB5omA5pyJ5Lq6IgogICAgZWNobyAtZSAiJHtncmVlbn1cdDQuJHtwbGFp
bn0g5bCB56aB5pel5b+XIgogICAgZWNobyAtZSAiJHtncmVlbn1cdDUuJHtwbGFpbn0g5bCB56aB
IElQIOWcsOWdgCIKICAgIGVjaG8gLWUgIiR7Z3JlZW59XHQ2LiR7cGxhaW59IOino+WwgSBJUCDl
nLDlnYAiCiAgICBlY2hvIC1lICIke2dyZWVufVx0Ny4ke3BsYWlufSDlrp7ml7bml6Xlv5ciCiAg
ICBlY2hvIC1lICIke2dyZWVufVx0OC4ke3BsYWlufSDmnI3liqHnirbmgIEiCiAgICBlY2hvIC1l
ICIke2dyZWVufVx0OS4ke3BsYWlufSDph43lkK/mnI3liqEiCiAgICBlY2hvIC1lICIke2dyZWVu
fVx0MTAuJHtwbGFpbn0g5Y246L29IEZhaWwyYmFuIOWSjCBJUCDpmZDliLYiCiAgICBlY2hvIC1l
ICIke2dyZWVufVx0MC4ke3BsYWlufSDov5Tlm57kuLvoj5zljZUiCiAgICByZWFkIC1ycCAi6K+3
6YCJ5oup77yaIiBjaG9pY2UKICAgIGNhc2UgIiRjaG9pY2UiIGluCiAgICAgICAgMCkKICAgICAg
ICAgICAgc2hvd19tZW51CiAgICAgICAgICAgIDs7CiAgICAgICAgMSkKICAgICAgICAgICAgY29u
ZmlybSAi57un57ut5a6J6KOFIEZhaWwyYmFuIOWSjCBJUCDpmZDliLblkJfvvJ8iICJ5IgogICAg
ICAgICAgICBpZiBbWyAkPyA9PSAwIF1dOyB0aGVuCiAgICAgICAgICAgICAgICBpbnN0YWxsX2lw
bGltaXQKICAgICAgICAgICAgZWxzZQogICAgICAgICAgICAgICAgaXBsaW1pdF9tYWluCiAgICAg
ICAgICAgIGZpCiAgICAgICAgICAgIDs7CiAgICAgICAgMikKICAgICAgICAgICAgcmVhZCAtcnAg
Iuivt+i+k+WFpeaWsOeahOWwgeemgeaXtumVv++8iOWIhumSn++8iVvpu5jorqQgMzBd77yaIiBO
VU0KICAgICAgICAgICAgaWYgW1sgJE5VTSA9fiBeWzAtOV0rJCBdXTsgdGhlbgogICAgICAgICAg
ICAgICAgY3JlYXRlX2lwbGltaXRfamFpbHMgJHtOVU19CiAgICAgICAgICAgICAgICBpZiBbWyAk
cmVsZWFzZSA9PSAiYWxwaW5lIiBdXTsgdGhlbgogICAgICAgICAgICAgICAgICAgIHJjLXNlcnZp
Y2UgZmFpbDJiYW4gcmVzdGFydAogICAgICAgICAgICAgICAgZWxzZQogICAgICAgICAgICAgICAg
ICAgIHN5c3RlbWN0bCByZXN0YXJ0IGZhaWwyYmFuCiAgICAgICAgICAgICAgICBmaQogICAgICAg
ICAgICBlbHNlCiAgICAgICAgICAgICAgICBlY2hvIC1lICIke3JlZH0ke05VTX0g5LiN5piv5pWw
5a2X77yB6K+36YeN5paw6L6T5YWl44CCJHtwbGFpbn0iCiAgICAgICAgICAgIGZpCiAgICAgICAg
ICAgIGlwbGltaXRfbWFpbgogICAgICAgICAgICA7OwogICAgICAgIDMpCiAgICAgICAgICAgIGNv
bmZpcm0gIuehruWumuino+WwgSBJUCDpmZDliLbkuK3nmoTmiYDmnInkurrlkJfvvJ8iICJ5Igog
ICAgICAgICAgICBpZiBbWyAkPyA9PSAwIF1dOyB0aGVuCiAgICAgICAgICAgICAgICBmYWlsMmJh
bi1jbGllbnQgcmVsb2FkIC0tcmVzdGFydCAtLXVuYmFuIDN4LWlwbAogICAgICAgICAgICAgICAg
dHJ1bmNhdGUgLXMgMCAiJHtpcGxpbWl0X2Jhbm5lZF9sb2dfcGF0aH0iCiAgICAgICAgICAgICAg
ICBlY2hvIC1lICIke2dyZWVufeW3suino+WwgeaJgOacieeUqOaIt+OAgiR7cGxhaW59IgogICAg
ICAgICAgICAgICAgaXBsaW1pdF9tYWluCiAgICAgICAgICAgIGVsc2UKICAgICAgICAgICAgICAg
IGVjaG8gLWUgIiR7eWVsbG93fUNhbmNlbGxlZC4ke3BsYWlufSIKICAgICAgICAgICAgZmkKICAg
ICAgICAgICAgaXBsaW1pdF9tYWluCiAgICAgICAgICAgIDs7CiAgICAgICAgNCkKICAgICAgICAg
ICAgc2hvd19iYW5sb2cKICAgICAgICAgICAgaXBsaW1pdF9tYWluCiAgICAgICAgICAgIDs7CiAg
ICAgICAgNSkKICAgICAgICAgICAgcmVhZCAtcnAgIuivt+i+k+WFpeimgeWwgeemgeeahCBJUCDl
nLDlnYDvvJoiIGJhbl9pcAogICAgICAgICAgICBpcF92YWxpZGF0aW9uCiAgICAgICAgICAgIGlm
IFtbICRiYW5faXAgPX4gJGlwdjRfcmVnZXggfHwgJGJhbl9pcCA9fiAkaXB2Nl9yZWdleCBdXTsg
dGhlbgogICAgICAgICAgICAgICAgZmFpbDJiYW4tY2xpZW50IHNldCAzeC1pcGwgYmFuaXAgIiRi
YW5faXAiCiAgICAgICAgICAgICAgICBlY2hvIC1lICIke2dyZWVufUlQIOWcsOWdgCAke2Jhbl9p
cH0g5bey5bCB56aB5oiQ5Yqf44CCJHtwbGFpbn0iCiAgICAgICAgICAgIGVsc2UKICAgICAgICAg
ICAgICAgIGVjaG8gLWUgIiR7cmVkfUlQIOWcsOWdgOagvOW8j+S4jeWvue+8geivt+mHjeaWsOi+
k+WFpeOAgiR7cGxhaW59IgogICAgICAgICAgICBmaQogICAgICAgICAgICBpcGxpbWl0X21haW4K
ICAgICAgICAgICAgOzsKICAgICAgICA2KQogICAgICAgICAgICByZWFkIC1ycCAi6K+36L6T5YWl
6KaB6Kej5bCB55qEIElQIOWcsOWdgO+8miIgdW5iYW5faXAKICAgICAgICAgICAgaXBfdmFsaWRh
dGlvbgogICAgICAgICAgICBpZiBbWyAkdW5iYW5faXAgPX4gJGlwdjRfcmVnZXggfHwgJHVuYmFu
X2lwID1+ICRpcHY2X3JlZ2V4IF1dOyB0aGVuCiAgICAgICAgICAgICAgICBmYWlsMmJhbi1jbGll
bnQgc2V0IDN4LWlwbCB1bmJhbmlwICIkdW5iYW5faXAiCiAgICAgICAgICAgICAgICBlY2hvIC1l
ICIke2dyZWVufUlQIOWcsOWdgCAke3VuYmFuX2lwfSDlt7Lop6PlsIHmiJDlip/jgIIke3BsYWlu
fSIKICAgICAgICAgICAgZWxzZQogICAgICAgICAgICAgICAgZWNobyAtZSAiJHtyZWR9SVAg5Zyw
5Z2A5qC85byP5LiN5a+577yB6K+36YeN5paw6L6T5YWl44CCJHtwbGFpbn0iCiAgICAgICAgICAg
IGZpCiAgICAgICAgICAgIGlwbGltaXRfbWFpbgogICAgICAgICAgICA7OwogICAgICAgIDcpCiAg
ICAgICAgICAgIHRhaWwgLWYgL3Zhci9sb2cvZmFpbDJiYW4ubG9nCiAgICAgICAgICAgIGlwbGlt
aXRfbWFpbgogICAgICAgICAgICA7OwogICAgICAgIDgpCiAgICAgICAgICAgIHNlcnZpY2UgZmFp
bDJiYW4gc3RhdHVzCiAgICAgICAgICAgIGlwbGltaXRfbWFpbgogICAgICAgICAgICA7OwogICAg
ICAgIDkpCiAgICAgICAgICAgIGlmIFtbICRyZWxlYXNlID09ICJhbHBpbmUiIF1dOyB0aGVuCiAg
ICAgICAgICAgICAgICByYy1zZXJ2aWNlIGZhaWwyYmFuIHJlc3RhcnQKICAgICAgICAgICAgZWxz
ZQogICAgICAgICAgICAgICAgc3lzdGVtY3RsIHJlc3RhcnQgZmFpbDJiYW4KICAgICAgICAgICAg
ZmkKICAgICAgICAgICAgaXBsaW1pdF9tYWluCiAgICAgICAgICAgIDs7CiAgICAgICAgMTApCiAg
ICAgICAgICAgIHJlbW92ZV9pcGxpbWl0CiAgICAgICAgICAgIGlwbGltaXRfbWFpbgogICAgICAg
ICAgICA7OwogICAgICAgICopCiAgICAgICAgICAgIGVjaG8gLWUgIiR7cmVkfemAiemhueaXoOaV
iO+8jOivt+i+k+WFpeato+ehrueahOaVsOWtl+OAgiR7cGxhaW59XG4iCiAgICAgICAgICAgIGlw
bGltaXRfbWFpbgogICAgICAgICAgICA7OwogICAgZXNhYwp9CgpzZXR1cF9mYWlsMmJhbl9pcGxp
bWl0KCkgewogICAgIyBIb25vciB0aGUgc2FtZSB0b2dnbGUgdGhlIHBhbmVsIHVzZXMgKGlzRmFp
bDJCYW5FbmFibGVkKTogZW5hYmxlZCB3aGVuIHRoZQogICAgIyB2YXIgaXMgdW5zZXQgb3IgZXhh
Y3RseSAidHJ1ZSI7IGFueSBvdGhlciBleHBsaWNpdCB2YWx1ZSBtZWFucyB0aGUgb3BlcmF0b3IK
ICAgICMgb3B0ZWQgb3V0LCBzbyBkbyBub3RoaW5nIHJhdGhlciB0aGFuIGluc3RhbGwgYSBmYWls
MmJhbiB0aGUgcGFuZWwgaWdub3Jlcy4KICAgIGlmIFtbIC1uICIke1hVSV9FTkFCTEVfRkFJTDJC
QU4reH0iICYmICIke1hVSV9FTkFCTEVfRkFJTDJCQU59IiAhPSAidHJ1ZSIgXV07IHRoZW4KICAg
ICAgICBlY2hvIC1lICIke3llbGxvd31YVUlfRU5BQkxFX0ZBSUwyQkFOPSR7WFVJX0VOQUJMRV9G
QUlMMkJBTn0sIOi3s+i/hyBGYWlsMmJhbiDorr7nva7jgIIke3BsYWlufVxuIgogICAgICAgIHJl
dHVybiAwCiAgICBmaQoKICAgIGlmICEgY29tbWFuZCAtdiBmYWlsMmJhbi1jbGllbnQgJj4gL2Rl
di9udWxsOyB0aGVuCiAgICAgICAgZWNobyAtZSAiJHtncmVlbn1GYWlsMmJhbiDmnKrlronoo4Xv
vIzmraPlnKjlronoo4UuLi7vvIEke3BsYWlufVxuIgoKICAgICAgICAjIEluc3RhbGwgZmFpbDJi
YW4gdG9nZXRoZXIgd2l0aCBuZnRhYmxlcy4gUmVjZW50IGZhaWwyYmFuIHBhY2thZ2VzCiAgICAg
ICAgIyBkZWZhdWx0IHRvIGBiYW5hY3Rpb24gPSBuZnRhYmxlcy1tdWx0aXBvcnRgIGluIC9ldGMv
ZmFpbDJiYW4vamFpbC5jb25mLAogICAgICAgICMgYnV0IHRoZSBgbmZ0YWJsZXNgIHBhY2thZ2Ug
aXNuJ3QgcHVsbGVkIGluIGFzIGEgZGVwZW5kZW5jeSBvbiBtb3N0CiAgICAgICAgIyBtaW5pbWFs
IHNlcnZlciBpbWFnZXMgKERlYmlhbiAxMissIFVidW50dSAyNCssIGZyZXNoIFJIRUwtZmFtaWx5
KS4KICAgICAgICAjIFdpdGhvdXQgYG5mdGAgaW4gUEFUSCB0aGUgZGVmYXVsdCBzc2hkIGphaWwg
ZmFpbHMgdG8gYmFuIHdpdGgKICAgICAgICAjICAgc3RkZXJyOiAnL2Jpbi9zaDogMTogbmZ0OiBu
b3QgZm91bmQnCiAgICAgICAgIyBldmVuIHRob3VnaCBvdXIgb3duIDN4LWlwbCBqYWlsIHVzZXMg
aXB0YWJsZXMuIEJ1bmRsaW5nIHRoZSBiaW5hcnkKICAgICAgICAjIGF0IGluc3RhbGwgdGltZSBw
cmV2ZW50cyB0aGF0IGNvbmZ1c2luZyBsb2cgc3BhbSBmb3IgbmV3IGluc3RhbGxzLgogICAgICAg
IGNhc2UgIiR7cmVsZWFzZX0iIGluCiAgICAgICAgICAgIHVidW50dSkKICAgICAgICAgICAgICAg
IGFwdC1nZXQgdXBkYXRlCiAgICAgICAgICAgICAgICBpZiBbWyAiJHtvc192ZXJzaW9ufSIgLWdl
IDI0MDAgXV07IHRoZW4KICAgICAgICAgICAgICAgICAgICBhcHQtZ2V0IGluc3RhbGwgcHl0aG9u
My1waXAgLXkKICAgICAgICAgICAgICAgICAgICBweXRob24zIC1tIHBpcCBpbnN0YWxsIHB5YXN5
bmNoYXQgLS1icmVhay1zeXN0ZW0tcGFja2FnZXMKICAgICAgICAgICAgICAgIGZpCiAgICAgICAg
ICAgICAgICBhcHQtZ2V0IGluc3RhbGwgZmFpbDJiYW4gbmZ0YWJsZXMgLXkKICAgICAgICAgICAg
ICAgIDs7CiAgICAgICAgICAgIGRlYmlhbikKICAgICAgICAgICAgICAgIGFwdC1nZXQgdXBkYXRl
CiAgICAgICAgICAgICAgICBpZiBbICIkb3NfdmVyc2lvbiIgLWdlIDEyIF07IHRoZW4KICAgICAg
ICAgICAgICAgICAgICBhcHQtZ2V0IGluc3RhbGwgLXkgcHl0aG9uMy1zeXN0ZW1kCiAgICAgICAg
ICAgICAgICBmaQogICAgICAgICAgICAgICAgYXB0LWdldCBpbnN0YWxsIC15IGZhaWwyYmFuIG5m
dGFibGVzCiAgICAgICAgICAgICAgICA7OwogICAgICAgICAgICBhcm1iaWFuKQogICAgICAgICAg
ICAgICAgYXB0LWdldCB1cGRhdGUgJiYgYXB0LWdldCBpbnN0YWxsIGZhaWwyYmFuIG5mdGFibGVz
IC15CiAgICAgICAgICAgICAgICA7OwogICAgICAgICAgICBmZWRvcmEgfCBhbXpuIHwgdmlydHVv
enpvIHwgcmhlbCB8IGFsbWFsaW51eCB8IHJvY2t5IHwgb2wpCiAgICAgICAgICAgICAgICBpZiBb
WyAiJHtyZWxlYXNlfSIgIT0gImZlZG9yYSIgXV0gJiYgISBkbmYgcmVwb2xpc3QgZW5hYmxlZCAy
PiAvZGV2L251bGwgfCBncmVwIC1xaXcgZXBlbDsgdGhlbgogICAgICAgICAgICAgICAgICAgIGRu
ZiBpbnN0YWxsIC15IGVwZWwtcmVsZWFzZSBcCiAgICAgICAgICAgICAgICAgICAgICAgIHx8IGRu
ZiBpbnN0YWxsIC15ICJodHRwczovL2RsLmZlZG9yYXByb2plY3Qub3JnL3B1Yi9lcGVsL2VwZWwt
cmVsZWFzZS1sYXRlc3QtJChycG0gLUUgJXJoZWwpLm5vYXJjaC5ycG0iIFwKICAgICAgICAgICAg
ICAgICAgICAgICAgfHwgZWNobyAtZSAiJHt5ZWxsb3d95peg5rOV5ZCv55SoIEVQRUwg5rqQ77yb
6L+Z5Liq57O757uf5LiKIGZhaWwyYmFuIOWPquiDveS7jiBFUEVMIOWuieijheOAgiR7cGxhaW59
IgogICAgICAgICAgICAgICAgZmkKICAgICAgICAgICAgICAgIGRuZiBtYWtlY2FjaGUgLXkgJiYg
ZG5mIC15IGluc3RhbGwgZmFpbDJiYW4gbmZ0YWJsZXMKICAgICAgICAgICAgICAgIDs7CiAgICAg
ICAgICAgIGNlbnRvcykKICAgICAgICAgICAgICAgIGlmIFtbICIke1ZFUlNJT05fSUR9IiA9fiBe
NyBdXTsgdGhlbgogICAgICAgICAgICAgICAgICAgIHl1bSBtYWtlY2FjaGUgLXkgJiYgeXVtIGlu
c3RhbGwgZXBlbC1yZWxlYXNlIC15CiAgICAgICAgICAgICAgICAgICAgIyBPbiBFTDcgZmFpbDJi
YW4gcHVsbHMgaW4gZmlyZXdhbGxkLCB3aGljaCBpcyBlbmFibGVkIG9uIHRoZQogICAgICAgICAg
ICAgICAgICAgICMgbmV4dCBib290IGFuZCBibG9ja3MgZXZlcnkgcGFuZWwvaW5ib3VuZCBwb3J0
LiBUaGUgSVAgTGltaXQKICAgICAgICAgICAgICAgICAgICAjIGphaWwgdXNlcyByYXcgaXB0YWJs
ZXMsIHNvIGEgZmlyZXdhbGxkIHRoYXQgd2FzIG5vdCB0aGVyZQogICAgICAgICAgICAgICAgICAg
ICMgYmVmb3JlIGlzIG5vdCBuZWVkZWQ6IGtlZXAgaXQgZnJvbSBzdGFydGluZyBvbiByZWJvb3Qu
CiAgICAgICAgICAgICAgICAgICAgcnBtIC1xIGZpcmV3YWxsZCAmPiAvZGV2L251bGwgJiYgaGFk
X2ZpcmV3YWxsZD0xIHx8IGhhZF9maXJld2FsbGQ9MAogICAgICAgICAgICAgICAgICAgIHl1bSAt
eSBpbnN0YWxsIGZhaWwyYmFuIG5mdGFibGVzCiAgICAgICAgICAgICAgICAgICAgaWYgW1sgIiR7
aGFkX2ZpcmV3YWxsZH0iID09ICIwIiBdXSAmJiBycG0gLXEgZmlyZXdhbGxkICY+IC9kZXYvbnVs
bDsgdGhlbgogICAgICAgICAgICAgICAgICAgICAgICBzeXN0ZW1jdGwgZGlzYWJsZSBmaXJld2Fs
bGQgMj4gL2Rldi9udWxsCiAgICAgICAgICAgICAgICAgICAgICAgIGVjaG8gLWUgIiR7eWVsbG93
fWZhaWwyYmFuIOmhuuW4puWuieijheS6hiBmaXJld2FsbGTvvIzlt7LlsIblhbblhbPpl63vvIzk
u6XlhY3ph43lkK/lkI7mjKHkvY/kvaDnmoTnq6/lj6PjgIIke3BsYWlufQoiCiAgICAgICAgICAg
ICAgICAgICAgZmkKICAgICAgICAgICAgICAgIGVsc2UKICAgICAgICAgICAgICAgICAgICBkbmYg
bWFrZWNhY2hlIC15ICYmIGRuZiAteSBpbnN0YWxsIGZhaWwyYmFuIG5mdGFibGVzCiAgICAgICAg
ICAgICAgICBmaQogICAgICAgICAgICAgICAgOzsKICAgICAgICAgICAgYXJjaCB8IG1hbmphcm8g
fCBwYXJjaCkKICAgICAgICAgICAgICAgIHBhY21hbiAtU3kgLS1ub2NvbmZpcm0gZmFpbDJiYW4g
bmZ0YWJsZXMKICAgICAgICAgICAgICAgIDs7CiAgICAgICAgICAgIGFscGluZSkKICAgICAgICAg
ICAgICAgIGFwayBhZGQgZmFpbDJiYW4gbmZ0YWJsZXMKICAgICAgICAgICAgICAgIDs7CiAgICAg
ICAgICAgICopCiAgICAgICAgICAgICAgICBlY2hvIC1lICIke3JlZH3kuI3mlK/mjIHnmoTns7vn
u5/vvIzor7fmiYvliqjlronoo4XmiYDpnIDova/ku7bjgIIke3BsYWlufVxuIgogICAgICAgICAg
ICAgICAgcmV0dXJuIDEKICAgICAgICAgICAgICAgIDs7CiAgICAgICAgZXNhYwoKICAgICAgICBp
ZiAhIGNvbW1hbmQgLXYgZmFpbDJiYW4tY2xpZW50ICY+IC9kZXYvbnVsbDsgdGhlbgogICAgICAg
ICAgICBlY2hvIC1lICIke3JlZH1GYWlsMmJhbiDlronoo4XlpLHotKXjgIIke3BsYWlufVxuIgog
ICAgICAgICAgICByZXR1cm4gMQogICAgICAgIGZpCgogICAgICAgIGVjaG8gLWUgIiR7Z3JlZW59
RmFpbDJiYW4g5a6J6KOF5oiQ5Yqf77yBJHtwbGFpbn1cbiIKICAgIGVsc2UKICAgICAgICBlY2hv
IC1lICIke3llbGxvd31GYWlsMmJhbiDlt7Llronoo4XjgIIke3BsYWlufVxuIgogICAgZmkKCiAg
ICBlY2hvIC1lICIke2dyZWVufeato+WcqOmFjee9riBJUCDpmZDliLYuLi4ke3BsYWlufVxuIgoK
ICAgICMgbWFrZSBzdXJlIHRoZXJlJ3Mgbm8gY29uZmxpY3QgZm9yIGphaWwgZmlsZXMKICAgIGlw
bGltaXRfcmVtb3ZlX2NvbmZsaWN0cwoKICAgICMgQ2hlY2sgaWYgbG9nIGZpbGUgZXhpc3RzCiAg
ICBpZiAhIHRlc3QgLWYgIiR7aXBsaW1pdF9iYW5uZWRfbG9nX3BhdGh9IjsgdGhlbgogICAgICAg
IHRvdWNoICR7aXBsaW1pdF9iYW5uZWRfbG9nX3BhdGh9CiAgICBmaQoKICAgICMgQ2hlY2sgaWYg
c2VydmljZSBsb2cgZmlsZSBleGlzdHMgc28gZmFpbDJiYW4gd29uJ3QgcmV0dXJuIGVycm9yCiAg
ICBpZiAhIHRlc3QgLWYgIiR7aXBsaW1pdF9sb2dfcGF0aH0iOyB0aGVuCiAgICAgICAgdG91Y2gg
JHtpcGxpbWl0X2xvZ19wYXRofQogICAgZmkKCiAgICAjIENyZWF0ZSB0aGUgaXBsaW1pdCBqYWls
IGZpbGVzCiAgICAjIHdlIGRpZG4ndCBwYXNzIHRoZSBiYW50aW1lIGhlcmUgdG8gdXNlIHRoZSBk
ZWZhdWx0IHZhbHVlCiAgICBjcmVhdGVfaXBsaW1pdF9qYWlscwoKICAgICMgTGF1bmNoaW5nIGZh
aWwyYmFuCiAgICBpZiBbWyAkcmVsZWFzZSA9PSAiYWxwaW5lIiBdXTsgdGhlbgogICAgICAgIGlm
IFtbICQocmMtc2VydmljZSBmYWlsMmJhbiBzdGF0dXMgfCBncmVwIC1GICdzdGF0dXM6IHN0YXJ0
ZWQnIC1jKSA9PSAwIF1dOyB0aGVuCiAgICAgICAgICAgIHJjLXNlcnZpY2UgZmFpbDJiYW4gc3Rh
cnQKICAgICAgICBlbHNlCiAgICAgICAgICAgIHJjLXNlcnZpY2UgZmFpbDJiYW4gcmVzdGFydAog
ICAgICAgIGZpCiAgICAgICAgcmMtdXBkYXRlIGFkZCBmYWlsMmJhbgogICAgZWxzZQogICAgICAg
IGlmICEgc3lzdGVtY3RsIGlzLWFjdGl2ZSAtLXF1aWV0IGZhaWwyYmFuOyB0aGVuCiAgICAgICAg
ICAgIHN5c3RlbWN0bCBzdGFydCBmYWlsMmJhbgogICAgICAgIGVsc2UKICAgICAgICAgICAgc3lz
dGVtY3RsIHJlc3RhcnQgZmFpbDJiYW4KICAgICAgICBmaQogICAgICAgIHN5c3RlbWN0bCBlbmFi
bGUgZmFpbDJiYW4KICAgIGZpCgogICAgZWNobyAtZSAiJHtncmVlbn1JUCDpmZDliLblronoo4Xl
ubbphY3nva7miJDlip/vvIEke3BsYWlufVxuIgogICAgcmV0dXJuIDAKfQoKIyBpbnN0YWxsX2lw
bGltaXQgaXMgdGhlIGludGVyYWN0aXZlIChtZW51KSBlbnRyeSBwb2ludDogaXQgcnVucyB0aGUg
c2hhcmVkCiMgc2V0dXAgYW5kIHRoZW4gcmV0dXJucyB0byB0aGUgbWVudS4gVGhlIG5vbi1pbnRl
cmFjdGl2ZSBpbnN0YWxsZXIgcGF0aCB1c2VzCiMgc2V0dXBfZmFpbDJiYW5faXBsaW1pdCBkaXJl
Y3RseSB2aWEgYHgtdWkgc2V0dXAtZmFpbDJiYW5gLgppbnN0YWxsX2lwbGltaXQoKSB7CiAgICBz
ZXR1cF9mYWlsMmJhbl9pcGxpbWl0CiAgICBiZWZvcmVfc2hvd19tZW51Cn0KCnJlbW92ZV9pcGxp
bWl0KCkgewogICAgZWNobyAtZSAiJHtncmVlbn1cdDEuJHtwbGFpbn0g5Y+q5Yig6ZmkIElQIOmZ
kOWItumFjee9riIKICAgIGVjaG8gLWUgIiR7Z3JlZW59XHQyLiR7cGxhaW59IOWNuOi9vSBGYWls
MmJhbiDlkowgSVAg6ZmQ5Yi2IgogICAgZWNobyAtZSAiJHtncmVlbn1cdDAuJHtwbGFpbn0g6L+U
5Zue5Li76I+c5Y2VIgogICAgcmVhZCAtcnAgIuivt+mAieaLqe+8miIgbnVtCiAgICBjYXNlICIk
bnVtIiBpbgogICAgICAgIDEpCiAgICAgICAgICAgIHJtIC1mIC9ldGMvZmFpbDJiYW4vZmlsdGVy
LmQvM3gtaXBsLmNvbmYKICAgICAgICAgICAgcm0gLWYgL2V0Yy9mYWlsMmJhbi9hY3Rpb24uZC8z
eC1pcGwuY29uZgogICAgICAgICAgICBybSAtZiAvZXRjL2ZhaWwyYmFuL2phaWwuZC8zeC1pcGwu
Y29uZgogICAgICAgICAgICBpZiBbWyAkcmVsZWFzZSA9PSAiYWxwaW5lIiBdXTsgdGhlbgogICAg
ICAgICAgICAgICAgcmMtc2VydmljZSBmYWlsMmJhbiByZXN0YXJ0CiAgICAgICAgICAgIGVsc2UK
ICAgICAgICAgICAgICAgIHN5c3RlbWN0bCByZXN0YXJ0IGZhaWwyYmFuCiAgICAgICAgICAgIGZp
CiAgICAgICAgICAgIGVjaG8gLWUgIiR7Z3JlZW59SVAg6ZmQ5Yi25bey5Yig6Zmk77yBJHtwbGFp
bn1cbiIKICAgICAgICAgICAgYmVmb3JlX3Nob3dfbWVudQogICAgICAgICAgICA7OwogICAgICAg
IDIpCiAgICAgICAgICAgIHJtIC1yZiAvZXRjL2ZhaWwyYmFuCiAgICAgICAgICAgIGlmIFtbICRy
ZWxlYXNlID09ICJhbHBpbmUiIF1dOyB0aGVuCiAgICAgICAgICAgICAgICByYy1zZXJ2aWNlIGZh
aWwyYmFuIHN0b3AKICAgICAgICAgICAgZWxzZQogICAgICAgICAgICAgICAgc3lzdGVtY3RsIHN0
b3AgZmFpbDJiYW4KICAgICAgICAgICAgZmkKICAgICAgICAgICAgY2FzZSAiJHtyZWxlYXNlfSIg
aW4KICAgICAgICAgICAgICAgIHVidW50dSB8IGRlYmlhbiB8IGFybWJpYW4pCiAgICAgICAgICAg
ICAgICAgICAgYXB0LWdldCByZW1vdmUgLXkgZmFpbDJiYW4KICAgICAgICAgICAgICAgICAgICBh
cHQtZ2V0IHB1cmdlIC15IGZhaWwyYmFuIC15CiAgICAgICAgICAgICAgICAgICAgYXB0LWdldCBh
dXRvcmVtb3ZlIC15CiAgICAgICAgICAgICAgICAgICAgOzsKICAgICAgICAgICAgICAgIGZlZG9y
YSB8IGFtem4gfCB2aXJ0dW96em8gfCByaGVsIHwgYWxtYWxpbnV4IHwgcm9ja3kgfCBvbCkKICAg
ICAgICAgICAgICAgICAgICBkbmYgcmVtb3ZlIGZhaWwyYmFuIC15CiAgICAgICAgICAgICAgICAg
ICAgZG5mIGF1dG9yZW1vdmUgLXkKICAgICAgICAgICAgICAgICAgICA7OwogICAgICAgICAgICAg
ICAgY2VudG9zKQogICAgICAgICAgICAgICAgICAgIGlmIFtbICIke1ZFUlNJT05fSUR9IiA9fiBe
NyBdXTsgdGhlbgogICAgICAgICAgICAgICAgICAgICAgICB5dW0gcmVtb3ZlIGZhaWwyYmFuIC15
CiAgICAgICAgICAgICAgICAgICAgICAgIHl1bSBhdXRvcmVtb3ZlIC15CiAgICAgICAgICAgICAg
ICAgICAgZWxzZQogICAgICAgICAgICAgICAgICAgICAgICBkbmYgcmVtb3ZlIGZhaWwyYmFuIC15
CiAgICAgICAgICAgICAgICAgICAgICAgIGRuZiBhdXRvcmVtb3ZlIC15CiAgICAgICAgICAgICAg
ICAgICAgZmkKICAgICAgICAgICAgICAgICAgICA7OwogICAgICAgICAgICAgICAgYXJjaCB8IG1h
bmphcm8gfCBwYXJjaCkKICAgICAgICAgICAgICAgICAgICBwYWNtYW4gLVJucyAtLW5vY29uZmly
bSBmYWlsMmJhbgogICAgICAgICAgICAgICAgICAgIDs7CiAgICAgICAgICAgICAgICBhbHBpbmUp
CiAgICAgICAgICAgICAgICAgICAgYXBrIGRlbCBmYWlsMmJhbgogICAgICAgICAgICAgICAgICAg
IDs7CiAgICAgICAgICAgICAgICAqKQogICAgICAgICAgICAgICAgICAgIGVjaG8gLWUgIiR7cmVk
feS4jeaUr+aMgeeahOezu+e7n++8jOivt+aJi+WKqOWNuOi9vSBGYWlsMmJhbuOAgiR7cGxhaW59
XG4iCiAgICAgICAgICAgICAgICAgICAgZXhpdCAxCiAgICAgICAgICAgICAgICAgICAgOzsKICAg
ICAgICAgICAgZXNhYwogICAgICAgICAgICBlY2hvIC1lICIke2dyZWVufUZhaWwyYmFuIOWSjCBJ
UCDpmZDliLblt7LliKDpmaTvvIEke3BsYWlufVxuIgogICAgICAgICAgICBiZWZvcmVfc2hvd19t
ZW51CiAgICAgICAgICAgIDs7CiAgICAgICAgMCkKICAgICAgICAgICAgc2hvd19tZW51CiAgICAg
ICAgICAgIDs7CiAgICAgICAgKikKICAgICAgICAgICAgZWNobyAtZSAiJHtyZWR96YCJ6aG55peg
5pWI77yM6K+36L6T5YWl5q2j56Gu55qE5pWw5a2X44CCJHtwbGFpbn1cbiIKICAgICAgICAgICAg
cmVtb3ZlX2lwbGltaXQKICAgICAgICAgICAgOzsKICAgIGVzYWMKfQoKc2hvd19iYW5sb2coKSB7
CiAgICBsb2NhbCBzeXN0ZW1fbG9nPSIvdmFyL2xvZy9mYWlsMmJhbi5sb2ciCgogICAgZWNobyAt
ZSAiJHtncmVlbn3mraPlnKjmn6XnnIvlsIHnpoHml6Xlv5cuLi4ke3BsYWlufVxuIgoKICAgIGlm
IFtbICRyZWxlYXNlID09ICJhbHBpbmUiIF1dOyB0aGVuCiAgICAgICAgaWYgW1sgJChyYy1zZXJ2
aWNlIGZhaWwyYmFuIHN0YXR1cyB8IGdyZXAgLUYgJ3N0YXR1czogc3RhcnRlZCcgLWMpID09IDAg
XV07IHRoZW4KICAgICAgICAgICAgZWNobyAtZSAiJHtyZWR9RmFpbDJiYW4g5pyN5Yqh5rKh5pyJ
6L+Q6KGM77yBJHtwbGFpbn1cbiIKICAgICAgICAgICAgcmV0dXJuIDEKICAgICAgICBmaQogICAg
ZWxzZQogICAgICAgIGlmICEgc3lzdGVtY3RsIGlzLWFjdGl2ZSAtLXF1aWV0IGZhaWwyYmFuOyB0
aGVuCiAgICAgICAgICAgIGVjaG8gLWUgIiR7cmVkfUZhaWwyYmFuIOacjeWKoeayoeaciei/kOih
jO+8gSR7cGxhaW59XG4iCiAgICAgICAgICAgIHJldHVybiAxCiAgICAgICAgZmkKICAgIGZpCgog
ICAgaWYgW1sgLWYgIiRzeXN0ZW1fbG9nIiBdXTsgdGhlbgogICAgICAgIGVjaG8gLWUgIiR7Z3Jl
ZW59ZmFpbDJiYW4ubG9nIOS4reacgOi/keeahOWwgeemgeiusOW9le+8miR7cGxhaW59IgogICAg
ICAgIGdyZXAgIjN4LWlwbCIgIiRzeXN0ZW1fbG9nIiB8IGdyZXAgLUUgIkJhbnxVbmJhbiIgfCB0
YWlsIC1uIDEwIHx8IGVjaG8gLWUgIiR7eWVsbG93feacgOi/keayoeacieWwgeemgeiusOW9lSR7
cGxhaW59IgogICAgICAgIGVjaG8gIiIKICAgIGZpCgogICAgaWYgW1sgLWYgIiR7aXBsaW1pdF9i
YW5uZWRfbG9nX3BhdGh9IiBdXTsgdGhlbgogICAgICAgIGVjaG8gLWUgIiR7Z3JlZW59M1gtSVBM
IOWwgeemgeaXpeW/l++8miR7cGxhaW59IgogICAgICAgIGlmIFtbIC1zICIke2lwbGltaXRfYmFu
bmVkX2xvZ19wYXRofSIgXV07IHRoZW4KICAgICAgICAgICAgZ3JlcCAtdiAiSU5JVCIgIiR7aXBs
aW1pdF9iYW5uZWRfbG9nX3BhdGh9IiB8IHRhaWwgLW4gMTAgfHwgZWNobyAtZSAiJHt5ZWxsb3d9
5rKh5pyJ5bCB56aB6K6w5b2VJHtwbGFpbn0iCiAgICAgICAgZWxzZQogICAgICAgICAgICBlY2hv
IC1lICIke3llbGxvd33lsIHnpoHml6Xlv5fmmK/nqbrnmoQke3BsYWlufSIKICAgICAgICBmaQog
ICAgZWxzZQogICAgICAgIGVjaG8gLWUgIiR7cmVkfeaJvuS4jeWIsOWwgeemgeaXpeW/l+aWh+S7
tu+8miR7aXBsaW1pdF9iYW5uZWRfbG9nX3BhdGh9JHtwbGFpbn0iCiAgICBmaQoKICAgIGVjaG8g
LWUgIlxuJHtncmVlbn3lvZPliY3lsIHnpoHnirbmgIHvvJoke3BsYWlufSIKICAgIGZhaWwyYmFu
LWNsaWVudCBzdGF0dXMgM3gtaXBsIHx8IGVjaG8gLWUgIiR7eWVsbG93feaXoOazleiOt+WPluWw
geemgeeKtuaAgSR7cGxhaW59Igp9CgpjcmVhdGVfaXBsaW1pdF9qYWlscygpIHsKICAgICMgVXNl
IGRlZmF1bHQgYmFudGltZSBpZiBub3QgcGFzc2VkID0+IDMwIG1pbnV0ZXMKICAgIGxvY2FsIGJh
bnRpbWU9IiR7MTotMzB9IgoKICAgICMgVW5jb21tZW50ICdhbGxvd2lwdjYgPSBhdXRvJyBpbiBm
YWlsMmJhbi5jb25mCiAgICBzZWQgLWkgJ3MvI2FsbG93aXB2NiA9IGF1dG8vYWxsb3dpcHY2ID0g
YXV0by9nJyAvZXRjL2ZhaWwyYmFuL2ZhaWwyYmFuLmNvbmYKCiAgICAjIERlYmlhbiAxMisgLyBV
YnVudHUgMjIuMDQrIGxvZyBzc2hkIHRvIHRoZSBqb3VybmFsIG9ubHk7IGEgamFpbC5kIG92ZXJy
aWRlCiAgICAjIHN1cnZpdmVzIHBhY2thZ2UgdXBncmFkZXMuIE9ubHkgdGhlIHN0b2NrICdiYWNr
ZW5kID0gYXV0bycgaXMgb3ZlcnJpZGRlbi4KICAgIGlmIFtbICggIiR7cmVsZWFzZX0iID09ICJk
ZWJpYW4iICYmICR7b3NfdmVyc2lvbn0gLWdlIDEyICkgfHwgKCAiJHtyZWxlYXNlfSIgPT0gInVi
dW50dSIgJiYgJHtvc192ZXJzaW9ufSAtZ2UgMjIwMCApIF1dICYmCiAgICAgICAgc2VkIC1uICcw
LC9hY3Rpb24gPS9wJyAvZXRjL2ZhaWwyYmFuL2phaWwuY29uZiB8IGdyZXAgLXEgJ15iYWNrZW5k
ID0gYXV0byc7IHRoZW4KICAgICAgICBjYXQgPDwgRU9GID4gL2V0Yy9mYWlsMmJhbi9qYWlsLmQv
M3gtaXBsLWJhY2tlbmQuY29uZgpbREVGQVVMVF0KYmFja2VuZCA9IHN5c3RlbWQKRU9GCiAgICBm
aQoKICAgIGNhdCA8PCBFT0YgPiAvZXRjL2ZhaWwyYmFuL2phaWwuZC8zeC1pcGwuY29uZgpbM3gt
aXBsXQplbmFibGVkPXRydWUKYmFja2VuZD1hdXRvCmZpbHRlcj0zeC1pcGwKYWN0aW9uPTN4LWlw
bApsb2dwYXRoPSR7aXBsaW1pdF9sb2dfcGF0aH0KbWF4cmV0cnk9MQpmaW5kdGltZT0zMgpiYW50
aW1lPSR7YmFudGltZX1tCkVPRgoKICAgIGNhdCA8PCBFT0YgPiAvZXRjL2ZhaWwyYmFuL2ZpbHRl
ci5kLzN4LWlwbC5jb25mCltEZWZpbml0aW9uXQpkYXRlcGF0dGVybiA9IF4lJVkvJSVtLyUlZCAl
JUg6JSVNOiUlUwpmYWlscmVnZXggICA9IFxbTElNSVRfSVBcXVxzKkVtYWlsXHMqPVxzKjxGLVVT
RVI+Lis8L0YtVVNFUj5ccypcfFx8XHMqRGlzY29ubmVjdGluZyBPTEQgSVBccyo9XHMqPEFERFI+
XHMqXHxcfFxzKlRpbWVzdGFtcFxzKj1ccypcZCsKaWdub3JlcmVnZXggPQpFT0YKCiAgICAjIFBv
cnRzIHRvIGV4ZW1wdCBmcm9tIHRoZSBiYW4gc28gYW4gb3Zlci1saW1pdCBwcm94eSBjbGllbnQg
Y2FuIG5ldmVyIGxvY2sKICAgICMgdGhlIGFkbWluaXN0cmF0b3Igb3V0IG9mIFNTSCBvciB0aGUg
cGFuZWwuIFRoZSBiYW4gc3RpbGwgY292ZXJzIGV2ZXJ5IG90aGVyCiAgICAjIFRDUCBhbmQgVURQ
IHBvcnQgKGluY2x1ZGluZyBhbGwgWHJheSBpbmJvdW5kcywgZS5nLiBVRFAtYmFzZWQgSHlzdGVy
aWEyKSwgc28KICAgICMgSVAtbGltaXQga2VlcHMgd29ya2luZyBmb3IgaW5ib3VuZHMgYWRkZWQg
bGF0ZXIgd2l0aG91dCByZWdlbmVyYXRpbmcgdGhlc2UgZmlsZXMuCiAgICBsb2NhbCBzc2hfcG9y
dHMKICAgIHNzaF9wb3J0cz0kKGdyZXAgLW9QICdeW1s6c3BhY2U6XV0qUG9ydFtbOnNwYWNlOl1d
K1xLWzAtOV0rJyAvZXRjL3NzaC9zc2hkX2NvbmZpZyAyPi9kZXYvbnVsbCB8IHBhc3RlIC1zZCwg
LSkKICAgIFtbIC16ICIke3NzaF9wb3J0c30iIF1dICYmIHNzaF9wb3J0cz0iMjIiCiAgICBsb2Nh
bCBwYW5lbF9wb3J0CiAgICBwYW5lbF9wb3J0PSQoJHt4dWlfZm9sZGVyfS94LXVpIHNldHRpbmcg
LXNob3cgdHJ1ZSAyPi9kZXYvbnVsbCB8IGdyZXAgLUVvICdwb3J0OiAuKycgfCBhd2sgJ3twcmlu
dCAkMn0nKQogICAgbG9jYWwgZXhlbXB0X3BvcnRzPSIke3NzaF9wb3J0c30iCiAgICBbWyAtbiAi
JHtwYW5lbF9wb3J0fSIgXV0gJiYgZXhlbXB0X3BvcnRzPSIke2V4ZW1wdF9wb3J0c30sJHtwYW5l
bF9wb3J0fSIKCiAgICBjYXQgPDwgRU9GID4gL2V0Yy9mYWlsMmJhbi9hY3Rpb24uZC8zeC1pcGwu
Y29uZgpbSU5DTFVERVNdCmJlZm9yZSA9IGlwdGFibGVzLWFsbHBvcnRzLmNvbmYKCltEZWZpbml0
aW9uXQphY3Rpb25zdGFydCA9IDxpcHRhYmxlcz4gLU4gZjJiLTxuYW1lPgogICAgICAgICAgICAg
IDxpcHRhYmxlcz4gLUEgZjJiLTxuYW1lPiAtaiA8cmV0dXJudHlwZT4KICAgICAgICAgICAgICA8
aXB0YWJsZXM+IC1JIDxjaGFpbj4gLWogZjJiLTxuYW1lPgoKYWN0aW9uc3RvcCA9IDxpcHRhYmxl
cz4gLUQgPGNoYWluPiAtaiBmMmItPG5hbWU+CiAgICAgICAgICAgICA8YWN0aW9uZmx1c2g+CiAg
ICAgICAgICAgICA8aXB0YWJsZXM+IC1YIGYyYi08bmFtZT4KCmFjdGlvbmNoZWNrID0gPGlwdGFi
bGVzPiAtbiAtTCA8Y2hhaW4+IHwgZ3JlcCAtcSAnZjJiLTxuYW1lPlsgXHRdJwoKYWN0aW9uYmFu
ID0gPGlwdGFibGVzPiAtSSBmMmItPG5hbWU+IDEgLXMgPGlwPiAtcCB0Y3AgLW0gbXVsdGlwb3J0
ICEgLS1kcG9ydHMgPGV4ZW1wdHBvcnRzPiAtaiA8YmxvY2t0eXBlPgogICAgICAgICAgICA8aXB0
YWJsZXM+IC1JIGYyYi08bmFtZT4gMSAtcyA8aXA+IC1wIHVkcCAtbSBtdWx0aXBvcnQgISAtLWRw
b3J0cyA8ZXhlbXB0cG9ydHM+IC1qIDxibG9ja3R5cGU+CiAgICAgICAgICAgIGVjaG8gIlwkKGRh
dGUgKyIlJVkvJSVtLyUlZCAlJUg6JSVNOiUlUyIpICAgQkFOICAgW0VtYWlsXSA9IDxGLVVTRVI+
IFtJUF0gPSA8aXA+IGJhbm5lZCBmb3IgPGJhbnRpbWU+IHNlY29uZHMuIiA+PiAke2lwbGltaXRf
YmFubmVkX2xvZ19wYXRofQoKYWN0aW9udW5iYW4gPSA8aXB0YWJsZXM+IC1EIGYyYi08bmFtZT4g
LXMgPGlwPiAtcCB0Y3AgLW0gbXVsdGlwb3J0ICEgLS1kcG9ydHMgPGV4ZW1wdHBvcnRzPiAtaiA8
YmxvY2t0eXBlPgogICAgICAgICAgICAgIDxpcHRhYmxlcz4gLUQgZjJiLTxuYW1lPiAtcyA8aXA+
IC1wIHVkcCAtbSBtdWx0aXBvcnQgISAtLWRwb3J0cyA8ZXhlbXB0cG9ydHM+IC1qIDxibG9ja3R5
cGU+CiAgICAgICAgICAgICAgZWNobyAiXCQoZGF0ZSArIiUlWS8lJW0vJSVkICUlSDolJU06JSVT
IikgICBVTkJBTiAgIFtFbWFpbF0gPSA8Ri1VU0VSPiBbSVBdID0gPGlwPiB1bmJhbm5lZC4iID4+
ICR7aXBsaW1pdF9iYW5uZWRfbG9nX3BhdGh9CgpbSW5pdF0KbmFtZSA9IGRlZmF1bHQKY2hhaW4g
PSBJTlBVVApleGVtcHRwb3J0cyA9ICR7ZXhlbXB0X3BvcnRzfQpFT0YKCiAgICBlY2hvIC1lICIk
e2dyZWVufUlQIOmZkOWItuinhOWImeW3suWIm+W7uu+8jOWwgeemgeaXtumVvyAke2JhbnRpbWV9
IOWIhumSn+OAgiR7cGxhaW59Igp9CgppcGxpbWl0X3JlbW92ZV9jb25mbGljdHMoKSB7CiAgICBs
b2NhbCBqYWlsX2ZpbGVzPSgKICAgICAgICAvZXRjL2ZhaWwyYmFuL2phaWwuY29uZgogICAgICAg
IC9ldGMvZmFpbDJiYW4vamFpbC5sb2NhbAogICAgKQoKICAgIGZvciBmaWxlIGluICIke2phaWxf
ZmlsZXNbQF19IjsgZG8KICAgICAgICAjIENoZWNrIGZvciBbM3gtaXBsXSBjb25maWcgaW4gamFp
bCBmaWxlIHRoZW4gcmVtb3ZlIGl0CiAgICAgICAgaWYgdGVzdCAtZiAiJHtmaWxlfSIgJiYgZ3Jl
cCAtcXcgJzN4LWlwbCcgJHtmaWxlfTsgdGhlbgogICAgICAgICAgICBzZWQgLWkgIi9cWzN4LWlw
bFxdLywvXiQvZCIgJHtmaWxlfQogICAgICAgICAgICBlY2hvIC1lICIke3llbGxvd33mraPlnKjn
p7vpmaQgamFpbCDkuK3lhrLnqoHnmoQgWzN4LWlwbF3vvIgke2ZpbGV977yJ77yBJHtwbGFpbn1c
biIKICAgICAgICBmaQogICAgZG9uZQp9CgpTU0hfcG9ydF9mb3J3YXJkaW5nKCkgewogICAgbG9j
YWwgVVJMX2xpc3RzPSgKICAgICAgICAiaHR0cHM6Ly9hcGk0LmlwaWZ5Lm9yZyIKICAgICAgICAi
aHR0cHM6Ly9pcHY0LmljYW5oYXppcC5jb20iCiAgICAgICAgImh0dHBzOi8vdjQuYXBpLmlwaW5m
by5pby9pcCIKICAgICAgICAiaHR0cHM6Ly9pcHY0Lm15ZXh0ZXJuYWxpcC5jb20vcmF3IgogICAg
ICAgICJodHRwczovLzQuaWRlbnQubWUiCiAgICAgICAgImh0dHBzOi8vY2hlY2staG9zdC5uZXQv
aXAiCiAgICApCiAgICBsb2NhbCBzZXJ2ZXJfaXA9IiIKICAgIGZvciBpcF9hZGRyZXNzIGluICIk
e1VSTF9saXN0c1tAXX0iOyBkbwogICAgICAgIGxvY2FsIHJlc3BvbnNlPSQoY3VybCAtcyAtdyAi
XG4le2h0dHBfY29kZX0iIC0tbWF4LXRpbWUgMyAiJHtpcF9hZGRyZXNzfSIgMj4gL2Rldi9udWxs
KQogICAgICAgIGxvY2FsIGh0dHBfY29kZT0kKGVjaG8gIiRyZXNwb25zZSIgfCB0YWlsIC1uMSkK
ICAgICAgICBsb2NhbCBpcF9yZXN1bHQ9JChlY2hvICIkcmVzcG9uc2UiIHwgaGVhZCAtbi0xIHwg
dHIgLWQgJ1s6c3BhY2U6XSInKQogICAgICAgIGlmIFtbICIke2h0dHBfY29kZX0iID09ICIyMDAi
ICYmICIke2lwX3Jlc3VsdH0iID1+IF5bMC05XStcLlswLTldK1wuWzAtOV0rXC5bMC05XSskIF1d
OyB0aGVuCiAgICAgICAgICAgIHNlcnZlcl9pcD0iJHtpcF9yZXN1bHR9IgogICAgICAgICAgICBi
cmVhawogICAgICAgIGZpCiAgICBkb25lCgogICAgaWYgW1sgLXogIiRzZXJ2ZXJfaXAiIF1dOyB0
aGVuCiAgICAgICAgZWNobyAtZSAiJHt5ZWxsb3d95peg5rOV6Ieq5Yqo6I635Y+W5pyN5Yqh5Zmo
IElQ44CCJHtwbGFpbn0iCiAgICAgICAgd2hpbGUgW1sgLXogIiRzZXJ2ZXJfaXAiIF1dOyBkbwog
ICAgICAgICAgICByZWFkIC1ycCAi6K+36L6T5YWl5pyN5Yqh5Zmo55qE5YWs572RIElQdjQg5Zyw
5Z2A77yaIiBzZXJ2ZXJfaXAKICAgICAgICAgICAgc2VydmVyX2lwPSIke3NlcnZlcl9pcC8vIC99
IgogICAgICAgICAgICBpZiBbWyAhICIkc2VydmVyX2lwIiA9fiBeWzAtOV0rXC5bMC05XStcLlsw
LTldK1wuWzAtOV0rJCBdXTsgdGhlbgogICAgICAgICAgICAgICAgZWNobyAtZSAiJHtyZWR9SVB2
NCDlnLDlnYDmoLzlvI/kuI3lr7nvvIzor7fph43mlrDovpPlhaXjgIIke3BsYWlufSIKICAgICAg
ICAgICAgICAgIHNlcnZlcl9pcD0iIgogICAgICAgICAgICBmaQogICAgICAgIGRvbmUKICAgIGZp
CgogICAgbG9jYWwgZXhpc3Rpbmdfd2ViQmFzZVBhdGg9JCgke3h1aV9mb2xkZXJ9L3gtdWkgc2V0
dGluZyAtc2hvdyB0cnVlIHwgZ3JlcCAtRW8gJ3dlYkJhc2VQYXRoOiAuKycgfCBhd2sgJ3twcmlu
dCAkMn0nKQogICAgbG9jYWwgZXhpc3RpbmdfcG9ydD0kKCR7eHVpX2ZvbGRlcn0veC11aSBzZXR0
aW5nIC1zaG93IHRydWUgfCBncmVwIC1FbyAncG9ydDogLisnIHwgYXdrICd7cHJpbnQgJDJ9JykK
ICAgIGxvY2FsIGV4aXN0aW5nX2xpc3RlbklQPSQoJHt4dWlfZm9sZGVyfS94LXVpIHNldHRpbmcg
LWdldExpc3RlbiB0cnVlIHwgZ3JlcCAtRW8gJ2xpc3RlbklQOiAuKycgfCBhd2sgJ3twcmludCAk
Mn0nKQogICAgbG9jYWwgZXhpc3RpbmdfY2VydD0kKCR7eHVpX2ZvbGRlcn0veC11aSBzZXR0aW5n
IC1nZXRDZXJ0IHRydWUgfCBncmVwIC1FbyAnY2VydDogLisnIHwgYXdrICd7cHJpbnQgJDJ9JykK
ICAgIGxvY2FsIGV4aXN0aW5nX2tleT0kKCR7eHVpX2ZvbGRlcn0veC11aSBzZXR0aW5nIC1nZXRD
ZXJ0IHRydWUgfCBncmVwIC1FbyAna2V5OiAuKycgfCBhd2sgJ3twcmludCAkMn0nKQoKICAgIGxv
Y2FsIGNvbmZpZ19saXN0ZW5JUD0iIgogICAgbG9jYWwgbGlzdGVuX2Nob2ljZT0iIgoKICAgIGlm
IFtbIC1uICIkZXhpc3RpbmdfY2VydCIgJiYgLW4gIiRleGlzdGluZ19rZXkiIF1dOyB0aGVuCiAg
ICAgICAgZWNobyAtZSAiJHtncmVlbn3pnaLmnb/lt7LlkK/nlKggU1NM77yM6L+e5o6l5a6J5YWo
44CCJHtwbGFpbn0iCiAgICAgICAgYmVmb3JlX3Nob3dfbWVudQogICAgZmkKICAgIGlmIFtbIC16
ICIkZXhpc3RpbmdfY2VydCIgJiYgLXogIiRleGlzdGluZ19rZXkiICYmICgteiAiJGV4aXN0aW5n
X2xpc3RlbklQIiB8fCAiJGV4aXN0aW5nX2xpc3RlbklQIiA9PSAiMC4wLjAuMCIpIF1dOyB0aGVu
CiAgICAgICAgZWNobyAtZSAiXG4ke3JlZH3orablkYrvvJrmsqHmnInmib7liLDor4Hkuablkozn
p4HpkqXvvIHpnaLmnb/ov57mjqXkuI3lronlhajjgIIke3BsYWlufSIKICAgICAgICBlY2hvICLo
r7fnlLPor7for4HkuabvvIzmiJborr7nva4gU1NIIOerr+WPo+i9rOWPkeOAgiIKICAgIGZpCgog
ICAgaWYgW1sgLW4gIiRleGlzdGluZ19saXN0ZW5JUCIgJiYgIiRleGlzdGluZ19saXN0ZW5JUCIg
IT0gIjAuMC4wLjAiICYmICgteiAiJGV4aXN0aW5nX2NlcnQiICYmIC16ICIkZXhpc3Rpbmdfa2V5
IikgXV07IHRoZW4KICAgICAgICBlY2hvIC1lICJcbiR7Z3JlZW595b2T5YmNIFNTSCDnq6/lj6Po
vazlj5HphY3nva7vvJoke3BsYWlufSIKICAgICAgICBlY2hvIC1lICLmma7pgJogU1NIIOWRveS7
pO+8miIKICAgICAgICBlY2hvIC1lICIke3llbGxvd31zc2ggLUwgMjIyMjoke2V4aXN0aW5nX2xp
c3RlbklQfToke2V4aXN0aW5nX3BvcnR9IHJvb3RAJHtzZXJ2ZXJfaXB9JHtwbGFpbn0iCiAgICAg
ICAgZWNobyAtZSAiXG7kvb/nlKggU1NIIOWvhumSpeaXtu+8miIKICAgICAgICBlY2hvIC1lICIk
e3llbGxvd31zc2ggLWkgPHNzaGtleXBhdGg+IC1MIDIyMjI6JHtleGlzdGluZ19saXN0ZW5JUH06
JHtleGlzdGluZ19wb3J0fSByb290QCR7c2VydmVyX2lwfSR7cGxhaW59IgogICAgICAgIGVjaG8g
LWUgIlxu6L+e5o6l5ZCO77yM55So6L+Z5Liq5Zyw5Z2A5omT5byA6Z2i5p2/77yaIgogICAgICAg
IGVjaG8gLWUgIiR7eWVsbG93fWh0dHA6Ly9sb2NhbGhvc3Q6MjIyMiR7ZXhpc3Rpbmdfd2ViQmFz
ZVBhdGh9JHtwbGFpbn0iCiAgICBmaQoKICAgIGVjaG8gLWUgIlxu6K+36YCJ5oup77yaIgogICAg
ZWNobyAtZSAiJHtncmVlbn0xLiR7cGxhaW59IOiuvue9ruebkeWQrCBJUCIKICAgIGVjaG8gLWUg
IiR7Z3JlZW59Mi4ke3BsYWlufSDmuIXpmaTnm5HlkKwgSVAiCiAgICBlY2hvIC1lICIke2dyZWVu
fTAuJHtwbGFpbn0g6L+U5Zue5Li76I+c5Y2VIgogICAgcmVhZCAtcnAgIuivt+mAieaLqe+8miIg
bnVtCgogICAgY2FzZSAiJG51bSIgaW4KICAgICAgICAxKQogICAgICAgICAgICBpZiBbWyAteiAi
JGV4aXN0aW5nX2xpc3RlbklQIiB8fCAiJGV4aXN0aW5nX2xpc3RlbklQIiA9PSAiMC4wLjAuMCIg
XV07IHRoZW4KICAgICAgICAgICAgICAgIGVjaG8gLWUgIlxu6L+Y5rKh5pyJ6K6+572u55uR5ZCs
IElQ77yM6K+36YCJ5oup77yaIgogICAgICAgICAgICAgICAgZWNobyAtZSAiMS4g5L2/55So6buY
6K6kIElQ77yIMTI3LjAuMC4x77yJIgogICAgICAgICAgICAgICAgZWNobyAtZSAiMi4g6Ieq5a6a
5LmJIElQIgogICAgICAgICAgICAgICAgcmVhZCAtcnAgIuivt+mAieaLqe+8iDEg5oiWIDLvvInv
vJoiIGxpc3Rlbl9jaG9pY2UKCiAgICAgICAgICAgICAgICBjb25maWdfbGlzdGVuSVA9IjEyNy4w
LjAuMSIKICAgICAgICAgICAgICAgIFtbICIkbGlzdGVuX2Nob2ljZSIgPT0gIjIiIF1dICYmIHJl
YWQgLXJwICLor7fovpPlhaXopoHnm5HlkKznmoQgSVDvvJoiIGNvbmZpZ19saXN0ZW5JUAoKICAg
ICAgICAgICAgICAgICR7eHVpX2ZvbGRlcn0veC11aSBzZXR0aW5nIC1saXN0ZW5JUCAiJHtjb25m
aWdfbGlzdGVuSVB9IiA+IC9kZXYvbnVsbCAyPiYxCiAgICAgICAgICAgICAgICBlY2hvIC1lICIk
e2dyZWVufeebkeWQrCBJUCDlt7Lorr7nva7kuLogJHtjb25maWdfbGlzdGVuSVB944CCJHtwbGFp
bn0iCiAgICAgICAgICAgICAgICBlY2hvIC1lICJcbiR7Z3JlZW59U1NIIOerr+WPo+i9rOWPkemF
jee9ru+8miR7cGxhaW59IgogICAgICAgICAgICAgICAgZWNobyAtZSAi5pmu6YCaIFNTSCDlkb3k
u6TvvJoiCiAgICAgICAgICAgICAgICBlY2hvIC1lICIke3llbGxvd31zc2ggLUwgMjIyMjoke2Nv
bmZpZ19saXN0ZW5JUH06JHtleGlzdGluZ19wb3J0fSByb290QCR7c2VydmVyX2lwfSR7cGxhaW59
IgogICAgICAgICAgICAgICAgZWNobyAtZSAiXG7kvb/nlKggU1NIIOWvhumSpeaXtu+8miIKICAg
ICAgICAgICAgICAgIGVjaG8gLWUgIiR7eWVsbG93fXNzaCAtaSA8c3Noa2V5cGF0aD4gLUwgMjIy
Mjoke2NvbmZpZ19saXN0ZW5JUH06JHtleGlzdGluZ19wb3J0fSByb290QCR7c2VydmVyX2lwfSR7
cGxhaW59IgogICAgICAgICAgICAgICAgZWNobyAtZSAiXG7ov57mjqXlkI7vvIznlKjov5nkuKrl
nLDlnYDmiZPlvIDpnaLmnb/vvJoiCiAgICAgICAgICAgICAgICBlY2hvIC1lICIke3llbGxvd31o
dHRwOi8vbG9jYWxob3N0OjIyMjIke2V4aXN0aW5nX3dlYkJhc2VQYXRofSR7cGxhaW59IgogICAg
ICAgICAgICAgICAgcmVzdGFydAogICAgICAgICAgICBlbHNlCiAgICAgICAgICAgICAgICBjb25m
aWdfbGlzdGVuSVA9IiR7ZXhpc3RpbmdfbGlzdGVuSVB9IgogICAgICAgICAgICAgICAgZWNobyAt
ZSAiJHtncmVlbn3lvZPliY3nm5HlkKwgSVAg5bey57uP5pivICR7Y29uZmlnX2xpc3RlbklQfeOA
giR7cGxhaW59IgogICAgICAgICAgICBmaQogICAgICAgICAgICA7OwogICAgICAgIDIpCiAgICAg
ICAgICAgICR7eHVpX2ZvbGRlcn0veC11aSBzZXR0aW5nIC1saXN0ZW5JUCAwLjAuMC4wID4gL2Rl
di9udWxsIDI+JjEKICAgICAgICAgICAgZWNobyAtZSAiJHtncmVlbn3nm5HlkKwgSVAg5bey5riF
6Zmk44CCJHtwbGFpbn0iCiAgICAgICAgICAgIHJlc3RhcnQKICAgICAgICAgICAgOzsKICAgICAg
ICAwKQogICAgICAgICAgICBzaG93X21lbnUKICAgICAgICAgICAgOzsKICAgICAgICAqKQogICAg
ICAgICAgICBlY2hvIC1lICIke3JlZH3pgInpobnml6DmlYjvvIzor7fovpPlhaXmraPnoa7nmoTm
lbDlrZfjgIIke3BsYWlufVxuIgogICAgICAgICAgICBTU0hfcG9ydF9mb3J3YXJkaW5nCiAgICAg
ICAgICAgIDs7CiAgICBlc2FjCn0KCiMgUG9zdGdyZVNRTCBzZXJ2aWNlIG1hbmFnZW1lbnQgKGZv
ciBwYW5lbHMgY29uZmlndXJlZCB3aXRoIFhVSV9EQl9UWVBFPXBvc3RncmVzKS4KCnBvc3RncmVz
cWxfaW5zdGFsbGVkKCkgewogICAgY29tbWFuZCAtdiBwZ19sc2NsdXN0ZXJzID4gL2Rldi9udWxs
IDI+JjEgfHwgY29tbWFuZCAtdiBwc3FsID4gL2Rldi9udWxsIDI+JjEgfHwgY29tbWFuZCAtdiBw
b3N0Z3JlcyA+IC9kZXYvbnVsbCAyPiYxCn0KCiMgUHJpbnRzICJWRVIgQ0xVU1RFUiIgb2YgdGhl
IGZpcnN0IGNvbmZpZ3VyZWQgY2x1c3RlciBvbiBEZWJpYW4tc3R5bGUgaW5zdGFsbHMgKGUuZy4g
IjE2IG1haW4iKS4KcGdfY2x1c3Rlcl9pbmZvKCkgewogICAgaWYgY29tbWFuZCAtdiBwZ19sc2Ns
dXN0ZXJzID4gL2Rldi9udWxsIDI+JjE7IHRoZW4KICAgICAgICBwZ19sc2NsdXN0ZXJzIDI+IC9k
ZXYvbnVsbCB8IGF3ayAnJDEgfiAvXlswLTldKyQvIHtwcmludCAkMSwgJDI7IGV4aXR9JwogICAg
ZmkKfQoKIyBSZXNvbHZlcyB0aGUgc3lzdGVtZCB1bml0IHVzZWQgdG8gbWFuYWdlIHRoZSBQb3N0
Z3JlU1FMIHNlcnZlci4KcGdfc3lzdGVtZF91bml0KCkgewogICAgbG9jYWwgaW5mbyB2ZXIgY2x1
c3RlcgogICAgaW5mbz0iJChwZ19jbHVzdGVyX2luZm8pIgogICAgaWYgW1sgLW4gIiRpbmZvIiBd
XTsgdGhlbgogICAgICAgIHZlcj0iJHtpbmZvJSUgKn0iCiAgICAgICAgY2x1c3Rlcj0iJHtpbmZv
IyMqIH0iCiAgICAgICAgZWNobyAicG9zdGdyZXNxbEAke3Zlcn0tJHtjbHVzdGVyfSIKICAgIGVs
aWYgW1sgLWYgIi91c3IvbGliL3N5c3RlbWQvc3lzdGVtL3Bvc3RncmVzcWwtJHtQR19UQVJHRVRf
TUFKT1J9LnNlcnZpY2UiIF1dOyB0aGVuCiAgICAgICAgZWNobyAicG9zdGdyZXNxbC0ke1BHX1RB
UkdFVF9NQUpPUn0iCiAgICBlbHNlCiAgICAgICAgZWNobyAicG9zdGdyZXNxbCIKICAgIGZpCn0K
CnBvc3RncmVzcWxfc3RhdHVzKCkgewogICAgaWYgISBwb3N0Z3Jlc3FsX2luc3RhbGxlZDsgdGhl
bgogICAgICAgIExPR0UgIui/meWPsOacuuWZqOS4iuS8vOS5juayoeacieWuieijhSBQb3N0Z3Jl
U1FM44CCIgogICAgICAgIHJldHVybiAxCiAgICBmaQogICAgaWYgY29tbWFuZCAtdiBwZ19sc2Ns
dXN0ZXJzID4gL2Rldi9udWxsIDI+JjE7IHRoZW4KICAgICAgICBwZ19sc2NsdXN0ZXJzCiAgICBl
bHNlCiAgICAgICAgc3lzdGVtY3RsIHN0YXR1cyAiJChwZ19zeXN0ZW1kX3VuaXQpIiAtLW5vLXBh
Z2VyCiAgICBmaQogICAgZWNobyAiIgogICAgaWYgY29tbWFuZCAtdiBzcyA+IC9kZXYvbnVsbCAy
PiYxOyB0aGVuCiAgICAgICAgbG9jYWwgbGlzdGVuaW5nCiAgICAgICAgbGlzdGVuaW5nPSQoc3Mg
LWx0bnAgMj4gL2Rldi9udWxsIHwgZ3JlcCAnOjU0MzInKQogICAgICAgIGlmIFtbIC1uICIkbGlz
dGVuaW5nIiBdXTsgdGhlbgogICAgICAgICAgICBlY2hvIC1lICIke2dyZWVufVBvc3RncmVTUUwg
5q2j5Zyo55uR5ZCsIDU0MzIg56uv5Y+j77yaJHtwbGFpbn0iCiAgICAgICAgICAgIGVjaG8gIiRs
aXN0ZW5pbmciCiAgICAgICAgZWxzZQogICAgICAgICAgICBlY2hvIC1lICIke3JlZH01NDMyIOer
r+WPo+ayoeacieebkeWQrO+8jOaVsOaNruW6k+ayoeaciei/kOihjOOAgiR7cGxhaW59IgogICAg
ICAgIGZpCiAgICBmaQp9Cgpwb3N0Z3Jlc3FsX3N0YXJ0KCkgewogICAgcGdfcmVxdWlyZV9pbnN0
YWxsZWQgfHwgcmV0dXJuIDEKICAgIGlmIFtbICRyZWxlYXNlID09ICJhbHBpbmUiIF1dOyB0aGVu
CiAgICAgICAgcmMtc2VydmljZSBwb3N0Z3Jlc3FsIHN0YXJ0CiAgICBlbHNlCiAgICAgICAgc3lz
dGVtY3RsIHN0YXJ0ICIkKHBnX3N5c3RlbWRfdW5pdCkiCiAgICBmaQogICAgc2xlZXAgMQogICAg
cG9zdGdyZXNxbF9zdGF0dXMKfQoKcG9zdGdyZXNxbF9zdG9wKCkgewogICAgcGdfcmVxdWlyZV9p
bnN0YWxsZWQgfHwgcmV0dXJuIDEKICAgIGlmIFtbICRyZWxlYXNlID09ICJhbHBpbmUiIF1dOyB0
aGVuCiAgICAgICAgcmMtc2VydmljZSBwb3N0Z3Jlc3FsIHN0b3AKICAgIGVsc2UKICAgICAgICBz
eXN0ZW1jdGwgc3RvcCAiJChwZ19zeXN0ZW1kX3VuaXQpIgogICAgZmkKICAgIExPR0kgIuW3suWQ
kSBQb3N0Z3JlU1FMIOWPkemAgeWBnOatouS/oeWPt+OAgiIKfQoKcG9zdGdyZXNxbF9yZXN0YXJ0
KCkgewogICAgcGdfcmVxdWlyZV9pbnN0YWxsZWQgfHwgcmV0dXJuIDEKICAgIGlmIFtbICRyZWxl
YXNlID09ICJhbHBpbmUiIF1dOyB0aGVuCiAgICAgICAgcmMtc2VydmljZSBwb3N0Z3Jlc3FsIHJl
c3RhcnQKICAgIGVsc2UKICAgICAgICBzeXN0ZW1jdGwgcmVzdGFydCAiJChwZ19zeXN0ZW1kX3Vu
aXQpIgogICAgZmkKICAgIHNsZWVwIDEKICAgIHBvc3RncmVzcWxfc3RhdHVzCn0KCnBvc3RncmVz
cWxfZW5hYmxlKCkgewogICAgcGdfcmVxdWlyZV9pbnN0YWxsZWQgfHwgcmV0dXJuIDEKICAgIGlm
IFtbICRyZWxlYXNlID09ICJhbHBpbmUiIF1dOyB0aGVuCiAgICAgICAgcmMtdXBkYXRlIGFkZCBw
b3N0Z3Jlc3FsIGRlZmF1bHQKICAgIGVsc2UKICAgICAgICBzeXN0ZW1jdGwgZW5hYmxlICIkKHBn
X3N5c3RlbWRfdW5pdCkiCiAgICBmaQogICAgaWYgW1sgJD8gPT0gMCBdXTsgdGhlbgogICAgICAg
IExPR0kgIuW3suiuvue9riBQb3N0Z3JlU1FMIOW8gOacuuiHquWQr+OAgiIKICAgIGVsc2UKICAg
ICAgICBMT0dFICLorr7nva4gUG9zdGdyZVNRTCDlvIDmnLroh6rlkK/lpLHotKXjgIIiCiAgICBm
aQp9Cgpwb3N0Z3Jlc3FsX2xvZygpIHsKICAgIHBnX3JlcXVpcmVfaW5zdGFsbGVkIHx8IHJldHVy
biAxCiAgICBsb2NhbCBpbmZvIHZlciBjbHVzdGVyIGxvZ2ZpbGUKICAgIGluZm89IiQocGdfY2x1
c3Rlcl9pbmZvKSIKICAgIGlmIFtbIC1uICIkaW5mbyIgXV07IHRoZW4KICAgICAgICB2ZXI9IiR7
aW5mbyUlICp9IgogICAgICAgIGNsdXN0ZXI9IiR7aW5mbyMjKiB9IgogICAgICAgIGxvZ2ZpbGU9
Ii92YXIvbG9nL3Bvc3RncmVzcWwvcG9zdGdyZXNxbC0ke3Zlcn0tJHtjbHVzdGVyfS5sb2ciCiAg
ICBmaQogICAgaWYgW1sgLW4gIiRsb2dmaWxlIiAmJiAtZiAiJGxvZ2ZpbGUiIF1dOyB0aGVuCiAg
ICAgICAgdGFpbCAtbiA0MCAiJGxvZ2ZpbGUiCiAgICBlbGlmIGNvbW1hbmQgLXYgam91cm5hbGN0
bCA+IC9kZXYvbnVsbCAyPiYxOyB0aGVuCiAgICAgICAgam91cm5hbGN0bCAtdSAiJChwZ19zeXN0
ZW1kX3VuaXQpIiAtbiA0MCAtLW5vLXBhZ2VyCiAgICBlbHNlCiAgICAgICAgTE9HRSAi5rKh5pyJ
5om+5YiwIFBvc3RncmVTUUwg5pel5b+X44CCIgogICAgZmkKfQoKcGdfcmVxdWlyZV9pbnN0YWxs
ZWQoKSB7CiAgICBpZiAhIHBvc3RncmVzcWxfaW5zdGFsbGVkOyB0aGVuCiAgICAgICAgTE9HRSAi
UG9zdGdyZVNRTCDmnKrlronoo4XvvIzor7flhYjnlKjmnKzoj5zljZXnrKwgMSDpobnlronoo4Xj
gIIiCiAgICAgICAgcmV0dXJuIDEKICAgIGZpCn0KCiMgQ29tcGxldGVseSByZW1vdmVzIHRoZSBQ
b3N0Z3JlU1FMIHNlcnZlciBhbmQgQUxMIG9mIGl0cyBkYXRhYmFzZXMgZnJvbSB0aGUgc3lzdGVt
LgojIEdhdGVkIGJlaGluZCBhbiBleHBsaWNpdCBjb25maXJtYXRpb24gYmVjYXVzZSB0aGlzIGlz
IHN5c3RlbS13aWRlIGFuZCBpcnJldmVyc2libGU6CiMgYW55IG90aGVyIGFwcGxpY2F0aW9uIHNo
YXJpbmcgdGhpcyBQb3N0Z3JlU1FMIGluc3RhbmNlIGxvc2VzIGl0cyBkYXRhIHRvby4gTWlycm9y
cyB0aGUKIyBwYWNrYWdlIG5hbWVzIHVzZWQgYnkgcGdfaW5zdGFsbF9sb2NhbCgpIHNvIHRoZSBy
aWdodCBwYWNrYWdlcyBhcmUgcmVtb3ZlZCBwZXIgZGlzdHJvLgpwdXJnZV9wb3N0Z3Jlc3FsKCkg
ewogICAgZWNobyAiIgogICAgZWNobyAtZSAiJHt5ZWxsb3d96L+Z5Liq6Z2i5p2/5LmL5YmN5L2/
55So55qE5pivIFBvc3RncmVTUUzjgIIke3BsYWlufSIKICAgIGVjaG8gLWUgIiR7cmVkfeitpuWR
iu+8miR7cGxhaW59IOW9u+W6leWIoOmZpOS8muenu+mZpCBQb3N0Z3JlU1FMIOacjeWKoeWSjOi/
meWPsOacuuWZqOS4iiR7cmVkfUFMTCR7cGxhaW59IOeahOaVsOaNruW6k++8jCIKICAgIGVjaG8g
LWUgIuWMheaLrOWFtuS7lueoi+W6j+S9v+eUqOeahOaVsOaNruW6k++8jOaXoOazleaBouWkjeOA
giIKICAgIGNvbmZpcm0gIuaYr+WQpuWQjOaXtuW9u+W6leWIoOmZpCBQb3N0Z3JlU1FMIOWPiuWF
tuWFqOmDqOaVsOaNru+8nyIgIm4iCiAgICBpZiBbWyAkPyAhPSAwIF1dOyB0aGVuCiAgICAgICAg
TE9HSSAi5bey5L+d55WZIFBvc3RncmVTUUzvvIzmlbDmja7msqHmnInliKDpmaTjgIIiCiAgICAg
ICAgcmV0dXJuIDAKICAgIGZpCgogICAgaWYgW1sgJHJlbGVhc2UgPT0gImFscGluZSIgXV07IHRo
ZW4KICAgICAgICByYy1zZXJ2aWNlIHBvc3RncmVzcWwgc3RvcCAyPiAvZGV2L251bGwKICAgICAg
ICByYy11cGRhdGUgZGVsIHBvc3RncmVzcWwgMj4gL2Rldi9udWxsCiAgICBlbHNlCiAgICAgICAg
c3lzdGVtY3RsIHN0b3AgIiQocGdfc3lzdGVtZF91bml0KSIgMj4gL2Rldi9udWxsCiAgICAgICAg
c3lzdGVtY3RsIGRpc2FibGUgIiQocGdfc3lzdGVtZF91bml0KSIgMj4gL2Rldi9udWxsCiAgICBm
aQoKICAgIGxvY2FsIHBnZGdfcGtncz0oKQogICAgY29tbWFuZCAtdiBycG0gPiAvZGV2L251bGwg
Mj4mMSAmJiBtYXBmaWxlIC10IHBnZGdfcGtncyA8IDwocnBtIC1xYSAtLXFmICcle05BTUV9XG4n
ICJwb3N0Z3Jlc3FsJHtQR19UQVJHRVRfTUFKT1J9KiIpCiAgICBjYXNlICIke3JlbGVhc2V9IiBp
bgogICAgICAgIHVidW50dSB8IGRlYmlhbiB8IGFybWJpYW4pCiAgICAgICAgICAgIGFwdC1nZXQg
LXkgLS1wdXJnZSByZW1vdmUgJ3Bvc3RncmVzcWwqJwogICAgICAgICAgICBhcHQtZ2V0IC15IGF1
dG9yZW1vdmUgLS1wdXJnZQogICAgICAgICAgICA7OwogICAgICAgIGZlZG9yYSB8IGFtem4gfCB2
aXJ0dW96em8gfCByaGVsIHwgYWxtYWxpbnV4IHwgcm9ja3kgfCBvbCkKICAgICAgICAgICAgZG5m
IHJlbW92ZSAteSBwb3N0Z3Jlc3FsIHBvc3RncmVzcWwtc2VydmVyIHBvc3RncmVzcWwtY29udHJp
YiAiJHtwZ2RnX3BrZ3NbQF19IgogICAgICAgICAgICA7OwogICAgICAgIGNlbnRvcykKICAgICAg
ICAgICAgaWYgW1sgIiR7VkVSU0lPTl9JRH0iID1+IF43IF1dOyB0aGVuCiAgICAgICAgICAgICAg
ICB5dW0gcmVtb3ZlIC15IHBvc3RncmVzcWwgcG9zdGdyZXNxbC1zZXJ2ZXIgcG9zdGdyZXNxbC1j
b250cmliCiAgICAgICAgICAgIGVsc2UKICAgICAgICAgICAgICAgIGRuZiByZW1vdmUgLXkgcG9z
dGdyZXNxbCBwb3N0Z3Jlc3FsLXNlcnZlciBwb3N0Z3Jlc3FsLWNvbnRyaWIgIiR7cGdkZ19wa2dz
W0BdfSIKICAgICAgICAgICAgZmkKICAgICAgICAgICAgOzsKICAgICAgICBhcmNoIHwgbWFuamFy
byB8IHBhcmNoKQogICAgICAgICAgICBwYWNtYW4gLVJucyAtLW5vY29uZmlybSBwb3N0Z3Jlc3Fs
CiAgICAgICAgICAgIDs7CiAgICAgICAgb3BlbnN1c2UtdHVtYmxld2VlZCB8IG9wZW5zdXNlLWxl
YXApCiAgICAgICAgICAgIHp5cHBlciAtcSByZW1vdmUgLXkgcG9zdGdyZXNxbCBwb3N0Z3Jlc3Fs
LXNlcnZlciBwb3N0Z3Jlc3FsLWNvbnRyaWIKICAgICAgICAgICAgOzsKICAgICAgICBhbHBpbmUp
CiAgICAgICAgICAgIGFwayBkZWwgcG9zdGdyZXNxbCBwb3N0Z3Jlc3FsLWNvbnRyaWIgcG9zdGdy
ZXNxbC1jbGllbnQKICAgICAgICAgICAgOzsKICAgICAgICAqKQogICAgICAgICAgICBMT0dFICLk
uI3mlK/mjIHlnKggJHtyZWxlYXNlfSDkuIroh6rliqjliKDpmaQgUG9zdGdyZVNRTO+8jOivt+aJ
i+WKqOWIoOmZpOOAgiIKICAgICAgICAgICAgcmV0dXJuIDEKICAgICAgICAgICAgOzsKICAgIGVz
YWMKCiAgICBybSAtcmYgL3Zhci9saWIvcG9zdGdyZXNxbCAvdmFyL2xpYi9wZ3NxbCAvdmFyL2xp
Yi9wb3N0Z3JlcyAvZXRjL3Bvc3RncmVzcWwKICAgIExPR0kgIlBvc3RncmVTUUwg5bey5b275bqV
5Yig6Zmk44CCIgp9CgojIFJIRUwtZmFtaWx5IGluaXRkYiB3cml0ZXMgcGdfaGJhLmNvbmYgaG9z
dCBydWxlcyB3aXRoIGlkZW50IGF1dGgsIHdoaWNoCiMgY29tcGFyZXMgdGhlIE9TIHVzZXJuYW1l
IGFnYWluc3QgdGhlIFBvc3RncmVzIHJvbGUgYW5kIGFsd2F5cyByZWplY3RzIHRoZQojIHJhbmRv
bWx5IGdlbmVyYXRlZCBwYW5lbCByb2xlIG92ZXIgVENQICgjNTgwNikuIFByZXBlbmQgcGFzc3dv
cmQtYXV0aCBydWxlcwojIHNjb3BlZCB0byB0aGUgcGFuZWwgZGF0YWJhc2U7IGZpcnN0IG1hdGNo
IHdpbnMsIGFuZCBtZDUgYWxzbyBhY2NlcHRzCiMgc2NyYW0tc2hhLTI1Ni1zdG9yZWQgdmVyaWZp
ZXJzLCBzbyB0aGlzIHdvcmtzIG9uIGV2ZXJ5IHN1cHBvcnRlZCBkaXN0cm8uCiMgTWlycm9ycyBw
Z19lbnN1cmVfaGJhX3Bhc3N3b3JkX2F1dGgoKSBmcm9tIGluc3RhbGwuc2guCnBnX2Vuc3VyZV9o
YmFfcGFzc3dvcmRfYXV0aCgpIHsKICAgIGxvY2FsIHBnX2RiPSIkMSIKICAgIGxvY2FsIGhiYV9m
aWxlCiAgICBoYmFfZmlsZT0kKHN1ZG8gLXUgcG9zdGdyZXMgcHNxbCAtdEFjICdTSE9XIGhiYV9m
aWxlJyAyPiAvZGV2L251bGwgfCB0ciAtZCAnWzpzcGFjZTpdJykKICAgIFtbIC1uICIke2hiYV9m
aWxlfSIgJiYgLWYgIiR7aGJhX2ZpbGV9IiBdXSB8fCByZXR1cm4gMAogICAgZ3JlcCAtRXEgIl5o
b3N0W1s6c3BhY2U6XV0rJHtwZ19kYn1bWzpzcGFjZTpdXSIgIiR7aGJhX2ZpbGV9IiAmJiByZXR1
cm4gMAogICAgbG9jYWwgdG1wCiAgICB0bXA9JChta3RlbXApIHx8IHJldHVybiAxCiAgICB7CiAg
ICAgICAgZWNobyAiIyBBZGRlZCBieSAzeC11aTogYWxsb3cgcGFzc3dvcmQgbG9naW5zIGZvciB0
aGUgcGFuZWwgZGF0YWJhc2UuIgogICAgICAgIGVjaG8gImhvc3QgICAgJHtwZ19kYn0gICAgYWxs
ICAgIDEyNy4wLjAuMS8zMiAgICBtZDUiCiAgICAgICAgZWNobyAiaG9zdCAgICAke3BnX2RifSAg
ICBhbGwgICAgOjoxLzEyOCAgICAgICAgIG1kNSIKICAgICAgICBjYXQgIiR7aGJhX2ZpbGV9Igog
ICAgfSA+ICIke3RtcH0iIHx8IHsKICAgICAgICBybSAtZiAiJHt0bXB9IgogICAgICAgIHJldHVy
biAxCiAgICB9CiAgICBjYXQgIiR7dG1wfSIgPiAiJHtoYmFfZmlsZX0iIHx8IHsKICAgICAgICBy
bSAtZiAiJHt0bXB9IgogICAgICAgIHJldHVybiAxCiAgICB9CiAgICBybSAtZiAiJHt0bXB9Igog
ICAgc3VkbyAtdSBwb3N0Z3JlcyBwc3FsIC10QWMgJ1NFTEVDVCBwZ19yZWxvYWRfY29uZigpJyA+
IC9kZXYvbnVsbCAyPiYxIHx8IHRydWUKfQoKIyBOZXcgaW5zdGFsbHMgZ2V0IHRoaXMgUG9zdGdy
ZVNRTCBtYWpvciBmcm9tIHRoZSBvZmZpY2lhbCBQR0RHIHJlcG9zaXRvcnk7IGRpc3Ryb3Mgb3IK
IyBDUFUgYXJjaGl0ZWN0dXJlcyBQR0RHIGRvZXMgbm90IGJ1aWxkIGZvciBmYWxsIGJhY2sgdG8g
dGhlIGRpc3RyaWJ1dGlvbidzIG93biBwYWNrYWdlLgpQR19UQVJHRVRfTUFKT1I9MTgKCnBnX2hh
c19kZWJpYW5fY2x1c3RlcigpIHsKICAgIGNvbW1hbmQgLXYgcGdfbHNjbHVzdGVycyA+IC9kZXYv
bnVsbCAyPiYxICYmIFtbIC1uICIkKHBnX2xzY2x1c3RlcnMgLWggMj4gL2Rldi9udWxsKSIgXV0K
fQoKIyBJbnN0YWxscyBwb3N0Z3Jlc3FsLSR7UEdfVEFSR0VUX01BSk9SfSBmcm9tIGFwdC5wb3N0
Z3Jlc3FsLm9yZy4gT24gZmFpbHVyZSBpdCByZW1vdmVzIHRoZQojIHJlcG9zaXRvcnkgaXQgYWRk
ZWQsIHNvIGFuIHVuc3VwcG9ydGVkIHJlbGVhc2UgY2Fubm90IGJyZWFrIGxhdGVyIGBhcHQtZ2V0
IHVwZGF0ZWAgcnVucy4KcGdfYXB0X2luc3RhbGxfcGdkZ19zZXJ2ZXIoKSB7CiAgICBsb2NhbCBs
aXN0IGFkZGVkX2xpc3RzPSgpCiAgICBmb3IgbGlzdCBpbiAvZXRjL2FwdC9zb3VyY2VzLmxpc3Qu
ZC9wZ2RnLmxpc3QgL2V0Yy9hcHQvc291cmNlcy5saXN0LmQvcGdkZy5zb3VyY2VzOyBkbwogICAg
ICAgIFtbIC1lICIke2xpc3R9IiBdXSB8fCBhZGRlZF9saXN0cys9KCIke2xpc3R9IikKICAgIGRv
bmUKICAgIGlmIGFwdC1nZXQgaW5zdGFsbCAteSAtcSBwb3N0Z3Jlc3FsLWNvbW1vbiBjYS1jZXJ0
aWZpY2F0ZXMgZ251cGcgPiYyIFwKICAgICAgICAmJiAvdXNyL3NoYXJlL3Bvc3RncmVzcWwtY29t
bW9uL3BnZGcvYXB0LnBvc3RncmVzcWwub3JnLnNoIC15ID4mMiBcCiAgICAgICAgJiYgYXB0LWdl
dCBpbnN0YWxsIC15IC1xICJwb3N0Z3Jlc3FsLSR7UEdfVEFSR0VUX01BSk9SfSIgPiYyOyB0aGVu
CiAgICAgICAgcmV0dXJuIDAKICAgIGZpCiAgICBmb3IgbGlzdCBpbiAiJHthZGRlZF9saXN0c1tA
XX0iOyBkbwogICAgICAgIHJtIC1mICIke2xpc3R9IgogICAgZG9uZQogICAgYXB0LWdldCB1cGRh
dGUgPiYyIHx8IHRydWUKICAgIGVjaG8gLWUgIiR7eWVsbG93fVBvc3RncmVTUUwgJHtQR19UQVJH
RVRfTUFKT1J9IOWcqOi/meS4quezu+e7n+S4iuS4jeWPr+eUqO+8jOaUueS4uuWuieijheezu+e7
n+iHquW4pueahCBQb3N0Z3JlU1FM44CCJHtwbGFpbn0iID4mMgogICAgcmV0dXJuIDEKfQoKIyBJ
bnN0YWxscyBwb3N0Z3Jlc3FsJHtQR19UQVJHRVRfTUFKT1J9LXNlcnZlciBmcm9tIHRoZSBQR0RH
IHl1bSByZXBvc2l0b3J5IChFTCA4KyBvbmx5KTsgb24KIyBmYWlsdXJlIGl0IHVuZG9lcyB0aGUg
cmVwb3NpdG9yeSBhbmQgbW9kdWxlIGNoYW5nZXMgaXQgbWFkZS4gVGhlIGNhbGxlciBydW5zIGlu
aXRkYi4KcGdfZWxfaW5zdGFsbF9wZ2RnX3NlcnZlcigpIHsKICAgIGxvY2FsIGVsdmVyCiAgICBl
bHZlcj0kKHJwbSAtRSAlcmhlbCAyPiAvZGV2L251bGwpCiAgICBbWyAiJHtlbHZlcn0iID1+IF5b
MC05XSskICYmICIke2VsdmVyfSIgLWdlIDggXV0gJiYgY29tbWFuZCAtdiBkbmYgPiAvZGV2L251
bGwgMj4mMSB8fCByZXR1cm4gMQogICAgW1sgLWYgL3Zhci9saWIvcGdzcWwvZGF0YS9QR19WRVJT
SU9OIF1dICYmIHJldHVybiAxCiAgICBsb2NhbCBhZGRlZF9yZXBvPWZhbHNlCiAgICBpZiAhIHJw
bSAtcSBwZ2RnLXJlZGhhdC1yZXBvID4gL2Rldi9udWxsIDI+JjE7IHRoZW4KICAgICAgICBpZiBk
bmYgaW5zdGFsbCAteSAtcSAiaHR0cHM6Ly9kb3dubG9hZC5wb3N0Z3Jlc3FsLm9yZy9wdWIvcmVw
b3MveXVtL3JlcG9ycG1zL0VMLSR7ZWx2ZXJ9LSQodW5hbWUgLW0pL3BnZGctcmVkaGF0LXJlcG8t
bGF0ZXN0Lm5vYXJjaC5ycG0iID4mMjsgdGhlbgogICAgICAgICAgICBhZGRlZF9yZXBvPXRydWUK
ICAgICAgICAgICAgZG5mIC1xeSBtb2R1bGUgZGlzYWJsZSBwb3N0Z3Jlc3FsID4gL2Rldi9udWxs
IDI+JjEgfHwgdHJ1ZQogICAgICAgIGZpCiAgICBmaQogICAgaWYgcnBtIC1xIHBnZGctcmVkaGF0
LXJlcG8gPiAvZGV2L251bGwgMj4mMSBcCiAgICAgICAgJiYgZG5mIGluc3RhbGwgLXkgLXEgInBv
c3RncmVzcWwke1BHX1RBUkdFVF9NQUpPUn0tc2VydmVyIiAicG9zdGdyZXNxbCR7UEdfVEFSR0VU
X01BSk9SfS1jb250cmliIiA+JjI7IHRoZW4KICAgICAgICByZXR1cm4gMAogICAgZmkKICAgIGlm
IFtbICIke2FkZGVkX3JlcG99IiA9PSAidHJ1ZSIgXV07IHRoZW4KICAgICAgICBkbmYgLXF5IG1v
ZHVsZSByZXNldCBwb3N0Z3Jlc3FsID4gL2Rldi9udWxsIDI+JjEgfHwgdHJ1ZQogICAgICAgIGRu
ZiByZW1vdmUgLXkgLXEgcGdkZy1yZWRoYXQtcmVwbyA+JjIgfHwgdHJ1ZQogICAgZmkKICAgIGVj
aG8gLWUgIiR7eWVsbG93fVBvc3RncmVTUUwgJHtQR19UQVJHRVRfTUFKT1J9IOWcqOi/meS4quez
u+e7n+S4iuS4jeWPr+eUqO+8jOaUueS4uuWuieijheezu+e7n+iHquW4pueahCBQb3N0Z3JlU1FM
44CCJHtwbGFpbn0iID4mMgogICAgcmV0dXJuIDEKfQoKIyBJbnN0YWxscyBhIGxvY2FsIFBvc3Rn
cmVTUUwgc2VydmVyIGFuZCBjcmVhdGVzIGEgZGVkaWNhdGVkIHh1aSB1c2VyL2RhdGFiYXNlLgoj
IFByb2dyZXNzIGdvZXMgdG8gc3RkZXJyOyBvbiBzdWNjZXNzIHRoZSBjb25uZWN0aW9uIERTTiBp
cyBwcmludGVkIHRvIHN0ZG91dCBzbwojIGNhbGxlcnMgY2FuIGNhcHR1cmUgaXQuIE1pcnJvcnMg
aW5zdGFsbF9wb3N0Z3Jlc19sb2NhbCgpIGZyb20gaW5zdGFsbC5zaCwgc28gdGhlCiMgcGFuZWwg
Y2FuIGJlIHNldCB1cCB3aXRob3V0IHJlLXJ1bm5pbmcgdGhlIHJlbW90ZSBpbnN0YWxsIHNjcmlw
dC4KcGdfaW5zdGFsbF9sb2NhbCgpIHsKICAgIGxvY2FsIHBnX3VzZXIgcGdfcGFzcyBwZ19kYiBw
Z19ob3N0IHBnX3BvcnQKICAgIHBnX3Bhc3M9JChnZW5fcmFuZG9tX3N0cmluZyAyNCkKICAgIHBn
X2RiPSJ4dWkiCiAgICBwZ19ob3N0PSIxMjcuMC4wLjEiCiAgICBwZ19wb3J0PSI1NDMyIgoKICAg
IGxvY2FsIHBnX3NlcnZpY2U9InBvc3RncmVzcWwiCiAgICBjYXNlICIke3JlbGVhc2V9IiBpbgog
ICAgICAgIHVidW50dSB8IGRlYmlhbiB8IGFybWJpYW4pCiAgICAgICAgICAgIGFwdC1nZXQgdXBk
YXRlID4mMiB8fCByZXR1cm4gMQogICAgICAgICAgICBpZiBwZ19oYXNfZGViaWFuX2NsdXN0ZXIg
fHwgISBwZ19hcHRfaW5zdGFsbF9wZ2RnX3NlcnZlcjsgdGhlbgogICAgICAgICAgICAgICAgYXB0
LWdldCBpbnN0YWxsIC15IC1xIHBvc3RncmVzcWwgPiYyIHx8IHJldHVybiAxCiAgICAgICAgICAg
IGZpCiAgICAgICAgICAgIDs7CiAgICAgICAgZmVkb3JhIHwgYW16biB8IHZpcnR1b3p6byB8IHJo
ZWwgfCBhbG1hbGludXggfCByb2NreSB8IG9sIHwgY2VudG9zKQogICAgICAgICAgICBpZiBbWyAi
JHtyZWxlYXNlfSIgIT0gImZlZG9yYSIgJiYgIiR7cmVsZWFzZX0iICE9ICJhbXpuIiBdXSAmJiBw
Z19lbF9pbnN0YWxsX3BnZGdfc2VydmVyOyB0aGVuCiAgICAgICAgICAgICAgICBwZ19zZXJ2aWNl
PSJwb3N0Z3Jlc3FsLSR7UEdfVEFSR0VUX01BSk9SfSIKICAgICAgICAgICAgICAgIFtbIC1mICIv
dmFyL2xpYi9wZ3NxbC8ke1BHX1RBUkdFVF9NQUpPUn0vZGF0YS9QR19WRVJTSU9OIiBdXSBcCiAg
ICAgICAgICAgICAgICAgICAgfHwgIi91c3IvcGdzcWwtJHtQR19UQVJHRVRfTUFKT1J9L2Jpbi9w
b3N0Z3Jlc3FsLSR7UEdfVEFSR0VUX01BSk9SfS1zZXR1cCIgaW5pdGRiID4mMiB8fCByZXR1cm4g
MQogICAgICAgICAgICBlbHNlCiAgICAgICAgICAgICAgICBpZiBbWyAiJHtyZWxlYXNlfSIgPT0g
ImNlbnRvcyIgJiYgIiR7VkVSU0lPTl9JRH0iID1+IF43IF1dOyB0aGVuCiAgICAgICAgICAgICAg
ICAgICAgeXVtIGluc3RhbGwgLXkgcG9zdGdyZXNxbC1zZXJ2ZXIgcG9zdGdyZXNxbC1jb250cmli
ID4mMiB8fCByZXR1cm4gMQogICAgICAgICAgICAgICAgZWxzZQogICAgICAgICAgICAgICAgICAg
IGRuZiBpbnN0YWxsIC15IC1xIHBvc3RncmVzcWwtc2VydmVyIHBvc3RncmVzcWwtY29udHJpYiA+
JjIgfHwgcmV0dXJuIDEKICAgICAgICAgICAgICAgIGZpCiAgICAgICAgICAgICAgICBbWyAtZCAv
dmFyL2xpYi9wZ3NxbC9kYXRhICYmIC1mIC92YXIvbGliL3Bnc3FsL2RhdGEvUEdfVkVSU0lPTiBd
XSB8fCBwb3N0Z3Jlc3FsLXNldHVwIC0taW5pdGRiID4mMiB8fCByZXR1cm4gMQogICAgICAgICAg
ICBmaQogICAgICAgICAgICA7OwogICAgICAgIGFyY2ggfCBtYW5qYXJvIHwgcGFyY2gpCiAgICAg
ICAgICAgIHBhY21hbiAtU3kgLS1ub2NvbmZpcm0gcG9zdGdyZXNxbCA+JjIgfHwgcmV0dXJuIDEK
ICAgICAgICAgICAgaWYgW1sgISAtZiAvdmFyL2xpYi9wb3N0Z3Jlcy9kYXRhL1BHX1ZFUlNJT04g
XV07IHRoZW4KICAgICAgICAgICAgICAgIHN1ZG8gLXUgcG9zdGdyZXMgaW5pdGRiIC1EIC92YXIv
bGliL3Bvc3RncmVzL2RhdGEgPiYyIHx8IHJldHVybiAxCiAgICAgICAgICAgIGZpCiAgICAgICAg
ICAgIDs7CiAgICAgICAgb3BlbnN1c2UtdHVtYmxld2VlZCB8IG9wZW5zdXNlLWxlYXApCiAgICAg
ICAgICAgIHp5cHBlciAtcSBpbnN0YWxsIC15IHBvc3RncmVzcWwtc2VydmVyIHBvc3RncmVzcWwt
Y29udHJpYiA+JjIgfHwgcmV0dXJuIDEKICAgICAgICAgICAgaWYgW1sgISAtZiAvdmFyL2xpYi9w
Z3NxbC9kYXRhL1BHX1ZFUlNJT04gXV07IHRoZW4KICAgICAgICAgICAgICAgIGluc3RhbGwgLWQg
LW8gcG9zdGdyZXMgLWcgcG9zdGdyZXMgLW0gNzAwIC92YXIvbGliL3Bnc3FsL2RhdGEgPiYyIHx8
IHJldHVybiAxCiAgICAgICAgICAgICAgICBzdSAtIHBvc3RncmVzIC1jICJpbml0ZGIgLUQgL3Zh
ci9saWIvcGdzcWwvZGF0YSIgPiYyIHx8IHJldHVybiAxCiAgICAgICAgICAgIGZpCiAgICAgICAg
ICAgIDs7CiAgICAgICAgYWxwaW5lKQogICAgICAgICAgICBhcGsgYWRkIC0tbm8tY2FjaGUgcG9z
dGdyZXNxbCBwb3N0Z3Jlc3FsLWNvbnRyaWIgPiYyIHx8IHJldHVybiAxCiAgICAgICAgICAgIGlm
IFtbICEgLWYgL3Zhci9saWIvcG9zdGdyZXNxbC9kYXRhL1BHX1ZFUlNJT04gXV07IHRoZW4KICAg
ICAgICAgICAgICAgIC9ldGMvaW5pdC5kL3Bvc3RncmVzcWwgc2V0dXAgPiYyIHx8IHJldHVybiAx
CiAgICAgICAgICAgIGZpCiAgICAgICAgICAgIHJjLXVwZGF0ZSBhZGQgcG9zdGdyZXNxbCBkZWZh
dWx0ID4mMiAyPiAvZGV2L251bGwgfHwgdHJ1ZQogICAgICAgICAgICByYy1zZXJ2aWNlIHBvc3Rn
cmVzcWwgc3RhcnQgPiYyIHx8IHJldHVybiAxCiAgICAgICAgICAgIDs7CiAgICAgICAgKikKICAg
ICAgICAgICAgZWNobyAtZSAiJHtyZWR95LiN5pSv5oyB5ZyoICR7cmVsZWFzZX0g5LiK6Ieq5Yqo
5a6J6KOFIFBvc3RncmVTUUwke3BsYWlufSIgPiYyCiAgICAgICAgICAgIHJldHVybiAxCiAgICAg
ICAgICAgIDs7CiAgICBlc2FjCgogICAgaWYgW1sgIiR7cmVsZWFzZX0iICE9ICJhbHBpbmUiIF1d
OyB0aGVuCiAgICAgICAgc3lzdGVtY3RsIGVuYWJsZSAtLW5vdyAiJHtwZ19zZXJ2aWNlfSIgPiYy
IHx8IHJldHVybiAxCiAgICBmaQoKICAgIGxvY2FsIGkKICAgIGZvciBpIGluIDEgMiAzIDQgNTsg
ZG8KICAgICAgICBzdWRvIC11IHBvc3RncmVzIHBzcWwgLXRBYyAnU0VMRUNUIDEnID4gL2Rldi9u
dWxsIDI+JjEgJiYgYnJlYWsKICAgICAgICBzbGVlcCAxCiAgICBkb25lCgogICAgbG9jYWwgZXhp
c3Rpbmdfb3duZXI9IiIKICAgIGV4aXN0aW5nX293bmVyPSQoc3VkbyAtdSBwb3N0Z3JlcyBwc3Fs
IC10QWMgXAogICAgICAgICJTRUxFQ1QgcGdfY2F0YWxvZy5wZ19nZXRfdXNlcmJ5aWQoZGF0ZGJh
KSBGUk9NIHBnX2RhdGFiYXNlIFdIRVJFIGRhdG5hbWU9JyR7cGdfZGJ9JyIgMj4gL2Rldi9udWxs
IFwKICAgICAgICB8IHRyIC1kICdbOnNwYWNlOl0nKQogICAgaWYgW1sgLW4gIiR7ZXhpc3Rpbmdf
b3duZXJ9IiAmJiAiJHtleGlzdGluZ19vd25lcn0iICE9ICJwb3N0Z3JlcyIgXV07IHRoZW4KICAg
ICAgICBwZ191c2VyPSIke2V4aXN0aW5nX293bmVyfSIKICAgIGVsc2UKICAgICAgICBwZ191c2Vy
PSQoZ2VuX3JhbmRvbV9zdHJpbmcgOCkKICAgIGZpCgogICAgc3VkbyAtdSBwb3N0Z3JlcyBwc3Fs
IC10QWMgIlNFTEVDVCAxIEZST00gcGdfcm9sZXMgV0hFUkUgcm9sbmFtZT0nJHtwZ191c2VyfSci
IDI+IC9kZXYvbnVsbCBcCiAgICAgICAgfCBncmVwIC1xIDEgXAogICAgICAgIHx8IHN1ZG8gLXUg
cG9zdGdyZXMgcHNxbCAtYyAiQ1JFQVRFIFVTRVIgXCIke3BnX3VzZXJ9XCIgV0lUSCBQQVNTV09S
RCAnJHtwZ19wYXNzfSc7IiA+JjIgfHwgcmV0dXJuIDEKCiAgICBzdWRvIC11IHBvc3RncmVzIHBz
cWwgLXRBYyAiU0VMRUNUIDEgRlJPTSBwZ19kYXRhYmFzZSBXSEVSRSBkYXRuYW1lPScke3BnX2Ri
fSciIDI+IC9kZXYvbnVsbCBcCiAgICAgICAgfCBncmVwIC1xIDEgXAogICAgICAgIHx8IHN1ZG8g
LXUgcG9zdGdyZXMgcHNxbCAtYyAiQ1JFQVRFIERBVEFCQVNFIFwiJHtwZ19kYn1cIiBPV05FUiBc
IiR7cGdfdXNlcn1cIjsiID4mMiB8fCByZXR1cm4gMQoKICAgIHN1ZG8gLXUgcG9zdGdyZXMgcHNx
bCAtYyAiQUxURVIgVVNFUiBcIiR7cGdfdXNlcn1cIiBXSVRIIFBBU1NXT1JEICcke3BnX3Bhc3N9
JzsiID4mMiB8fCByZXR1cm4gMQoKICAgIHBnX2Vuc3VyZV9oYmFfcGFzc3dvcmRfYXV0aCAiJHtw
Z19kYn0iIFwKICAgICAgICB8fCBlY2hvIC1lICIke3llbGxvd33orablkYrvvJrml6Dms5Xkv67m
lLkgcGdfaGJhLmNvbmbvvIxQb3N0Z3JlU1FMIOWPr+iDveS8muaLkue7nemdouadv+eZu+W9le+8
iGlkZW50IOiupOivge+8ieOAgiR7cGxhaW59IiA+JjIKCiAgICBsb2NhbCBwZ19wYXNzX2VuYwog
ICAgcGdfcGFzc19lbmM9JChwcmludGYgJyVzJyAiJHtwZ19wYXNzfSIgfCBzZWQgLWUgJ3MvJS8l
MjUvZycgLWUgJ3MvOi8lM0EvZycgLWUgJ3MvQC8lNDAvZycgLWUgJ3N8L3wlMkZ8ZycgLWUgJ3Mv
Py8lM0YvZycgLWUgJ3MvIy8lMjMvZycpCgogICAgZWNobyAicG9zdGdyZXM6Ly8ke3BnX3VzZXJ9
OiR7cGdfcGFzc19lbmN9QCR7cGdfaG9zdH06JHtwZ19wb3J0fS8ke3BnX2RifT9zc2xtb2RlPWRp
c2FibGUiCiAgICByZXR1cm4gMAp9CgojIEluc3RhbGxzIHRoZSBQb3N0Z3JlU1FMIGNsaWVudCB0
b29scyAocGdfZHVtcC9wZ19yZXN0b3JlKSB1c2VkIGJ5IGluLXBhbmVsIGJhY2t1cC4KcGdfZW5z
dXJlX2NsaWVudCgpIHsKICAgIGlmIGNvbW1hbmQgLXYgcGdfZHVtcCA+IC9kZXYvbnVsbCAyPiYx
ICYmIGNvbW1hbmQgLXYgcGdfcmVzdG9yZSA+IC9kZXYvbnVsbCAyPiYxOyB0aGVuCiAgICAgICAg
cmV0dXJuIDAKICAgIGZpCiAgICBlY2hvIC1lICIke3llbGxvd33mraPlnKjlronoo4UgUG9zdGdy
ZVNRTCDlrqLmiLfnq6/lt6XlhbfvvIhwZ19kdW1wL3BnX3Jlc3RvcmXvvIkuLi4ke3BsYWlufSIg
PiYyCiAgICBjYXNlICIke3JlbGVhc2V9IiBpbgogICAgICAgIHVidW50dSB8IGRlYmlhbiB8IGFy
bWJpYW4pCiAgICAgICAgICAgIGFwdC1nZXQgdXBkYXRlID4mMiAmJiBhcHQtZ2V0IGluc3RhbGwg
LXkgLXEgcG9zdGdyZXNxbC1jbGllbnQgPiYyIHx8IHJldHVybiAxCiAgICAgICAgICAgIDs7CiAg
ICAgICAgZmVkb3JhIHwgYW16biB8IHZpcnR1b3p6byB8IHJoZWwgfCBhbG1hbGludXggfCByb2Nr
eSB8IG9sKQogICAgICAgICAgICBkbmYgaW5zdGFsbCAteSAtcSBwb3N0Z3Jlc3FsID4mMiB8fCBy
ZXR1cm4gMQogICAgICAgICAgICA7OwogICAgICAgIGNlbnRvcykKICAgICAgICAgICAgaWYgW1sg
IiR7VkVSU0lPTl9JRH0iID1+IF43IF1dOyB0aGVuCiAgICAgICAgICAgICAgICB5dW0gaW5zdGFs
bCAteSBwb3N0Z3Jlc3FsID4mMiB8fCByZXR1cm4gMQogICAgICAgICAgICBlbHNlCiAgICAgICAg
ICAgICAgICBkbmYgaW5zdGFsbCAteSAtcSBwb3N0Z3Jlc3FsID4mMiB8fCByZXR1cm4gMQogICAg
ICAgICAgICBmaQogICAgICAgICAgICA7OwogICAgICAgIGFyY2ggfCBtYW5qYXJvIHwgcGFyY2gp
CiAgICAgICAgICAgIHBhY21hbiAtU3kgLS1ub2NvbmZpcm0gcG9zdGdyZXNxbCA+JjIgfHwgcmV0
dXJuIDEKICAgICAgICAgICAgOzsKICAgICAgICBvcGVuc3VzZS10dW1ibGV3ZWVkIHwgb3BlbnN1
c2UtbGVhcCkKICAgICAgICAgICAgenlwcGVyIC1xIGluc3RhbGwgLXkgcG9zdGdyZXNxbCA+JjIg
fHwgcmV0dXJuIDEKICAgICAgICAgICAgOzsKICAgICAgICBhbHBpbmUpCiAgICAgICAgICAgIGFw
ayBhZGQgLS1uby1jYWNoZSBwb3N0Z3Jlc3FsLWNsaWVudCA+JjIgfHwgcmV0dXJuIDEKICAgICAg
ICAgICAgOzsKICAgICAgICAqKQogICAgICAgICAgICByZXR1cm4gMQogICAgICAgICAgICA7Owog
ICAgZXNhYwogICAgY29tbWFuZCAtdiBwZ19kdW1wID4gL2Rldi9udWxsIDI+JjEgJiYgY29tbWFu
ZCAtdiBwZ19yZXN0b3JlID4gL2Rldi9udWxsIDI+JjEKfQoKIyBQcmludHMgdGhlIG1ham9yIHZl
cnNpb24gb2YgdGhlIGluc3RhbGxlZCBwZ19yZXN0b3JlLCBvciBub3RoaW5nIHdoZW4gYWJzZW50
LgpwZ19jbGllbnRfbWFqb3IoKSB7CiAgICBjb21tYW5kIC12IHBnX3Jlc3RvcmUgPiAvZGV2L251
bGwgMj4mMSB8fCByZXR1cm4gMQogICAgcGdfcmVzdG9yZSAtLXZlcnNpb24gMj4gL2Rldi9udWxs
IHwgZ3JlcCAtb0UgJ1swLTldKycgfCBoZWFkIC1uIDEKfQoKIyBJbnN0YWxscyBvciB1cGdyYWRl
cyB0aGUgUG9zdGdyZVNRTCBjbGllbnQgdG9vbHMgKHBnX2R1bXAvcGdfcmVzdG9yZSkgc28gdGhl
aXIKIyBtYWpvciB2ZXJzaW9uIGlzIGF0IGxlYXN0ICQxIChlLmcuIDE3KTsgd2l0aCBubyBhcmd1
bWVudCBhbnkgaW5zdGFsbGVkIHZlcnNpb24KIyBpcyBhY2NlcHRlZC4gRmFsbHMgYmFjayB0byB0
aGUgb2ZmaWNpYWwgUG9zdGdyZVNRTCBwYWNrYWdlIHJlcG9zaXRvcnkgd2hlbiB0aGUKIyBkaXN0
cmlidXRpb24gb25lIGlzIHRvbyBvbGQuIFJlc3RvcmluZyBhIHBhbmVsIGJhY2t1cCBtYWRlIGJ5
IGEgbmV3ZXIgcGdfZHVtcAojIG5lZWRzIHRoaXM6ICAgeC11aSBwZ2NsaWVudCA8bWFqb3I+CnBn
X3VwZ3JhZGVfY2xpZW50KCkgewogICAgbG9jYWwgd2FudD0iJDEiIGhhdmUKICAgIGlmIFtbIC1u
ICIkd2FudCIgJiYgISAiJHdhbnQiID1+IF5bMC05XSskIF1dOyB0aGVuCiAgICAgICAgTE9HRSAi
SW52YWxpZCBQb3N0Z3JlU1FMIG1ham9yIHZlcnNpb24gJyR7d2FudH0nIChleHBlY3RlZCBhIG51
bWJlciBsaWtlIDE3KS4iCiAgICAgICAgcmV0dXJuIDEKICAgIGZpCiAgICBoYXZlPSQocGdfY2xp
ZW50X21ham9yKQogICAgaWYgW1sgLW4gIiRoYXZlIiBdXTsgdGhlbgogICAgICAgIGlmIFtbIC16
ICIkd2FudCIgfHwgIiRoYXZlIiAtZ2UgIiR3YW50IiBdXTsgdGhlbgogICAgICAgICAgICBMT0dJ
ICJQb3N0Z3JlU1FMIGNsaWVudCB0b29scyBhcmUgYWxyZWFkeSBpbnN0YWxsZWQgKHZlcnNpb24g
JHtoYXZlfSkuIgogICAgICAgICAgICByZXR1cm4gMAogICAgICAgIGZpCiAgICAgICAgTE9HSSAi
SW5zdGFsbGVkIFBvc3RncmVTUUwgY2xpZW50IHRvb2xzIGFyZSB2ZXJzaW9uICR7aGF2ZX07IHZl
cnNpb24gJHt3YW50fSBvciBuZXdlciBpcyByZXF1aXJlZC4iCiAgICBmaQogICAgaWYgW1sgIiR7
cnVubmluZ19pbl9kb2NrZXJ9IiA9PSAidHJ1ZSIgXV07IHRoZW4KICAgICAgICBMT0dJICJOb3Rl
OiBwYWNrYWdlcyBpbnN0YWxsZWQgaW5zaWRlIHRoZSBjb250YWluZXIgYXJlIGxvc3Qgd2hlbiB0
aGUgY29udGFpbmVyIGlzIHJlY3JlYXRlZC4iCiAgICBmaQogICAgY2FzZSAiJHtyZWxlYXNlfSIg
aW4KICAgICAgICB1YnVudHUgfCBkZWJpYW4gfCBhcm1iaWFuKQogICAgICAgICAgICBhcHQtZ2V0
IHVwZGF0ZSA+JjIgfHwgcmV0dXJuIDEKICAgICAgICAgICAgaWYgW1sgLXogIiR3YW50IiBdXTsg
dGhlbgogICAgICAgICAgICAgICAgYXB0LWdldCBpbnN0YWxsIC15IC1xIHBvc3RncmVzcWwtY2xp
ZW50ID4mMiB8fCByZXR1cm4gMQogICAgICAgICAgICBlbGlmICEgYXB0LWdldCBpbnN0YWxsIC15
IC1xICJwb3N0Z3Jlc3FsLWNsaWVudC0ke3dhbnR9IiA+JjI7IHRoZW4KICAgICAgICAgICAgICAg
IExPR0kgInBvc3RncmVzcWwtY2xpZW50LSR7d2FudH0gaXMgbm90IGluIHRoZSBkaXN0cmlidXRp
b24gcmVwb3NpdG9yaWVzOyBhZGRpbmcgdGhlIG9mZmljaWFsIFBvc3RncmVTUUwgYXB0IHJlcG9z
aXRvcnkuLi4iCiAgICAgICAgICAgICAgICBhcHQtZ2V0IGluc3RhbGwgLXkgLXEgcG9zdGdyZXNx
bC1jb21tb24gY2EtY2VydGlmaWNhdGVzIGdudXBnID4mMiB8fCByZXR1cm4gMQogICAgICAgICAg
ICAgICAgL3Vzci9zaGFyZS9wb3N0Z3Jlc3FsLWNvbW1vbi9wZ2RnL2FwdC5wb3N0Z3Jlc3FsLm9y
Zy5zaCAteSA+JjIgfHwgcmV0dXJuIDEKICAgICAgICAgICAgICAgIGFwdC1nZXQgaW5zdGFsbCAt
eSAtcSAicG9zdGdyZXNxbC1jbGllbnQtJHt3YW50fSIgPiYyIHx8IHJldHVybiAxCiAgICAgICAg
ICAgIGZpCiAgICAgICAgICAgIDs7CiAgICAgICAgZmVkb3JhIHwgYW16biB8IHZpcnR1b3p6byB8
IHJoZWwgfCBhbG1hbGludXggfCByb2NreSB8IG9sIHwgY2VudG9zKQogICAgICAgICAgICBsb2Nh
bCBwa2dfbWdyPSJkbmYiCiAgICAgICAgICAgIGNvbW1hbmQgLXYgZG5mID4gL2Rldi9udWxsIDI+
JjEgfHwgcGtnX21ncj0ieXVtIgogICAgICAgICAgICBpZiBbWyAteiAiJHdhbnQiIF1dOyB0aGVu
CiAgICAgICAgICAgICAgICAiJHBrZ19tZ3IiIGluc3RhbGwgLXkgLXEgcG9zdGdyZXNxbCA+JjIg
fHwgcmV0dXJuIDEKICAgICAgICAgICAgZWxpZiAhICIkcGtnX21nciIgaW5zdGFsbCAteSAtcSAi
cG9zdGdyZXNxbCR7d2FudH0iID4mMjsgdGhlbgogICAgICAgICAgICAgICAgbG9jYWwgZWx2ZXIK
ICAgICAgICAgICAgICAgIGVsdmVyPSQocnBtIC1FICVyaGVsIDI+IC9kZXYvbnVsbCkKICAgICAg
ICAgICAgICAgIGlmIFtbICEgIiRlbHZlciIgPX4gXlswLTldKyQgXV07IHRoZW4KICAgICAgICAg
ICAgICAgICAgICBMT0dFICLml6Dms5Xor4bliKsgRUwg57O757uf54mI5pys77yM6K+35omL5Yqo
5a6J6KOFIFBvc3RncmVTUUwgJHt3YW50fSDlrqLmiLfnq6/lt6XlhbfjgIIiCiAgICAgICAgICAg
ICAgICAgICAgcmV0dXJuIDEKICAgICAgICAgICAgICAgIGZpCiAgICAgICAgICAgICAgICBMT0dJ
ICJwb3N0Z3Jlc3FsJHt3YW50fSBpcyBub3QgaW4gdGhlIGVuYWJsZWQgcmVwb3NpdG9yaWVzOyBh
ZGRpbmcgdGhlIG9mZmljaWFsIFBvc3RncmVTUUwgeXVtIHJlcG9zaXRvcnkuLi4iCiAgICAgICAg
ICAgICAgICAiJHBrZ19tZ3IiIGluc3RhbGwgLXkgImh0dHBzOi8vZG93bmxvYWQucG9zdGdyZXNx
bC5vcmcvcHViL3JlcG9zL3l1bS9yZXBvcnBtcy9FTC0ke2VsdmVyfS0kKHVuYW1lIC1tKS9wZ2Rn
LXJlZGhhdC1yZXBvLWxhdGVzdC5ub2FyY2gucnBtIiA+JjIgfHwgcmV0dXJuIDEKICAgICAgICAg
ICAgICAgIGlmIFtbICIkcGtnX21nciIgPT0gImRuZiIgXV07IHRoZW4KICAgICAgICAgICAgICAg
ICAgICBkbmYgLXF5IG1vZHVsZSBkaXNhYmxlIHBvc3RncmVzcWwgPiYyIHx8IHRydWUKICAgICAg
ICAgICAgICAgIGZpCiAgICAgICAgICAgICAgICAiJHBrZ19tZ3IiIGluc3RhbGwgLXkgLXEgInBv
c3RncmVzcWwke3dhbnR9IiA+JjIgfHwgcmV0dXJuIDEKICAgICAgICAgICAgZmkKICAgICAgICAg
ICAgOzsKICAgICAgICBhcmNoIHwgbWFuamFybyB8IHBhcmNoKQogICAgICAgICAgICBwYWNtYW4g
LVN5IC0tbm9jb25maXJtIHBvc3RncmVzcWwgPiYyIHx8IHJldHVybiAxCiAgICAgICAgICAgIDs7
CiAgICAgICAgb3BlbnN1c2UtdHVtYmxld2VlZCB8IG9wZW5zdXNlLWxlYXApCiAgICAgICAgICAg
IGlmIFtbIC16ICIkd2FudCIgXV0gfHwgISB6eXBwZXIgLXEgaW5zdGFsbCAteSAicG9zdGdyZXNx
bCR7d2FudH0iID4mMjsgdGhlbgogICAgICAgICAgICAgICAgenlwcGVyIC1xIGluc3RhbGwgLXkg
cG9zdGdyZXNxbCA+JjIgfHwgcmV0dXJuIDEKICAgICAgICAgICAgZmkKICAgICAgICAgICAgOzsK
ICAgICAgICBhbHBpbmUpCiAgICAgICAgICAgIGlmIFtbIC16ICIkd2FudCIgXV0gfHwgISBhcGsg
YWRkIC0tbm8tY2FjaGUgInBvc3RncmVzcWwke3dhbnR9LWNsaWVudCIgPiYyOyB0aGVuCiAgICAg
ICAgICAgICAgICBhcGsgYWRkIC0tbm8tY2FjaGUgcG9zdGdyZXNxbC1jbGllbnQgPiYyIHx8IHJl
dHVybiAxCiAgICAgICAgICAgIGZpCiAgICAgICAgICAgIDs7CiAgICAgICAgKikKICAgICAgICAg
ICAgTE9HRSAiVW5zdXBwb3J0ZWQgT1MgJyR7cmVsZWFzZX0nOyBpbnN0YWxsIHRoZSBQb3N0Z3Jl
U1FMIGNsaWVudCB0b29scyBtYW51YWxseS4iCiAgICAgICAgICAgIHJldHVybiAxCiAgICAgICAg
ICAgIDs7CiAgICBlc2FjCiAgICBoYXNoIC1yIDI+IC9kZXYvbnVsbAogICAgaGF2ZT0kKHBnX2Ns
aWVudF9tYWpvcikKICAgIGlmIFtbIC1uICIkd2FudCIgJiYgKCAteiAiJGhhdmUiIHx8ICIkaGF2
ZSIgLWx0ICIkd2FudCIgKSAmJiAteCAiL3Vzci9wZ3NxbC0ke3dhbnR9L2Jpbi9wZ19yZXN0b3Jl
IiBdXTsgdGhlbgogICAgICAgIGxuIC1zZiAiL3Vzci9wZ3NxbC0ke3dhbnR9L2Jpbi9wZ19kdW1w
IiAvdXNyL2xvY2FsL2Jpbi9wZ19kdW1wCiAgICAgICAgbG4gLXNmICIvdXNyL3Bnc3FsLSR7d2Fu
dH0vYmluL3BnX3Jlc3RvcmUiIC91c3IvbG9jYWwvYmluL3BnX3Jlc3RvcmUKICAgICAgICBoYXNo
IC1yIDI+IC9kZXYvbnVsbAogICAgICAgIGhhdmU9JChwZ19jbGllbnRfbWFqb3IpCiAgICBmaQog
ICAgaWYgW1sgLXogIiRoYXZlIiBdXTsgdGhlbgogICAgICAgIExPR0UgInBnX2R1bXAvcGdfcmVz
dG9yZSBhcmUgc3RpbGwgdW5hdmFpbGFibGUgYWZ0ZXIgaW5zdGFsbGF0aW9uLiIKICAgICAgICBy
ZXR1cm4gMQogICAgZmkKICAgIGlmIFtbIC1uICIkd2FudCIgJiYgIiRoYXZlIiAtbHQgIiR3YW50
IiBdXTsgdGhlbgogICAgICAgIExPR0UgIlBvc3RncmVTUUwgY2xpZW50IHRvb2xzIGFyZSB2ZXJz
aW9uICR7aGF2ZX0gYWZ0ZXIgaW5zdGFsbGF0aW9uIGJ1dCAke3dhbnR9IG9yIG5ld2VyIGlzIHJl
cXVpcmVkOyBpbnN0YWxsIHRoZW0gbWFudWFsbHkuIgogICAgICAgIHJldHVybiAxCiAgICBmaQog
ICAgTE9HSSAiUG9zdGdyZVNRTCBjbGllbnQgdG9vbHMgYXJlIHJlYWR5ICh2ZXJzaW9uICR7aGF2
ZX0pLiIKICAgIHJldHVybiAwCn0KCiMgV3JpdGVzIFhVSV9EQl9UWVBFL1hVSV9EQl9EU04gaW50
byB0aGUgc2VydmljZSBlbnYgZmlsZSwgcHJlc2VydmluZyBvdGhlciBlbnRyaWVzLgpwZ193cml0
ZV9lbnYoKSB7CiAgICBsb2NhbCBkc249IiQxIiBlbnZmaWxlCiAgICBlbnZmaWxlPSIkKHh1aV9l
bnZfZmlsZV9wYXRoKSIKICAgIGluc3RhbGwgLWQgLW0gNzU1ICIkKGRpcm5hbWUgIiRlbnZmaWxl
IikiCiAgICB0b3VjaCAiJGVudmZpbGUiCiAgICBzZWQgLWkgJy9eWFVJX0RCX1RZUEU9L2Q7IC9e
WFVJX0RCX0RTTj0vZCcgIiRlbnZmaWxlIgogICAgewogICAgICAgIGVjaG8gIlhVSV9EQl9UWVBF
PXBvc3RncmVzIgogICAgICAgIGVjaG8gIlhVSV9EQl9EU049JHtkc259IgogICAgfSA+PiAiJGVu
dmZpbGUiCiAgICBjaG1vZCA2MDAgIiRlbnZmaWxlIgp9CgpwZ19pbnN0YWxsX3NlcnZlcl9hY3Rp
b24oKSB7CiAgICBpZiBwb3N0Z3Jlc3FsX2luc3RhbGxlZDsgdGhlbgogICAgICAgIExPR0kgIui/
meWPsOacuuWZqOS4iuS8vOS5juW3sue7j+WuieijheS6hiBQb3N0Z3JlU1FM44CCIgogICAgICAg
IGNvbmZpcm0gIuS7jeeEtui/kOihjOiuvue9ruWQl++8iOehruS/nSB4dWkg5pWw5o2u5bqT5ZKM
55So5oi35a2Y5Zyo77yJ77yfIiAibiIgfHwgcmV0dXJuIDAKICAgIGZpCiAgICBMT0dJICLmraPl
nKjlronoo4UgUG9zdGdyZVNRTCDlubbliJvlu7rkuJPnlKjnmoTnlKjmiLflkozmlbDmja7lupMu
Li4iCiAgICBsb2NhbCBkc24KICAgIGRzbj0kKHBnX2luc3RhbGxfbG9jYWwpCiAgICBpZiBbWyAk
PyAtbmUgMCB8fCAteiAiJGRzbiIgXV07IHRoZW4KICAgICAgICBMT0dFICJQb3N0Z3JlU1FMIOWu
ieijheWksei0peOAgiIKICAgICAgICByZXR1cm4gMQogICAgZmkKICAgIFBHX0xBU1RfRFNOPSIk
ZHNuIgogICAgcGdfZW5zdXJlX2NsaWVudCB8fCBMT0dFICJwZ19kdW1wL3BnX3Jlc3RvcmUg5a6J
6KOF5aSx6LSl77yI6Z2i5p2/5pWw5o2u5bqT5aSH5Lu95Y+v6IO95peg5rOV5L2/55So77yJ44CC
IgogICAgZWNobyAiIgogICAgTE9HSSAiUG9zdGdyZVNRTCDlt7Llronoo4Xlpb3jgIIiCiAgICBl
Y2hvIC1lICIke2dyZWVufei/nuaOpSBEU07vvJoke3BsYWlufSAke2Rzbn0iCiAgICBlY2hvIC1l
ICIke3llbGxvd33nlKjnrKwgMiDpobnmioogU1FMaXRlIOaVsOaNrui/geenu+i/h+WOu++8jOW5
tuaKiumdouadv+WIh+aNouWIsCBQb3N0Z3JlU1FM44CCJHtwbGFpbn0iCn0KCiMgQ29waWVzIHRo
ZSBjdXJyZW50IFNRTGl0ZSBkYXRhIGludG8gUG9zdGdyZVNRTCwgdGhlbiBzd2l0Y2hlcyB0aGUg
cGFuZWwgb3Zlci4KbWlncmF0ZV90b19wb3N0Z3JlcygpIHsKICAgIGlmIFtbICEgLXggIiR7eHVp
X2ZvbGRlcn0veC11aSIgXV07IHRoZW4KICAgICAgICBMT0dFICJ4LXVpIOacquWuieijheOAgiIK
ICAgICAgICByZXR1cm4gMQogICAgZmkKICAgIGVjaG8gIiIKICAgIGVjaG8gLWUgIiR7eWVsbG93
fei/meS8muaKiuW9k+WJjeeahCBTUUxpdGUg5pWw5o2u5aSN5Yi25YiwIFBvc3RncmVTUUwg5pWw
5o2u5bqT77yMJHtwbGFpbn0iCiAgICBlY2hvIC1lICIke3llbGxvd33nhLblkI7miorpnaLmnb/l
iIfmjaLliLAgUG9zdGdyZVNRTCDlubbph43lkK/jgIIke3BsYWlufSIKICAgIGVjaG8gLWUgIiR7
cmVkfeebruagh+aVsOaNruW6k+mHjOW3suacieeahOmdouadv+aVsOaNruihqOS8muiiq+a4heep
uuW5tuimhuebluOAgiR7cGxhaW59IgogICAgY29uZmlybSAiQ29udGludWU/IiAibiIgfHwgcmV0
dXJuIDAKCiAgICBsb2NhbCBkc249IiIgcGdfbW9kZQogICAgaWYgW1sgLW4gIiRQR19MQVNUX0RT
TiIgXV07IHRoZW4KICAgICAgICBlY2hvIC1lICLmnKzmrKHlt7LliJvlu7rkuobkuIDkuKogUG9z
dGdyZVNRTCDmlbDmja7lupPvvJoiCiAgICAgICAgZWNobyAtZSAiICAke2dyZWVufSR7UEdfTEFT
VF9EU059JHtwbGFpbn0iCiAgICAgICAgY29uZmlybSAi6L+B56e75Yiw6L+Z5Liq5pWw5o2u5bqT
5ZCX77yfIiAieSIgJiYgZHNuPSIkUEdfTEFTVF9EU04iCiAgICBmaQoKICAgIGlmIFtbIC16ICIk
ZHNuIiBdXTsgdGhlbgogICAgICAgIGVjaG8gIiIKICAgICAgICBlY2hvIC1lICIke2dyZWVufVx0
MS4ke3BsYWlufSDlnKjmnKzmnLrlronoo4UgUG9zdGdyZVNRTCDlubbliJvlu7rkuJPnlKjnlKjm
iLflkozmlbDmja7lupPvvIjmjqjojZDvvIkiCiAgICAgICAgZWNobyAtZSAiJHtncmVlbn1cdDIu
JHtwbGFpbn0g5L2/55So5bey5pyJ55qEIFBvc3RncmVTUUwg5pyN5Yqh77yI6L6T5YWlIERTTu+8
iSIKICAgICAgICByZWFkIC1ycCAiQ2hvb3NlIFsxXTogIiBwZ19tb2RlCiAgICAgICAgcGdfbW9k
ZT0iJHtwZ19tb2RlOi0xfSIKICAgICAgICBpZiBbWyAiJHBnX21vZGUiID09ICIyIiBdXTsgdGhl
bgogICAgICAgICAgICB3aGlsZSBbWyAteiAiJGRzbiIgXV07IGRvCiAgICAgICAgICAgICAgICBy
ZWFkIC1ycCAi6K+36L6T5YWlIFBvc3RncmVTUUwgRFNO77yIcG9zdGdyZXM6Ly/nlKjmiLc65a+G
56CBQOS4u+acujrnq6/lj6Mv5bqT5ZCNP3NzbG1vZGU9ZGlzYWJsZe+8ie+8miIgZHNuCiAgICAg
ICAgICAgICAgICBkc249IiR7ZHNuLy8gL30iCiAgICAgICAgICAgIGRvbmUKICAgICAgICBlbHNl
CiAgICAgICAgICAgIExPR0kgIuato+WcqOacrOacuuWuieijhSBQb3N0Z3JlU1FM77yI6ZyA6KaB
5LiA54K55pe26Ze077yJLi4uIgogICAgICAgICAgICBkc249JChwZ19pbnN0YWxsX2xvY2FsKQog
ICAgICAgICAgICBpZiBbWyAkPyAtbmUgMCB8fCAteiAiJGRzbiIgXV07IHRoZW4KICAgICAgICAg
ICAgICAgIExPR0UgIlBvc3RncmVTUUwg5a6J6KOF5aSx6LSl77yM5bey5Lit5q2i6L+B56e744CC
IgogICAgICAgICAgICAgICAgcmV0dXJuIDEKICAgICAgICAgICAgZmkKICAgICAgICAgICAgUEdf
TEFTVF9EU049IiRkc24iCiAgICAgICAgZmkKICAgIGZpCgogICAgcGdfZW5zdXJlX2NsaWVudCB8
fCBMT0dFICJwZ19kdW1wL3BnX3Jlc3RvcmUg5a6J6KOF5aSx6LSl77yI6Z2i5p2/5YaF55qE5pWw
5o2u5bqT5aSH5Lu9IC8g5oGi5aSN5Y+v6IO95peg5rOV5L2/55So77yJ44CCIgoKICAgIExPR0kg
Iuato+WcqOWBnOatoumdouadv+S7peS/neivgeaVsOaNruS4gOiHtC4uLiIKICAgIHN0b3AgMCA+
IC9kZXYvbnVsbCAyPiYxCgogICAgZWNobyAiIgogICAgTE9HSSAi5q2j5Zyo5oqK5pWw5o2u6L+B
56e75YiwIFBvc3RncmVTUUwuLi4iCiAgICBpZiAhICR7eHVpX2ZvbGRlcn0veC11aSBtaWdyYXRl
LWRiIC0tZHNuICIkZHNuIjsgdGhlbgogICAgICAgIExPR0UgIui/geenu+Wksei0pe+8jOmdouad
v+ayoeacieWIh+aNouWIsCBQb3N0Z3JlU1FM44CCIgogICAgICAgIHN0YXJ0IDAgPiAvZGV2L251
bGwgMj4mMQogICAgICAgIHJldHVybiAxCiAgICBmaQoKICAgIHBnX3dyaXRlX2VudiAiJGRzbiIK
ICAgIExPR0kgIuW3suaKiuaVsOaNruW6k+iuvue9ruWGmeWFpSAkKHh1aV9lbnZfZmlsZV9wYXRo
Ke+8iFhVSV9EQl9UWVBFPXBvc3RncmVz77yJ44CCIgogICAgTE9HSSAi5q2j5Zyo5LulIFBvc3Rn
cmVTUUwg6YeN5ZCv6Z2i5p2/Li4uIgogICAgcmVzdGFydCAwCiAgICBzbGVlcCAxCiAgICBpZiBj
aGVja19zdGF0dXM7IHRoZW4KICAgICAgICBMT0dJICLov4Hnp7vlrozmiJDvvIzpnaLmnb/lt7Ll
nKjkvb/nlKggUG9zdGdyZVNRTOOAgiIKICAgIGVsc2UKICAgICAgICBMT0dFICLpnaLmnb/msqHm
nInlkK/liqjvvIzor7fmn6XnnIvml6Xlv5fvvIjkuLvoj5zljZXnrKwgMTcg6aG577yJ44CCU1FM
aXRlIOaVsOaNruayoeacieaUueWKqOOAgiIKICAgIGZpCn0KCnBvc3RncmVzcWxfbWVudSgpIHsK
ICAgIGVjaG8gLWUgIiR7Z3JlZW59XHQxLiR7cGxhaW59ICR7Z3JlZW595a6J6KOFJHtwbGFpbn0g
UG9zdGdyZVNRTO+8iOacjeWKoeerryArIOWuouaIt+erryArIHh1aSDmlbDmja7lupPvvIkiCiAg
ICBlY2hvIC1lICIke2dyZWVufVx0Mi4ke3BsYWlufSDov4Hnp7sgU1FMaXRlICR7Z3JlZW59LT4k
e3BsYWlufSBQb3N0Z3JlU1FMIgogICAgZWNobyAtZSAiJHtncmVlbn1cdDMuJHtwbGFpbn0g54q2
5oCB77yI6ZuG576k5ZKMIDU0MzIg56uv5Y+j77yJIgogICAgZWNobyAtZSAiJHtncmVlbn1cdDQu
JHtwbGFpbn0gJHtncmVlbn3lkK/liqgke3BsYWlufSBQb3N0Z3JlU1FMIgogICAgZWNobyAtZSAi
JHtncmVlbn1cdDUuJHtwbGFpbn0gJHtyZWR95YGc5q2iJHtwbGFpbn0gUG9zdGdyZVNRTCIKICAg
IGVjaG8gLWUgIiR7Z3JlZW59XHQ2LiR7cGxhaW59IOmHjeWQryBQb3N0Z3JlU1FMIgogICAgZWNo
byAtZSAiJHtncmVlbn1cdDcuJHtwbGFpbn0gJHtncmVlbn3lvIDlkK8ke3BsYWlufSDlvIDmnLro
h6rlkK8iCiAgICBlY2hvIC1lICIke2dyZWVufVx0OC4ke3BsYWlufSDmn6XnnIsgUG9zdGdyZVNR
TCDml6Xlv5ciCiAgICBlY2hvIC1lICIke2dyZWVufVx0OS4ke3BsYWlufSDovazmjaIgU1FMaXRl
ICR7Z3JlZW59LmRiIDwtPiAuZHVtcCR7cGxhaW59IgogICAgZWNobyAtZSAiJHtncmVlbn1cdDEw
LiR7cGxhaW59IOWuieijhSAvIOWNh+e6p+WuouaIt+err+W3peWFt++8iHBnX2R1bXAvcGdfcmVz
dG9yZe+8iSIKICAgIGVjaG8gLWUgIiR7Z3JlZW59XHQwLiR7cGxhaW59IOi/lOWbnuS4u+iPnOWN
lSIKICAgIHJlYWQgLXJwICLor7fpgInmi6nvvJoiIGNob2ljZQogICAgY2FzZSAiJGNob2ljZSIg
aW4KICAgICAgICAwKQogICAgICAgICAgICBzaG93X21lbnUKICAgICAgICAgICAgOzsKICAgICAg
ICAxKQogICAgICAgICAgICBwZ19pbnN0YWxsX3NlcnZlcl9hY3Rpb24KICAgICAgICAgICAgcG9z
dGdyZXNxbF9tZW51CiAgICAgICAgICAgIDs7CiAgICAgICAgMikKICAgICAgICAgICAgbWlncmF0
ZV90b19wb3N0Z3JlcwogICAgICAgICAgICBwb3N0Z3Jlc3FsX21lbnUKICAgICAgICAgICAgOzsK
ICAgICAgICAzKQogICAgICAgICAgICBwb3N0Z3Jlc3FsX3N0YXR1cwogICAgICAgICAgICBwb3N0
Z3Jlc3FsX21lbnUKICAgICAgICAgICAgOzsKICAgICAgICA0KQogICAgICAgICAgICBwb3N0Z3Jl
c3FsX3N0YXJ0CiAgICAgICAgICAgIHBvc3RncmVzcWxfbWVudQogICAgICAgICAgICA7OwogICAg
ICAgIDUpCiAgICAgICAgICAgIHBvc3RncmVzcWxfc3RvcAogICAgICAgICAgICBwb3N0Z3Jlc3Fs
X21lbnUKICAgICAgICAgICAgOzsKICAgICAgICA2KQogICAgICAgICAgICBwb3N0Z3Jlc3FsX3Jl
c3RhcnQKICAgICAgICAgICAgcG9zdGdyZXNxbF9tZW51CiAgICAgICAgICAgIDs7CiAgICAgICAg
NykKICAgICAgICAgICAgcG9zdGdyZXNxbF9lbmFibGUKICAgICAgICAgICAgcG9zdGdyZXNxbF9t
ZW51CiAgICAgICAgICAgIDs7CiAgICAgICAgOCkKICAgICAgICAgICAgcG9zdGdyZXNxbF9sb2cK
ICAgICAgICAgICAgcG9zdGdyZXNxbF9tZW51CiAgICAgICAgICAgIDs7CiAgICAgICAgOSkKICAg
ICAgICAgICAgbWlncmF0ZV9kYl9wcm9tcHQKICAgICAgICAgICAgcG9zdGdyZXNxbF9tZW51CiAg
ICAgICAgICAgIDs7CiAgICAgICAgMTApCiAgICAgICAgICAgIHJlYWQgLXJwICLpnIDopoHnmoQg
UG9zdGdyZVNRTCDkuLvniYjmnKzvvIjnm7TmjqXlm57ovaYgPSDkuI3pmZDvvInvvJoiIHBnX2Ns
aWVudF92ZXIKICAgICAgICAgICAgcGdfdXBncmFkZV9jbGllbnQgIiRwZ19jbGllbnRfdmVyIgog
ICAgICAgICAgICBwb3N0Z3Jlc3FsX21lbnUKICAgICAgICAgICAgOzsKICAgICAgICAqKQogICAg
ICAgICAgICBlY2hvIC1lICIke3JlZH3pgInpobnml6DmlYjvvIzor7fovpPlhaXmraPnoa7nmoTm
lbDlrZfjgIIke3BsYWlufVxuIgogICAgICAgICAgICBwb3N0Z3Jlc3FsX21lbnUKICAgICAgICAg
ICAgOzsKICAgIGVzYWMKfQoKIyBDb252ZXJ0IGJldHdlZW4gdGhlIHBhbmVsJ3MgU1FMaXRlIGRh
dGFiYXNlIGFuZCBhIHBvcnRhYmxlIC5kdW1wIChTUUwgdGV4dCkKIyBmaWxlIHVzaW5nIHRoZSBi
dW5kbGVkIHgtdWkgYmluYXJ5LiBXaXRoIG5vIGFyZ3VtZW50cyBpdCBkdW1wcyB0aGUgaW5zdGFs
bGVkCiMgcGFuZWwgZGF0YWJhc2U7IGFuIG9wdGlvbmFsIHNlY29uZCBhcmd1bWVudCBvdmVycmlk
ZXMgdGhlIG91dHB1dCBwYXRoLgojICAgeC11aSBtaWdyYXRlREIgW2ZpbGUuZGJ8ZmlsZS5kdW1w
XSBbb3V0cHV0XQptaWdyYXRlX2RiKCkgewogICAgbG9jYWwgaW5wdXQ9IiQxIiBvdXRwdXQ9IiQy
IgogICAgbG9jYWwgZGVmYXVsdF9kYj0iL2V0Yy94LXVpL3gtdWkuZGIiCiAgICBsb2NhbCBiaW49
IiR7eHVpX2ZvbGRlcn0veC11aSIKCiAgICBbWyAteiAiJGlucHV0IiBdXSAmJiBpbnB1dD0iJGRl
ZmF1bHRfZGIiCgogICAgaWYgW1sgISAteCAiJGJpbiIgXV07IHRoZW4KICAgICAgICBMT0dFICJ4
LXVpIGJpbmFyeSBub3QgZm91bmQgYXQgJHtiaW59LiBJcyB0aGUgcGFuZWwgaW5zdGFsbGVkPyIK
ICAgICAgICByZXR1cm4gMQogICAgZmkKCiAgICBpZiAhICIkYmluIiBtaWdyYXRlLWRiIC1oIDI+
JjEgfCBncmVwIC1xIC0tICctZHVtcCc7IHRoZW4KICAgICAgICBMT0dFICJUaGlzIHgtdWkgYnVp
bGQgZG9lcyBub3Qgc3VwcG9ydCAuZGIgPC0+IC5kdW1wIGNvbnZlcnNpb24geWV0LiIKICAgICAg
ICBMT0dFICLor7flhYjljYfnuqfpnaLmnb/vvIh4LXVpIHVwZGF0Ze+8ieWIsOaUr+aMgSAnbWln
cmF0ZS1kYiAtLWR1bXAvLS1yZXN0b3JlJyDnmoTniYjmnKzjgIIiCiAgICAgICAgcmV0dXJuIDEK
ICAgIGZpCgogICAgaWYgW1sgISAtZiAiJGlucHV0IiBdXTsgdGhlbgogICAgICAgIExPR0UgIuaJ
vuS4jeWIsOi+k+WFpeaWh+S7tu+8miR7aW5wdXR9IgogICAgICAgIGVjaG8gLWUgIlVzYWdlOiAk
e2dyZWVufXgtdWkgbWlncmF0ZURCIFtmaWxlLmRifGZpbGUuZHVtcF0gW291dHB1dF0ke3BsYWlu
fSIKICAgICAgICByZXR1cm4gMQogICAgZmkKCiAgICBsb2NhbCBtb2RlCiAgICBjYXNlICIkaW5w
dXQiIGluCiAgICAgICAgKi5kYiB8ICouc3FsaXRlIHwgKi5zcWxpdGUzKQogICAgICAgICAgICBt
b2RlPSJkdW1wIgogICAgICAgICAgICA7OwogICAgICAgICouZHVtcCB8ICouc3FsKQogICAgICAg
ICAgICBtb2RlPSJyZXN0b3JlIgogICAgICAgICAgICA7OwogICAgICAgICopCiAgICAgICAgICAg
IGlmIGhlYWQgLWMgMTYgIiRpbnB1dCIgfCBncmVwIC1xICJTUUxpdGUgZm9ybWF0IDMiOyB0aGVu
CiAgICAgICAgICAgICAgICBtb2RlPSJkdW1wIgogICAgICAgICAgICBlbHNlCiAgICAgICAgICAg
ICAgICBtb2RlPSJyZXN0b3JlIgogICAgICAgICAgICBmaQogICAgICAgICAgICA7OwogICAgZXNh
YwoKICAgIGlmIFtbICIkbW9kZSIgPT0gImR1bXAiIF1dOyB0aGVuCiAgICAgICAgW1sgLXogIiRv
dXRwdXQiIF1dICYmIG91dHB1dD0iJHtpbnB1dCUuKn0uZHVtcCIKICAgICAgICBpZiBbWyAtZiAi
JG91dHB1dCIgXV07IHRoZW4KICAgICAgICAgICAgY29uZmlybSAi6L6T5Ye65paH5Lu2ICR7b3V0
cHV0fSDlt7LlrZjlnKjvvIzlsIbooqvopobnm5bjgILmmK/lkKbnu6fnu63vvJ8iICJuIiB8fCBy
ZXR1cm4gMAogICAgICAgIGZpCiAgICAgICAgTE9HSSAi5q2j5Zyo5oqKIFNRTGl0ZSDmlbDmja7l
upPlr7zlh7rkuLogU1FMIOaWh+acrO+8miIKICAgICAgICBlY2hvIC1lICIgICR7Z3JlZW59JHtp
bnB1dH0ke3BsYWlufSAtPiAke2dyZWVufSR7b3V0cHV0fSR7cGxhaW59IgogICAgICAgIGlmICIk
YmluIiBtaWdyYXRlLWRiIC0tc3JjICIkaW5wdXQiIC0tZHVtcCAiJG91dHB1dCI7IHRoZW4KICAg
ICAgICAgICAgTE9HSSAiRG9uZS4gV3JvdGUgJHtvdXRwdXR9LiIKICAgICAgICBlbHNlCiAgICAg
ICAgICAgIExPR0UgIuWvvOWHuuWksei0peOAgiIKICAgICAgICAgICAgcmV0dXJuIDEKICAgICAg
ICBmaQogICAgZWxzZQogICAgICAgIFtbIC16ICIkb3V0cHV0IiBdXSAmJiBvdXRwdXQ9IiR7aW5w
dXQlLip9LmRiIgogICAgICAgIGlmIFtbICIkb3V0cHV0IiA9PSAiJGRlZmF1bHRfZGIiIF1dICYm
IGNoZWNrX3N0YXR1cyA+IC9kZXYvbnVsbCAyPiYxOyB0aGVuCiAgICAgICAgICAgIExPR0UgIngt
dWkg5q2j5Zyo6L+Q6KGM77yM5LiN6IO95oGi5aSN5Yiw5q2j5Zyo5L2/55So55qE5pWw5o2u5bqT
77yIJHtkZWZhdWx0X2Rife+8ieOAgiIKICAgICAgICAgICAgTE9HRSAi6K+35YWI5YGc5q2i6Z2i
5p2/77yIeC11aSBzdG9w77yJ77yM5oiW5o2i5LiA5Liq6L6T5Ye66Lev5b6E44CCIgogICAgICAg
ICAgICByZXR1cm4gMQogICAgICAgIGZpCiAgICAgICAgaWYgW1sgLWYgIiRvdXRwdXQiIF1dOyB0
aGVuCiAgICAgICAgICAgIGNvbmZpcm0gIui+k+WHuuaWh+S7tiAke291dHB1dH0g5bey5a2Y5Zyo
77yM5bCG6KKr6KaG55uW44CC5piv5ZCm57un57ut77yfIiAibiIgfHwgcmV0dXJuIDAKICAgICAg
ICAgICAgcm0gLWYgIiRvdXRwdXQiCiAgICAgICAgZmkKICAgICAgICBMT0dJICLmraPlnKjnlKgg
U1FMIOaWh+acrOmHjeW7uiBTUUxpdGUg5pWw5o2u5bqT77yaIgogICAgICAgIGVjaG8gLWUgIiAg
JHtncmVlbn0ke2lucHV0fSR7cGxhaW59IC0+ICR7Z3JlZW59JHtvdXRwdXR9JHtwbGFpbn0iCiAg
ICAgICAgaWYgIiRiaW4iIG1pZ3JhdGUtZGIgLS1yZXN0b3JlICIkaW5wdXQiIC0tb3V0ICIkb3V0
cHV0IjsgdGhlbgogICAgICAgICAgICBMT0dJICJEb25lLiBDcmVhdGVkICR7b3V0cHV0fS4iCiAg
ICAgICAgZWxzZQogICAgICAgICAgICBMT0dFICLmgaLlpI3lpLHotKXjgIIiCiAgICAgICAgICAg
IHJtIC1mICIkb3V0cHV0IgogICAgICAgICAgICByZXR1cm4gMQogICAgICAgIGZpCiAgICBmaQp9
CgojIEludGVyYWN0aXZlIHdyYXBwZXIgYXJvdW5kIG1pZ3JhdGVfZGIgZm9yIHRoZSBtZW51OiBw
cm9tcHRzIGZvciB0aGUgcGF0aHMgYW5kCiMgbGV0cyBtaWdyYXRlX2RiIGF1dG8tZGV0ZWN0IHRo
ZSBkaXJlY3Rpb24uCm1pZ3JhdGVfZGJfcHJvbXB0KCkgewogICAgbG9jYWwgZGVmYXVsdF9kYj0i
L2V0Yy94LXVpL3gtdWkuZGIiCiAgICBsb2NhbCBpbnB1dCBvdXRwdXQKICAgIGVjaG8gLWUgIuWc
qCBTUUxpdGUgJHtncmVlbn0uZGIke3BsYWlufSDlkozpgJrnlKjnmoQgJHtncmVlbn0uZHVtcCR7
cGxhaW59IO+8iOiHquWKqOWIpOaWrei9rOaNouaWueWQke+8ieOAgiIKICAgIHJlYWQgLXJwICLo
vpPlhaXmlofku7YgWyR7ZGVmYXVsdF9kYn1d77yaIiBpbnB1dAogICAgaW5wdXQ9IiR7aW5wdXQ6
LSRkZWZhdWx0X2RifSIKICAgIHJlYWQgLXJwICLovpPlh7rmlofku7bvvIjnm7TmjqXlm57ovaYg
PSDoh6rliqjlkb3lkI3vvIzmlL7lnKjovpPlhaXmlofku7bml4HovrnvvInvvJoiIG91dHB1dAog
ICAgbWlncmF0ZV9kYiAiJGlucHV0IiAiJG91dHB1dCIKfQoKc2hvd191c2FnZSgpIHsKICAgIGVj
aG8gLWUgIuKUjOKUgOKUgOKUgOKUgOKUgOKUgOKUgOKUgOKUgOKUgOKUgOKUgOKUgOKUgOKUgOKU
gOKUgOKUgOKUgOKUgOKUgOKUgOKUgOKUgOKUgOKUgOKUgOKUgOKUgOKUgOKUgOKUgOKUgOKUgOKU
gOKUgOKUgOKUgOKUgOKUgOKUgOKUgOKUgOKUgOKUgOKUgOKUgOKUgOKUgOKUgOKUgOKUgOKUgOKU
gOKUgOKUgOKUgOKUgOKUgOKUgOKUgOKUgOKUgOKUgOKUkArilIIgICR7Ymx1ZX14LXVpIOWRveS7
pOeUqOazle+8miR7cGxhaW59ICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgICAg
ICAgICAgICDilIIK4pSCICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgICAg
ICAgICAgICAgICAgICAgICAgICAgIOKUggrilIIgICR7Ymx1ZX14LXVpJHtwbGFpbn0gICAgICAg
ICAgICAgICAgICAgICAtIOaJk+W8gOeuoeeQhuiPnOWNlSAgICAgICAgICAgICAgICAgICAgICAg
4pSCCuKUgiAgJHtibHVlfXgtdWkgc3RhcnQke3BsYWlufSAgICAgICAgICAgICAgIC0g5ZCv5Yqo
ICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgIOKUggrilIIgICR7Ymx1ZX14LXVpIHN0b3Ak
e3BsYWlufSAgICAgICAgICAgICAgICAtIOWBnOatoiAgICAgICAgICAgICAgICAgICAgICAgICAg
ICAgICDilIIK4pSCICAke2JsdWV9eC11aSByZXN0YXJ0JHtwbGFpbn0gICAgICAgICAgICAgLSDp
h43lkK8gICAgICAgICAgICAgICAgICAgICAgICAgICAgICAg4pSCCuKUgiAgJHtibHVlfXgtdWkg
cmVzdGFydC14cmF5JHtwbGFpbn0gICAgICAgIC0g6YeN5ZCvIFhyYXkgICAgICAgICAgICAgICAg
ICAgICAgICAgIOKUggrilIIgICR7Ymx1ZX14LXVpIHN0YXR1cyR7cGxhaW59ICAgICAgICAgICAg
ICAtIOafpeeci+eKtuaAgSAgICAgICAgICAgICAgICAgICAgICAgICAgIOKUggrilIIgICR7Ymx1
ZX14LXVpIHNldHRpbmdzJHtwbGFpbn0gICAgICAgICAgICAtIOafpeeci+W9k+WJjeiuvue9riAg
ICAgICAgICAgICAgICAgICAgICAg4pSCCuKUgiAgJHtibHVlfXgtdWkgZW5hYmxlJHtwbGFpbn0g
ICAgICAgICAgICAgIC0g5byA5ZCv5byA5py66Ieq5ZCvICAgICAgICAgICAgICAgICAgICAgICDi
lIIK4pSCICAke2JsdWV9eC11aSBkaXNhYmxlJHtwbGFpbn0gICAgICAgICAgICAgLSDlhbPpl63l
vIDmnLroh6rlkK8gICAgICAgICAgICAgICAgICAgICAgIOKUggrilIIgICR7Ymx1ZX14LXVpIGxv
ZyR7cGxhaW59ICAgICAgICAgICAgICAgICAtIOafpeeci+aXpeW/lyAgICAgICAgICAgICAgICAg
ICAgICAgICAgIOKUggrilIIgICR7Ymx1ZX14LXVpIGJhbmxvZyR7cGxhaW59ICAgICAgICAgICAg
ICAtIOafpeeciyBGYWlsMmJhbiDlsIHnpoHml6Xlv5cgICAgICAgICAgICAg4pSCCuKUgiAgJHti
bHVlfXgtdWkgdXBkYXRlJHtwbGFpbn0gICAgICAgICAgICAgIC0g5Y2H57qn77yIeC11aS1raXQg
5aKe5by654mI77yJICAgICAgICAgICAg4pSCCuKUgiAgJHtibHVlfXgtdWkgdXBkYXRlLWRldiR7
cGxhaW59ICAgICAgICAgIC0g5o2i5oiQ5a6Y5pa55byA5Y+R54mI77yI5Lii5aSx5aKe5by65Yqf
6IO977yJICAgICDilIIK4pSCICAke2JsdWV9eC11aSB1cGRhdGUtYWxsLWdlb2ZpbGVzJHtwbGFp
bn0gLSDmm7TmlrDlhajpg6ggR2VvIOaWh+S7tiAgICAgICAgICAgICAgICAgIOKUggrilIIgICR7
Ymx1ZX14LXVpIG1pZ3JhdGVEQiBb5paH5Lu2XSR7cGxhaW59ICAgIC0g6L2s5o2iIC5kYiA8LT4g
LmR1bXDvvIhTUUxpdGXvvIkgICAgICAg4pSCCuKUgiAgJHtibHVlfXgtdWkgcGdjbGllbnQgW+eJ
iOacrF0ke3BsYWlufSAgICAgLSDljYfnuqcgcGdfZHVtcC9wZ19yZXN0b3JlICAgICAgICAgICAg
4pSCCuKUgiAgJHtibHVlfXgtdWkgbGVnYWN5JHtwbGFpbn0gICAgICAgICAgICAgIC0g5o2i5oiQ
5a6Y5pa55pen54mI5pys77yI5Lii5aSx5aKe5by65Yqf6IO977yJICAgICDilIIK4pSCICAke2Js
dWV9eC11aSBpbnN0YWxsJHtwbGFpbn0gICAgICAgICAgICAgLSDlronoo4UgICAgICAgICAgICAg
ICAgICAgICAgICAgICAgICAg4pSCCuKUgiAgJHtibHVlfXgtdWkgdW5pbnN0YWxsJHtwbGFpbn0g
ICAgICAgICAgIC0g5Y246L29ICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgIOKUggrilJTi
lIDilIDilIDilIDilIDilIDilIDilIDilIDilIDilIDilIDilIDilIDilIDilIDilIDilIDilIDi
lIDilIDilIDilIDilIDilIDilIDilIDilIDilIDilIDilIDilIDilIDilIDilIDilIDilIDilIDi
lIDilIDilIDilIDilIDilIDilIDilIDilIDilIDilIDilIDilIDilIDilIDilIDilIDilIDilIDi
lIDilIDilIDilIDilIDilIDilIDilJgiCn0KCmtpdF91cGdyYWRlKCkgewogICAgY29uZmlybSAi
5Y2H57qn5Yiw5pyA5paw55qEIHgtdWkta2l0IOWinuW8uueJiO+8iOaVsOaNruOAgeerr+WPo+OA
gei0puWPt+mDveS4jeWPmO+8ie+8nyIgInkiIHx8IHsgW1sgJCMgPT0gMCBdXSAmJiBiZWZvcmVf
c2hvd19tZW51OyByZXR1cm4gMDsgfQogICAgYmFzaCA8KGN1cmwgLWZzU0wgaHR0cHM6Ly9yYXcu
Z2l0aHVidXNlcmNvbnRlbnQuY29tL3doYXRrZW4vM3gtdWkveC11aS1raXQveC11aS1raXQuc2gp
IHVwZ3JhZGUKICAgIFtbICQjID09IDAgXV0gJiYgYmVmb3JlX3Nob3dfbWVudQp9CgpraXRfdXBk
YXRlX21lbnUoKSB7CiAgICBiYXNoIDwoY3VybCAtZnNTTCBodHRwczovL3Jhdy5naXRodWJ1c2Vy
Y29udGVudC5jb20vd2hhdGtlbi8zeC11aS94LXVpLWtpdC94LXVpLWtpdC5zaCkgbWVudSAmJiBl
Y2hvIC1lICIke2dyZWVufeiPnOWNleW3suabtOaWsO+8jOmHjeaWsOi+k+WFpSB4LXVpIOWNs+WP
r+S9v+eUqOaWsOiPnOWNleOAgiR7cGxhaW59IgogICAgW1sgJCMgPT0gMCBdXSAmJiBiZWZvcmVf
c2hvd19tZW51Cn0KCmtpdF93YXJuX29mZmljaWFsKCkgewogICAgZWNobyAtZSAiJHtyZWR95rOo
5oSP77ya5a6Y5pa554mI5pys5rKh5pyJ5LiA6ZSu5Lit6L2s44CB5Y2P6K6u5qih5p2/44CB5Z+f
5ZCN6K+B5Lmm562J5aKe5by65Yqf6IO977yM5o2i6L+H5Y676L+Z5Lqb5Yqf6IO95Lya5raI5aSx
44CCJHtwbGFpbn0iCiAgICBlY2hvIC1lICIke3llbGxvd33mg7PmjaLlm57lop7lvLrniYjvvIzo
v5DooYzvvJp4LXVpIHVwZGF0ZSR7cGxhaW59IgogICAgY29uZmlybSAi5LuN54S26KaB57un57ut
5ZCX77yfIiAibiIKfQoKc2hvd19tZW51KCkgewogICAgZWNobyAtZSAiCuKVlOKUgOKUgOKUgOKU
gOKUgOKUgOKUgOKUgOKUgOKUgOKUgOKUgOKUgOKUgOKUgOKUgOKUgOKUgOKUgOKUgOKUgOKUgOKU
gOKUgOKUgOKUgOKUgOKUgOKUgOKUgOKUgOKUgOKUgOKUgOKUgOKUgOKUgOKUgOKUgOKUgOKUgOKU
gOKUgOKUgOKUgOKUgOKUgOKUgOKUgOKUgOKVlwrilIIgICR7Z3JlZW59R09EVUNLIMK3IDNYLVVJ
IOmdouadv+euoeeQhuiEmuacrO+8iOS4reaWh+eJiO+8iSR7cGxhaW59ICAgICAgICAgICDilIIK
4pSCICAke2dyZWVufTAuJHtwbGFpbn0g6YCA5Ye66ISa5pysICAgICAgICAgICAgICAgICAgICAg
ICAgICAgICAgICAgICAgIOKUggrilILilIDilIDilIDilIDilIDilIDilIDilIDilIDilIDilIDi
lIDilIDilIDilIDilIDilIDilIDilIDilIDilIDilIDilIDilIDilIDilIDilIDilIDilIDilIDi
lIDilIDilIDilIDilIDilIDilIDilIDilIDilIDilIDilIDilIDilIDilIDilIDilIDilIDilIDi
lIDilIIK4pSCICAke2dyZWVufTEuJHtwbGFpbn0g5a6J6KOF6Z2i5p2/ICAgICAgICAgICAgICAg
ICAgICAgICAgICAgICAgICAgICAgIOKUggrilIIgICR7Z3JlZW59Mi4ke3BsYWlufSDljYfnuqfp
naLmnb/vvIh4LXVpLWtpdCDlop7lvLrniYjvvIzkv53nlZnmlbDmja7vvIkgICAgICAgIOKUggri
lIIgICR7Z3JlZW59My4ke3BsYWlufSDmjaLmiJDlrpjmlrnlvIDlj5HniYjvvIgke3JlZH3kvJrk
uKLlpLHlop7lvLrlip/og70ke3BsYWlufe+8iSAgICAgICAgICAgICDilIIK4pSCICAke2dyZWVu
fTQuJHtwbGFpbn0g5pu05paw5pys6I+c5Y2V77yI5Lit5paH54mI77yJICAgICAgICAgICAgICAg
ICAgICAgICAgIOKUggrilIIgICR7Z3JlZW59NS4ke3BsYWlufSDmjaLmiJDlrpjmlrnml6fniYjm
nKzvvIgke3JlZH3kvJrkuKLlpLHlop7lvLrlip/og70ke3BsYWlufe+8iSAgICAgICAgICAgICDi
lIIK4pSCICAke2dyZWVufTYuJHtwbGFpbn0g5Y246L296Z2i5p2/ICAgICAgICAgICAgICAgICAg
ICAgICAgICAgICAgICAgICAgIOKUggrilILilIDilIDilIDilIDilIDilIDilIDilIDilIDilIDi
lIDilIDilIDilIDilIDilIDilIDilIDilIDilIDilIDilIDilIDilIDilIDilIDilIDilIDilIDi
lIDilIDilIDilIDilIDilIDilIDilIDilIDilIDilIDilIDilIDilIDilIDilIDilIDilIDilIDi
lIDilIDilIIK4pSCICAke2dyZWVufTcuJHtwbGFpbn0g6YeN572u55So5oi35ZCN5ZKM5a+G56CB
ICAgICAgICAgICAgICAgICAgICAgICAgICAgICDilIIK4pSCICAke2dyZWVufTguJHtwbGFpbn0g
6YeN572u6Z2i5p2/6K6/6Zeu6Lev5b6EICAgICAgICAgICAgICAgICAgICAgICAgICAgICDilIIK
4pSCICAke2dyZWVufTkuJHtwbGFpbn0g6YeN572u6Z2i5p2/6K6+572uICAgICAgICAgICAgICAg
ICAgICAgICAgICAgICAgICAg4pSCCuKUgiAgJHtncmVlbn0xMC4ke3BsYWlufSDkv67mlLnpnaLm
nb/nq6/lj6MgICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgIOKUggrilIIgICR7Z3JlZW59
MTEuJHtwbGFpbn0g5p+l55yL5b2T5YmN6K6+572uICAgICAgICAgICAgICAgICAgICAgICAgICAg
ICAgICDilIIK4pSC4pSA4pSA4pSA4pSA4pSA4pSA4pSA4pSA4pSA4pSA4pSA4pSA4pSA4pSA4pSA
4pSA4pSA4pSA4pSA4pSA4pSA4pSA4pSA4pSA4pSA4pSA4pSA4pSA4pSA4pSA4pSA4pSA4pSA4pSA
4pSA4pSA4pSA4pSA4pSA4pSA4pSA4pSA4pSA4pSA4pSA4pSA4pSA4pSA4pSA4pSA4pSCCuKUgiAg
JHtncmVlbn0xMi4ke3BsYWlufSDlkK/liqggICAgICAgICAgICAgICAgICAgICAgICAgICAgICAg
ICAgICAgICAg4pSCCuKUgiAgJHtncmVlbn0xMy4ke3BsYWlufSDlgZzmraIgICAgICAgICAgICAg
ICAgICAgICAgICAgICAgICAgICAgICAgICAg4pSCCuKUgiAgJHtncmVlbn0xNC4ke3BsYWlufSDp
h43lkK8gICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgICAg4pSCCuKUgiAgJHtn
cmVlbn0xNS4ke3BsYWlufSDph43lkK8gWHJheSAgICAgICAgICAgICAgICAgICAgICAgICAgICAg
ICAgICAg4pSCCuKUgiAgJHtncmVlbn0xNi4ke3BsYWlufSDmn6XnnIvnirbmgIEgICAgICAgICAg
ICAgICAgICAgICAgICAgICAgICAgICAgICDilIIK4pSCICAke2dyZWVufTE3LiR7cGxhaW59IOaX
peW/l+euoeeQhiAgICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgIOKUggrilILilIDi
lIDilIDilIDilIDilIDilIDilIDilIDilIDilIDilIDilIDilIDilIDilIDilIDilIDilIDilIDi
lIDilIDilIDilIDilIDilIDilIDilIDilIDilIDilIDilIDilIDilIDilIDilIDilIDilIDilIDi
lIDilIDilIDilIDilIDilIDilIDilIDilIDilIDilIDilIIK4pSCICAke2dyZWVufTE4LiR7cGxh
aW59IOW8gOWQr+W8gOacuuiHquWQryAgICAgICAgICAgICAgICAgICAgICAgICAgICAgICAg4pSC
CuKUgiAgJHtncmVlbn0xOS4ke3BsYWlufSDlhbPpl63lvIDmnLroh6rlkK8gICAgICAgICAgICAg
ICAgICAgICAgICAgICAgICAgIOKUggrilILilIDilIDilIDilIDilIDilIDilIDilIDilIDilIDi
lIDilIDilIDilIDilIDilIDilIDilIDilIDilIDilIDilIDilIDilIDilIDilIDilIDilIDilIDi
lIDilIDilIDilIDilIDilIDilIDilIDilIDilIDilIDilIDilIDilIDilIDilIDilIDilIDilIDi
lIDilIDilIIK4pSCICAke2dyZWVufTIwLiR7cGxhaW59IFNTTCDor4HkuabnrqHnkIYgICAgICAg
ICAgICAgICAgICAgICAgICAgICAgICAgIOKUggrilIIgICR7Z3JlZW59MjEuJHtwbGFpbn0gQ2xv
dWRmbGFyZSBTU0wg6K+B5LmmICAgICAgICAgICAgICAgICAgICAgICAgIOKUggrilIIgICR7Z3Jl
ZW59MjIuJHtwbGFpbn0gSVAg6ZmQ5Yi2566h55CG77yIRmFpbDJiYW7vvIkgICAgICAgICAgICAg
ICAgICAgICDilIIK4pSCICAke2dyZWVufTIzLiR7cGxhaW59IOmYsueBq+WimeeuoeeQhiAgICAg
ICAgICAgICAgICAgICAgICAgICAgICAgICAgICDilIIK4pSCICAke2dyZWVufTI0LiR7cGxhaW59
IFNTSCDnq6/lj6Povazlj5HnrqHnkIYgICAgICAgICAgICAgICAgICAgICAgICAgICAg4pSCCuKU
giAgJHtncmVlbn0yNS4ke3BsYWlufSBQb3N0Z3JlU1FMIOaVsOaNruW6k+euoeeQhiAgICAgICAg
ICAgICAgICAgICAgICAg4pSCCuKUguKUgOKUgOKUgOKUgOKUgOKUgOKUgOKUgOKUgOKUgOKUgOKU
gOKUgOKUgOKUgOKUgOKUgOKUgOKUgOKUgOKUgOKUgOKUgOKUgOKUgOKUgOKUgOKUgOKUgOKUgOKU
gOKUgOKUgOKUgOKUgOKUgOKUgOKUgOKUgOKUgOKUgOKUgOKUgOKUgOKUgOKUgOKUgOKUgOKUgOKU
gOKUggrilIIgICR7Z3JlZW59MjYuJHtwbGFpbn0gQkJSIOWKoOmAnyAgICAgICAgICAgICAgICAg
ICAgICAgICAgICAgICAgICAgIOKUggrilIIgICR7Z3JlZW59MjcuJHtwbGFpbn0g5pu05pawIEdl
byDop4TliJnmlofku7YgICAgICAgICAgICAgICAgICAgICAgICAgICDilIIK4pSCICAke2dyZWVu
fTI4LiR7cGxhaW59IOe9kemAn+a1i+ivle+8iFNwZWVkdGVzdO+8iSAgICAgICAgICAgICAgICAg
ICAgICAg4pSCCuKVmuKUgOKUgOKUgOKUgOKUgOKUgOKUgOKUgOKUgOKUgOKUgOKUgOKUgOKUgOKU
gOKUgOKUgOKUgOKUgOKUgOKUgOKUgOKUgOKUgOKUgOKUgOKUgOKUgOKUgOKUgOKUgOKUgOKUgOKU
gOKUgOKUgOKUgOKUgOKUgOKUgOKUgOKUgOKUgOKUgOKUgOKUgOKUgOKUgOKUgOKUgOKVnQoiCiAg
ICBzaG93X3N0YXR1cwogICAgZWNobyAmJiByZWFkIC1ycCAi6K+36L6T5YWl6YCJ6aG5IFswLTI4
Xe+8miIgbnVtCgogICAgY2FzZSAiJHtudW19IiBpbgogICAgICAgIDApCiAgICAgICAgICAgIGV4
aXQgMAogICAgICAgICAgICA7OwogICAgICAgIDEpCiAgICAgICAgICAgIGNoZWNrX3VuaW5zdGFs
bCAmJiBpbnN0YWxsCiAgICAgICAgICAgIDs7CiAgICAgICAgMikKICAgICAgICAgICAgY2hlY2tf
aW5zdGFsbCAmJiBraXRfdXBncmFkZQogICAgICAgICAgICA7OwogICAgICAgIDMpCiAgICAgICAg
ICAgIGNoZWNrX2luc3RhbGwgJiYga2l0X3dhcm5fb2ZmaWNpYWwgJiYgdXBkYXRlX2RldgogICAg
ICAgICAgICA7OwogICAgICAgIDQpCiAgICAgICAgICAgIGNoZWNrX2luc3RhbGwgJiYga2l0X3Vw
ZGF0ZV9tZW51CiAgICAgICAgICAgIDs7CiAgICAgICAgNSkKICAgICAgICAgICAgY2hlY2tfaW5z
dGFsbCAmJiBraXRfd2Fybl9vZmZpY2lhbCAmJiBsZWdhY3lfdmVyc2lvbgogICAgICAgICAgICA7
OwogICAgICAgIDYpCiAgICAgICAgICAgIGNoZWNrX2luc3RhbGwgJiYgdW5pbnN0YWxsCiAgICAg
ICAgICAgIDs7CiAgICAgICAgNykKICAgICAgICAgICAgY2hlY2tfaW5zdGFsbCAmJiByZXNldF91
c2VyCiAgICAgICAgICAgIDs7CiAgICAgICAgOCkKICAgICAgICAgICAgY2hlY2tfaW5zdGFsbCAm
JiByZXNldF93ZWJiYXNlcGF0aAogICAgICAgICAgICA7OwogICAgICAgIDkpCiAgICAgICAgICAg
IGNoZWNrX2luc3RhbGwgJiYgcmVzZXRfY29uZmlnCiAgICAgICAgICAgIDs7CiAgICAgICAgMTAp
CiAgICAgICAgICAgIGNoZWNrX2luc3RhbGwgJiYgc2V0X3BvcnQKICAgICAgICAgICAgOzsKICAg
ICAgICAxMSkKICAgICAgICAgICAgY2hlY2tfaW5zdGFsbCAmJiBjaGVja19jb25maWcKICAgICAg
ICAgICAgOzsKICAgICAgICAxMikKICAgICAgICAgICAgY2hlY2tfaW5zdGFsbCAmJiBzdGFydAog
ICAgICAgICAgICA7OwogICAgICAgIDEzKQogICAgICAgICAgICBjaGVja19pbnN0YWxsICYmIHN0
b3AKICAgICAgICAgICAgOzsKICAgICAgICAxNCkKICAgICAgICAgICAgY2hlY2tfaW5zdGFsbCAm
JiByZXN0YXJ0CiAgICAgICAgICAgIDs7CiAgICAgICAgMTUpCiAgICAgICAgICAgIGNoZWNrX2lu
c3RhbGwgJiYgcmVzdGFydF94cmF5CiAgICAgICAgICAgIDs7CiAgICAgICAgMTYpCiAgICAgICAg
ICAgIGNoZWNrX2luc3RhbGwgJiYgc3RhdHVzCiAgICAgICAgICAgIDs7CiAgICAgICAgMTcpCiAg
ICAgICAgICAgIGNoZWNrX2luc3RhbGwgJiYgc2hvd19sb2cKICAgICAgICAgICAgOzsKICAgICAg
ICAxOCkKICAgICAgICAgICAgY2hlY2tfaW5zdGFsbCAmJiBlbmFibGUKICAgICAgICAgICAgOzsK
ICAgICAgICAxOSkKICAgICAgICAgICAgY2hlY2tfaW5zdGFsbCAmJiBkaXNhYmxlCiAgICAgICAg
ICAgIDs7CiAgICAgICAgMjApCiAgICAgICAgICAgIHNzbF9jZXJ0X2lzc3VlX21haW4KICAgICAg
ICAgICAgOzsKICAgICAgICAyMSkKICAgICAgICAgICAgc3NsX2NlcnRfaXNzdWVfQ0YKICAgICAg
ICAgICAgOzsKICAgICAgICAyMikKICAgICAgICAgICAgaXBsaW1pdF9tYWluCiAgICAgICAgICAg
IDs7CiAgICAgICAgMjMpCiAgICAgICAgICAgIGZpcmV3YWxsX21lbnUKICAgICAgICAgICAgOzsK
ICAgICAgICAyNCkKICAgICAgICAgICAgU1NIX3BvcnRfZm9yd2FyZGluZwogICAgICAgICAgICA7
OwogICAgICAgIDI1KQogICAgICAgICAgICBwb3N0Z3Jlc3FsX21lbnUKICAgICAgICAgICAgOzsK
ICAgICAgICAyNikKICAgICAgICAgICAgYmJyX21lbnUKICAgICAgICAgICAgOzsKICAgICAgICAy
NykKICAgICAgICAgICAgdXBkYXRlX2dlbwogICAgICAgICAgICA7OwogICAgICAgIDI4KQogICAg
ICAgICAgICBydW5fc3BlZWR0ZXN0CiAgICAgICAgICAgIDs7CiAgICAgICAgKikKICAgICAgICAg
ICAgTE9HRSAi6K+36L6T5YWl5q2j56Gu55qE5pWw5a2XIFswLTI4XSIKICAgICAgICAgICAgOzsK
ICAgIGVzYWMKfQoKaWYgW1sgJCMgLWd0IDAgXV07IHRoZW4KICAgIGNhc2UgJDEgaW4KICAgICAg
ICAic3RhcnQiKQogICAgICAgICAgICBjaGVja19pbnN0YWxsIDAgJiYgc3RhcnQgMAogICAgICAg
ICAgICA7OwogICAgICAgICJzdG9wIikKICAgICAgICAgICAgY2hlY2tfaW5zdGFsbCAwICYmIHN0
b3AgMAogICAgICAgICAgICA7OwogICAgICAgICJyZXN0YXJ0IikKICAgICAgICAgICAgY2hlY2tf
aW5zdGFsbCAwICYmIHJlc3RhcnQgMAogICAgICAgICAgICA7OwogICAgICAgICJyZXN0YXJ0LXhy
YXkiKQogICAgICAgICAgICBjaGVja19pbnN0YWxsIDAgJiYgcmVzdGFydF94cmF5IDAKICAgICAg
ICAgICAgOzsKICAgICAgICAic3RhdHVzIikKICAgICAgICAgICAgY2hlY2tfaW5zdGFsbCAwICYm
IHN0YXR1cyAwCiAgICAgICAgICAgIDs7CiAgICAgICAgInNldHRpbmdzIikKICAgICAgICAgICAg
Y2hlY2tfaW5zdGFsbCAwICYmIGNoZWNrX2NvbmZpZyAwCiAgICAgICAgICAgIDs7CiAgICAgICAg
ImVuYWJsZSIpCiAgICAgICAgICAgIGNoZWNrX2luc3RhbGwgMCAmJiBlbmFibGUgMAogICAgICAg
ICAgICA7OwogICAgICAgICJkaXNhYmxlIikKICAgICAgICAgICAgY2hlY2tfaW5zdGFsbCAwICYm
IGRpc2FibGUgMAogICAgICAgICAgICA7OwogICAgICAgICJsb2ciKQogICAgICAgICAgICBjaGVj
a19pbnN0YWxsIDAgJiYgc2hvd19sb2cgMAogICAgICAgICAgICA7OwogICAgICAgICJiYW5sb2ci
KQogICAgICAgICAgICBjaGVja19pbnN0YWxsIDAgJiYgc2hvd19iYW5sb2cgMAogICAgICAgICAg
ICA7OwogICAgICAgICJzZXR1cC1mYWlsMmJhbiIpCiAgICAgICAgICAgIHNldHVwX2ZhaWwyYmFu
X2lwbGltaXQKICAgICAgICAgICAgOzsKICAgICAgICAidXBkYXRlIikKICAgICAgICAgICAgY2hl
Y2tfaW5zdGFsbCAwICYmIGtpdF91cGdyYWRlIDAKICAgICAgICAgICAgOzsKICAgICAgICAidXBk
YXRlLWRldiIpCiAgICAgICAgICAgIGNoZWNrX2luc3RhbGwgMCAmJiB1cGRhdGVfZGV2IDAKICAg
ICAgICAgICAgOzsKICAgICAgICAibGVnYWN5IikKICAgICAgICAgICAgY2hlY2tfaW5zdGFsbCAw
ICYmIGxlZ2FjeV92ZXJzaW9uIDAKICAgICAgICAgICAgOzsKICAgICAgICAiaW5zdGFsbCIpCiAg
ICAgICAgICAgIGNoZWNrX3VuaW5zdGFsbCAwICYmIGluc3RhbGwgMAogICAgICAgICAgICA7Owog
ICAgICAgICJ1bmluc3RhbGwiKQogICAgICAgICAgICBjaGVja19pbnN0YWxsIDAgJiYgdW5pbnN0
YWxsIDAKICAgICAgICAgICAgOzsKICAgICAgICAidXBkYXRlLWFsbC1nZW9maWxlcyIpCiAgICAg
ICAgICAgIGdlb191cGRhdGVkPTAKICAgICAgICAgICAgaWYgY2hlY2tfaW5zdGFsbCAwICYmIHVw
ZGF0ZV9hbGxfZ2VvZmlsZXMgMDsgdGhlbgogICAgICAgICAgICAgICAgW1sgJGdlb191cGRhdGVk
IC1lcSAwIF1dIHx8IHJlc3RhcnQgMAogICAgICAgICAgICBmaQogICAgICAgICAgICA7OwogICAg
ICAgICJtaWdyYXRlREIiKQogICAgICAgICAgICBtaWdyYXRlX2RiICIkMiIgIiQzIgogICAgICAg
ICAgICA7OwogICAgICAgICJwZ2NsaWVudCIpCiAgICAgICAgICAgIHBnX3VwZ3JhZGVfY2xpZW50
ICIkMiIKICAgICAgICAgICAgOzsKICAgICAgICAqKSBzaG93X3VzYWdlIDs7CiAgICBlc2FjCmVs
c2UKICAgIHNob3dfbWVudQpmaQo=
MENU_EOF
  if ! bash -n "$tmp" 2>/dev/null; then
    yellow "    中文菜单文件损坏，保留原来的菜单"
    rm -f "$tmp"; return 0
  fi
  install -m 755 "$tmp" /usr/bin/x-ui
  [ -d "$XUI_DIR" ] && install -m 755 "$tmp" "$XUI_DIR/x-ui.sh"
  rm -f "$tmp"
  green "    已安装中文管理菜单：在服务器上输入 x-ui 即可打开"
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
  green "==> 2/3 替换程序（数据库、端口、账号、节点都不动），开启 BBR，安装中文菜单"
  enable_bbr
  install_menu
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

  green "==> 3/5 换上带新功能的程序，开启 BBR，安装中文菜单"
  enable_bbr
  install_menu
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
  menu) install_menu ;;
  *)
    banner
    sed -n '2,18p' "$0" | sed 's/^# \{0,1\}//' 2>/dev/null || true
    ;;
esac
