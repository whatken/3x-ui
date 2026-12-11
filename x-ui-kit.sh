#!/usr/bin/env bash
# x-ui-kit —— 3x-ui v3.11.0（带一键中转 / 一键协议模板 / 自动放行防火墙）安装与迁移工具
#
#   bash x-ui-kit.sh install                     全新安装（随机端口/路径/账号密码，安装时会问域名）
#   bash x-ui-kit.sh install <备份文件.tar.gz>    重装系统后：安装并恢复备份（端口、账号、节点、证书全部原样）
#   bash x-ui-kit.sh install <x-ui.db>           用一个数据库文件恢复（缺的证书自动补，证书名称 = 节点 SNI）
#   加 --domain 域名 可直接指定证书域名、不再询问（不加且直接回车 = 不用域名，用 IP 访问）
#   加 --bin 文件 用指定的已编译程序（不加时自动用同目录的 x-ui-linux-amd64 / arm64，找不到才现场编译）
#   x-ui-kit upgrade     已装好的机器：只换成新版程序（数据、端口、账号都不变）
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
KIT_VER="2026.12.11"
KIT_DIR="$DB_DIR/kit"
BIN_CACHE="/root/.x-ui-kit-bin"
KIT_REPO="whatken/3x-ui"
KIT_BRANCH="x-ui-kit"
KIT_RAW="https://raw.githubusercontent.com/$KIT_REPO/$KIT_BRANCH/x-ui-kit.sh"
KIT_BIN_URL="https://raw.githubusercontent.com/$KIT_REPO/$KIT_BRANCH/bin"
PREBUILT_SHA_AMD64="8d49e89c62f30b1d7779f77803e6ad45b63c8bdcf207f5e6c62f6323dc8cfce2"
PREBUILT_SHA_ARM64="11d97deffc44bdc65586b3b1ccad240ef1e348b313b2e3728815db250d0662bb"
DOMAIN_SET=0
BIN_ARG=""
export KIT_DEFAULT_CN="$DEFAULT_CN" XUI_DB="$DB_FILE"

red() { echo -e "\033[31m$*\033[0m"; }
green() { echo -e "\033[32m$*\033[0m"; }
yellow() { echo -e "\033[33m$*\033[0m"; }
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
  write_helper
  panel_settings
  echo "管理地址: $(panel_scheme)://$(panel_host):${PANEL_PORT}/${PANEL_PATH}/"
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
ZGlmZiAtLWdpdCBhL2Zyb250ZW5kL3NyYy9saWIveHJheS9pbmJvdW5kLWxpbmsudHMgYi9mcm9u
dGVuZC9zcmMvbGliL3hyYXkvaW5ib3VuZC1saW5rLnRzCmluZGV4IGU1MGY0Y2YuLjIxOTA4NWMg
MTAwNjQ0Ci0tLSBhL2Zyb250ZW5kL3NyYy9saWIveHJheS9pbmJvdW5kLWxpbmsudHMKKysrIGIv
ZnJvbnRlbmQvc3JjL2xpYi94cmF5L2luYm91bmQtbGluay50cwpAQCAtOTg5LDcgKzk4OSwxMCBA
QCBleHBvcnQgZnVuY3Rpb24gZ2VuVHVpY0xpbmsoaW5wdXQ6IEdlblR1aWNMaW5rSW5wdXQpOiBz
dHJpbmcgewogICAgIChzZXJ2ZXIudWRwX3JlbGF5X21vZGUgYXMgc3RyaW5nKSB8fCAocmF3U2V0
dGluZ3MudWRwX3JlbGF5X21vZGUgYXMgc3RyaW5nKSB8fCAnbmF0aXZlJzsKICAgdXJsLnNlYXJj
aFBhcmFtcy5zZXQoJ3VkcF9yZWxheV9tb2RlJywgdWRwUmVsYXkpOwogCi0gIGNvbnN0IGFsbG93
SW5zZWN1cmUgPSBleHRlcm5hbFByb3h5Py5hbGxvd0luc2VjdXJlID8gJzEnIDogJzAnOworICAv
LyBTZWxmLXNpZ25lZCBjZXJ0cyBmcm9tIHRoZSBwcm90b2NvbCB0ZW1wbGF0ZXMgY2Fubm90IGJl
IHZlcmlmaWVkLCBhbmQgVFVJQworICAvLyBsaW5rcyBoYXZlIG5vIHBpbiBwYXJhbWV0ZXIsIHNv
IHRob3NlIGxpbmtzIG11c3Qgc2tpcCB2ZXJpZmljYXRpb24uCisgIGNvbnN0IHNlbGZTaWduZWQg
PSBTdHJpbmcoc2VydmVyLmNlcnRpZmljYXRlID8/ICcnKS5pbmNsdWRlcygnL2NlcnRzL3NlbGZz
aWduZWQtJyk7CisgIGNvbnN0IGFsbG93SW5zZWN1cmUgPSBleHRlcm5hbFByb3h5Py5hbGxvd0lu
c2VjdXJlIHx8IHNlbGZTaWduZWQgPyAnMScgOiAnMCc7CiAgIHVybC5zZWFyY2hQYXJhbXMuc2V0
KCdhbGxvd19pbnNlY3VyZScsIGFsbG93SW5zZWN1cmUpOwogCiAgIGlmIChyZW1hcmspIHsKZGlm
ZiAtLWdpdCBhL2Zyb250ZW5kL3NyYy9wYWdlcy9pbmJvdW5kcy9JbmJvdW5kVGVtcGxhdGVNb2Rh
bC50c3ggYi9mcm9udGVuZC9zcmMvcGFnZXMvaW5ib3VuZHMvSW5ib3VuZFRlbXBsYXRlTW9kYWwu
dHN4Cm5ldyBmaWxlIG1vZGUgMTAwNjQ0CmluZGV4IDAwMDAwMDAuLmY2ZWM4ZDAKLS0tIC9kZXYv
bnVsbAorKysgYi9mcm9udGVuZC9zcmMvcGFnZXMvaW5ib3VuZHMvSW5ib3VuZFRlbXBsYXRlTW9k
YWwudHN4CkBAIC0wLDAgKzEsNTIzIEBACitpbXBvcnQgeyB1c2VDYWxsYmFjaywgdXNlRWZmZWN0
LCB1c2VTdGF0ZSB9IGZyb20gJ3JlYWN0JzsKK2ltcG9ydCB7IHVzZVRyYW5zbGF0aW9uIH0gZnJv
bSAncmVhY3QtaTE4bmV4dCc7CitpbXBvcnQgeworICBBbGVydCwKKyAgQnV0dG9uLAorICBGb3Jt
LAorICBJbnB1dCwKKyAgSW5wdXROdW1iZXIsCisgIG1lc3NhZ2UsCisgIE1vZGFsLAorICBTZWxl
Y3QsCisgIFNwYWNlLAorICBUYWcsCisgIFRvb2x0aXAsCisgIFR5cG9ncmFwaHksCit9IGZyb20g
J2FudGQnOworaW1wb3J0IHsgUmFkYXJDaGFydE91dGxpbmVkLCBTeW5jT3V0bGluZWQgfSBmcm9t
ICdAYW50LWRlc2lnbi9pY29ucyc7CisKK2ltcG9ydCB7IEh0dHBVdGlsLCBSYW5kb21VdGlsIH0g
ZnJvbSAnQC91dGlscyc7CitpbXBvcnQgeworICBjcmVhdGVEZWZhdWx0SHlzdGVyaWFDbGllbnQs
CisgIGNyZWF0ZURlZmF1bHRIeXN0ZXJpYUluYm91bmRTZXR0aW5ncywKKyAgY3JlYXRlRGVmYXVs
dFRyb2phbkNsaWVudCwKKyAgY3JlYXRlRGVmYXVsdFRyb2phbkluYm91bmRTZXR0aW5ncywKKyAg
Y3JlYXRlRGVmYXVsdFR1aWNDbGllbnQsCisgIGNyZWF0ZURlZmF1bHRUdWljSW5ib3VuZFNldHRp
bmdzLAorICBjcmVhdGVEZWZhdWx0Vmxlc3NDbGllbnQsCisgIGNyZWF0ZURlZmF1bHRWbGVzc0lu
Ym91bmRTZXR0aW5ncywKK30gZnJvbSAnQC9saWIveHJheS9pbmJvdW5kLWRlZmF1bHRzJzsKK2lt
cG9ydCB7CisgIGNyZWF0ZUh5c3RlcmlhVGxzU2V0dGluZ3NXaXRoRGVmYXVsdENlcnQsCisgIGNy
ZWF0ZVRsc1NldHRpbmdzV2l0aERlZmF1bHRDZXJ0LAorfSBmcm9tICdAL2xpYi94cmF5L2luYm91
bmQtdGxzLWRlZmF1bHRzJzsKK2ltcG9ydCB7IGZvcm1WYWx1ZXNUb1dpcmVQYXlsb2FkLCByYXdJ
bmJvdW5kVG9Gb3JtVmFsdWVzIH0gZnJvbSAnQC9saWIveHJheS9pbmJvdW5kLWZvcm0tYWRhcHRl
cic7CitpbXBvcnQgeyBjb21wb3NlSW5ib3VuZFRhZyB9IGZyb20gJ0AvbGliL3hyYXkvaW5ib3Vu
ZC10YWcnOworaW1wb3J0IHsgSW5ib3VuZEZvcm1TY2hlbWEgfSBmcm9tICdAL3NjaGVtYXMvZm9y
bXMvaW5ib3VuZC1mb3JtJzsKK2ltcG9ydCB7IFNuaWZmaW5nU2NoZW1hIH0gZnJvbSAnQC9zY2hl
bWFzL3ByaW1pdGl2ZXMvc25pZmZpbmcnOworaW1wb3J0IHsgVGNwU3RyZWFtU2V0dGluZ3NTY2hl
bWEgfSBmcm9tICdAL3NjaGVtYXMvcHJvdG9jb2xzL3N0cmVhbS90Y3AnOworaW1wb3J0IHsgSHlz
dGVyaWFTdHJlYW1TZXR0aW5nc1NjaGVtYSB9IGZyb20gJ0Avc2NoZW1hcy9wcm90b2NvbHMvc3Ry
ZWFtL2h5c3RlcmlhJzsKK2ltcG9ydCB7IFJlYWxpdHlTdHJlYW1TZXR0aW5nc1NjaGVtYSB9IGZy
b20gJ0Avc2NoZW1hcy9wcm90b2NvbHMvc2VjdXJpdHkvcmVhbGl0eSc7CitpbXBvcnQgdHlwZSB7
IFJlYWxpdHlTY2FuUmVzdWx0IH0gZnJvbSAnQC9nZW5lcmF0ZWQvdHlwZXMnOworCit0eXBlIFJh
dyA9IFJlY29yZDxzdHJpbmcsIHVua25vd24+OworCit0eXBlIEl0ZW1LZXkgPSAndmxlc3NfcmVh
bGl0eScgfCAndHJvamFuX3RscycgfCAnaHlzdGVyaWEyJyB8ICd0dWljJzsKK3R5cGUgVGVtcGxh
dGVLZXkgPSAnYWxsJyB8IEl0ZW1LZXkgfCAnYW55dGxzJzsKKworaW50ZXJmYWNlIFRlbXBsYXRl
SXRlbSB7CisgIGtleTogSXRlbUtleTsKKyAgbGFiZWw6IHN0cmluZzsKKyAgcmVtYXJrOiBzdHJp
bmc7CisgIHByb3RvY29sOiBzdHJpbmc7CisgIHBvcnQ6IG51bWJlcjsKK30KKworaW50ZXJmYWNl
IFNlbGZTaWduZWRDZXJ0IHsKKyAgY2VydDogc3RyaW5nOworICBrZXk6IHN0cmluZzsKKyAgc2hh
MjU2OiBzdHJpbmc7CisgIGNlcnRGaWxlOiBzdHJpbmc7CisgIGtleUZpbGU6IHN0cmluZzsKK30K
KworaW50ZXJmYWNlIEluYm91bmRUZW1wbGF0ZU1vZGFsUHJvcHMgeworICBvcGVuOiBib29sZWFu
OworICBvbkNsb3NlOiAoKSA9PiB2b2lkOworICB1c2VkUG9ydHM6IG51bWJlcltdOworICBvbkNy
ZWF0ZWQ6ICgpID0+IHZvaWQ7Cit9CisKK2NvbnN0IElURU1TOiBSZWNvcmQ8SXRlbUtleSwgT21p
dDxUZW1wbGF0ZUl0ZW0sICdwb3J0Jz4+ID0geworICB2bGVzc19yZWFsaXR5OiB7CisgICAga2V5
OiAndmxlc3NfcmVhbGl0eScsCisgICAgbGFiZWw6ICdWTEVTUyArIFJlYWxpdHkgKFZpc2lvbikn
LAorICAgIHJlbWFyazogJ1ZMRVNTLVJlYWxpdHknLAorICAgIHByb3RvY29sOiAndmxlc3MnLAor
ICB9LAorICB0cm9qYW5fdGxzOiB7IGtleTogJ3Ryb2phbl90bHMnLCBsYWJlbDogJ1Ryb2phbics
IHJlbWFyazogJ1Ryb2phbi1UTFMnLCBwcm90b2NvbDogJ3Ryb2phbicgfSwKKyAgaHlzdGVyaWEy
OiB7IGtleTogJ2h5c3RlcmlhMicsIGxhYmVsOiAnSHlzdGVyaWEyJywgcmVtYXJrOiAnSHlzdGVy
aWEyJywgcHJvdG9jb2w6ICdoeXN0ZXJpYScgfSwKKyAgdHVpYzogeyBrZXk6ICd0dWljJywgbGFi
ZWw6ICdUVUlDIHY1JywgcmVtYXJrOiAnVFVJQycsIHByb3RvY29sOiAndHVpYycgfSwKK307CisK
K2NvbnN0IEFMTF9LRVlTOiBJdGVtS2V5W10gPSBbJ3ZsZXNzX3JlYWxpdHknLCAndHJvamFuX3Rs
cycsICdoeXN0ZXJpYTInLCAndHVpYyddOworY29uc3QgU0VMRl9TSUdORUQ6IEl0ZW1LZXlbXSA9
IFsndHJvamFuX3RscycsICdoeXN0ZXJpYTInLCAndHVpYyddOworCitmdW5jdGlvbiBwZW1MaW5l
cyhwZW06IHN0cmluZyk6IHN0cmluZ1tdIHsKKyAgcmV0dXJuIHBlbS5zcGxpdCgnXG4nKS5maWx0
ZXIoKGxpbmUpID0+IGxpbmUudHJpbSgpICE9PSAnJyk7Cit9CisKKy8vIElubGluZSBjZXJ0aWZp
Y2F0ZSwgdGhlIHNhbWUgc2hhcGUgdGhlIFRMUyBmb3JtIHByb2R1Y2VzIHdpdGggInVzZUZpbGUi
IG9mZi4KK2Z1bmN0aW9uIHdpdGhJbmxpbmVDZXJ0KHRsczogUmF3LCBjZXJ0OiBTZWxmU2lnbmVk
Q2VydCwgc25pOiBzdHJpbmcpOiBSYXcgeworICBjb25zdCBjZXJ0cyA9IEFycmF5LmlzQXJyYXko
dGxzLmNlcnRpZmljYXRlcykgPyAodGxzLmNlcnRpZmljYXRlcyBhcyBSYXdbXSkgOiBbXTsKKyAg
Y29uc3QgYmFzZSA9IGNlcnRzWzBdID8/IHt9OworICB0bHMuY2VydGlmaWNhdGVzID0gWworICAg
IHsKKyAgICAgIC4uLmJhc2UsCisgICAgICB1c2VGaWxlOiBmYWxzZSwKKyAgICAgIGNlcnRpZmlj
YXRlRmlsZTogJycsCisgICAgICBrZXlGaWxlOiAnJywKKyAgICAgIGNlcnRpZmljYXRlOiBwZW1M
aW5lcyhjZXJ0LmNlcnQpLAorICAgICAga2V5OiBwZW1MaW5lcyhjZXJ0LmtleSksCisgICAgfSwK
KyAgXTsKKyAgdGxzLnNlcnZlck5hbWUgPSBzbmk7CisgIGNvbnN0IHNldHRpbmdzID0KKyAgICB0
bHMuc2V0dGluZ3MgJiYgdHlwZW9mIHRscy5zZXR0aW5ncyA9PT0gJ29iamVjdCcgJiYgIUFycmF5
LmlzQXJyYXkodGxzLnNldHRpbmdzKQorICAgICAgPyB7IC4uLih0bHMuc2V0dGluZ3MgYXMgUmF3
KSB9CisgICAgICA6IHt9OworICAvLyBDbGllbnRzIHBpbiB0aGUgc2VsZi1zaWduZWQgY2VydGlm
aWNhdGUgKHNoYXJlLWxpbmsgInBjcyIpIGluc3RlYWQgb2YgYWxsb3dJbnNlY3VyZS4KKyAgc2V0
dGluZ3MucGlubmVkUGVlckNlcnRTaGEyNTYgPSBbY2VydC5zaGEyNTZdOworICB0bHMuc2V0dGlu
Z3MgPSBzZXR0aW5nczsKKyAgcmV0dXJuIHRsczsKK30KKworZXhwb3J0IGludGVyZmFjZSBUZW1w
bGF0ZUNvbnRleHQgeworICByZWFsaXR5VGFyZ2V0OiBzdHJpbmc7CisgIHJlYWxpdHlOYW1lczog
c3RyaW5nW107CisgIHNuaTogc3RyaW5nOworICBrZXlzPzogeyBwcml2YXRlS2V5OiBzdHJpbmc7
IHB1YmxpY0tleTogc3RyaW5nIH07CisgIGNlcnQ/OiBTZWxmU2lnbmVkQ2VydDsKK30KKworLy8g
QnVpbGRzIHNldHRpbmdzL3N0cmVhbVNldHRpbmdzIGZvciBvbmUgdGVtcGxhdGUsIG1pcnJvcmlu
ZyB3aGF0IHRoZSBpbmJvdW5kCisvLyBmb3JtIHNldHMgd2hlbiB0aGF0IHByb3RvY29sIGFuZCBz
ZWN1cml0eSBhcmUgcGlja2VkIGJ5IGhhbmQuCitleHBvcnQgZnVuY3Rpb24gYnVpbGRUZW1wbGF0
ZUluYm91bmQoa2V5OiBJdGVtS2V5LCBjdHg6IFRlbXBsYXRlQ29udGV4dCk6IFJhdyB7CisgIGNv
bnN0IHRjcCA9IFRjcFN0cmVhbVNldHRpbmdzU2NoZW1hLnBhcnNlKHsgaGVhZGVyOiB7IHR5cGU6
ICdub25lJyB9IH0pOworICBpZiAoa2V5ID09PSAndmxlc3NfcmVhbGl0eScpIHsKKyAgICBpZiAo
IWN0eC5rZXlzKSB0aHJvdyBuZXcgRXJyb3IoJ3gyNTUxOScpOworICAgIGNvbnN0IHJlYWxpdHkg
PSBSZWFsaXR5U3RyZWFtU2V0dGluZ3NTY2hlbWEucGFyc2Uoe30pIGFzIFJhdzsKKyAgICBjb25z
dCBob3N0ID0gY3R4LnJlYWxpdHlUYXJnZXQuc3BsaXQoJzonKVswXSA/PyAnJzsKKyAgICByZWFs
aXR5LnRhcmdldCA9IGN0eC5yZWFsaXR5VGFyZ2V0OworICAgIHJlYWxpdHkuc2VydmVyTmFtZXMg
PSBjdHgucmVhbGl0eU5hbWVzLmxlbmd0aCA+IDAgPyBjdHgucmVhbGl0eU5hbWVzIDogW2hvc3Rd
OworICAgIHJlYWxpdHkuc2hvcnRJZHMgPSBSYW5kb21VdGlsLnJhbmRvbVNob3J0SWRzKCkKKyAg
ICAgIC5zcGxpdCgnLCcpCisgICAgICAubWFwKChzKSA9PiBzLnRyaW0oKSkKKyAgICAgIC5maWx0
ZXIoQm9vbGVhbik7CisgICAgcmVhbGl0eS5wcml2YXRlS2V5ID0gY3R4LmtleXMucHJpdmF0ZUtl
eTsKKyAgICBjb25zdCBjbGllbnRTaWRlID0geyAuLi4ocmVhbGl0eS5zZXR0aW5ncyBhcyBSYXcp
IH07CisgICAgY2xpZW50U2lkZS5wdWJsaWNLZXkgPSBjdHgua2V5cy5wdWJsaWNLZXk7CisgICAg
Y2xpZW50U2lkZS5zcGlkZXJYID0gYC8ke1JhbmRvbVV0aWwucmFuZG9tU2VxKDE1KX1gOworICAg
IHJlYWxpdHkuc2V0dGluZ3MgPSBjbGllbnRTaWRlOworICAgIHJldHVybiB7CisgICAgICBzZXR0
aW5nczogeworICAgICAgICAuLi5jcmVhdGVEZWZhdWx0Vmxlc3NJbmJvdW5kU2V0dGluZ3MoKSwK
KyAgICAgICAgY2xpZW50czogW2NyZWF0ZURlZmF1bHRWbGVzc0NsaWVudCh7IGZsb3c6ICd4dGxz
LXJwcngtdmlzaW9uJyB9KV0sCisgICAgICB9LAorICAgICAgc3RyZWFtU2V0dGluZ3M6IHsgbmV0
d29yazogJ3RjcCcsIHNlY3VyaXR5OiAncmVhbGl0eScsIHRjcFNldHRpbmdzOiB0Y3AsIHJlYWxp
dHlTZXR0aW5nczogcmVhbGl0eSB9LAorICAgIH07CisgIH0KKyAgY29uc3QgY2VydCA9IGN0eC5j
ZXJ0OworICBpZiAoIWNlcnQpIHRocm93IG5ldyBFcnJvcignY2VydGlmaWNhdGUnKTsKKyAgaWYg
KGtleSA9PT0gJ3Ryb2phbl90bHMnKSB7CisgICAgcmV0dXJuIHsKKyAgICAgIHNldHRpbmdzOiB7
IC4uLmNyZWF0ZURlZmF1bHRUcm9qYW5JbmJvdW5kU2V0dGluZ3MoKSwgY2xpZW50czogW2NyZWF0
ZURlZmF1bHRUcm9qYW5DbGllbnQoKV0gfSwKKyAgICAgIHN0cmVhbVNldHRpbmdzOiB7CisgICAg
ICAgIG5ldHdvcms6ICd0Y3AnLAorICAgICAgICBzZWN1cml0eTogJ3RscycsCisgICAgICAgIHRj
cFNldHRpbmdzOiB0Y3AsCisgICAgICAgIHRsc1NldHRpbmdzOiB3aXRoSW5saW5lQ2VydChjcmVh
dGVUbHNTZXR0aW5nc1dpdGhEZWZhdWx0Q2VydCgndGNwJyksIGNlcnQsIGN0eC5zbmkpLAorICAg
ICAgfSwKKyAgICB9OworICB9CisgIGlmIChrZXkgPT09ICdoeXN0ZXJpYTInKSB7CisgICAgcmV0
dXJuIHsKKyAgICAgIHNldHRpbmdzOiB7CisgICAgICAgIC4uLmNyZWF0ZURlZmF1bHRIeXN0ZXJp
YUluYm91bmRTZXR0aW5ncygpLAorICAgICAgICBjbGllbnRzOiBbY3JlYXRlRGVmYXVsdEh5c3Rl
cmlhQ2xpZW50KCldLAorICAgICAgfSwKKyAgICAgIHN0cmVhbVNldHRpbmdzOiB7CisgICAgICAg
IG5ldHdvcms6ICdoeXN0ZXJpYScsCisgICAgICAgIHNlY3VyaXR5OiAndGxzJywKKyAgICAgICAg
aHlzdGVyaWFTZXR0aW5nczogSHlzdGVyaWFTdHJlYW1TZXR0aW5nc1NjaGVtYS5wYXJzZSh7fSks
CisgICAgICAgIHRsc1NldHRpbmdzOiB3aXRoSW5saW5lQ2VydChjcmVhdGVIeXN0ZXJpYVRsc1Nl
dHRpbmdzV2l0aERlZmF1bHRDZXJ0KCksIGNlcnQsIGN0eC5zbmkpLAorICAgICAgICBmaW5hbG1h
c2s6IHsKKyAgICAgICAgICB0Y3A6IFtdLAorICAgICAgICAgIHVkcDogW3sgdHlwZTogJ3NhbGFt
YW5kZXInLCBzZXR0aW5nczogeyBwYXNzd29yZDogUmFuZG9tVXRpbC5yYW5kb21Mb3dlckFuZE51
bSgxNikgfSB9XSwKKyAgICAgICAgfSwKKyAgICAgIH0sCisgICAgfTsKKyAgfQorICAvLyBUVUlD
IHJ1bnMgb3V0c2lkZSBYcmF5IGFuZCByZWFkcyBpdHMgY2VydGlmaWNhdGUgZnJvbSBmaWxlcy4K
KyAgY29uc3QgdHVpYyA9IGNyZWF0ZURlZmF1bHRUdWljSW5ib3VuZFNldHRpbmdzKCkgYXMgdW5r
bm93biBhcyBSYXc7CisgIHR1aWMuc2VydmVyID0geworICAgIC4uLih0dWljLnNlcnZlciBhcyBS
YXcpLAorICAgIGNlcnRpZmljYXRlOiBjZXJ0LmNlcnRGaWxlLAorICAgIHByaXZhdGVfa2V5OiBj
ZXJ0LmtleUZpbGUsCisgICAgc25pOiBjdHguc25pLAorICB9OworICB0dWljLmNsaWVudHMgPSBb
Y3JlYXRlRGVmYXVsdFR1aWNDbGllbnQoKV07CisgIHJldHVybiB7CisgICAgc2V0dGluZ3M6IHR1
aWMsCisgICAgc3RyZWFtU2V0dGluZ3M6IHsgbmV0d29yazogJ3RjcCcsIHNlY3VyaXR5OiAnbm9u
ZScsIHRjcFNldHRpbmdzOiB0Y3AgfSwKKyAgfTsKK30KKworLy8gUnVucyB0aGUgYnVpbHQgaW5i
b3VuZCB0aHJvdWdoIHRoZSBzYW1lIHNjaGVtYSBhbmQgd2lyZSBhZGFwdGVyIGFzIHRoZSBmb3Jt
LgorZXhwb3J0IGZ1bmN0aW9uIHRlbXBsYXRlUGF5bG9hZCgKKyAgaXRlbTogUGljazxUZW1wbGF0
ZUl0ZW0sICdwcm90b2NvbCcgfCAncG9ydCc+LAorICBidWlsdDogUmF3LAorICByZW1hcms6IHN0
cmluZywKKyk6IHsgcGF5bG9hZD86IFJldHVyblR5cGU8dHlwZW9mIGZvcm1WYWx1ZXNUb1dpcmVQ
YXlsb2FkPjsgZXJyb3I/OiBzdHJpbmc7IGlzc3Vlcz86IHVua25vd24gfSB7CisgIGNvbnN0IHNl
dHRpbmdzID0gYnVpbHQuc2V0dGluZ3MgYXMgUmF3OworICBjb25zdCBzdHJlYW1TZXR0aW5ncyA9
IGJ1aWx0LnN0cmVhbVNldHRpbmdzIGFzIFJhdzsKKyAgY29uc3QgdmFsdWVzID0gcmF3SW5ib3Vu
ZFRvRm9ybVZhbHVlcyh7CisgICAgcHJvdG9jb2w6IGl0ZW0ucHJvdG9jb2wsCisgICAgc2V0dGlu
Z3MsCisgICAgc3RyZWFtU2V0dGluZ3MsCisgICAgc25pZmZpbmc6IFNuaWZmaW5nU2NoZW1hLnBh
cnNlKHt9KSwKKyAgICBwb3J0OiBpdGVtLnBvcnQsCisgICAgbGlzdGVuOiAnJywKKyAgICB0YWc6
IGNvbXBvc2VJbmJvdW5kVGFnKHsKKyAgICAgIHBvcnQ6IGl0ZW0ucG9ydCwKKyAgICAgIG5vZGVJ
ZDogbnVsbCwKKyAgICAgIHByb3RvY29sOiBpdGVtLnByb3RvY29sLAorICAgICAgc3RyZWFtU2V0
dGluZ3MsCisgICAgICBzZXR0aW5ncywKKyAgICB9KSwKKyAgICByZW1hcmssCisgICAgZW5hYmxl
OiB0cnVlLAorICAgIHRyYWZmaWNSZXNldDogJ25ldmVyJywKKyAgICBzaGFyZUFkZHJTdHJhdGVn
eTogJ2xpc3RlbicsCisgIH0pOworICBjb25zdCBwYXJzZWQgPSBJbmJvdW5kRm9ybVNjaGVtYS5z
YWZlUGFyc2UodmFsdWVzKTsKKyAgaWYgKCFwYXJzZWQuc3VjY2VzcykgeworICAgIGNvbnN0IGlz
c3VlID0gcGFyc2VkLmVycm9yLmlzc3Vlc1swXTsKKyAgICByZXR1cm4geworICAgICAgZXJyb3I6
IGAke2lzc3VlPy5wYXRoLmpvaW4oJy4nKSA/PyAnJ30gJHtpc3N1ZT8ubWVzc2FnZSA/PyAnJ31g
LnRyaW0oKSwKKyAgICAgIGlzc3VlczogcGFyc2VkLmVycm9yLmlzc3VlcywKKyAgICB9OworICB9
CisgIHJldHVybiB7IHBheWxvYWQ6IGZvcm1WYWx1ZXNUb1dpcmVQYXlsb2FkKHBhcnNlZC5kYXRh
KSB9OworfQorCitleHBvcnQgZGVmYXVsdCBmdW5jdGlvbiBJbmJvdW5kVGVtcGxhdGVNb2RhbCh7
CisgIG9wZW4sCisgIG9uQ2xvc2UsCisgIHVzZWRQb3J0cywKKyAgb25DcmVhdGVkLAorfTogSW5i
b3VuZFRlbXBsYXRlTW9kYWxQcm9wcykgeworICBjb25zdCB7IHQgfSA9IHVzZVRyYW5zbGF0aW9u
KCk7CisgIGNvbnN0IFttZXNzYWdlQXBpLCBjb250ZXh0SG9sZGVyXSA9IG1lc3NhZ2UudXNlTWVz
c2FnZSgpOworICBjb25zdCBbdGVtcGxhdGUsIHNldFRlbXBsYXRlXSA9IHVzZVN0YXRlPFRlbXBs
YXRlS2V5PignYWxsJyk7CisgIGNvbnN0IFtyZW1hcmtQcmVmaXgsIHNldFJlbWFya1ByZWZpeF0g
PSB1c2VTdGF0ZSgnJyk7CisgIGNvbnN0IFtpdGVtcywgc2V0SXRlbXNdID0gdXNlU3RhdGU8VGVt
cGxhdGVJdGVtW10+KFtdKTsKKyAgY29uc3QgW3BvcnRMb2FkaW5nLCBzZXRQb3J0TG9hZGluZ10g
PSB1c2VTdGF0ZShmYWxzZSk7CisgIGNvbnN0IFtyZWFsaXR5VGFyZ2V0LCBzZXRSZWFsaXR5VGFy
Z2V0XSA9IHVzZVN0YXRlKCcnKTsKKyAgY29uc3QgW3JlYWxpdHlOYW1lcywgc2V0UmVhbGl0eU5h
bWVzXSA9IHVzZVN0YXRlPHN0cmluZ1tdPihbXSk7CisgIGNvbnN0IFtzY2FuLCBzZXRTY2FuXSA9
IHVzZVN0YXRlPFJlYWxpdHlTY2FuUmVzdWx0IHwgbnVsbD4obnVsbCk7CisgIGNvbnN0IFtzY2Fu
bmluZywgc2V0U2Nhbm5pbmddID0gdXNlU3RhdGUoZmFsc2UpOworICBjb25zdCBbc25pLCBzZXRT
bmldID0gdXNlU3RhdGUoJ3d3dy5iaW5nLmNvbScpOworICBjb25zdCBbY3JlYXRpbmcsIHNldENy
ZWF0aW5nXSA9IHVzZVN0YXRlKGZhbHNlKTsKKworICBjb25zdCByYW5kb21Qb3J0cyA9IHVzZUNh
bGxiYWNrKAorICAgIGFzeW5jIChsaXN0OiBUZW1wbGF0ZUl0ZW1bXSkgPT4geworICAgICAgc2V0
UG9ydExvYWRpbmcodHJ1ZSk7CisgICAgICBjb25zdCBtc2cgPSBhd2FpdCBIdHRwVXRpbC5wb3N0
PG51bWJlcltdPigKKyAgICAgICAgJy9wYW5lbC9hcGkveHJheS9yZWxheS9mcmVlUG9ydHMnLAor
ICAgICAgICB7IGNvdW50OiBsaXN0Lmxlbmd0aCwgZXhjbHVkZTogdXNlZFBvcnRzLmpvaW4oJywn
KSB9LAorICAgICAgICB7IHNpbGVudDogdHJ1ZSB9LAorICAgICAgKTsKKyAgICAgIHNldFBvcnRM
b2FkaW5nKGZhbHNlKTsKKyAgICAgIGNvbnN0IHBvcnRzID0gbXNnLnN1Y2Nlc3MgJiYgQXJyYXku
aXNBcnJheShtc2cub2JqKSA/IG1zZy5vYmogOiBbXTsKKyAgICAgIHNldEl0ZW1zKAorICAgICAg
ICBsaXN0Lm1hcCgoaXRlbSwgaSkgPT4gKHsKKyAgICAgICAgICAuLi5pdGVtLAorICAgICAgICAg
IHBvcnQ6IHBvcnRzW2ldID8/IFJhbmRvbVV0aWwucmFuZG9tSW50ZWdlcigyMDAwMCwgNjAwMDAp
LAorICAgICAgICB9KSksCisgICAgICApOworICAgIH0sCisgICAgW3VzZWRQb3J0c10sCisgICk7
CisKKyAgY29uc3Qgc2NhblJlYWxpdHkgPSB1c2VDYWxsYmFjayhhc3luYyAoKSA9PiB7CisgICAg
c2V0U2Nhbm5pbmcodHJ1ZSk7CisgICAgY29uc3QgbXNnID0gYXdhaXQgSHR0cFV0aWwucG9zdDxS
ZWFsaXR5U2NhblJlc3VsdFtdPigKKyAgICAgICcvcGFuZWwvYXBpL3NlcnZlci9zY2FuUmVhbGl0
eVRhcmdldHMnLAorICAgICAge30sCisgICAgICB7IHNpbGVudDogdHJ1ZSB9LAorICAgICk7Cisg
ICAgc2V0U2Nhbm5pbmcoZmFsc2UpOworICAgIGNvbnN0IHJlc3VsdHMgPSBtc2cuc3VjY2VzcyAm
JiBBcnJheS5pc0FycmF5KG1zZy5vYmopID8gbXNnLm9iaiA6IFtdOworICAgIGNvbnN0IGJlc3Qg
PSByZXN1bHRzLmZpbmQoKHIpID0+IHIuZmVhc2libGUpID8/IG51bGw7CisgICAgc2V0U2Nhbihi
ZXN0KTsKKyAgICBpZiAoYmVzdCkgeworICAgICAgc2V0UmVhbGl0eVRhcmdldChiZXN0LnRhcmdl
dCk7CisgICAgICBjb25zdCBuYW1lcyA9CisgICAgICAgIChiZXN0LmNlcnRWYWxpZCB8fCBiZXN0
LmNlcnRDaGFpblZhbGlkKSAmJiBiZXN0LnNlcnZlck5hbWVzPy5sZW5ndGgKKyAgICAgICAgICA/
IGJlc3Quc2VydmVyTmFtZXMKKyAgICAgICAgICA6IFtiZXN0Lmhvc3RdOworICAgICAgc2V0UmVh
bGl0eU5hbWVzKG5hbWVzKTsKKyAgICAgIHNldFNuaShuYW1lc1swXSA/PyAnd3d3LmJpbmcuY29t
Jyk7CisgICAgfSBlbHNlIHsKKyAgICAgIG1lc3NhZ2VBcGkud2FybmluZyh0KCdwYWdlcy5pbmJv
dW5kcy50cGwuc2NhbkZhaWxlZCcpKTsKKyAgICB9CisgIH0sIFttZXNzYWdlQXBpLCB0XSk7CisK
KyAgdXNlRWZmZWN0KCgpID0+IHsKKyAgICBpZiAoIW9wZW4pIHJldHVybjsKKyAgICBzZXRUZW1w
bGF0ZSgnYWxsJyk7CisgICAgc2V0UmVtYXJrUHJlZml4KCcnKTsKKyAgICBzZXRTY2FuKG51bGwp
OworICAgIHNldFJlYWxpdHlUYXJnZXQoJycpOworICAgIHNldFJlYWxpdHlOYW1lcyhbXSk7Cisg
ICAgc2V0U25pKCd3d3cuYmluZy5jb20nKTsKKyAgICB2b2lkIHJhbmRvbVBvcnRzKEFMTF9LRVlT
Lm1hcCgoaykgPT4gKHsgLi4uSVRFTVNba10sIHBvcnQ6IDAgfSkpKTsKKyAgICB2b2lkIHNjYW5S
ZWFsaXR5KCk7CisgICAgLyogZXNsaW50LWRpc2FibGUtbmV4dC1saW5lIHJlYWN0LWhvb2tzL2V4
aGF1c3RpdmUtZGVwcyAqLworICB9LCBbb3Blbl0pOworCisgIGNvbnN0IG9uVGVtcGxhdGVDaGFu
Z2UgPSAobmV4dDogVGVtcGxhdGVLZXkpID0+IHsKKyAgICBzZXRUZW1wbGF0ZShuZXh0KTsKKyAg
ICBpZiAobmV4dCA9PT0gJ2FueXRscycpIHsKKyAgICAgIHNldEl0ZW1zKFtdKTsKKyAgICAgIHJl
dHVybjsKKyAgICB9CisgICAgY29uc3Qga2V5cyA9IG5leHQgPT09ICdhbGwnID8gQUxMX0tFWVMg
OiBbbmV4dF07CisgICAgdm9pZCByYW5kb21Qb3J0cyhrZXlzLm1hcCgoaykgPT4gKHsgLi4uSVRF
TVNba10sIHBvcnQ6IDAgfSkpKTsKKyAgfTsKKworICBjb25zdCBoYXNSZWFsaXR5ID0gaXRlbXMu
c29tZSgoaSkgPT4gaS5rZXkgPT09ICd2bGVzc19yZWFsaXR5Jyk7CisgIGNvbnN0IGhhc1NlbGZT
aWduZWQgPSBpdGVtcy5zb21lKChpKSA9PiBTRUxGX1NJR05FRC5pbmNsdWRlcyhpLmtleSkpOwor
ICBjb25zdCBwb3J0Q29uZmxpY3QgPSAoaXRlbTogVGVtcGxhdGVJdGVtKSA9PgorICAgIHVzZWRQ
b3J0cy5pbmNsdWRlcyhpdGVtLnBvcnQpIHx8IGl0ZW1zLmZpbHRlcigoaSkgPT4gaS5wb3J0ID09
PSBpdGVtLnBvcnQpLmxlbmd0aCA+IDE7CisgIGNvbnN0IHJlYWxpdHlPayA9ICFoYXNSZWFsaXR5
IHx8IC9eW15cczovXSs6XGQrJC8udGVzdChyZWFsaXR5VGFyZ2V0KTsKKyAgY29uc3QgaXNWYWxp
ZCA9CisgICAgaXRlbXMubGVuZ3RoID4gMCAmJgorICAgIGl0ZW1zLmV2ZXJ5KChpKSA9PiBpLnBv
cnQgPiAwICYmIGkucG9ydCA8PSA2NTUzNSAmJiAhcG9ydENvbmZsaWN0KGkpKSAmJgorICAgIHJl
YWxpdHlPayAmJgorICAgICghaGFzU2VsZlNpZ25lZCB8fCBzbmkudHJpbSgpICE9PSAnJyk7CisK
KyAgY29uc3QgYnVpbGRJbmJvdW5kID0gYXN5bmMgKGl0ZW06IFRlbXBsYXRlSXRlbSk6IFByb21p
c2U8UmF3PiA9PiB7CisgICAgY29uc3QgY3R4OiBUZW1wbGF0ZUNvbnRleHQgPSB7IHJlYWxpdHlU
YXJnZXQsIHJlYWxpdHlOYW1lcywgc25pOiBzbmkudHJpbSgpIH07CisgICAgaWYgKGl0ZW0ua2V5
ID09PSAndmxlc3NfcmVhbGl0eScpIHsKKyAgICAgIGNvbnN0IGtleXMgPSBhd2FpdCBIdHRwVXRp
bC5nZXQ8eyBwcml2YXRlS2V5OiBzdHJpbmc7IHB1YmxpY0tleTogc3RyaW5nIH0+KAorICAgICAg
ICAnL3BhbmVsL2FwaS9zZXJ2ZXIvZ2V0TmV3WDI1NTE5Q2VydCcsCisgICAgICAgIHVuZGVmaW5l
ZCwKKyAgICAgICAgeyBzaWxlbnQ6IHRydWUgfSwKKyAgICAgICk7CisgICAgICBpZiAoIWtleXMu
c3VjY2VzcyB8fCAha2V5cy5vYmopIHRocm93IG5ldyBFcnJvcigneDI1NTE5Jyk7CisgICAgICBj
dHgua2V5cyA9IGtleXMub2JqOworICAgIH0gZWxzZSB7CisgICAgICBjb25zdCBjZXJ0TXNnID0g
YXdhaXQgSHR0cFV0aWwucG9zdDxTZWxmU2lnbmVkQ2VydD4oCisgICAgICAgICcvcGFuZWwvYXBp
L3hyYXkvcmVsYXkvc2VsZlNpZ25lZENlcnQnLAorICAgICAgICB7IHNuaTogY3R4LnNuaSB9LAor
ICAgICAgICB7IHNpbGVudDogdHJ1ZSB9LAorICAgICAgKTsKKyAgICAgIGlmICghY2VydE1zZy5z
dWNjZXNzIHx8ICFjZXJ0TXNnLm9iaikgdGhyb3cgbmV3IEVycm9yKGNlcnRNc2cubXNnIHx8ICdj
ZXJ0aWZpY2F0ZScpOworICAgICAgY3R4LmNlcnQgPSBjZXJ0TXNnLm9iajsKKyAgICB9CisgICAg
cmV0dXJuIGJ1aWxkVGVtcGxhdGVJbmJvdW5kKGl0ZW0ua2V5LCBjdHgpOworICB9OworCisgIGNv
bnN0IG9uQ3JlYXRlID0gYXN5bmMgKCkgPT4geworICAgIGlmICghaXNWYWxpZCkgcmV0dXJuOwor
ICAgIHNldENyZWF0aW5nKHRydWUpOworICAgIGxldCBjcmVhdGVkID0gMDsKKyAgICB0cnkgewor
ICAgICAgZm9yIChjb25zdCBpdGVtIG9mIGl0ZW1zKSB7CisgICAgICAgIHRyeSB7CisgICAgICAg
ICAgY29uc3QgYnVpbHQgPSBhd2FpdCBidWlsZEluYm91bmQoaXRlbSk7CisgICAgICAgICAgY29u
c3QgcmVtYXJrID0gcmVtYXJrUHJlZml4LnRyaW0oKQorICAgICAgICAgICAgPyBgJHtyZW1hcmtQ
cmVmaXgudHJpbSgpfS0ke2l0ZW0ucmVtYXJrfWAKKyAgICAgICAgICAgIDogaXRlbS5yZW1hcms7
CisgICAgICAgICAgY29uc3QgcmVzdWx0ID0gdGVtcGxhdGVQYXlsb2FkKGl0ZW0sIGJ1aWx0LCBy
ZW1hcmspOworICAgICAgICAgIGlmICghcmVzdWx0LnBheWxvYWQpIHsKKyAgICAgICAgICAgIGNv
bnNvbGUuZXJyb3IoJ1tJbmJvdW5kVGVtcGxhdGVNb2RhbF0gdmFsaWRhdGlvbiBmYWlsZWQnLCBy
ZXN1bHQuaXNzdWVzKTsKKyAgICAgICAgICAgIG1lc3NhZ2VBcGkuZXJyb3IoYCR7aXRlbS5sYWJl
bH06ICR7cmVzdWx0LmVycm9yfWApOworICAgICAgICAgICAgY29udGludWU7CisgICAgICAgICAg
fQorICAgICAgICAgIGNvbnN0IHBheWxvYWQgPSByZXN1bHQucGF5bG9hZDsKKyAgICAgICAgICBj
b25zdCBtc2cgPSBhd2FpdCBIdHRwVXRpbC5wb3N0KCcvcGFuZWwvYXBpL2luYm91bmRzL2FkZCcs
IHBheWxvYWQsIHsgc2lsZW50U3VjY2VzczogdHJ1ZSB9KTsKKyAgICAgICAgICBpZiAobXNnLnN1
Y2Nlc3MpIGNyZWF0ZWQrKzsKKyAgICAgICAgfSBjYXRjaCAoZSkgeworICAgICAgICAgIGNvbnNv
bGUuZXJyb3IoJ1tJbmJvdW5kVGVtcGxhdGVNb2RhbF0nLCBlKTsKKyAgICAgICAgICBtZXNzYWdl
QXBpLmVycm9yKGAke2l0ZW0ubGFiZWx9OiAkeyhlIGFzIEVycm9yKS5tZXNzYWdlfWApOworICAg
ICAgICB9CisgICAgICB9CisgICAgfSBmaW5hbGx5IHsKKyAgICAgIHNldENyZWF0aW5nKGZhbHNl
KTsKKyAgICB9CisgICAgaWYgKGNyZWF0ZWQgPiAwKSB7CisgICAgICBtZXNzYWdlQXBpLnN1Y2Nl
c3ModCgncGFnZXMuaW5ib3VuZHMudHBsLmRvbmUnLCB7IGNvdW50OiBjcmVhdGVkIH0pKTsKKyAg
ICAgIG9uQ3JlYXRlZCgpOworICAgICAgb25DbG9zZSgpOworICAgIH0KKyAgfTsKKworICBjb25z
dCB0ZW1wbGF0ZU9wdGlvbnMgPSBbCisgICAgeyB2YWx1ZTogJ2FsbCcsIGxhYmVsOiBg4piFICR7
dCgncGFnZXMuaW5ib3VuZHMudHBsLmFsbCcpfWAgfSwKKyAgICB7IHZhbHVlOiAndmxlc3NfcmVh
bGl0eScsIGxhYmVsOiBJVEVNUy52bGVzc19yZWFsaXR5LmxhYmVsIH0sCisgICAgeyB2YWx1ZTog
J3Ryb2phbl90bHMnLCBsYWJlbDogYFRyb2phbiAoJHt0KCdwYWdlcy5pbmJvdW5kcy50cGwuc2Vs
ZlNpZ25lZCcpfSlgIH0sCisgICAgeyB2YWx1ZTogJ2h5c3RlcmlhMicsIGxhYmVsOiBgSHlzdGVy
aWEyICgke3QoJ3BhZ2VzLmluYm91bmRzLnRwbC5zZWxmU2lnbmVkJyl9KWAgfSwKKyAgICB7IHZh
bHVlOiAndHVpYycsIGxhYmVsOiBgVFVJQyAoJHt0KCdwYWdlcy5pbmJvdW5kcy50cGwuc2VsZlNp
Z25lZCcpfSlgIH0sCisgICAgeworICAgICAgdmFsdWU6ICdhbnl0bHMnLAorICAgICAgbGFiZWw6
IGBBbnlUTFMgKCR7dCgncGFnZXMuaW5ib3VuZHMudHBsLnVuc3VwcG9ydGVkJyl9KWAsCisgICAg
ICBkaXNhYmxlZDogdHJ1ZSwKKyAgICB9LAorICBdOworCisgIHJldHVybiAoCisgICAgPE1vZGFs
CisgICAgICBvcGVuPXtvcGVufQorICAgICAgdGl0bGU9e3QoJ3BhZ2VzLmluYm91bmRzLnRwbC50
aXRsZScpfQorICAgICAgb25DYW5jZWw9e29uQ2xvc2V9CisgICAgICBvbk9rPXsoKSA9PiB2b2lk
IG9uQ3JlYXRlKCl9CisgICAgICBva1RleHQ9e3QoJ3BhZ2VzLmluYm91bmRzLnRwbC5jcmVhdGUn
KX0KKyAgICAgIGNhbmNlbFRleHQ9e3QoJ2Nsb3NlJyl9CisgICAgICBva0J1dHRvblByb3BzPXt7
IGRpc2FibGVkOiAhaXNWYWxpZCB8fCBwb3J0TG9hZGluZyB9fQorICAgICAgY29uZmlybUxvYWRp
bmc9e2NyZWF0aW5nfQorICAgICAgbWFza0Nsb3NhYmxlPXtmYWxzZX0KKyAgICAgIGRlc3Ryb3lP
bkhpZGRlbgorICAgID4KKyAgICAgIHtjb250ZXh0SG9sZGVyfQorICAgICAgPEZvcm0gbGF5b3V0
PSJ2ZXJ0aWNhbCI+CisgICAgICAgIDxGb3JtLkl0ZW0gbGFiZWw9e3QoJ3BhZ2VzLmluYm91bmRz
LnRwbC50ZW1wbGF0ZScpfT4KKyAgICAgICAgICA8U2VsZWN0CisgICAgICAgICAgICB2YWx1ZT17
dGVtcGxhdGV9CisgICAgICAgICAgICBvbkNoYW5nZT17KHY6IFRlbXBsYXRlS2V5KSA9PiBvblRl
bXBsYXRlQ2hhbmdlKHYpfQorICAgICAgICAgICAgb3B0aW9ucz17dGVtcGxhdGVPcHRpb25zfQor
ICAgICAgICAgIC8+CisgICAgICAgIDwvRm9ybS5JdGVtPgorICAgICAgICA8Rm9ybS5JdGVtIGxh
YmVsPXt0KCdwYWdlcy5pbmJvdW5kcy50cGwucmVtYXJrJyl9PgorICAgICAgICAgIDxJbnB1dAor
ICAgICAgICAgICAgdmFsdWU9e3JlbWFya1ByZWZpeH0KKyAgICAgICAgICAgIHBsYWNlaG9sZGVy
PSJISyIKKyAgICAgICAgICAgIG9uQ2hhbmdlPXsoZSkgPT4gc2V0UmVtYXJrUHJlZml4KGUudGFy
Z2V0LnZhbHVlKX0KKyAgICAgICAgICAvPgorICAgICAgICA8L0Zvcm0uSXRlbT4KKworICAgICAg
ICB7aXRlbXMubWFwKChpdGVtLCBpZHgpID0+ICgKKyAgICAgICAgICA8Rm9ybS5JdGVtCisgICAg
ICAgICAgICBrZXk9e2l0ZW0ua2V5fQorICAgICAgICAgICAgbGFiZWw9e2l0ZW0ubGFiZWx9Cisg
ICAgICAgICAgICB2YWxpZGF0ZVN0YXR1cz17cG9ydENvbmZsaWN0KGl0ZW0pID8gJ2Vycm9yJyA6
IHVuZGVmaW5lZH0KKyAgICAgICAgICAgIGhlbHA9e3BvcnRDb25mbGljdChpdGVtKSA/IHQoJ3Bh
Z2VzLmluYm91bmRzLnRwbC5wb3J0VXNlZCcpIDogdW5kZWZpbmVkfQorICAgICAgICAgID4KKyAg
ICAgICAgICAgIDxTcGFjZT4KKyAgICAgICAgICAgICAgPFR5cG9ncmFwaHkuVGV4dD57dCgncGFn
ZXMuaW5ib3VuZHMucG9ydCcpfTwvVHlwb2dyYXBoeS5UZXh0PgorICAgICAgICAgICAgICA8SW5w
dXROdW1iZXIKKyAgICAgICAgICAgICAgICBtaW49ezF9CisgICAgICAgICAgICAgICAgbWF4PXs2
NTUzNX0KKyAgICAgICAgICAgICAgICB2YWx1ZT17aXRlbS5wb3J0fQorICAgICAgICAgICAgICAg
IG9uQ2hhbmdlPXsodikgPT4KKyAgICAgICAgICAgICAgICAgIHNldEl0ZW1zKChwcmV2KSA9Pgor
ICAgICAgICAgICAgICAgICAgICBwcmV2Lm1hcCgocCwgaSkgPT4gKGkgPT09IGlkeCA/IHsgLi4u
cCwgcG9ydDogTnVtYmVyKHYpIHx8IDAgfSA6IHApKSwKKyAgICAgICAgICAgICAgICAgICkKKyAg
ICAgICAgICAgICAgICB9CisgICAgICAgICAgICAgIC8+CisgICAgICAgICAgICAgIDxUb29sdGlw
IHRpdGxlPXt0KCdwYWdlcy5pbmJvdW5kcy50cGwucmFuZG9tUG9ydCcpfT4KKyAgICAgICAgICAg
ICAgICA8QnV0dG9uCisgICAgICAgICAgICAgICAgICBzaXplPSJzbWFsbCIKKyAgICAgICAgICAg
ICAgICAgIGljb249ezxTeW5jT3V0bGluZWQgYXJpYS1oaWRkZW4gLz59CisgICAgICAgICAgICAg
ICAgICBsb2FkaW5nPXtwb3J0TG9hZGluZ30KKyAgICAgICAgICAgICAgICAgIG9uQ2xpY2s9eygp
ID0+IHZvaWQgcmFuZG9tUG9ydHMoaXRlbXMpfQorICAgICAgICAgICAgICAgIC8+CisgICAgICAg
ICAgICAgIDwvVG9vbHRpcD4KKyAgICAgICAgICAgIDwvU3BhY2U+CisgICAgICAgICAgPC9Gb3Jt
Lkl0ZW0+CisgICAgICAgICkpfQorCisgICAgICAgIHtoYXNSZWFsaXR5ICYmICgKKyAgICAgICAg
ICA8Rm9ybS5JdGVtIGxhYmVsPXt0KCdwYWdlcy5pbmJvdW5kcy50cGwucmVhbGl0eVRhcmdldCcp
fT4KKyAgICAgICAgICAgIDxTcGFjZS5Db21wYWN0IHN0eWxlPXt7IHdpZHRoOiAnMTAwJScgfX0+
CisgICAgICAgICAgICAgIDxJbnB1dAorICAgICAgICAgICAgICAgIHZhbHVlPXtyZWFsaXR5VGFy
Z2V0fQorICAgICAgICAgICAgICAgIHBsYWNlaG9sZGVyPSJ3d3cuZXhhbXBsZS5jb206NDQzIgor
ICAgICAgICAgICAgICAgIG9uQ2hhbmdlPXsoZSkgPT4geworICAgICAgICAgICAgICAgICAgc2V0
UmVhbGl0eVRhcmdldChlLnRhcmdldC52YWx1ZS50cmltKCkpOworICAgICAgICAgICAgICAgICAg
c2V0UmVhbGl0eU5hbWVzKFtdKTsKKyAgICAgICAgICAgICAgICAgIHNldFNjYW4obnVsbCk7Cisg
ICAgICAgICAgICAgICAgfX0KKyAgICAgICAgICAgICAgLz4KKyAgICAgICAgICAgICAgPEJ1dHRv
bgorICAgICAgICAgICAgICAgIGljb249ezxSYWRhckNoYXJ0T3V0bGluZWQgYXJpYS1oaWRkZW4g
Lz59CisgICAgICAgICAgICAgICAgbG9hZGluZz17c2Nhbm5pbmd9CisgICAgICAgICAgICAgICAg
b25DbGljaz17KCkgPT4gdm9pZCBzY2FuUmVhbGl0eSgpfQorICAgICAgICAgICAgICA+CisgICAg
ICAgICAgICAgICAge3QoJ3BhZ2VzLmluYm91bmRzLnRwbC5zY2FuJyl9CisgICAgICAgICAgICAg
IDwvQnV0dG9uPgorICAgICAgICAgICAgPC9TcGFjZS5Db21wYWN0PgorICAgICAgICAgICAge3Nj
YW4gJiYgKAorICAgICAgICAgICAgICA8U3BhY2Ugc2l6ZT17NH0gc3R5bGU9e3sgbWFyZ2luVG9w
OiA2IH19IHdyYXA+CisgICAgICAgICAgICAgICAgPFRhZyBjb2xvcj0iZ3JlZW4iPnt0KCdwYWdl
cy5pbmJvdW5kcy50cGwuc2NhbkJlc3QnKX08L1RhZz4KKyAgICAgICAgICAgICAgICA8VHlwb2dy
YXBoeS5UZXh0IHR5cGU9InNlY29uZGFyeSI+CisgICAgICAgICAgICAgICAgICB7c2Nhbi5ob3N0
fSDCtyB7c2Nhbi5sYXRlbmN5TXN9IG1zIMK3IHtzY2FuLnRsc1ZlcnNpb259CisgICAgICAgICAg
ICAgICAgPC9UeXBvZ3JhcGh5LlRleHQ+CisgICAgICAgICAgICAgIDwvU3BhY2U+CisgICAgICAg
ICAgICApfQorICAgICAgICAgIDwvRm9ybS5JdGVtPgorICAgICAgICApfQorCisgICAgICAgIHto
YXNTZWxmU2lnbmVkICYmICgKKyAgICAgICAgICA8Rm9ybS5JdGVtIGxhYmVsPXt0KCdwYWdlcy5p
bmJvdW5kcy50cGwuY2VydFNuaScpfT4KKyAgICAgICAgICAgIDxJbnB1dCB2YWx1ZT17c25pfSBv
bkNoYW5nZT17KGUpID0+IHNldFNuaShlLnRhcmdldC52YWx1ZS50cmltKCkpfSAvPgorICAgICAg
ICAgIDwvRm9ybS5JdGVtPgorICAgICAgICApfQorCisgICAgICAgIHt0ZW1wbGF0ZSA9PT0gJ2Fu
eXRscycgJiYgKAorICAgICAgICAgIDxBbGVydCB0eXBlPSJ3YXJuaW5nIiBzaG93SWNvbiB0aXRs
ZT17dCgncGFnZXMuaW5ib3VuZHMudHBsLmFueXRsc0hpbnQnKX0gLz4KKyAgICAgICAgKX0KKyAg
ICAgICAge2l0ZW1zLmxlbmd0aCA+IDAgJiYgdGVtcGxhdGUgIT09ICdhbnl0bHMnICYmICgKKyAg
ICAgICAgICA8QWxlcnQKKyAgICAgICAgICAgIHR5cGU9ImluZm8iCisgICAgICAgICAgICBzaG93
SWNvbgorICAgICAgICAgICAgdGl0bGU9e3QoJ3BhZ2VzLmluYm91bmRzLnRwbC5maXJld2FsbCcp
fQorICAgICAgICAgICAgZGVzY3JpcHRpb249e2l0ZW1zCisgICAgICAgICAgICAgIC5tYXAoKGkp
ID0+IGAke2kucG9ydH0vJHtpLmtleSA9PT0gJ2h5c3RlcmlhMicgfHwgaS5rZXkgPT09ICd0dWlj
JyA/ICd1ZHAnIDogJ3RjcCd9YCkKKyAgICAgICAgICAgICAgLmpvaW4oJywgJyl9CisgICAgICAg
ICAgLz4KKyAgICAgICAgKX0KKyAgICAgICAge2hhc1NlbGZTaWduZWQgJiYgdGVtcGxhdGUgIT09
ICdhbnl0bHMnICYmICgKKyAgICAgICAgICA8QWxlcnQKKyAgICAgICAgICAgIHR5cGU9Indhcm5p
bmciCisgICAgICAgICAgICBzaG93SWNvbgorICAgICAgICAgICAgc3R5bGU9e3sgbWFyZ2luVG9w
OiA4IH19CisgICAgICAgICAgICB0aXRsZT17dCgncGFnZXMuaW5ib3VuZHMudHBsLnNlbGZTaWdu
ZWRIaW50Jyl9CisgICAgICAgICAgLz4KKyAgICAgICAgKX0KKyAgICAgIDwvRm9ybT4KKyAgICA8
L01vZGFsPgorICApOworfQpkaWZmIC0tZ2l0IGEvZnJvbnRlbmQvc3JjL3BhZ2VzL2luYm91bmRz
L0luYm91bmRzUGFnZS50c3ggYi9mcm9udGVuZC9zcmMvcGFnZXMvaW5ib3VuZHMvSW5ib3VuZHNQ
YWdlLnRzeAppbmRleCBmZjFkNTQ2Li43M2Y1YjFkIDEwMDY0NAotLS0gYS9mcm9udGVuZC9zcmMv
cGFnZXMvaW5ib3VuZHMvSW5ib3VuZHNQYWdlLnRzeAorKysgYi9mcm9udGVuZC9zcmMvcGFnZXMv
aW5ib3VuZHMvSW5ib3VuZHNQYWdlLnRzeApAQCAtNDgsNiArNDgsNyBAQCBjb25zdCBQcm9tcHRN
b2RhbCA9IGxhenkoKCkgPT4gaW1wb3J0KCdAL2NvbXBvbmVudHMvZmVlZGJhY2svUHJvbXB0TW9k
YWwnKSk7CiBpbXBvcnQgeyB1c2VJbmJvdW5kcyB9IGZyb20gJy4vdXNlSW5ib3VuZHMnOwogaW1w
b3J0IHsgSW5ib3VuZExpc3QgfSBmcm9tICcuL2xpc3QnOwogaW1wb3J0IHsgTGF6eU1vdW50IH0g
ZnJvbSAnQC9jb21wb25lbnRzL3V0aWxpdHknOworaW1wb3J0IEluYm91bmRUZW1wbGF0ZU1vZGFs
IGZyb20gJy4vSW5ib3VuZFRlbXBsYXRlTW9kYWwnOwogY29uc3QgSW5ib3VuZEZvcm1Nb2RhbCA9
IGxhenkoKCkgPT4gaW1wb3J0KCcuL2Zvcm0vSW5ib3VuZEZvcm1Nb2RhbCcpKTsKIGNvbnN0IENs
b25lSW5ib3VuZE1vZGFsID0gbGF6eSgoKSA9PiBpbXBvcnQoJy4vQ2xvbmVJbmJvdW5kTW9kYWwn
KSk7CiBjb25zdCBJbmJvdW5kSW5mb01vZGFsID0gbGF6eSgoKSA9PiBpbXBvcnQoJy4vaW5mby9J
bmJvdW5kSW5mb01vZGFsJykpOwpAQCAtNDU3LDYgKzQ1OCwxMyBAQCBleHBvcnQgZGVmYXVsdCBm
dW5jdGlvbiBJbmJvdW5kc1BhZ2UoKSB7CiAgICAgfSk7CiAgIH0sIFtvcGVuUHJvbXB0LCByZWZy
ZXNoLCB0XSk7CiAKKyAgY29uc3QgW3RlbXBsYXRlT3Blbiwgc2V0VGVtcGxhdGVPcGVuXSA9IHVz
ZVN0YXRlKGZhbHNlKTsKKyAgY29uc3Qgb25PcGVuVGVtcGxhdGUgPSB1c2VDYWxsYmFjaygoKSA9
PiBzZXRUZW1wbGF0ZU9wZW4odHJ1ZSksIFtdKTsKKyAgY29uc3QgdGVtcGxhdGVVc2VkUG9ydHMg
PSB1c2VNZW1vKAorICAgICgpID0+IChkYkluYm91bmRzIHx8IFtdKS5tYXAoKGliKSA9PiBOdW1i
ZXIoaWIucG9ydCkpLmZpbHRlcigocCkgPT4gcCA+IDApLAorICAgIFtkYkluYm91bmRzXSwKKyAg
KTsKKwogICBjb25zdCBvbkFkZEluYm91bmQgPSB1c2VDYWxsYmFjaygoKSA9PiB7CiAgICAgc2V0
Rm9ybU1vZGUoJ2FkZCcpOwogICAgIHNldEZvcm1EYkluYm91bmQobnVsbCk7CkBAIC03OTcsNiAr
ODA1LDcgQEAgZXhwb3J0IGRlZmF1bHQgZnVuY3Rpb24gSW5ib3VuZHNQYWdlKCkgewogICAgICAg
ICAgICAgICAgICAgICAgIGhhc0FjdGl2ZU5vZGU9e3Nob3dOb2RlSW5mb30KICAgICAgICAgICAg
ICAgICAgICAgICBob3N0cz17aG9zdHN9CiAgICAgICAgICAgICAgICAgICAgICAgb25BZGRJbmJv
dW5kPXtvbkFkZEluYm91bmR9CisgICAgICAgICAgICAgICAgICAgICAgb25PcGVuVGVtcGxhdGU9
e29uT3BlblRlbXBsYXRlfQogICAgICAgICAgICAgICAgICAgICAgIG9uR2VuZXJhbEFjdGlvbj17
b25HZW5lcmFsQWN0aW9ufQogICAgICAgICAgICAgICAgICAgICAgIG9uUm93QWN0aW9uPXsoeyBr
ZXksIGRiSW5ib3VuZCB9KSA9PgogICAgICAgICAgICAgICAgICAgICAgICAgb25Sb3dBY3Rpb24o
eyBrZXksIGRiSW5ib3VuZDogZGJJbmJvdW5kIGFzIHVua25vd24gYXMgREJJbmJvdW5kIH0pCkBA
IC04MTAsNiArODE5LDE0IEBAIGV4cG9ydCBkZWZhdWx0IGZ1bmN0aW9uIEluYm91bmRzUGFnZSgp
IHsKICAgICAgICAgICA8L0xheW91dC5Db250ZW50PgogICAgICAgICA8L0xheW91dD4KIAorICAg
ICAgICA8TGF6eU1vdW50IHdoZW49e3RlbXBsYXRlT3Blbn0+CisgICAgICAgICAgPEluYm91bmRU
ZW1wbGF0ZU1vZGFsCisgICAgICAgICAgICBvcGVuPXt0ZW1wbGF0ZU9wZW59CisgICAgICAgICAg
ICBvbkNsb3NlPXsoKSA9PiBzZXRUZW1wbGF0ZU9wZW4oZmFsc2UpfQorICAgICAgICAgICAgdXNl
ZFBvcnRzPXt0ZW1wbGF0ZVVzZWRQb3J0c30KKyAgICAgICAgICAgIG9uQ3JlYXRlZD17cmVmcmVz
aH0KKyAgICAgICAgICAvPgorICAgICAgICA8L0xhenlNb3VudD4KICAgICAgICAgPExhenlNb3Vu
dCB3aGVuPXtmb3JtT3Blbn0+CiAgICAgICAgICAgPEluYm91bmRGb3JtTW9kYWwKICAgICAgICAg
ICAgIG9wZW49e2Zvcm1PcGVufQpkaWZmIC0tZ2l0IGEvZnJvbnRlbmQvc3JjL3BhZ2VzL2luYm91
bmRzL2xpc3QvSW5ib3VuZExpc3QudHN4IGIvZnJvbnRlbmQvc3JjL3BhZ2VzL2luYm91bmRzL2xp
c3QvSW5ib3VuZExpc3QudHN4CmluZGV4IGJhZDkxNDQuLmI5ZmVhYzAgMTAwNjQ0Ci0tLSBhL2Zy
b250ZW5kL3NyYy9wYWdlcy9pbmJvdW5kcy9saXN0L0luYm91bmRMaXN0LnRzeAorKysgYi9mcm9u
dGVuZC9zcmMvcGFnZXMvaW5ib3VuZHMvbGlzdC9JbmJvdW5kTGlzdC50c3gKQEAgLTI1LDYgKzI1
LDcgQEAgaW1wb3J0IHsKICAgSW5mb0NpcmNsZU91dGxpbmVkLAogICBEZWxldGVPdXRsaW5lZCwK
ICAgU2VhcmNoT3V0bGluZWQsCisgIFRodW5kZXJib2x0T3V0bGluZWQsCiB9IGZyb20gJ0BhbnQt
ZGVzaWduL2ljb25zJzsKIAogaW1wb3J0IHsgSHR0cFV0aWwgfSBmcm9tICdAL3V0aWxzJzsKQEAg
LTYxLDYgKzYyLDcgQEAgZXhwb3J0IGRlZmF1bHQgZnVuY3Rpb24gSW5ib3VuZExpc3QoewogICBo
YXNBY3RpdmVOb2RlLAogICBob3N0cywKICAgb25BZGRJbmJvdW5kLAorICBvbk9wZW5UZW1wbGF0
ZSwKICAgb25HZW5lcmFsQWN0aW9uLAogICBvblJvd0FjdGlvbiwKICAgb25CdWxrRGVsZXRlLApA
QCAtMjMwLDYgKzIzMiwxNiBAQCBleHBvcnQgZGVmYXVsdCBmdW5jdGlvbiBJbmJvdW5kTGlzdCh7
CiAgICAgICAgICAgPgogICAgICAgICAgICAgeyFpc01vYmlsZSAmJiB0KCdwYWdlcy5pbmJvdW5k
cy5hZGRJbmJvdW5kJyl9CiAgICAgICAgICAgPC9CdXR0b24+CisgICAgICAgICAge29uT3BlblRl
bXBsYXRlICYmICgKKyAgICAgICAgICAgIDxCdXR0b24KKyAgICAgICAgICAgICAgdHlwZT0icHJp
bWFyeSIKKyAgICAgICAgICAgICAgb25DbGljaz17b25PcGVuVGVtcGxhdGV9CisgICAgICAgICAg
ICAgIGljb249ezxUaHVuZGVyYm9sdE91dGxpbmVkIGFyaWEtaGlkZGVuIC8+fQorICAgICAgICAg
ICAgICBhcmlhLWxhYmVsPXt0KCdwYWdlcy5pbmJvdW5kcy50cGwudGl0bGUnKX0KKyAgICAgICAg
ICAgID4KKyAgICAgICAgICAgICAgeyFpc01vYmlsZSAmJiB0KCdwYWdlcy5pbmJvdW5kcy50cGwu
dGl0bGUnKX0KKyAgICAgICAgICAgIDwvQnV0dG9uPgorICAgICAgICAgICl9CiAgICAgICAgICAg
PERyb3Bkb3duIHRyaWdnZXI9e1snY2xpY2snXX0gbWVudT17Z2VuZXJhbEFjdGlvbnNNZW51fT4K
ICAgICAgICAgICAgIDxCdXR0b24KICAgICAgICAgICAgICAgdHlwZT0icHJpbWFyeSIKZGlmZiAt
LWdpdCBhL2Zyb250ZW5kL3NyYy9wYWdlcy9pbmJvdW5kcy9saXN0L3R5cGVzLnRzIGIvZnJvbnRl
bmQvc3JjL3BhZ2VzL2luYm91bmRzL2xpc3QvdHlwZXMudHMKaW5kZXggYWI3NmUzMy4uYjE4Y2Nm
NSAxMDA2NDQKLS0tIGEvZnJvbnRlbmQvc3JjL3BhZ2VzL2luYm91bmRzL2xpc3QvdHlwZXMudHMK
KysrIGIvZnJvbnRlbmQvc3JjL3BhZ2VzL2luYm91bmRzL2xpc3QvdHlwZXMudHMKQEAgLTgwLDYg
KzgwLDcgQEAgZXhwb3J0IGludGVyZmFjZSBJbmJvdW5kTGlzdFByb3BzIHsKICAgaGFzQWN0aXZl
Tm9kZTogYm9vbGVhbjsKICAgaG9zdHM6IEhvc3RSZWNvcmRbXTsKICAgb25BZGRJbmJvdW5kOiAo
KSA9PiB2b2lkOworICBvbk9wZW5UZW1wbGF0ZT86ICgpID0+IHZvaWQ7CiAgIG9uR2VuZXJhbEFj
dGlvbjogKGtleTogR2VuZXJhbEFjdGlvbikgPT4gdm9pZDsKICAgb25Sb3dBY3Rpb246IChhY3Rp
b246IHsga2V5OiBSb3dBY3Rpb247IGRiSW5ib3VuZDogREJJbmJvdW5kUmVjb3JkIH0pID0+IHZv
aWQ7CiAgIG9uQnVsa0RlbGV0ZTogKGlkczogbnVtYmVyW10pID0+IFByb21pc2U8Ym9vbGVhbj47
CmRpZmYgLS1naXQgYS9mcm9udGVuZC9zcmMvcGFnZXMvaW5kZXgvQmFja3VwTW9kYWwudHN4IGIv
ZnJvbnRlbmQvc3JjL3BhZ2VzL2luZGV4L0JhY2t1cE1vZGFsLnRzeAppbmRleCA0NzNkMzA1Li4z
ZjZiYWE0IDEwMDY0NAotLS0gYS9mcm9udGVuZC9zcmMvcGFnZXMvaW5kZXgvQmFja3VwTW9kYWwu
dHN4CisrKyBiL2Zyb250ZW5kL3NyYy9wYWdlcy9pbmRleC9CYWNrdXBNb2RhbC50c3gKQEAgLTEs
NyArMSw3IEBACiBpbXBvcnQgeyB1c2VTdGF0ZSB9IGZyb20gJ3JlYWN0JzsKIGltcG9ydCB7IHVz
ZVRyYW5zbGF0aW9uIH0gZnJvbSAncmVhY3QtaTE4bmV4dCc7CiBpbXBvcnQgeyBCdXR0b24sIENo
ZWNrYm94LCBNb2RhbCB9IGZyb20gJ2FudGQnOwotaW1wb3J0IHsgRG93bmxvYWRPdXRsaW5lZCwg
VXBsb2FkT3V0bGluZWQgfSBmcm9tICdAYW50LWRlc2lnbi9pY29ucyc7CitpbXBvcnQgeyBEb3du
bG9hZE91dGxpbmVkLCBIaXN0b3J5T3V0bGluZWQsIFVwbG9hZE91dGxpbmVkIH0gZnJvbSAnQGFu
dC1kZXNpZ24vaWNvbnMnOwogCiBpbXBvcnQgeyBIdHRwVXRpbCwgUHJvbWlzZVV0aWwgfSBmcm9t
ICdAL3V0aWxzJzsKIGltcG9ydCAnLi9CYWNrdXBNb2RhbC5jc3MnOwpAQCAtMTEsNiArMTEsMTUg
QEAgaW50ZXJmYWNlIEJ1c3lFdmVudCB7CiAgIHRpcD86IHN0cmluZzsKIH0KIAoraW50ZXJmYWNl
IExlZ2FjeUltcG9ydFJlcG9ydCB7CisgIGluYm91bmRzOiBudW1iZXI7CisgIGNlcnRzQ3JlYXRl
ZDogc3RyaW5nW107CisgIHBvcnRzT3BlbmVkOiBzdHJpbmdbXTsKKyAgcGFuZWxQb3J0OiBudW1i
ZXI7CisgIHBhbmVsUGF0aDogc3RyaW5nOworICBwYW5lbFRsczogYm9vbGVhbjsKK30KKwogaW50
ZXJmYWNlIEJhY2t1cE1vZGFsUHJvcHMgewogICBvcGVuOiBib29sZWFuOwogICBiYXNlUGF0aDog
c3RyaW5nOwpAQCAtNjcsNiArNzYsNTMgQEAgZXhwb3J0IGRlZmF1bHQgZnVuY3Rpb24gQmFja3Vw
TW9kYWwoewogICAgIGZpbGVJbnB1dC5jbGljaygpOwogICB9CiAKKyAgLy8gT25lLXN0ZXAgaW1w
b3J0IG9mIGFuIG9sZGVyIHBhbmVsJ3MgeC11aS5kYjogdGFrZXMgdGhlIG9sZCBwYW5lbCBhZGRy
ZXNzIGFuZAorICAvLyBsb2dpbnMsIHJlcGxhY2VzIG1pc3NpbmcgY2VydGlmaWNhdGUgZmlsZXMg
YW5kIG9wZW5zIHRoZSBwb3J0cywgdGhlbiBmb2xsb3dzIHRoZSBwYW5lbC4KKyAgZnVuY3Rpb24g
aW1wb3J0TGVnYWN5RGIoKSB7CisgICAgY29uc3QgZmlsZUlucHV0ID0gZG9jdW1lbnQuY3JlYXRl
RWxlbWVudCgnaW5wdXQnKTsKKyAgICBmaWxlSW5wdXQudHlwZSA9ICdmaWxlJzsKKyAgICBmaWxl
SW5wdXQuYWNjZXB0ID0gJy5kYic7CisgICAgZmlsZUlucHV0LmFkZEV2ZW50TGlzdGVuZXIoJ2No
YW5nZScsIGFzeW5jIChlKSA9PiB7CisgICAgICBjb25zdCBkYkZpbGUgPSAoZS50YXJnZXQgYXMg
SFRNTElucHV0RWxlbWVudCkuZmlsZXM/LlswXTsKKyAgICAgIGlmICghZGJGaWxlKSByZXR1cm47
CisKKyAgICAgIGNvbnN0IGZvcm1EYXRhID0gbmV3IEZvcm1EYXRhKCk7CisgICAgICBmb3JtRGF0
YS5hcHBlbmQoJ2RiJywgZGJGaWxlKTsKKyAgICAgIGZvcm1EYXRhLmFwcGVuZCgna2VlcEhvc3RT
ZXR0aW5ncycsICdmYWxzZScpOworCisgICAgICBvbkNsb3NlKCk7CisgICAgICBvbkJ1c3koeyBi
dXN5OiB0cnVlLCB0aXA6IGAke3QoJ3BhZ2VzLmluZGV4LmxlZ2FjeUltcG9ydCcpfeKApmAgfSk7
CisKKyAgICAgIGNvbnN0IHVwbG9hZCA9IGF3YWl0IEh0dHBVdGlsLnBvc3Q8TGVnYWN5SW1wb3J0
UmVwb3J0PigKKyAgICAgICAgJy9wYW5lbC9hcGkvc2VydmVyL2ltcG9ydExlZ2FjeURCJywKKyAg
ICAgICAgZm9ybURhdGEsCisgICAgICAgIHsgaGVhZGVyczogeyAnQ29udGVudC1UeXBlJzogJ211
bHRpcGFydC9mb3JtLWRhdGEnIH0gfSwKKyAgICAgICk7CisgICAgICBpZiAoIXVwbG9hZD8uc3Vj
Y2VzcykgeworICAgICAgICBvbkJ1c3koeyBidXN5OiBmYWxzZSB9KTsKKyAgICAgICAgcmV0dXJu
OworICAgICAgfQorICAgICAgY29uc3QgciA9IHVwbG9hZC5vYmo7CisgICAgICBjb25zdCBwb3J0
ID0gcj8ucGFuZWxQb3J0IHx8IE51bWJlcih3aW5kb3cubG9jYXRpb24ucG9ydCkgfHwgMDsKKyAg
ICAgIGNvbnN0IHBhdGggPSByPy5wYW5lbFBhdGggfHwgJy8nOworICAgICAgY29uc3Qgc2NoZW1l
ID0gcj8ucGFuZWxUbHMgPyAnaHR0cHMnIDogJ2h0dHAnOworICAgICAgY29uc3QgdGFyZ2V0ID0g
YCR7c2NoZW1lfTovLyR7d2luZG93LmxvY2F0aW9uLmhvc3RuYW1lfSR7cG9ydCA/IGA6JHtwb3J0
fWAgOiAnJ30ke3BhdGh9YDsKKyAgICAgIG9uQnVzeSh7CisgICAgICAgIGJ1c3k6IHRydWUsCisg
ICAgICAgIHRpcDogdCgncGFnZXMuaW5kZXgubGVnYWN5SW1wb3J0RG9uZScsIHsKKyAgICAgICAg
ICBpbmJvdW5kczogcj8uaW5ib3VuZHMgPz8gMCwKKyAgICAgICAgICBjZXJ0czogcj8uY2VydHND
cmVhdGVkPy5sZW5ndGggPz8gMCwKKyAgICAgICAgICBwb3J0czogcj8ucG9ydHNPcGVuZWQ/Lmxl
bmd0aCA/PyAwLAorICAgICAgICAgIHVybDogdGFyZ2V0LAorICAgICAgICB9KSwKKyAgICAgIH0p
OworICAgICAgLy8gVGhlIHBhbmVsIHJlc3RhcnRzIG9uIHRoZSBpbXBvcnRlZCBwb3J0L3BhdGg7
IGdpdmUgaXQgdGltZSwgdGhlbiBmb2xsb3cgaXQuCisgICAgICBhd2FpdCBQcm9taXNlVXRpbC5z
bGVlcCg5MDAwKTsKKyAgICAgIHdpbmRvdy5sb2NhdGlvbi5ocmVmID0gdGFyZ2V0OworICAgIH0p
OworICAgIGZpbGVJbnB1dC5jbGljaygpOworICB9CisKICAgcmV0dXJuICgKICAgICA8TW9kYWwg
b3Blbj17b3Blbn0gdGl0bGU9e3QoJ3BhZ2VzLmluZGV4LmJhY2t1cFRpdGxlJyl9IGZvb3Rlcj17
bnVsbH0gb25DYW5jZWw9e29uQ2xvc2V9PgogICAgICAge2lzUG9zdGdyZXMgJiYgKApAQCAtMTI0
LDYgKzE4MCwyMSBAQCBleHBvcnQgZGVmYXVsdCBmdW5jdGlvbiBCYWNrdXBNb2RhbCh7CiAgICAg
ICAgICAgLz4KICAgICAgICAgPC9kaXY+CiAKKyAgICAgICAgeyFpc1Bvc3RncmVzICYmICgKKyAg
ICAgICAgICA8ZGl2IGNsYXNzTmFtZT0iYmFja3VwLWl0ZW0iPgorICAgICAgICAgICAgPGRpdiBj
bGFzc05hbWU9ImJhY2t1cC1tZXRhIj4KKyAgICAgICAgICAgICAgPGRpdiBjbGFzc05hbWU9ImJh
Y2t1cC10aXRsZSI+e3QoJ3BhZ2VzLmluZGV4LmxlZ2FjeUltcG9ydCcpfTwvZGl2PgorICAgICAg
ICAgICAgICA8ZGl2IGNsYXNzTmFtZT0iYmFja3VwLWRlc2NyaXB0aW9uIj57dCgncGFnZXMuaW5k
ZXgubGVnYWN5SW1wb3J0RGVzYycpfTwvZGl2PgorICAgICAgICAgICAgPC9kaXY+CisgICAgICAg
ICAgICA8QnV0dG9uCisgICAgICAgICAgICAgIHR5cGU9InByaW1hcnkiCisgICAgICAgICAgICAg
IGFyaWEtbGFiZWw9e3QoJ3BhZ2VzLmluZGV4LmxlZ2FjeUltcG9ydCcpfQorICAgICAgICAgICAg
ICBvbkNsaWNrPXtpbXBvcnRMZWdhY3lEYn0KKyAgICAgICAgICAgICAgaWNvbj17PEhpc3RvcnlP
dXRsaW5lZCBhcmlhLWhpZGRlbiAvPn0KKyAgICAgICAgICAgIC8+CisgICAgICAgICAgPC9kaXY+
CisgICAgICAgICl9CisKICAgICAgICAgPGRpdiBjbGFzc05hbWU9ImJhY2t1cC1pdGVtIj4KICAg
ICAgICAgICA8ZGl2IGNsYXNzTmFtZT0iYmFja3VwLW1ldGEiPgogICAgICAgICAgICAgPENoZWNr
Ym94CmRpZmYgLS1naXQgYS9mcm9udGVuZC9zcmMvcGFnZXMvaW5kZXgvRG9tYWluTW9kYWwudHN4
IGIvZnJvbnRlbmQvc3JjL3BhZ2VzL2luZGV4L0RvbWFpbk1vZGFsLnRzeApuZXcgZmlsZSBtb2Rl
IDEwMDY0NAppbmRleCAwMDAwMDAwLi42NjM2NjQzCi0tLSAvZGV2L251bGwKKysrIGIvZnJvbnRl
bmQvc3JjL3BhZ2VzL2luZGV4L0RvbWFpbk1vZGFsLnRzeApAQCAtMCwwICsxLDM1MyBAQAoraW1w
b3J0IHsgdXNlQ2FsbGJhY2ssIHVzZUVmZmVjdCwgdXNlUmVmLCB1c2VTdGF0ZSB9IGZyb20gInJl
YWN0IjsKK2ltcG9ydCB7IHVzZVRyYW5zbGF0aW9uIH0gZnJvbSAicmVhY3QtaTE4bmV4dCI7Citp
bXBvcnQgeworICBBbGVydCwKKyAgQnV0dG9uLAorICBEZXNjcmlwdGlvbnMsCisgIElucHV0LAor
ICBNb2RhbCwKKyAgU3BhY2UsCisgIFNwaW4sCisgIFRhZywKKyAgVHlwb2dyYXBoeSwKK30gZnJv
bSAiYW50ZCI7CitpbXBvcnQgeworICBHbG9iYWxPdXRsaW5lZCwKKyAgU2FmZXR5Q2VydGlmaWNh
dGVPdXRsaW5lZCwKKyAgU2VhcmNoT3V0bGluZWQsCit9IGZyb20gIkBhbnQtZGVzaWduL2ljb25z
IjsKKworaW1wb3J0IHsgSHR0cFV0aWwgfSBmcm9tICJAL3V0aWxzIjsKKworaW50ZXJmYWNlIEtp
dEpvYiB7CisgIHN0YXRlOiAiIiB8ICJxdWV1ZWQiIHwgInJ1bm5pbmciIHwgIm9rIiB8ICJmYWls
IjsKKyAgZG9tYWluOiBzdHJpbmc7CisgIG1lc3NhZ2U6IHN0cmluZzsKKyAgbG9nOiBzdHJpbmc7
CisgIHRpbWU6IG51bWJlcjsKK30KKworaW50ZXJmYWNlIEtpdERvbWFpbkluZm8geworICBhdmFp
bGFibGU6IGJvb2xlYW47CisgIGRvbWFpbjogc3RyaW5nOworICBjZXJ0U3ViamVjdDogc3RyaW5n
OworICBjZXJ0SXNzdWVyOiBzdHJpbmc7CisgIGNlcnROYW1lczogc3RyaW5nW10gfCBudWxsOwor
ICBjZXJ0Tm90QWZ0ZXI6IG51bWJlcjsKKyAgdHJ1c3RlZDogYm9vbGVhbjsKKyAgc2VydmVySXA6
IHN0cmluZzsKKyAgam9iOiBLaXRKb2I7Cit9CisKK2ludGVyZmFjZSBLaXREb21haW5DaGVjayB7
CisgIGRvbWFpbjogc3RyaW5nOworICByZXNvbHZlZDogc3RyaW5nW107CisgIHNlcnZlcklwOiBz
dHJpbmc7CisgIG1hdGNoOiBib29sZWFuOworfQorCitpbnRlcmZhY2UgRG9tYWluTW9kYWxQcm9w
cyB7CisgIG9wZW46IGJvb2xlYW47CisgIG9uQ2xvc2U6ICgpID0+IHZvaWQ7Cit9CisKKy8vIFRo
ZSBVUkwgdGhlIHBhbmVsIHdpbGwgYW5zd2VyIG9uIG9uY2UgaXQgc2VydmVzIHRoZSBnaXZlbiBk
b21haW4uCitleHBvcnQgZnVuY3Rpb24gcGFuZWxVcmxGb3IoZG9tYWluOiBzdHJpbmcpOiBzdHJp
bmcgeworICBjb25zdCBwb3J0ID0gd2luZG93LmxvY2F0aW9uLnBvcnQgPyBgOiR7d2luZG93Lmxv
Y2F0aW9uLnBvcnR9YCA6ICIiOworICBjb25zdCBiYXNlID0gd2luZG93LlhfVUlfQkFTRV9QQVRI
IHx8ICIvIjsKKyAgcmV0dXJuIGBodHRwczovLyR7ZG9tYWlufSR7cG9ydH0ke2Jhc2Uuc3RhcnRz
V2l0aCgiLyIpID8gYmFzZSA6IGAvJHtiYXNlfWB9YDsKK30KKworZXhwb3J0IGRlZmF1bHQgZnVu
Y3Rpb24gRG9tYWluTW9kYWwoeyBvcGVuLCBvbkNsb3NlIH06IERvbWFpbk1vZGFsUHJvcHMpIHsK
KyAgY29uc3QgeyB0IH0gPSB1c2VUcmFuc2xhdGlvbigpOworICBjb25zdCBbaW5mbywgc2V0SW5m
b10gPSB1c2VTdGF0ZTxLaXREb21haW5JbmZvIHwgbnVsbD4obnVsbCk7CisgIGNvbnN0IFtkb21h
aW4sIHNldERvbWFpbl0gPSB1c2VTdGF0ZSgiIik7CisgIGNvbnN0IFtjaGVjaywgc2V0Q2hlY2td
ID0gdXNlU3RhdGU8S2l0RG9tYWluQ2hlY2sgfCBudWxsPihudWxsKTsKKyAgY29uc3QgW2NoZWNr
aW5nLCBzZXRDaGVja2luZ10gPSB1c2VTdGF0ZShmYWxzZSk7CisgIGNvbnN0IFtzdWJtaXR0aW5n
LCBzZXRTdWJtaXR0aW5nXSA9IHVzZVN0YXRlKGZhbHNlKTsKKyAgY29uc3QgW3dhdGNoaW5nLCBz
ZXRXYXRjaGluZ10gPSB1c2VTdGF0ZShmYWxzZSk7CisgIGNvbnN0IHRpbWVyID0gdXNlUmVmPG51
bWJlciB8IHVuZGVmaW5lZD4odW5kZWZpbmVkKTsKKworICBjb25zdCBsb2FkID0gdXNlQ2FsbGJh
Y2soYXN5bmMgKCkgPT4geworICAgIC8vIFRoZSBwYW5lbCByZXN0YXJ0cyBhdCB0aGUgZW5kIG9m
IGEgY2hhbmdlLCBzbyBmYWlsZWQgcG9sbHMgYXJlIGV4cGVjdGVkLgorICAgIGNvbnN0IG1zZyA9
IGF3YWl0IEh0dHBVdGlsLmdldDxLaXREb21haW5JbmZvPigKKyAgICAgICIvcGFuZWwvYXBpL3Nl
cnZlci9raXREb21haW4iLAorICAgICAgdW5kZWZpbmVkLAorICAgICAgeworICAgICAgICBzaWxl
bnQ6IHRydWUsCisgICAgICB9LAorICAgICk7CisgICAgaWYgKG1zZz8uc3VjY2VzcyAmJiBtc2cu
b2JqKSB7CisgICAgICBzZXRJbmZvKG1zZy5vYmopOworICAgICAgcmV0dXJuIG1zZy5vYmo7Cisg
ICAgfQorICAgIHJldHVybiBudWxsOworICB9LCBbXSk7CisKKyAgdXNlRWZmZWN0KCgpID0+IHsK
KyAgICBpZiAoIW9wZW4pIHJldHVybjsKKyAgICB2b2lkIGxvYWQoKTsKKyAgfSwgW29wZW4sIGxv
YWRdKTsKKworICAvLyBQb2xsIHdoaWxlIGEgY2hhbmdlIGlzIHF1ZXVlZCBvciBydW5uaW5nLgor
ICB1c2VFZmZlY3QoKCkgPT4geworICAgIGNvbnN0IHN0YXRlID0gaW5mbz8uam9iPy5zdGF0ZTsK
KyAgICBjb25zdCBidXN5ID0gc3RhdGUgPT09ICJxdWV1ZWQiIHx8IHN0YXRlID09PSAicnVubmlu
ZyI7CisgICAgaWYgKCFvcGVuIHx8ICEoYnVzeSB8fCB3YXRjaGluZykpIHJldHVybjsKKyAgICB0
aW1lci5jdXJyZW50ID0gd2luZG93LnNldFRpbWVvdXQoYXN5bmMgKCkgPT4geworICAgICAgY29u
c3QgbmV4dCA9IGF3YWl0IGxvYWQoKTsKKyAgICAgIGNvbnN0IHMgPSBuZXh0Py5qb2I/LnN0YXRl
OworICAgICAgaWYgKHMgPT09ICJvayIgfHwgcyA9PT0gImZhaWwiKSBzZXRXYXRjaGluZyhmYWxz
ZSk7CisgICAgICBlbHNlIGlmICghbmV4dCkgc2V0SW5mbygoY3VyKSA9PiAoY3VyID8geyAuLi5j
dXIgfSA6IGN1cikpOyAvLyByZXRyeSB3aGlsZSB0aGUgcGFuZWwgcmVzdGFydHMKKyAgICB9LCAz
MDAwKTsKKyAgICByZXR1cm4gKCkgPT4gd2luZG93LmNsZWFyVGltZW91dCh0aW1lci5jdXJyZW50
KTsKKyAgfSwgW29wZW4sIGluZm8sIHdhdGNoaW5nLCBsb2FkXSk7CisKKyAgYXN5bmMgZnVuY3Rp
b24gcnVuQ2hlY2soKSB7CisgICAgaWYgKCFkb21haW4udHJpbSgpKSByZXR1cm47CisgICAgc2V0
Q2hlY2tpbmcodHJ1ZSk7CisgICAgY29uc3QgbXNnID0gYXdhaXQgSHR0cFV0aWwucG9zdDxLaXRE
b21haW5DaGVjaz4oCisgICAgICAiL3BhbmVsL2FwaS9zZXJ2ZXIva2l0RG9tYWluQ2hlY2siLAor
ICAgICAgeworICAgICAgICBkb21haW46IGRvbWFpbi50cmltKCksCisgICAgICB9LAorICAgICk7
CisgICAgc2V0Q2hlY2tpbmcoZmFsc2UpOworICAgIHNldENoZWNrKG1zZz8uc3VjY2VzcyAmJiBt
c2cub2JqID8gbXNnLm9iaiA6IG51bGwpOworICB9CisKKyAgYXN5bmMgZnVuY3Rpb24gYXBwbHko
KSB7CisgICAgaWYgKCFjaGVjaz8ubWF0Y2gpIHJldHVybjsKKyAgICBzZXRTdWJtaXR0aW5nKHRy
dWUpOworICAgIGNvbnN0IG1zZyA9IGF3YWl0IEh0dHBVdGlsLnBvc3QoCisgICAgICAiL3BhbmVs
L2FwaS9zZXJ2ZXIva2l0RG9tYWluIiwKKyAgICAgIHsgZG9tYWluOiBjaGVjay5kb21haW4gfSwK
KyAgICAgIHsKKyAgICAgICAgc2lsZW50U3VjY2VzczogdHJ1ZSwKKyAgICAgIH0sCisgICAgKTsK
KyAgICBzZXRTdWJtaXR0aW5nKGZhbHNlKTsKKyAgICBpZiAobXNnPy5zdWNjZXNzKSB7CisgICAg
ICBzZXRXYXRjaGluZyh0cnVlKTsKKyAgICAgIHNldEluZm8oKGN1cikgPT4KKyAgICAgICAgY3Vy
CisgICAgICAgICAgPyB7CisgICAgICAgICAgICAgIC4uLmN1ciwKKyAgICAgICAgICAgICAgam9i
OiB7CisgICAgICAgICAgICAgICAgc3RhdGU6ICJxdWV1ZWQiLAorICAgICAgICAgICAgICAgIGRv
bWFpbjogY2hlY2suZG9tYWluLAorICAgICAgICAgICAgICAgIG1lc3NhZ2U6ICIiLAorICAgICAg
ICAgICAgICAgIGxvZzogIiIsCisgICAgICAgICAgICAgICAgdGltZTogMCwKKyAgICAgICAgICAg
ICAgfSwKKyAgICAgICAgICAgIH0KKyAgICAgICAgICA6IGN1ciwKKyAgICAgICk7CisgICAgfQor
ICB9CisKKyAgY29uc3Qgam9iID0gaW5mbz8uam9iOworICBjb25zdCBidXN5ID0KKyAgICBqb2I/
LnN0YXRlID09PSAicXVldWVkIiB8fCBqb2I/LnN0YXRlID09PSAicnVubmluZyIgfHwgc3VibWl0
dGluZzsKKyAgY29uc3QgaXAgPSBjaGVjaz8uc2VydmVySXAgfHwgaW5mbz8uc2VydmVySXAgfHwg
Ij8iOworCisgIGxldCBjZXJ0VGFnID0gPFRhZz57dCgicGFnZXMuaW5kZXgua2l0RG9tYWluLmNl
cnRNaXNzaW5nIil9PC9UYWc+OworICBpZiAoaW5mbz8uY2VydE5vdEFmdGVyKSB7CisgICAgY29u
c3QgZGF0ZSA9IG5ldyBEYXRlKGluZm8uY2VydE5vdEFmdGVyICogMTAwMCkudG9Mb2NhbGVEYXRl
U3RyaW5nKCk7CisgICAgY2VydFRhZyA9ICgKKyAgICAgIDxTcGFjZSBzaXplPXs0fSB3cmFwPgor
ICAgICAgICB7aW5mby50cnVzdGVkID8gKAorICAgICAgICAgIDxUYWcgY29sb3I9InN1Y2Nlc3Mi
PgorICAgICAgICAgICAge3QoInBhZ2VzLmluZGV4LmtpdERvbWFpbi5jZXJ0VHJ1c3RlZCIsIHsK
KyAgICAgICAgICAgICAgaXNzdWVyOiBpbmZvLmNlcnRJc3N1ZXIsCisgICAgICAgICAgICB9KX0K
KyAgICAgICAgICA8L1RhZz4KKyAgICAgICAgKSA6ICgKKyAgICAgICAgICA8VGFnIGNvbG9yPSJ3
YXJuaW5nIj57dCgicGFnZXMuaW5kZXgua2l0RG9tYWluLmNlcnRTZWxmIil9PC9UYWc+CisgICAg
ICAgICl9CisgICAgICAgIDxUeXBvZ3JhcGh5LlRleHQgdHlwZT0ic2Vjb25kYXJ5Ij4KKyAgICAg
ICAgICB7dCgicGFnZXMuaW5kZXgua2l0RG9tYWluLmV4cGlyZXMiLCB7IGRhdGUgfSl9CisgICAg
ICAgIDwvVHlwb2dyYXBoeS5UZXh0PgorICAgICAgPC9TcGFjZT4KKyAgICApOworICB9CisKKyAg
cmV0dXJuICgKKyAgICA8TW9kYWwKKyAgICAgIG9wZW49e29wZW59CisgICAgICB0aXRsZT17Cisg
ICAgICAgIDxTcGFjZT4KKyAgICAgICAgICA8U2FmZXR5Q2VydGlmaWNhdGVPdXRsaW5lZCAvPgor
ICAgICAgICAgIHt0KCJwYWdlcy5pbmRleC5raXREb21haW4udGl0bGUiKX0KKyAgICAgICAgPC9T
cGFjZT4KKyAgICAgIH0KKyAgICAgIGZvb3Rlcj17bnVsbH0KKyAgICAgIG9uQ2FuY2VsPXtvbkNs
b3NlfQorICAgICAgd2lkdGg9ezU2MH0KKyAgICAgIGRlc3Ryb3lPbkhpZGRlbgorICAgID4KKyAg
ICAgIHshaW5mbyA/ICgKKyAgICAgICAgPGRpdiBzdHlsZT17eyB0ZXh0QWxpZ246ICJjZW50ZXIi
LCBwYWRkaW5nOiAyNCB9fT4KKyAgICAgICAgICA8U3BpbiAvPgorICAgICAgICA8L2Rpdj4KKyAg
ICAgICkgOiAoCisgICAgICAgIDxTcGFjZSBkaXJlY3Rpb249InZlcnRpY2FsIiBzaXplPSJtaWRk
bGUiIHN0eWxlPXt7IHdpZHRoOiAiMTAwJSIgfX0+CisgICAgICAgICAgPERlc2NyaXB0aW9ucyBz
aXplPSJzbWFsbCIgY29sdW1uPXsxfSBib3JkZXJlZD4KKyAgICAgICAgICAgIDxEZXNjcmlwdGlv
bnMuSXRlbSBsYWJlbD17dCgicGFnZXMuaW5kZXgua2l0RG9tYWluLmN1cnJlbnQiKX0+CisgICAg
ICAgICAgICAgIHtpbmZvLmRvbWFpbiA/ICgKKyAgICAgICAgICAgICAgICA8VHlwb2dyYXBoeS5U
ZXh0IHN0cm9uZz57aW5mby5kb21haW59PC9UeXBvZ3JhcGh5LlRleHQ+CisgICAgICAgICAgICAg
ICkgOiAoCisgICAgICAgICAgICAgICAgdCgicGFnZXMuaW5kZXgua2l0RG9tYWluLm5vbmUiKQor
ICAgICAgICAgICAgICApfQorICAgICAgICAgICAgPC9EZXNjcmlwdGlvbnMuSXRlbT4KKyAgICAg
ICAgICAgIDxEZXNjcmlwdGlvbnMuSXRlbSBsYWJlbD17dCgicGFnZXMuaW5kZXgua2l0RG9tYWlu
LmNlcnQiKX0+CisgICAgICAgICAgICAgIHtjZXJ0VGFnfQorICAgICAgICAgICAgPC9EZXNjcmlw
dGlvbnMuSXRlbT4KKyAgICAgICAgICAgIDxEZXNjcmlwdGlvbnMuSXRlbSBsYWJlbD17dCgicGFn
ZXMuaW5kZXgua2l0RG9tYWluLnNlcnZlcklwIil9PgorICAgICAgICAgICAgICA8VHlwb2dyYXBo
eS5UZXh0IGNvcHlhYmxlPntpbmZvLnNlcnZlcklwIHx8ICItIn08L1R5cG9ncmFwaHkuVGV4dD4K
KyAgICAgICAgICAgIDwvRGVzY3JpcHRpb25zLkl0ZW0+CisgICAgICAgICAgPC9EZXNjcmlwdGlv
bnM+CisKKyAgICAgICAgICB7IWluZm8uYXZhaWxhYmxlICYmICgKKyAgICAgICAgICAgIDxBbGVy
dAorICAgICAgICAgICAgICB0eXBlPSJ3YXJuaW5nIgorICAgICAgICAgICAgICBzaG93SWNvbgor
ICAgICAgICAgICAgICB0aXRsZT17dCgicGFnZXMuaW5kZXgua2l0RG9tYWluLnVuYXZhaWxhYmxl
Iil9CisgICAgICAgICAgICAvPgorICAgICAgICAgICl9CisKKyAgICAgICAgICB7am9iPy5zdGF0
ZSA9PT0gInF1ZXVlZCIgJiYgKAorICAgICAgICAgICAgPEFsZXJ0CisgICAgICAgICAgICAgIHR5
cGU9ImluZm8iCisgICAgICAgICAgICAgIHNob3dJY29uCisgICAgICAgICAgICAgIGljb249ezxT
cGluIHNpemU9InNtYWxsIiAvPn0KKyAgICAgICAgICAgICAgdGl0bGU9e3QoInBhZ2VzLmluZGV4
LmtpdERvbWFpbi5xdWV1ZWQiKX0KKyAgICAgICAgICAgIC8+CisgICAgICAgICAgKX0KKyAgICAg
ICAgICB7am9iPy5zdGF0ZSA9PT0gInJ1bm5pbmciICYmICgKKyAgICAgICAgICAgIDxBbGVydAor
ICAgICAgICAgICAgICB0eXBlPSJpbmZvIgorICAgICAgICAgICAgICBzaG93SWNvbgorICAgICAg
ICAgICAgICBpY29uPXs8U3BpbiBzaXplPSJzbWFsbCIgLz59CisgICAgICAgICAgICAgIHRpdGxl
PXt0KCJwYWdlcy5pbmRleC5raXREb21haW4ucnVubmluZyIsIHsgZG9tYWluOiBqb2IuZG9tYWlu
IH0pfQorICAgICAgICAgICAgLz4KKyAgICAgICAgICApfQorICAgICAgICAgIHtqb2I/LnN0YXRl
ID09PSAib2siICYmICgKKyAgICAgICAgICAgIDxBbGVydAorICAgICAgICAgICAgICB0eXBlPSJz
dWNjZXNzIgorICAgICAgICAgICAgICBzaG93SWNvbgorICAgICAgICAgICAgICB0aXRsZT17dCgi
cGFnZXMuaW5kZXgua2l0RG9tYWluLm9rIiwgeyBkb21haW46IGpvYi5kb21haW4gfSl9CisgICAg
ICAgICAgICAgIGRlc2NyaXB0aW9uPXsKKyAgICAgICAgICAgICAgICA8U3BhY2UgZGlyZWN0aW9u
PSJ2ZXJ0aWNhbCIgc2l6ZT17NH0+CisgICAgICAgICAgICAgICAgICA8VHlwb2dyYXBoeS5UZXh0
IGNvcHlhYmxlIGNvZGU+CisgICAgICAgICAgICAgICAgICAgIHtwYW5lbFVybEZvcihqb2IuZG9t
YWluKX0KKyAgICAgICAgICAgICAgICAgIDwvVHlwb2dyYXBoeS5UZXh0PgorICAgICAgICAgICAg
ICAgICAgPEJ1dHRvbgorICAgICAgICAgICAgICAgICAgICB0eXBlPSJwcmltYXJ5IgorICAgICAg
ICAgICAgICAgICAgICBzaXplPSJzbWFsbCIKKyAgICAgICAgICAgICAgICAgICAgaHJlZj17cGFu
ZWxVcmxGb3Ioam9iLmRvbWFpbil9CisgICAgICAgICAgICAgICAgICAgIGljb249ezxHbG9iYWxP
dXRsaW5lZCAvPn0KKyAgICAgICAgICAgICAgICAgID4KKyAgICAgICAgICAgICAgICAgICAge3Qo
InBhZ2VzLmluZGV4LmtpdERvbWFpbi5vcGVuIil9CisgICAgICAgICAgICAgICAgICA8L0J1dHRv
bj4KKyAgICAgICAgICAgICAgICA8L1NwYWNlPgorICAgICAgICAgICAgICB9CisgICAgICAgICAg
ICAvPgorICAgICAgICAgICl9CisgICAgICAgICAge2pvYj8uc3RhdGUgPT09ICJmYWlsIiAmJiAo
CisgICAgICAgICAgICA8QWxlcnQKKyAgICAgICAgICAgICAgdHlwZT0iZXJyb3IiCisgICAgICAg
ICAgICAgIHNob3dJY29uCisgICAgICAgICAgICAgIHRpdGxlPXt0KCJwYWdlcy5pbmRleC5raXRE
b21haW4uZmFpbCIsIHsgbXNnOiBqb2IubWVzc2FnZSB9KX0KKyAgICAgICAgICAgIC8+CisgICAg
ICAgICAgKX0KKyAgICAgICAgICB7am9iPy5sb2cgJiYgKGpvYi5zdGF0ZSA9PT0gIm9rIiB8fCBq
b2Iuc3RhdGUgPT09ICJmYWlsIikgJiYgKAorICAgICAgICAgICAgPGRldGFpbHM+CisgICAgICAg
ICAgICAgIDxzdW1tYXJ5Pnt0KCJwYWdlcy5pbmRleC5raXREb21haW4ubG9nIil9PC9zdW1tYXJ5
PgorICAgICAgICAgICAgICA8cHJlCisgICAgICAgICAgICAgICAgc3R5bGU9e3sKKyAgICAgICAg
ICAgICAgICAgIG1heEhlaWdodDogMjAwLAorICAgICAgICAgICAgICAgICAgb3ZlcmZsb3c6ICJh
dXRvIiwKKyAgICAgICAgICAgICAgICAgIGZvbnRTaXplOiAxMiwKKyAgICAgICAgICAgICAgICAg
IHdoaXRlU3BhY2U6ICJwcmUtd3JhcCIsCisgICAgICAgICAgICAgICAgfX0KKyAgICAgICAgICAg
ICAgPgorICAgICAgICAgICAgICAgIHtqb2IubG9nfQorICAgICAgICAgICAgICA8L3ByZT4KKyAg
ICAgICAgICAgIDwvZGV0YWlscz4KKyAgICAgICAgICApfQorCisgICAgICAgICAgPGRpdj4KKyAg
ICAgICAgICAgIDxUeXBvZ3JhcGh5LlRleHQgc3Ryb25nPgorICAgICAgICAgICAgICB7dCgicGFn
ZXMuaW5kZXgua2l0RG9tYWluLm5ld0RvbWFpbiIpfQorICAgICAgICAgICAgPC9UeXBvZ3JhcGh5
LlRleHQ+CisgICAgICAgICAgICA8U3BhY2UuQ29tcGFjdCBzdHlsZT17eyB3aWR0aDogIjEwMCUi
LCBtYXJnaW5Ub3A6IDYgfX0+CisgICAgICAgICAgICAgIDxJbnB1dAorICAgICAgICAgICAgICAg
IHZhbHVlPXtkb21haW59CisgICAgICAgICAgICAgICAgZGlzYWJsZWQ9e2J1c3kgfHwgIWluZm8u
YXZhaWxhYmxlfQorICAgICAgICAgICAgICAgIHBsYWNlaG9sZGVyPXt0KCJwYWdlcy5pbmRleC5r
aXREb21haW4ucGxhY2Vob2xkZXIiKX0KKyAgICAgICAgICAgICAgICBwcmVmaXg9ezxHbG9iYWxP
dXRsaW5lZCAvPn0KKyAgICAgICAgICAgICAgICBvbkNoYW5nZT17KGUpID0+IHsKKyAgICAgICAg
ICAgICAgICAgIHNldERvbWFpbihlLnRhcmdldC52YWx1ZSk7CisgICAgICAgICAgICAgICAgICBz
ZXRDaGVjayhudWxsKTsKKyAgICAgICAgICAgICAgICB9fQorICAgICAgICAgICAgICAgIG9uUHJl
c3NFbnRlcj17cnVuQ2hlY2t9CisgICAgICAgICAgICAgIC8+CisgICAgICAgICAgICAgIDxCdXR0
b24KKyAgICAgICAgICAgICAgICBpY29uPXs8U2VhcmNoT3V0bGluZWQgLz59CisgICAgICAgICAg
ICAgICAgbG9hZGluZz17Y2hlY2tpbmd9CisgICAgICAgICAgICAgICAgZGlzYWJsZWQ9e2J1c3kg
fHwgIWluZm8uYXZhaWxhYmxlIHx8ICFkb21haW4udHJpbSgpfQorICAgICAgICAgICAgICAgIG9u
Q2xpY2s9e3J1bkNoZWNrfQorICAgICAgICAgICAgICA+CisgICAgICAgICAgICAgICAge3QoInBh
Z2VzLmluZGV4LmtpdERvbWFpbi5jaGVjayIpfQorICAgICAgICAgICAgICA8L0J1dHRvbj4KKyAg
ICAgICAgICAgIDwvU3BhY2UuQ29tcGFjdD4KKyAgICAgICAgICA8L2Rpdj4KKworICAgICAgICAg
IHtjaGVjayAmJiAoCisgICAgICAgICAgICA8QWxlcnQKKyAgICAgICAgICAgICAgdHlwZT17Y2hl
Y2subWF0Y2ggPyAic3VjY2VzcyIgOiAid2FybmluZyJ9CisgICAgICAgICAgICAgIHNob3dJY29u
CisgICAgICAgICAgICAgIHRpdGxlPXsKKyAgICAgICAgICAgICAgICBjaGVjay5tYXRjaAorICAg
ICAgICAgICAgICAgICAgPyB0KCJwYWdlcy5pbmRleC5raXREb21haW4ubWF0Y2giLCB7CisgICAg
ICAgICAgICAgICAgICAgICAgZG9tYWluOiBjaGVjay5kb21haW4sCisgICAgICAgICAgICAgICAg
ICAgICAgaXAsCisgICAgICAgICAgICAgICAgICAgIH0pCisgICAgICAgICAgICAgICAgICA6IGNo
ZWNrLnJlc29sdmVkLmxlbmd0aAorICAgICAgICAgICAgICAgICAgICA/IHQoInBhZ2VzLmluZGV4
LmtpdERvbWFpbi5taXNtYXRjaCIsIHsKKyAgICAgICAgICAgICAgICAgICAgICAgIGRvbWFpbjog
Y2hlY2suZG9tYWluLAorICAgICAgICAgICAgICAgICAgICAgICAgcmVzb2x2ZWQ6IGNoZWNrLnJl
c29sdmVkLmpvaW4oIiwgIiksCisgICAgICAgICAgICAgICAgICAgICAgICBpcCwKKyAgICAgICAg
ICAgICAgICAgICAgICB9KQorICAgICAgICAgICAgICAgICAgICA6IHQoInBhZ2VzLmluZGV4Lmtp
dERvbWFpbi51bnJlc29sdmVkIiwgeworICAgICAgICAgICAgICAgICAgICAgICAgZG9tYWluOiBj
aGVjay5kb21haW4sCisgICAgICAgICAgICAgICAgICAgICAgICBpcCwKKyAgICAgICAgICAgICAg
ICAgICAgICB9KQorICAgICAgICAgICAgICB9CisgICAgICAgICAgICAvPgorICAgICAgICAgICl9
CisKKyAgICAgICAgICA8QnV0dG9uCisgICAgICAgICAgICB0eXBlPSJwcmltYXJ5IgorICAgICAg
ICAgICAgYmxvY2sKKyAgICAgICAgICAgIGljb249ezxTYWZldHlDZXJ0aWZpY2F0ZU91dGxpbmVk
IC8+fQorICAgICAgICAgICAgZGlzYWJsZWQ9eyFjaGVjaz8ubWF0Y2ggfHwgYnVzeX0KKyAgICAg
ICAgICAgIGxvYWRpbmc9e2J1c3l9CisgICAgICAgICAgICBvbkNsaWNrPXthcHBseX0KKyAgICAg
ICAgICA+CisgICAgICAgICAgICB7dCgicGFnZXMuaW5kZXgua2l0RG9tYWluLmFwcGx5Iil9Cisg
ICAgICAgICAgPC9CdXR0b24+CisgICAgICAgICAgPFR5cG9ncmFwaHkuUGFyYWdyYXBoCisgICAg
ICAgICAgICB0eXBlPSJzZWNvbmRhcnkiCisgICAgICAgICAgICBzdHlsZT17eyBtYXJnaW5Cb3R0
b206IDAsIGZvbnRTaXplOiAxMiB9fQorICAgICAgICAgID4KKyAgICAgICAgICAgIHt0KCJwYWdl
cy5pbmRleC5raXREb21haW4uYXBwbHlIaW50Iil9CisgICAgICAgICAgICA8YnIgLz4KKyAgICAg
ICAgICAgIHt0KCJwYWdlcy5pbmRleC5raXREb21haW4ubm90ZSIpfQorICAgICAgICAgIDwvVHlw
b2dyYXBoeS5QYXJhZ3JhcGg+CisgICAgICAgIDwvU3BhY2U+CisgICAgICApfQorICAgIDwvTW9k
YWw+CisgICk7Cit9CmRpZmYgLS1naXQgYS9mcm9udGVuZC9zcmMvcGFnZXMvaW5kZXgvSW5kZXhQ
YWdlLnRzeCBiL2Zyb250ZW5kL3NyYy9wYWdlcy9pbmRleC9JbmRleFBhZ2UudHN4CmluZGV4IGM2
ZDRmZWYuLjJkM2NiZDYgMTAwNjQ0Ci0tLSBhL2Zyb250ZW5kL3NyYy9wYWdlcy9pbmRleC9JbmRl
eFBhZ2UudHN4CisrKyBiL2Zyb250ZW5kL3NyYy9wYWdlcy9pbmRleC9JbmRleFBhZ2UudHN4CkBA
IC0zNSw2ICszNSw3IEBAIGNvbnN0IEpzb25FZGl0b3IgPSBsYXp5KCgpID0+IGltcG9ydCgnQC9j
b21wb25lbnRzL2Zvcm0vSnNvbkVkaXRvcicpKTsKIGNvbnN0IFBhbmVsVXBkYXRlTW9kYWwgPSBs
YXp5KCgpID0+IGltcG9ydCgnLi9QYW5lbFVwZGF0ZU1vZGFsJykpOwogY29uc3QgTG9nTW9kYWwg
PSBsYXp5KCgpID0+IGltcG9ydCgnLi9Mb2dNb2RhbCcpKTsKIGNvbnN0IEJhY2t1cE1vZGFsID0g
bGF6eSgoKSA9PiBpbXBvcnQoJy4vQmFja3VwTW9kYWwnKSk7Citjb25zdCBEb21haW5Nb2RhbCA9
IGxhenkoKCkgPT4gaW1wb3J0KCcuL0RvbWFpbk1vZGFsJykpOwogY29uc3QgU3lzdGVtSGlzdG9y
eU1vZGFsID0gbGF6eSgoKSA9PiBpbXBvcnQoJy4vU3lzdGVtSGlzdG9yeU1vZGFsJykpOwogY29u
c3QgWHJheU1ldHJpY3NNb2RhbCA9IGxhenkoKCkgPT4gaW1wb3J0KCcuL1hyYXlNZXRyaWNzTW9k
YWwnKSk7CiBjb25zdCBYcmF5TG9nTW9kYWwgPSBsYXp5KCgpID0+IGltcG9ydCgnLi9YcmF5TG9n
TW9kYWwnKSk7CkBAIC02NSw2ICs2Niw3IEBAIGV4cG9ydCBkZWZhdWx0IGZ1bmN0aW9uIEluZGV4
UGFnZSgpIHsKICAgY29uc3QgW3Nob3dJcCwgc2V0U2hvd0lwXSA9IHVzZVN0YXRlKGZhbHNlKTsK
ICAgY29uc3QgW2xvZ3NPcGVuLCBzZXRMb2dzT3Blbl0gPSB1c2VTdGF0ZShmYWxzZSk7CiAgIGNv
bnN0IFtiYWNrdXBPcGVuLCBzZXRCYWNrdXBPcGVuXSA9IHVzZVN0YXRlKGZhbHNlKTsKKyAgY29u
c3QgW2RvbWFpbk9wZW4sIHNldERvbWFpbk9wZW5dID0gdXNlU3RhdGUoZmFsc2UpOwogICBjb25z
dCBbcGFuZWxVcGRhdGVPcGVuLCBzZXRQYW5lbFVwZGF0ZU9wZW5dID0gdXNlU3RhdGUoZmFsc2Up
OwogICBjb25zdCBbc3lzSGlzdG9yeU9wZW4sIHNldFN5c0hpc3RvcnlPcGVuXSA9IHVzZVN0YXRl
KGZhbHNlKTsKICAgY29uc3QgW3hyYXlNZXRyaWNzT3Blbiwgc2V0WHJheU1ldHJpY3NPcGVuXSA9
IHVzZVN0YXRlKGZhbHNlKTsKQEAgLTIwOCw2ICsyMTAsNyBAQCBleHBvcnQgZGVmYXVsdCBmdW5j
dGlvbiBJbmRleFBhZ2UoKSB7CiAgICAgICAgICAgICAgICAgICAgIG9uT3BlbkFtbmV6aWFXR0xv
Z3M9eygpID0+IHNldEFtbmV6aWF3Z0xvZ3NPcGVuKHRydWUpfQogICAgICAgICAgICAgICAgICAg
ICBvbk9wZW5Db25maWc9e29wZW5Db25maWd9CiAgICAgICAgICAgICAgICAgICAgIG9uT3BlbkJh
Y2t1cD17KCkgPT4gc2V0QmFja3VwT3Blbih0cnVlKX0KKyAgICAgICAgICAgICAgICAgICAgb25P
cGVuRG9tYWluPXsoKSA9PiBzZXREb21haW5PcGVuKHRydWUpfQogICAgICAgICAgICAgICAgICAg
ICBvbk9wZW5TeXN0ZW1IaXN0b3J5PXsoKSA9PiBzZXRTeXNIaXN0b3J5T3Blbih0cnVlKX0KICAg
ICAgICAgICAgICAgICAgICAgb25PcGVuWHJheU1ldHJpY3M9eygpID0+IHNldFhyYXlNZXRyaWNz
T3Blbih0cnVlKX0KICAgICAgICAgICAgICAgICAgICAgb25PcGVuUGFuZWxVcGRhdGU9eygpID0+
IHNldFBhbmVsVXBkYXRlT3Blbih0cnVlKX0KQEAgLTMyNyw2ICszMzAsOSBAQCBleHBvcnQgZGVm
YXVsdCBmdW5jdGlvbiBJbmRleFBhZ2UoKSB7CiAgICAgICAgICAgICBvbkJ1c3k9e3NldEJ1c3l9
CiAgICAgICAgICAgLz4KICAgICAgICAgPC9MYXp5TW91bnQ+CisgICAgICAgIDxMYXp5TW91bnQg
d2hlbj17ZG9tYWluT3Blbn0+CisgICAgICAgICAgPERvbWFpbk1vZGFsIG9wZW49e2RvbWFpbk9w
ZW59IG9uQ2xvc2U9eygpID0+IHNldERvbWFpbk9wZW4oZmFsc2UpfSAvPgorICAgICAgICA8L0xh
enlNb3VudD4KICAgICAgICAgPExhenlNb3VudCB3aGVuPXtzeXNIaXN0b3J5T3Blbn0+CiAgICAg
ICAgICAgPFN5c3RlbUhpc3RvcnlNb2RhbAogICAgICAgICAgICAgb3Blbj17c3lzSGlzdG9yeU9w
ZW59CmRpZmYgLS1naXQgYS9mcm9udGVuZC9zcmMvcGFnZXMvaW5kZXgvT3ZlcnZpZXdBY3Rpb25C
YXIudHN4IGIvZnJvbnRlbmQvc3JjL3BhZ2VzL2luZGV4L092ZXJ2aWV3QWN0aW9uQmFyLnRzeApp
bmRleCA5MDBjZTFlLi5lYmVjMDM4IDEwMDY0NAotLS0gYS9mcm9udGVuZC9zcmMvcGFnZXMvaW5k
ZXgvT3ZlcnZpZXdBY3Rpb25CYXIudHN4CisrKyBiL2Zyb250ZW5kL3NyYy9wYWdlcy9pbmRleC9P
dmVydmlld0FjdGlvbkJhci50c3gKQEAgLTEzLDYgKzEzLDcgQEAgaW1wb3J0IHsKICAgRmlsZVRl
eHRPdXRsaW5lZCwKICAgUG93ZXJvZmZPdXRsaW5lZCwKICAgUmVsb2FkT3V0bGluZWQsCisgIFNh
ZmV0eUNlcnRpZmljYXRlT3V0bGluZWQsCiB9IGZyb20gJ0BhbnQtZGVzaWduL2ljb25zJzsKIAog
aW1wb3J0IHsgZm9ybWF0UGFuZWxWZXJzaW9uIH0gZnJvbSAnQC9saWIvcGFuZWwtdmVyc2lvbic7
CkBAIC0zMyw2ICszNCw3IEBAIGludGVyZmFjZSBPdmVydmlld0FjdGlvbkJhclByb3BzIHsKICAg
b25PcGVuQW1uZXppYVdHTG9nczogKCkgPT4gdm9pZDsKICAgb25PcGVuQ29uZmlnOiAoKSA9PiB2
b2lkOwogICBvbk9wZW5CYWNrdXA6ICgpID0+IHZvaWQ7CisgIG9uT3BlbkRvbWFpbjogKCkgPT4g
dm9pZDsKICAgb25PcGVuU3lzdGVtSGlzdG9yeTogKCkgPT4gdm9pZDsKICAgb25PcGVuWHJheU1l
dHJpY3M6ICgpID0+IHZvaWQ7CiAgIG9uT3BlblBhbmVsVXBkYXRlOiAoKSA9PiB2b2lkOwpAQCAt
NjcsNiArNjksNyBAQCBleHBvcnQgZGVmYXVsdCBmdW5jdGlvbiBPdmVydmlld0FjdGlvbkJhcih7
CiAgIG9uT3BlbkFtbmV6aWFXR0xvZ3MsCiAgIG9uT3BlbkNvbmZpZywKICAgb25PcGVuQmFja3Vw
LAorICBvbk9wZW5Eb21haW4sCiAgIG9uT3BlblN5c3RlbUhpc3RvcnksCiAgIG9uT3BlblhyYXlN
ZXRyaWNzLAogICBvbk9wZW5QYW5lbFVwZGF0ZSwKQEAgLTEzMiw2ICsxMzUsMTIgQEAgZXhwb3J0
IGRlZmF1bHQgZnVuY3Rpb24gT3ZlcnZpZXdBY3Rpb25CYXIoewogICAgICAgICB0ZXh0OiB0KCdw
YWdlcy5pbmRleC5iYWNrdXBUaXRsZScpLAogICAgICAgICBvbkNsaWNrOiBvbk9wZW5CYWNrdXAs
CiAgICAgICB9LAorICAgICAgeworICAgICAgICBrZXk6ICdkb21haW4nLAorICAgICAgICBpY29u
OiA8U2FmZXR5Q2VydGlmaWNhdGVPdXRsaW5lZCBhcmlhLWhpZGRlbiAvPiwKKyAgICAgICAgdGV4
dDogdCgncGFnZXMuaW5kZXgua2l0RG9tYWluQnRuJyksCisgICAgICAgIG9uQ2xpY2s6IG9uT3Bl
bkRvbWFpbiwKKyAgICAgIH0sCiAgICAgXSwKICAgICBbCiAgICAgICB7CmRpZmYgLS1naXQgYS9m
cm9udGVuZC9zcmMvcGFnZXMveHJheS9vdXRib3VuZHMvT3V0Ym91bmRzVGFiLnRzeCBiL2Zyb250
ZW5kL3NyYy9wYWdlcy94cmF5L291dGJvdW5kcy9PdXRib3VuZHNUYWIudHN4CmluZGV4IGI1M2E4
NmUuLjA4MjVjY2QgMTAwNjQ0Ci0tLSBhL2Zyb250ZW5kL3NyYy9wYWdlcy94cmF5L291dGJvdW5k
cy9PdXRib3VuZHNUYWIudHN4CisrKyBiL2Zyb250ZW5kL3NyYy9wYWdlcy94cmF5L291dGJvdW5k
cy9PdXRib3VuZHNUYWIudHN4CkBAIC0zNSw2ICszNSw3IEBAIGltcG9ydCB7CiAgIFdhcm5pbmdP
dXRsaW5lZCwKICAgRXhwb3J0T3V0bGluZWQsCiAgIEltcG9ydE91dGxpbmVkLAorICBCcmFuY2hl
c091dGxpbmVkLAogfSBmcm9tICdAYW50LWRlc2lnbi9pY29ucyc7CiAKIGltcG9ydCB7IGlzT3V0
Ym91bmRQcm90b2NvbCB9IGZyb20gJ0Avc2NoZW1hcy9wcmltaXRpdmVzJzsKQEAgLTQ0LDYgKzQ1
LDcgQEAgaW1wb3J0IFByb21wdE1vZGFsIGZyb20gJ0AvY29tcG9uZW50cy9mZWVkYmFjay9Qcm9t
cHRNb2RhbCc7CiBpbXBvcnQgVGV4dE1vZGFsIGZyb20gJ0AvY29tcG9uZW50cy9mZWVkYmFjay9U
ZXh0TW9kYWwnOwogCiBpbXBvcnQgT3V0Ym91bmRGb3JtTW9kYWwgZnJvbSAnLi9PdXRib3VuZEZv
cm1Nb2RhbCc7CitpbXBvcnQgUmVsYXlNb2RhbCBmcm9tICcuL1JlbGF5TW9kYWwnOwogaW1wb3J0
IHsgcHJvcGFnYXRlT3V0Ym91bmRUYWdSZW5hbWUgfSBmcm9tICcuLi9iYXNpY3MvaGVscGVycyc7
CiBpbXBvcnQgeyBwbGFuT3V0Ym91bmREZWxldGlvbiwgYXBwbHlPdXRib3VuZERlbGV0aW9uIH0g
ZnJvbSAnLi4vcmVmZXJlbmNlLWNsZWFudXAnOwogaW1wb3J0IERlbGV0aW9uSW1wYWN0TGlzdCBm
cm9tICcuLi9EZWxldGlvbkltcGFjdExpc3QnOwpAQCAtMTEwLDcgKzExMiw3IEBAIGV4cG9ydCBk
ZWZhdWx0IGZ1bmN0aW9uIE91dGJvdW5kc1RhYih7CiAgIG91dGJvdW5kVGVzdFN0YXRlcywKICAg
c3Vic2NyaXB0aW9uVGVzdFN0YXRlcywKICAgdGVzdGluZ0FsbCwKLSAgaW5ib3VuZFRhZ3M6IF9p
bmJvdW5kVGFncywKKyAgaW5ib3VuZFRhZ3MsCiAgIHN1YnNjcmlwdGlvbk91dGJvdW5kcywKICAg
c3Vic2NyaXB0aW9uT3V0Ym91bmRUYWdzLAogICBpc01vYmlsZSwKQEAgLTI5MSw2ICsyOTMsNyBA
QCBleHBvcnQgZGVmYXVsdCBmdW5jdGlvbiBPdXRib3VuZHNUYWIoewogICB9CiAKICAgY29uc3Qg
W2ltcG9ydE9wZW4sIHNldEltcG9ydE9wZW5dID0gdXNlU3RhdGUoZmFsc2UpOworICBjb25zdCBb
cmVsYXlPcGVuLCBzZXRSZWxheU9wZW5dID0gdXNlU3RhdGUoZmFsc2UpOwogICBjb25zdCBbZXhw
b3J0T3Blbiwgc2V0RXhwb3J0T3Blbl0gPSB1c2VTdGF0ZShmYWxzZSk7CiAgIGNvbnN0IFtleHBv
cnRDb250ZW50LCBzZXRFeHBvcnRDb250ZW50XSA9IHVzZVN0YXRlKCcnKTsKIApAQCAtNTUxLDYg
KzU1NCwxMyBAQCBleHBvcnQgZGVmYXVsdCBmdW5jdGlvbiBPdXRib3VuZHNUYWIoewogICAgIDw+
CiAgICAgICB7bW9kYWxDb250ZXh0SG9sZGVyfQogICAgICAge21lc3NhZ2VDb250ZXh0SG9sZGVy
fQorICAgICAgPFJlbGF5TW9kYWwKKyAgICAgICAgb3Blbj17cmVsYXlPcGVufQorICAgICAgICBv
bkNsb3NlPXsoKSA9PiBzZXRSZWxheU9wZW4oZmFsc2UpfQorICAgICAgICB0ZW1wbGF0ZVNldHRp
bmdzPXt0ZW1wbGF0ZVNldHRpbmdzfQorICAgICAgICBpbmJvdW5kVGFncz17aW5ib3VuZFRhZ3N9
CisgICAgICAgIG9uRG9uZT17KCkgPT4gb25SZWZyZXNoWHJheURhdGE/LigpfQorICAgICAgLz4K
ICAgICAgIDxTcGFjZSBvcmllbnRhdGlvbj0idmVydGljYWwiIHNpemU9Im1pZGRsZSIgc3R5bGU9
e3sgd2lkdGg6ICcxMDAlJyB9fT4KICAgICAgICAgPFJvdyBndXR0ZXI9e1sxMiwgMTJdfSBhbGln
bj0ibWlkZGxlIiBqdXN0aWZ5PSJzcGFjZS1iZXR3ZWVuIj4KICAgICAgICAgICA8Q29sIHhzPXsy
NH0gc209ezEyfT4KQEAgLTU1OCw2ICs1NjgsMTMgQEAgZXhwb3J0IGRlZmF1bHQgZnVuY3Rpb24g
T3V0Ym91bmRzVGFiKHsKICAgICAgICAgICAgICAgPEJ1dHRvbiB0eXBlPSJwcmltYXJ5IiBpY29u
PXs8UGx1c091dGxpbmVkIGFyaWEtaGlkZGVuIC8+fSBvbkNsaWNrPXtvcGVuQWRkfT4KICAgICAg
ICAgICAgICAgICB7IWlzTW9iaWxlICYmIHQoJ3BhZ2VzLnhyYXkuT3V0Ym91bmRzJyl9CiAgICAg
ICAgICAgICAgIDwvQnV0dG9uPgorICAgICAgICAgICAgICA8QnV0dG9uCisgICAgICAgICAgICAg
ICAgdHlwZT0icHJpbWFyeSIKKyAgICAgICAgICAgICAgICBpY29uPXs8QnJhbmNoZXNPdXRsaW5l
ZCBhcmlhLWhpZGRlbiAvPn0KKyAgICAgICAgICAgICAgICBvbkNsaWNrPXsoKSA9PiBzZXRSZWxh
eU9wZW4odHJ1ZSl9CisgICAgICAgICAgICAgID4KKyAgICAgICAgICAgICAgICB7IWlzTW9iaWxl
ICYmIHQoJ3BhZ2VzLnhyYXkucmVsYXkudGl0bGUnKX0KKyAgICAgICAgICAgICAgPC9CdXR0b24+
CiAgICAgICAgICAgICAgIDxCdXR0b24gaWNvbj17PENsb3VkT3V0bGluZWQgYXJpYS1oaWRkZW4g
Lz59IG9uQ2xpY2s9e29wZW5TdWJNYW5hZ2VyfT4KICAgICAgICAgICAgICAgICB7dCgncGFnZXMu
eHJheS5vdXRib3VuZFN1Yi5tYW5hZ2UnKX0KICAgICAgICAgICAgICAgPC9CdXR0b24+CmRpZmYg
LS1naXQgYS9mcm9udGVuZC9zcmMvcGFnZXMveHJheS9vdXRib3VuZHMvUmVsYXlNb2RhbC50c3gg
Yi9mcm9udGVuZC9zcmMvcGFnZXMveHJheS9vdXRib3VuZHMvUmVsYXlNb2RhbC50c3gKbmV3IGZp
bGUgbW9kZSAxMDA2NDQKaW5kZXggMDAwMDAwMC4uZWM5OGJkMgotLS0gL2Rldi9udWxsCisrKyBi
L2Zyb250ZW5kL3NyYy9wYWdlcy94cmF5L291dGJvdW5kcy9SZWxheU1vZGFsLnRzeApAQCAtMCww
ICsxLDQ0MyBAQAoraW1wb3J0IHsgdXNlRWZmZWN0LCB1c2VNZW1vLCB1c2VSZWYsIHVzZVN0YXRl
IH0gZnJvbSAncmVhY3QnOworaW1wb3J0IHsgdXNlVHJhbnNsYXRpb24gfSBmcm9tICdyZWFjdC1p
MThuZXh0JzsKK2ltcG9ydCB7IEFsZXJ0LCBCdXR0b24sIEZvcm0sIElucHV0LCBtZXNzYWdlLCBN
b2RhbCwgU2VsZWN0LCBTcGFjZSwgVGFnLCBUeXBvZ3JhcGh5IH0gZnJvbSAnYW50ZCc7CitpbXBv
cnQgeyBTYWZldHlDZXJ0aWZpY2F0ZU91dGxpbmVkLCBUaHVuZGVyYm9sdE91dGxpbmVkIH0gZnJv
bSAnQGFudC1kZXNpZ24vaWNvbnMnOworCitpbXBvcnQgeyBIdHRwVXRpbCB9IGZyb20gJ0AvdXRp
bHMnOworaW1wb3J0IHsgcGFyc2VPdXRib3VuZExpbmsgfSBmcm9tICdAL2xpYi94cmF5L291dGJv
dW5kLWxpbmstcGFyc2VyJzsKK2ltcG9ydCB7IGZldGNoWHJheUNvbmZpZyB9IGZyb20gJ0AvaG9v
a3MvdXNlWHJheVNldHRpbmcnOworaW1wb3J0IHR5cGUgeyBYcmF5U2V0dGluZ3NWYWx1ZSB9IGZy
b20gJ0AvaG9va3MvdXNlWHJheVNldHRpbmcnOworCit0eXBlIFJhdyA9IFJlY29yZDxzdHJpbmcs
IHVua25vd24+OworCitpbnRlcmZhY2UgUGVlckNlcnRJbmZvIHsKKyAgc2hhMjU2OiBzdHJpbmc7
CisgIHN1YmplY3Q6IHN0cmluZzsKKyAgaXNzdWVyOiBzdHJpbmc7CisgIGRuc05hbWVzOiBzdHJp
bmc7CisgIG5vdEFmdGVyOiBudW1iZXI7CisgIHZhbGlkOiBib29sZWFuOworICB2ZXJpZnlFcnI6
IHN0cmluZzsKK30KKworaW50ZXJmYWNlIFJlbGF5VGVzdFJlc3VsdCB7CisgIHN1Y2Nlc3M6IGJv
b2xlYW47CisgIGRlbGF5OiBudW1iZXI7CisgIGVycm9yPzogc3RyaW5nOworfQorCitpbnRlcmZh
Y2UgUmVsYXlNb2RhbFByb3BzIHsKKyAgb3BlbjogYm9vbGVhbjsKKyAgb25DbG9zZTogKCkgPT4g
dm9pZDsKKyAgdGVtcGxhdGVTZXR0aW5nczogWHJheVNldHRpbmdzVmFsdWUgfCBudWxsOworICBp
bmJvdW5kVGFnczogc3RyaW5nW107CisgIG9uRG9uZTogKCkgPT4gdm9pZDsKK30KKworY29uc3Qg
YXNSZWNvcmQgPSAodjogdW5rbm93bik6IFJhdyB8IG51bGwgPT4KKyAgdiAmJiB0eXBlb2YgdiA9
PT0gJ29iamVjdCcgJiYgIUFycmF5LmlzQXJyYXkodikgPyAodiBhcyBSYXcpIDogbnVsbDsKKwor
ZXhwb3J0IGZ1bmN0aW9uIHJlbGF5U2VydmVyKG91dGJvdW5kOiBSYXcpOiB7IGFkZHJlc3M6IHN0
cmluZzsgcG9ydDogbnVtYmVyIH0gfCBudWxsIHsKKyAgY29uc3Qgc3QgPSBhc1JlY29yZChvdXRi
b3VuZC5zZXR0aW5ncyk7CisgIGlmICghc3QpIHJldHVybiBudWxsOworICBpZiAodHlwZW9mIHN0
LmFkZHJlc3MgPT09ICdzdHJpbmcnICYmIHN0LmFkZHJlc3MpIHsKKyAgICByZXR1cm4geyBhZGRy
ZXNzOiBzdC5hZGRyZXNzLCBwb3J0OiBOdW1iZXIoc3QucG9ydCkgfHwgMCB9OworICB9CisgIGZv
ciAoY29uc3Qga2V5IG9mIFsndm5leHQnLCAnc2VydmVycyddKSB7CisgICAgY29uc3QgbGlzdCA9
IHN0W2tleV07CisgICAgaWYgKEFycmF5LmlzQXJyYXkobGlzdCkgJiYgbGlzdC5sZW5ndGggPiAw
KSB7CisgICAgICBjb25zdCBmaXJzdCA9IGFzUmVjb3JkKGxpc3RbMF0pOworICAgICAgaWYgKGZp
cnN0ICYmIHR5cGVvZiBmaXJzdC5hZGRyZXNzID09PSAnc3RyaW5nJykgeworICAgICAgICByZXR1
cm4geyBhZGRyZXNzOiBmaXJzdC5hZGRyZXNzLCBwb3J0OiBOdW1iZXIoZmlyc3QucG9ydCkgfHwg
MCB9OworICAgICAgfQorICAgIH0KKyAgfQorICByZXR1cm4gbnVsbDsKK30KKworLy8gWHJheS1j
b3JlIGRyb3BwZWQgYWxsb3dJbnNlY3VyZSwgc28gdGhlIHBhcnNlciBpZ25vcmVzIGl0OyBzdWNo
IGxpbmtzIG5lZWQgYSBwaW4gaW5zdGVhZC4KK2V4cG9ydCBmdW5jdGlvbiBsaW5rU2tpcHNDZXJ0
Q2hlY2sobGluazogc3RyaW5nKTogYm9vbGVhbiB7CisgIHJldHVybiAvWz8mXShhbGxvd0luc2Vj
dXJlfGluc2VjdXJlKT0oMXx0cnVlKSg/PSZ8I3wkKS9pLnRlc3QobGluayk7Cit9CisKK2V4cG9y
dCBmdW5jdGlvbiBpc1B1cmVJbmJvdW5kUnVsZShydWxlOiBSYXcpOiBib29sZWFuIHsKKyAgaWYg
KCFBcnJheS5pc0FycmF5KHJ1bGUuaW5ib3VuZFRhZykgfHwgdHlwZW9mIHJ1bGUub3V0Ym91bmRU
YWcgIT09ICdzdHJpbmcnKSByZXR1cm4gZmFsc2U7CisgIGlmICghcnVsZS5vdXRib3VuZFRhZyB8
fCBydWxlLmJhbGFuY2VyVGFnKSByZXR1cm4gZmFsc2U7CisgIHJldHVybiBPYmplY3Qua2V5cyhy
dWxlKS5ldmVyeSgoaykgPT4gWyd0eXBlJywgJ2luYm91bmRUYWcnLCAnb3V0Ym91bmRUYWcnLCAn
cnVsZVRhZyddLmluY2x1ZGVzKGspKTsKK30KKworLy8gQWRkcyB0aGUgb3V0Ym91bmQgYW5kIHJv
dXRlcyB0aGUgY2hvc2VuIGluYm91bmRzIHRvIGl0LCBhZnRlciB0aGUgYXBpL2Jsb2NrZWQKKy8v
IHJ1bGVzIHNvIGFkIGFuZCBwcml2YXRlLUlQIGJsb2NraW5nIHN0aWxsIGFwcGx5IGZpcnN0Lgor
ZXhwb3J0IGZ1bmN0aW9uIGFwcGx5UmVsYXkoY29uZmlnOiBSYXcsIG91dGJvdW5kOiBSYXcsIGlu
Ym91bmRUYWdzOiBzdHJpbmdbXSk6IFJhdyB7CisgIGNvbnN0IG5leHQgPSBKU09OLnBhcnNlKEpT
T04uc3RyaW5naWZ5KGNvbmZpZykpIGFzIFJhdzsKKyAgY29uc3Qgb3V0Ym91bmRzID0gQXJyYXku
aXNBcnJheShuZXh0Lm91dGJvdW5kcykgPyAobmV4dC5vdXRib3VuZHMgYXMgUmF3W10pIDogW107
CisgIG91dGJvdW5kcy5wdXNoKG91dGJvdW5kKTsKKyAgbmV4dC5vdXRib3VuZHMgPSBvdXRib3Vu
ZHM7CisgIGNvbnN0IHJvdXRpbmcgPSBhc1JlY29yZChuZXh0LnJvdXRpbmcpID8/IHt9OworICBj
b25zdCBydWxlczogUmF3W10gPSBbXTsKKyAgY29uc3QgY3VycmVudCA9IEFycmF5LmlzQXJyYXko
cm91dGluZy5ydWxlcykgPyAocm91dGluZy5ydWxlcyBhcyBSYXdbXSkgOiBbXTsKKyAgZm9yIChj
b25zdCByIG9mIGN1cnJlbnQpIHsKKyAgICBpZiAoaXNQdXJlSW5ib3VuZFJ1bGUocikpIHsKKyAg
ICAgIGNvbnN0IHJlc3QgPSAoci5pbmJvdW5kVGFnIGFzIHN0cmluZ1tdKS5maWx0ZXIoKHRhZykg
PT4gIWluYm91bmRUYWdzLmluY2x1ZGVzKHRhZykpOworICAgICAgaWYgKHJlc3QubGVuZ3RoID09
PSAwKSBjb250aW51ZTsKKyAgICAgIHJ1bGVzLnB1c2goeyAuLi5yLCBpbmJvdW5kVGFnOiByZXN0
IH0pOworICAgIH0gZWxzZSB7CisgICAgICBydWxlcy5wdXNoKHIpOworICAgIH0KKyAgfQorICBs
ZXQgcG9zID0gMDsKKyAgcnVsZXMuZm9yRWFjaCgociwgaSkgPT4geworICAgIGlmIChyLm91dGJv
dW5kVGFnID09PSAnYXBpJyB8fCByLm91dGJvdW5kVGFnID09PSAnYmxvY2tlZCcpIHBvcyA9IGkg
KyAxOworICB9KTsKKyAgcnVsZXMuc3BsaWNlKHBvcywgMCwgeyB0eXBlOiAnZmllbGQnLCBpbmJv
dW5kVGFnOiBpbmJvdW5kVGFncywgb3V0Ym91bmRUYWc6IG91dGJvdW5kLnRhZyB9KTsKKyAgcm91
dGluZy5ydWxlcyA9IHJ1bGVzOworICBuZXh0LnJvdXRpbmcgPSByb3V0aW5nOworICByZXR1cm4g
bmV4dDsKK30KKworZnVuY3Rpb24gd2l0aFBpbihvdXRib3VuZDogUmF3LCBwaW46IHN0cmluZyk6
IFJhdyB7CisgIGNvbnN0IG5leHQgPSBKU09OLnBhcnNlKEpTT04uc3RyaW5naWZ5KG91dGJvdW5k
KSkgYXMgUmF3OworICBjb25zdCB0bHMgPSBhc1JlY29yZChhc1JlY29yZChuZXh0LnN0cmVhbVNl
dHRpbmdzKT8udGxzU2V0dGluZ3MpOworICBpZiAodGxzKSB0bHMucGlubmVkUGVlckNlcnRTaGEy
NTYgPSBwaW47CisgIHJldHVybiBuZXh0OworfQorCitmdW5jdGlvbiBkZWxheUNvbG9yKGQ6IG51
bWJlcik6IHN0cmluZyB7CisgIGlmIChkIDwgMCkgcmV0dXJuICdyZWQnOworICBpZiAoZCA8IDMw
MCkgcmV0dXJuICdncmVlbic7CisgIGlmIChkIDwgODAwKSByZXR1cm4gJ29yYW5nZSc7CisgIHJl
dHVybiAndm9sY2Fubyc7Cit9CisKK2V4cG9ydCBkZWZhdWx0IGZ1bmN0aW9uIFJlbGF5TW9kYWwo
eworICBvcGVuLAorICBvbkNsb3NlLAorICB0ZW1wbGF0ZVNldHRpbmdzLAorICBpbmJvdW5kVGFn
cywKKyAgb25Eb25lLAorfTogUmVsYXlNb2RhbFByb3BzKSB7CisgIGNvbnN0IHsgdCB9ID0gdXNl
VHJhbnNsYXRpb24oKTsKKyAgY29uc3QgW21lc3NhZ2VBcGksIGNvbnRleHRIb2xkZXJdID0gbWVz
c2FnZS51c2VNZXNzYWdlKCk7CisgIGNvbnN0IFtsaW5rLCBzZXRMaW5rXSA9IHVzZVN0YXRlKCcn
KTsKKyAgY29uc3QgW291dGJvdW5kLCBzZXRPdXRib3VuZF0gPSB1c2VTdGF0ZTxSYXcgfCBudWxs
PihudWxsKTsKKyAgY29uc3QgW3RhZywgc2V0VGFnXSA9IHVzZVN0YXRlKCcnKTsKKyAgY29uc3Qg
W3NlbGVjdGVkLCBzZXRTZWxlY3RlZF0gPSB1c2VTdGF0ZTxzdHJpbmdbXT4oW10pOworICBjb25z
dCBbaW5zZWN1cmUsIHNldEluc2VjdXJlXSA9IHVzZVN0YXRlKGZhbHNlKTsKKyAgY29uc3QgW2Nl
cnQsIHNldENlcnRdID0gdXNlU3RhdGU8UGVlckNlcnRJbmZvIHwgbnVsbD4obnVsbCk7CisgIGNv
bnN0IFtjZXJ0TG9hZGluZywgc2V0Q2VydExvYWRpbmddID0gdXNlU3RhdGUoZmFsc2UpOworICBj
b25zdCBbY2VydEVycm9yLCBzZXRDZXJ0RXJyb3JdID0gdXNlU3RhdGUoJycpOworICBjb25zdCBb
dGVzdCwgc2V0VGVzdF0gPSB1c2VTdGF0ZTxSZWxheVRlc3RSZXN1bHQgfCBudWxsPihudWxsKTsK
KyAgY29uc3QgW3Rlc3RpbmcsIHNldFRlc3RpbmddID0gdXNlU3RhdGUoZmFsc2UpOworICBjb25z
dCBbc2F2aW5nLCBzZXRTYXZpbmddID0gdXNlU3RhdGUoZmFsc2UpOworICBjb25zdCBwYXJzZWRM
aW5rUmVmID0gdXNlUmVmKCcnKTsKKworICBjb25zdCBjb25maWcgPSB0ZW1wbGF0ZVNldHRpbmdz
IGFzIHVua25vd24gYXMgUmF3IHwgbnVsbDsKKworICBjb25zdCBleGlzdGluZ1RhZ3MgPSB1c2VN
ZW1vKCgpID0+IHsKKyAgICBjb25zdCBsaXN0ID0gQXJyYXkuaXNBcnJheShjb25maWc/Lm91dGJv
dW5kcykgPyAoY29uZmlnLm91dGJvdW5kcyBhcyB1bmtub3duW10pIDogW107CisgICAgcmV0dXJu
IGxpc3QKKyAgICAgIC5tYXAoKG8pID0+IGFzUmVjb3JkKG8pPy50YWcpCisgICAgICAuZmlsdGVy
KCh2KTogdiBpcyBzdHJpbmcgPT4gdHlwZW9mIHYgPT09ICdzdHJpbmcnICYmIHYgIT09ICcnKTsK
KyAgfSwgW2NvbmZpZ10pOworCisgIGNvbnN0IHJvdXRlZEluYm91bmRzID0gdXNlTWVtbygoKSA9
PiB7CisgICAgY29uc3QgbWFwOiBSZWNvcmQ8c3RyaW5nLCBzdHJpbmc+ID0ge307CisgICAgY29u
c3Qgcm91dGluZyA9IGFzUmVjb3JkKGNvbmZpZz8ucm91dGluZyk7CisgICAgY29uc3QgcnVsZXMg
PSBBcnJheS5pc0FycmF5KHJvdXRpbmc/LnJ1bGVzKSA/IChyb3V0aW5nLnJ1bGVzIGFzIHVua25v
d25bXSkgOiBbXTsKKyAgICBmb3IgKGNvbnN0IGl0ZW0gb2YgcnVsZXMpIHsKKyAgICAgIGNvbnN0
IHIgPSBhc1JlY29yZChpdGVtKTsKKyAgICAgIGlmICghciB8fCAhaXNQdXJlSW5ib3VuZFJ1bGUo
cikpIGNvbnRpbnVlOworICAgICAgZm9yIChjb25zdCBpblRhZyBvZiByLmluYm91bmRUYWcgYXMg
c3RyaW5nW10pIHsKKyAgICAgICAgaWYgKCFtYXBbaW5UYWddKSBtYXBbaW5UYWddID0gci5vdXRi
b3VuZFRhZyBhcyBzdHJpbmc7CisgICAgICB9CisgICAgfQorICAgIHJldHVybiBtYXA7CisgIH0s
IFtjb25maWddKTsKKworICB1c2VFZmZlY3QoKCkgPT4geworICAgIGlmICghb3BlbikgcmV0dXJu
OworICAgIHNldExpbmsoJycpOworICAgIHNldE91dGJvdW5kKG51bGwpOworICAgIHNldFRhZygn
Jyk7CisgICAgc2V0U2VsZWN0ZWQoW10pOworICAgIHNldEluc2VjdXJlKGZhbHNlKTsKKyAgICBz
ZXRDZXJ0KG51bGwpOworICAgIHNldENlcnRFcnJvcignJyk7CisgICAgc2V0VGVzdChudWxsKTsK
KyAgICBwYXJzZWRMaW5rUmVmLmN1cnJlbnQgPSAnJzsKKyAgfSwgW29wZW5dKTsKKworICBjb25z
dCBzdHJlYW0gPSBhc1JlY29yZChvdXRib3VuZD8uc3RyZWFtU2V0dGluZ3MpOworICBjb25zdCB0
bHMgPSBzdHJlYW0/LnNlY3VyaXR5ID09PSAndGxzJyA/IGFzUmVjb3JkKHN0cmVhbS50bHNTZXR0
aW5ncykgOiBudWxsOworICBjb25zdCBpc1VkcCA9IG91dGJvdW5kPy5wcm90b2NvbCA9PT0gJ2h5
c3RlcmlhJzsKKyAgY29uc3QgcGluID0gdHlwZW9mIHRscz8ucGlubmVkUGVlckNlcnRTaGEyNTYg
PT09ICdzdHJpbmcnID8gdGxzLnBpbm5lZFBlZXJDZXJ0U2hhMjU2IDogJyc7CisgIGNvbnN0IGR1
cGxpY2F0ZVRhZyA9IHRhZyAhPT0gJycgJiYgZXhpc3RpbmdUYWdzLmluY2x1ZGVzKHRhZyk7Cisg
IGNvbnN0IGNlcnRPayA9ICFpbnNlY3VyZSB8fCAhIWNlcnQ/LnZhbGlkIHx8IHBpbiAhPT0gJyc7
CisgIGNvbnN0IGlzVmFsaWQgPQorICAgICEhb3V0Ym91bmQgJiYgdGFnICE9PSAnJyAmJiAhZHVw
bGljYXRlVGFnICYmIHNlbGVjdGVkLmxlbmd0aCA+IDAgJiYgY2VydE9rICYmICFjZXJ0TG9hZGlu
ZzsKKyAgY29uc3Qgc2VydmVyID0gb3V0Ym91bmQgPyByZWxheVNlcnZlcihvdXRib3VuZCkgOiBu
dWxsOworICBjb25zdCBtb3ZlZEluYm91bmRzID0gc2VsZWN0ZWQKKyAgICAuZmlsdGVyKChpblRh
ZykgPT4gcm91dGVkSW5ib3VuZHNbaW5UYWddICYmIHJvdXRlZEluYm91bmRzW2luVGFnXSAhPT0g
dGFnKQorICAgIC5tYXAoKGluVGFnKSA9PiBgJHtpblRhZ30g4oaSICR7cm91dGVkSW5ib3VuZHNb
aW5UYWddfWApOworCisgIGNvbnN0IGZldGNoQ2VydCA9IGFzeW5jICh0YXJnZXQ6IFJhdykgPT4g
eworICAgIGNvbnN0IHNydiA9IHJlbGF5U2VydmVyKHRhcmdldCk7CisgICAgY29uc3QgdGxzU2V0
dGluZ3MgPSBhc1JlY29yZChhc1JlY29yZCh0YXJnZXQuc3RyZWFtU2V0dGluZ3MpPy50bHNTZXR0
aW5ncyk7CisgICAgaWYgKCFzcnYgfHwgIXRsc1NldHRpbmdzKSByZXR1cm47CisgICAgc2V0Q2Vy
dExvYWRpbmcodHJ1ZSk7CisgICAgc2V0Q2VydEVycm9yKCcnKTsKKyAgICBzZXRUZXN0KG51bGwp
OworICAgIGNvbnN0IGFscG4gPSBBcnJheS5pc0FycmF5KHRsc1NldHRpbmdzLmFscG4pID8gKHRs
c1NldHRpbmdzLmFscG4gYXMgc3RyaW5nW10pLmpvaW4oJywnKSA6ICcnOworICAgIGNvbnN0IG1z
ZyA9IGF3YWl0IEh0dHBVdGlsLnBvc3Q8UGVlckNlcnRJbmZvPigKKyAgICAgICcvcGFuZWwvYXBp
L3hyYXkvcmVsYXkvcGVlckNlcnQnLAorICAgICAgeworICAgICAgICBhZGRyZXNzOiBzcnYuYWRk
cmVzcywKKyAgICAgICAgcG9ydDogc3J2LnBvcnQsCisgICAgICAgIHNuaTogdHlwZW9mIHRsc1Nl
dHRpbmdzLnNlcnZlck5hbWUgPT09ICdzdHJpbmcnID8gdGxzU2V0dGluZ3Muc2VydmVyTmFtZSA6
ICcnLAorICAgICAgICBhbHBuLAorICAgICAgfSwKKyAgICAgIHsgc2lsZW50OiB0cnVlIH0sCisg
ICAgKTsKKyAgICBzZXRDZXJ0TG9hZGluZyhmYWxzZSk7CisgICAgaWYgKG1zZy5zdWNjZXNzICYm
IG1zZy5vYmopIHsKKyAgICAgIGNvbnN0IGluZm8gPSBtc2cub2JqOworICAgICAgc2V0Q2VydChp
bmZvKTsKKyAgICAgIC8vIEEgdHJ1c3RlZCBjZXJ0aWZpY2F0ZSBuZWVkcyBubyBwaW4sIHNvIHRo
ZSByZWxheSBzdXJ2aXZlcyB0aGUgc2VydmVyIHJlbmV3aW5nIGl0LgorICAgICAgc2V0T3V0Ym91
bmQoKHByZXYpID0+IChwcmV2ID8gd2l0aFBpbihwcmV2LCBpbmZvLnZhbGlkID8gJycgOiBpbmZv
LnNoYTI1NikgOiBwcmV2KSk7CisgICAgfSBlbHNlIHsKKyAgICAgIHNldENlcnQobnVsbCk7Cisg
ICAgICBzZXRDZXJ0RXJyb3IobXNnLm1zZyB8fCB0KCdwYWdlcy54cmF5LnJlbGF5LmZhaWwnKSk7
CisgICAgfQorICB9OworCisgIGNvbnN0IHBhcnNlTGluayA9ICh2YWx1ZTogc3RyaW5nKSA9PiB7
CisgICAgY29uc3QgZmlyc3QgPSB2YWx1ZS50cmltKCkuc3BsaXQoL1xzKy8pWzBdID8/ICcnOwor
ICAgIGlmIChmaXJzdCA9PT0gcGFyc2VkTGlua1JlZi5jdXJyZW50KSByZXR1cm47CisgICAgcGFy
c2VkTGlua1JlZi5jdXJyZW50ID0gZmlyc3Q7CisgICAgc2V0Q2VydChudWxsKTsKKyAgICBzZXRD
ZXJ0RXJyb3IoJycpOworICAgIHNldFRlc3QobnVsbCk7CisgICAgY29uc3QgcGFyc2VkID0gZmly
c3QgPyBwYXJzZU91dGJvdW5kTGluayhmaXJzdCkgOiBudWxsOworICAgIHNldE91dGJvdW5kKHBh
cnNlZCk7CisgICAgaWYgKCFwYXJzZWQpIHsKKyAgICAgIHNldEluc2VjdXJlKGZhbHNlKTsKKyAg
ICAgIHJldHVybjsKKyAgICB9CisgICAgbGV0IGJhc2UgPSBTdHJpbmcocGFyc2VkLnRhZyA/PyAn
JykucmVwbGFjZSgvXHMrL2csICctJyk7CisgICAgaWYgKCFiYXNlKSBiYXNlID0gYHJlbGF5LSR7
U3RyaW5nKHBhcnNlZC5wcm90b2NvbCA/PyAnb3V0Jyl9YDsKKyAgICBsZXQgY2FuZGlkYXRlID0g
YmFzZTsKKyAgICBmb3IgKGxldCBpID0gMjsgZXhpc3RpbmdUYWdzLmluY2x1ZGVzKGNhbmRpZGF0
ZSk7IGkrKykgY2FuZGlkYXRlID0gYCR7YmFzZX0tJHtpfWA7CisgICAgc2V0VGFnKGNhbmRpZGF0
ZSk7CisgICAgY29uc3QgcGFyc2VkU3RyZWFtID0gYXNSZWNvcmQocGFyc2VkLnN0cmVhbVNldHRp
bmdzKTsKKyAgICBjb25zdCBwYXJzZWRUbHMgPSBwYXJzZWRTdHJlYW0/LnNlY3VyaXR5ID09PSAn
dGxzJyA/IGFzUmVjb3JkKHBhcnNlZFN0cmVhbS50bHNTZXR0aW5ncykgOiBudWxsOworICAgIGNv
bnN0IGhhc1BpbiA9CisgICAgICB0eXBlb2YgcGFyc2VkVGxzPy5waW5uZWRQZWVyQ2VydFNoYTI1
NiA9PT0gJ3N0cmluZycgJiYgcGFyc2VkVGxzLnBpbm5lZFBlZXJDZXJ0U2hhMjU2ICE9PSAnJzsK
KyAgICBjb25zdCBza2lwcyA9ICEhcGFyc2VkVGxzICYmIGxpbmtTa2lwc0NlcnRDaGVjayhmaXJz
dCkgJiYgIWhhc1BpbjsKKyAgICBzZXRJbnNlY3VyZShza2lwcyk7CisgICAgaWYgKHNraXBzICYm
IHBhcnNlZC5wcm90b2NvbCAhPT0gJ2h5c3RlcmlhJykgdm9pZCBmZXRjaENlcnQocGFyc2VkKTsK
KyAgfTsKKworICBjb25zdCBidWlsZE91dGJvdW5kID0gKCk6IFJhdyB8IG51bGwgPT4gKG91dGJv
dW5kID8geyAuLi5vdXRib3VuZCwgdGFnIH0gOiBudWxsKTsKKworICBjb25zdCBydW5UZXN0ID0g
YXN5bmMgKCk6IFByb21pc2U8UmVsYXlUZXN0UmVzdWx0IHwgbnVsbD4gPT4geworICAgIGNvbnN0
IG9iID0gYnVpbGRPdXRib3VuZCgpOworICAgIGlmICghb2IpIHJldHVybiBudWxsOworICAgIHNl
dFRlc3RpbmcodHJ1ZSk7CisgICAgY29uc3QgbXNnID0gYXdhaXQgSHR0cFV0aWwucG9zdDxSZWxh
eVRlc3RSZXN1bHQ+KAorICAgICAgJy9wYW5lbC9hcGkveHJheS90ZXN0T3V0Ym91bmQnLAorICAg
ICAgeyBvdXRib3VuZDogSlNPTi5zdHJpbmdpZnkob2IpLCBtb2RlOiAnaHR0cCcgfSwKKyAgICAg
IHsgc2lsZW50OiB0cnVlIH0sCisgICAgKTsKKyAgICBzZXRUZXN0aW5nKGZhbHNlKTsKKyAgICBj
b25zdCByZXN1bHQ6IFJlbGF5VGVzdFJlc3VsdCA9CisgICAgICBtc2cuc3VjY2VzcyAmJiBtc2cu
b2JqCisgICAgICAgID8gbXNnLm9iagorICAgICAgICA6IHsgc3VjY2VzczogZmFsc2UsIGRlbGF5
OiAtMSwgZXJyb3I6IG1zZy5tc2cgfHwgdCgncGFnZXMueHJheS5yZWxheS5mYWlsJykgfTsKKyAg
ICBzZXRUZXN0KHJlc3VsdCk7CisgICAgcmV0dXJuIHJlc3VsdDsKKyAgfTsKKworICBjb25zdCBv
bk9rID0gYXN5bmMgKCkgPT4geworICAgIGNvbnN0IG9iID0gYnVpbGRPdXRib3VuZCgpOworICAg
IGlmICghaXNWYWxpZCB8fCAhb2IgfHwgIWNvbmZpZykgcmV0dXJuOworICAgIHNldFNhdmluZyh0
cnVlKTsKKyAgICB0cnkgeworICAgICAgY29uc3QgcmVzdWx0ID0gYXdhaXQgcnVuVGVzdCgpOwor
ICAgICAgLy8gQSBjb25maWcgWHJheSByZWplY3RzIHdvdWxkIHN0b3AgdGhlIHdob2xlIGNvcmUg
KGV2ZXJ5IGluYm91bmQpIGFmdGVyIHRoZSBzYXZlLgorICAgICAgaWYgKHJlc3VsdCAmJiAhcmVz
dWx0LnN1Y2Nlc3MgJiYgKHJlc3VsdC5lcnJvciA/PyAnJykuc3RhcnRzV2l0aCgnWHJheSBwcm9j
ZXNzIGV4aXRlZCcpKSB7CisgICAgICAgIG1lc3NhZ2VBcGkuZXJyb3IodCgncGFnZXMueHJheS5y
ZWxheS5jb25maWdSZWplY3RlZCcpKTsKKyAgICAgICAgcmV0dXJuOworICAgICAgfQorICAgICAg
bGV0IHRlc3RVcmwgPSAnJzsKKyAgICAgIHRyeSB7CisgICAgICAgIHRlc3RVcmwgPSAoYXdhaXQg
ZmV0Y2hYcmF5Q29uZmlnKCkpLm91dGJvdW5kVGVzdFVybCA/PyAnJzsKKyAgICAgIH0gY2F0Y2gg
eworICAgICAgICBtZXNzYWdlQXBpLmVycm9yKHQoJ3BhZ2VzLnhyYXkucmVsYXkuZmFpbCcpKTsK
KyAgICAgICAgcmV0dXJuOworICAgICAgfQorICAgICAgY29uc3QgbmV4dCA9IGFwcGx5UmVsYXko
Y29uZmlnLCBvYiwgc2VsZWN0ZWQpOworICAgICAgY29uc3QgbXNnID0gYXdhaXQgSHR0cFV0aWwu
cG9zdCgnL3BhbmVsL2FwaS94cmF5L3VwZGF0ZScsIHsKKyAgICAgICAgeHJheVNldHRpbmc6IEpT
T04uc3RyaW5naWZ5KG5leHQsIG51bGwsIDIpLAorICAgICAgICBvdXRib3VuZFRlc3RVcmw6IHRl
c3RVcmwsCisgICAgICB9KTsKKyAgICAgIGlmICghbXNnLnN1Y2Nlc3MpIHJldHVybjsKKyAgICAg
IGlmIChyZXN1bHQgJiYgIXJlc3VsdC5zdWNjZXNzKSBtZXNzYWdlQXBpLndhcm5pbmcodCgncGFn
ZXMueHJheS5yZWxheS5hZGRlZEJ1dEZhaWxlZCcpKTsKKyAgICAgIGVsc2UgbWVzc2FnZUFwaS5z
dWNjZXNzKHQoJ3BhZ2VzLnhyYXkucmVsYXkuYWRkZWQnKSk7CisgICAgICBvbkRvbmUoKTsKKyAg
ICAgIG9uQ2xvc2UoKTsKKyAgICB9IGZpbmFsbHkgeworICAgICAgc2V0U2F2aW5nKGZhbHNlKTsK
KyAgICB9CisgIH07CisKKyAgcmV0dXJuICgKKyAgICA8TW9kYWwKKyAgICAgIG9wZW49e29wZW59
CisgICAgICB0aXRsZT17dCgncGFnZXMueHJheS5yZWxheS50aXRsZScpfQorICAgICAgb25DYW5j
ZWw9e29uQ2xvc2V9CisgICAgICBvbk9rPXsoKSA9PiB2b2lkIG9uT2soKX0KKyAgICAgIG9rVGV4
dD17dCgncGFnZXMueHJheS5yZWxheS5hZGQnKX0KKyAgICAgIGNhbmNlbFRleHQ9e3QoJ2Nsb3Nl
Jyl9CisgICAgICBva0J1dHRvblByb3BzPXt7IGRpc2FibGVkOiAhaXNWYWxpZCB9fQorICAgICAg
Y29uZmlybUxvYWRpbmc9e3NhdmluZ30KKyAgICAgIG1hc2tDbG9zYWJsZT17ZmFsc2V9CisgICAg
ICBkZXN0cm95T25IaWRkZW4KKyAgICA+CisgICAgICB7Y29udGV4dEhvbGRlcn0KKyAgICAgIDxB
bGVydCB0eXBlPSJpbmZvIiBzaG93SWNvbiB0aXRsZT17dCgncGFnZXMueHJheS5yZWxheS5kZXNj
Jyl9IHN0eWxlPXt7IG1hcmdpbkJvdHRvbTogMTIgfX0gLz4KKyAgICAgIDxGb3JtIGxheW91dD0i
dmVydGljYWwiPgorICAgICAgICA8Rm9ybS5JdGVtIGxhYmVsPXt0KCdwYWdlcy54cmF5LnJlbGF5
LmxpbmsnKX0+CisgICAgICAgICAgPElucHV0LlRleHRBcmVhCisgICAgICAgICAgICB2YWx1ZT17
bGlua30KKyAgICAgICAgICAgIGF1dG9TaXplPXt7IG1pblJvd3M6IDMsIG1heFJvd3M6IDYgfX0K
KyAgICAgICAgICAgIHBsYWNlaG9sZGVyPSJ2bGVzczovLyB2bWVzczovLyB0cm9qYW46Ly8gc3M6
Ly8gaHlzdGVyaWEyOi8vIgorICAgICAgICAgICAgb25DaGFuZ2U9eyhlKSA9PiB7CisgICAgICAg
ICAgICAgIHNldExpbmsoZS50YXJnZXQudmFsdWUpOworICAgICAgICAgICAgICBwYXJzZUxpbmso
ZS50YXJnZXQudmFsdWUpOworICAgICAgICAgICAgfX0KKyAgICAgICAgICAvPgorICAgICAgICAg
IHtsaW5rLnRyaW0oKSAhPT0gJycgJiYgIW91dGJvdW5kICYmICgKKyAgICAgICAgICAgIDxUeXBv
Z3JhcGh5LlRleHQgdHlwZT0iZGFuZ2VyIj57dCgncGFnZXMueHJheS5yZWxheS5iYWRMaW5rJyl9
PC9UeXBvZ3JhcGh5LlRleHQ+CisgICAgICAgICAgKX0KKyAgICAgICAgICB7b3V0Ym91bmQgJiYg
KAorICAgICAgICAgICAgPFNwYWNlIHNpemU9ezR9IHdyYXAgc3R5bGU9e3sgbWFyZ2luVG9wOiA2
IH19PgorICAgICAgICAgICAgICA8VGFnIGNvbG9yPSJwdXJwbGUiPntTdHJpbmcob3V0Ym91bmQu
cHJvdG9jb2wgPz8gJycpfTwvVGFnPgorICAgICAgICAgICAgICB7dHlwZW9mIHN0cmVhbT8ubmV0
d29yayA9PT0gJ3N0cmluZycgJiYgPFRhZyBjb2xvcj0iYmx1ZSI+e3N0cmVhbS5uZXR3b3JrfTwv
VGFnPn0KKyAgICAgICAgICAgICAge3R5cGVvZiBzdHJlYW0/LnNlY3VyaXR5ID09PSAnc3RyaW5n
JyAmJiBzdHJlYW0uc2VjdXJpdHkgIT09ICdub25lJyAmJiAoCisgICAgICAgICAgICAgICAgPFRh
ZyBjb2xvcj0iZ3JlZW4iPntzdHJlYW0uc2VjdXJpdHl9PC9UYWc+CisgICAgICAgICAgICAgICl9
CisgICAgICAgICAgICAgIHtzZXJ2ZXIgJiYgKAorICAgICAgICAgICAgICAgIDxUeXBvZ3JhcGh5
LlRleHQ+CisgICAgICAgICAgICAgICAgICB7c2VydmVyLmFkZHJlc3N9OntzZXJ2ZXIucG9ydH0K
KyAgICAgICAgICAgICAgICA8L1R5cG9ncmFwaHkuVGV4dD4KKyAgICAgICAgICAgICAgKX0KKyAg
ICAgICAgICAgIDwvU3BhY2U+CisgICAgICAgICAgKX0KKyAgICAgICAgPC9Gb3JtLkl0ZW0+CisK
KyAgICAgICAge3RscyAmJiAoCisgICAgICAgICAgPEZvcm0uSXRlbSBsYWJlbD17dCgncGFnZXMu
eHJheS5yZWxheS5jZXJ0Jyl9PgorICAgICAgICAgICAge2luc2VjdXJlICYmICgKKyAgICAgICAg
ICAgICAgPEFsZXJ0CisgICAgICAgICAgICAgICAgdHlwZT0id2FybmluZyIKKyAgICAgICAgICAg
ICAgICBzaG93SWNvbgorICAgICAgICAgICAgICAgIHN0eWxlPXt7IG1hcmdpbkJvdHRvbTogNiB9
fQorICAgICAgICAgICAgICAgIHRpdGxlPXt0KGlzVWRwID8gJ3BhZ2VzLnhyYXkucmVsYXkuaW5z
ZWN1cmVVZHBIaW50JyA6ICdwYWdlcy54cmF5LnJlbGF5Lmluc2VjdXJlSGludCcpfQorICAgICAg
ICAgICAgICAvPgorICAgICAgICAgICAgKX0KKyAgICAgICAgICAgIDxTcGFjZSB3cmFwPgorICAg
ICAgICAgICAgICB7IWlzVWRwICYmICgKKyAgICAgICAgICAgICAgICA8QnV0dG9uCisgICAgICAg
ICAgICAgICAgICBzaXplPSJzbWFsbCIKKyAgICAgICAgICAgICAgICAgIGljb249ezxTYWZldHlD
ZXJ0aWZpY2F0ZU91dGxpbmVkIGFyaWEtaGlkZGVuIC8+fQorICAgICAgICAgICAgICAgICAgbG9h
ZGluZz17Y2VydExvYWRpbmd9CisgICAgICAgICAgICAgICAgICBvbkNsaWNrPXsoKSA9PiBvdXRi
b3VuZCAmJiB2b2lkIGZldGNoQ2VydChvdXRib3VuZCl9CisgICAgICAgICAgICAgICAgPgorICAg
ICAgICAgICAgICAgICAge3QoJ3BhZ2VzLnhyYXkucmVsYXkuZmV0Y2hDZXJ0Jyl9CisgICAgICAg
ICAgICAgICAgPC9CdXR0b24+CisgICAgICAgICAgICAgICl9CisgICAgICAgICAgICAgIHtjZXJ0
ICYmICgKKyAgICAgICAgICAgICAgICA8VGFnIGNvbG9yPXtjZXJ0LnZhbGlkID8gJ2dyZWVuJyA6
ICdvcmFuZ2UnfT4KKyAgICAgICAgICAgICAgICAgIHt0KGNlcnQudmFsaWQgPyAncGFnZXMueHJh
eS5yZWxheS5jZXJ0VmFsaWQnIDogJ3BhZ2VzLnhyYXkucmVsYXkuY2VydFBpbm5lZCcpfQorICAg
ICAgICAgICAgICAgIDwvVGFnPgorICAgICAgICAgICAgICApfQorICAgICAgICAgICAgPC9TcGFj
ZT4KKyAgICAgICAgICAgIDxJbnB1dAorICAgICAgICAgICAgICBzdHlsZT17eyBtYXJnaW5Ub3A6
IDYgfX0KKyAgICAgICAgICAgICAgcHJlZml4PSJTSEEyNTYiCisgICAgICAgICAgICAgIHBsYWNl
aG9sZGVyPXt0KCdwYWdlcy54cmF5LnJlbGF5LnBpblBsYWNlaG9sZGVyJyl9CisgICAgICAgICAg
ICAgIHZhbHVlPXtwaW59CisgICAgICAgICAgICAgIG9uQ2hhbmdlPXsoZSkgPT4KKyAgICAgICAg
ICAgICAgICBzZXRPdXRib3VuZCgocHJldikgPT4gKHByZXYgPyB3aXRoUGluKHByZXYsIGUudGFy
Z2V0LnZhbHVlLnRyaW0oKSkgOiBwcmV2KSkKKyAgICAgICAgICAgICAgfQorICAgICAgICAgICAg
Lz4KKyAgICAgICAgICAgIHtjZXJ0ICYmICgKKyAgICAgICAgICAgICAgPFR5cG9ncmFwaHkuVGV4
dCB0eXBlPSJzZWNvbmRhcnkiIHN0eWxlPXt7IGZvbnRTaXplOiAxMiB9fT4KKyAgICAgICAgICAg
ICAgICB7Y2VydC5kbnNOYW1lcyB8fCBjZXJ0LnN1YmplY3R9IMK3IHt0KCdwYWdlcy54cmF5LnJl
bGF5LmNlcnRFeHBpcmUnKX17JyAnfQorICAgICAgICAgICAgICAgIHtuZXcgRGF0ZShjZXJ0Lm5v
dEFmdGVyKS50b0xvY2FsZURhdGVTdHJpbmcoKX0KKyAgICAgICAgICAgICAgPC9UeXBvZ3JhcGh5
LlRleHQ+CisgICAgICAgICAgICApfQorICAgICAgICAgICAge2NlcnRFcnJvciAmJiAoCisgICAg
ICAgICAgICAgIDxkaXY+CisgICAgICAgICAgICAgICAgPFR5cG9ncmFwaHkuVGV4dCB0eXBlPSJk
YW5nZXIiPntjZXJ0RXJyb3J9PC9UeXBvZ3JhcGh5LlRleHQ+CisgICAgICAgICAgICAgIDwvZGl2
PgorICAgICAgICAgICAgKX0KKyAgICAgICAgICA8L0Zvcm0uSXRlbT4KKyAgICAgICAgKX0KKwor
ICAgICAgICA8Rm9ybS5JdGVtCisgICAgICAgICAgbGFiZWw9e3QoJ3BhZ2VzLnhyYXkub3V0Ym91
bmQudGFnJyl9CisgICAgICAgICAgdmFsaWRhdGVTdGF0dXM9e2R1cGxpY2F0ZVRhZyA/ICd3YXJu
aW5nJyA6IHVuZGVmaW5lZH0KKyAgICAgICAgICBoZWxwPXtkdXBsaWNhdGVUYWcgPyB0KCdwYWdl
cy54cmF5LnJlbGF5LmR1cFRhZycpIDogdW5kZWZpbmVkfQorICAgICAgICA+CisgICAgICAgICAg
PElucHV0IHZhbHVlPXt0YWd9IHBsYWNlaG9sZGVyPSJyZWxheS11cyIgb25DaGFuZ2U9eyhlKSA9
PiBzZXRUYWcoZS50YXJnZXQudmFsdWUudHJpbSgpKX0gLz4KKyAgICAgICAgPC9Gb3JtLkl0ZW0+
CisKKyAgICAgICAgPEZvcm0uSXRlbQorICAgICAgICAgIGxhYmVsPXt0KCdwYWdlcy54cmF5LnJl
bGF5LmluYm91bmRzJyl9CisgICAgICAgICAgaGVscD17CisgICAgICAgICAgICBtb3ZlZEluYm91
bmRzLmxlbmd0aCA+IDAKKyAgICAgICAgICAgICAgPyBgJHt0KCdwYWdlcy54cmF5LnJlbGF5LnJl
cGxhY2VIaW50Jyl9ICR7bW92ZWRJbmJvdW5kcy5qb2luKCcsICcpfWAKKyAgICAgICAgICAgICAg
OiB1bmRlZmluZWQKKyAgICAgICAgICB9CisgICAgICAgID4KKyAgICAgICAgICA8U2VsZWN0Cisg
ICAgICAgICAgICBtb2RlPSJtdWx0aXBsZSIKKyAgICAgICAgICAgIHZhbHVlPXtzZWxlY3RlZH0K
KyAgICAgICAgICAgIG9uQ2hhbmdlPXsodjogc3RyaW5nW10pID0+IHNldFNlbGVjdGVkKHYpfQor
ICAgICAgICAgICAgcGxhY2Vob2xkZXI9e3QoJ3BhZ2VzLnhyYXkucmVsYXkuaW5ib3VuZHNIaW50
Jyl9CisgICAgICAgICAgICBvcHRpb25zPXtpbmJvdW5kVGFncworICAgICAgICAgICAgICAuZmls
dGVyKChpblRhZykgPT4gaW5UYWcgJiYgaW5UYWcgIT09ICdhcGknKQorICAgICAgICAgICAgICAu
bWFwKChpblRhZykgPT4gKHsgbGFiZWw6IGluVGFnLCB2YWx1ZTogaW5UYWcgfSkpfQorICAgICAg
ICAgIC8+CisgICAgICAgIDwvRm9ybS5JdGVtPgorCisgICAgICAgIDxGb3JtLkl0ZW0gbGFiZWw9
e3QoJ3BhZ2VzLnhyYXkucmVsYXkudGVzdCcpfT4KKyAgICAgICAgICA8U3BhY2Ugd3JhcD4KKyAg
ICAgICAgICAgIDxCdXR0b24KKyAgICAgICAgICAgICAgaWNvbj17PFRodW5kZXJib2x0T3V0bGlu
ZWQgYXJpYS1oaWRkZW4gLz59CisgICAgICAgICAgICAgIGxvYWRpbmc9e3Rlc3Rpbmd9CisgICAg
ICAgICAgICAgIGRpc2FibGVkPXshb3V0Ym91bmR9CisgICAgICAgICAgICAgIG9uQ2xpY2s9eygp
ID0+IHZvaWQgcnVuVGVzdCgpfQorICAgICAgICAgICAgPgorICAgICAgICAgICAgICB7dCgncGFn
ZXMueHJheS5yZWxheS50ZXN0Tm93Jyl9CisgICAgICAgICAgICA8L0J1dHRvbj4KKyAgICAgICAg
ICAgIHt0ZXN0ICYmCisgICAgICAgICAgICAgICh0ZXN0LnN1Y2Nlc3MgPyAoCisgICAgICAgICAg
ICAgICAgPFRhZyBjb2xvcj17ZGVsYXlDb2xvcih0ZXN0LmRlbGF5KX0+e3Rlc3QuZGVsYXl9IG1z
PC9UYWc+CisgICAgICAgICAgICAgICkgOiAoCisgICAgICAgICAgICAgICAgPFRhZyBjb2xvcj0i
cmVkIj57dCgncGFnZXMueHJheS5yZWxheS5mYWlsJyl9PC9UYWc+CisgICAgICAgICAgICAgICkp
fQorICAgICAgICAgIDwvU3BhY2U+CisgICAgICAgICAge3Rlc3QgJiYgIXRlc3Quc3VjY2VzcyAm
JiB0ZXN0LmVycm9yICYmICgKKyAgICAgICAgICAgIDxkaXY+CisgICAgICAgICAgICAgIDxUeXBv
Z3JhcGh5LlRleHQgdHlwZT0iZGFuZ2VyIiBzdHlsZT17eyB3b3JkQnJlYWs6ICdicmVhay1hbGwn
IH19PgorICAgICAgICAgICAgICAgIHt0ZXN0LmVycm9yfQorICAgICAgICAgICAgICA8L1R5cG9n
cmFwaHkuVGV4dD4KKyAgICAgICAgICAgIDwvZGl2PgorICAgICAgICAgICl9CisgICAgICAgIDwv
Rm9ybS5JdGVtPgorICAgICAgPC9Gb3JtPgorICAgIDwvTW9kYWw+CisgICk7Cit9CmRpZmYgLS1n
aXQgYS9mcm9udGVuZC9zcmMvdGVzdC9vdmVydmlldy11cGRhdGUtdGFnLWtleWJvYXJkLnRlc3Qu
dHN4IGIvZnJvbnRlbmQvc3JjL3Rlc3Qvb3ZlcnZpZXctdXBkYXRlLXRhZy1rZXlib2FyZC50ZXN0
LnRzeAppbmRleCA5M2VlNjQ1Li5lY2RhZTg2IDEwMDY0NAotLS0gYS9mcm9udGVuZC9zcmMvdGVz
dC9vdmVydmlldy11cGRhdGUtdGFnLWtleWJvYXJkLnRlc3QudHN4CisrKyBiL2Zyb250ZW5kL3Ny
Yy90ZXN0L292ZXJ2aWV3LXVwZGF0ZS10YWcta2V5Ym9hcmQudGVzdC50c3gKQEAgLTI4LDYgKzI4
LDcgQEAgZGVzY3JpYmUoJ092ZXJ2aWV3QWN0aW9uQmFyIHVwZGF0ZSB0YWcnLCAoKSA9PiB7CiAg
ICAgICAgIG9uT3BlbkFtbmV6aWFXR0xvZ3M9e25vb3B9CiAgICAgICAgIG9uT3BlbkNvbmZpZz17
bm9vcH0KICAgICAgICAgb25PcGVuQmFja3VwPXtub29wfQorICAgICAgICBvbk9wZW5Eb21haW49
e25vb3B9CiAgICAgICAgIG9uT3BlblN5c3RlbUhpc3Rvcnk9e25vb3B9CiAgICAgICAgIG9uT3Bl
blhyYXlNZXRyaWNzPXtub29wfQogICAgICAgICBvbk9wZW5QYW5lbFVwZGF0ZT17b25PcGVuUGFu
ZWxVcGRhdGV9CmRpZmYgLS1naXQgYS9pbnRlcm5hbC9kYXRhYmFzZS9kYi5nbyBiL2ludGVybmFs
L2RhdGFiYXNlL2RiLmdvCmluZGV4IDM2NTY5MzYuLmZiMzExMjIgMTAwNjQ0Ci0tLSBhL2ludGVy
bmFsL2RhdGFiYXNlL2RiLmdvCisrKyBiL2ludGVybmFsL2RhdGFiYXNlL2RiLmdvCkBAIC0xNzM3
LDYgKzE3MzcsMTAgQEAgZnVuYyBydW5TZWVkZXJzKGlzVXNlcnNFbXB0eSBib29sKSBlcnJvciB7
CiAJCXJldHVybiBlcnIKIAl9CiAKKwlpZiBlcnIgOj0gbm9ybWFsaXplSW5ib3VuZFBpbm5lZFBl
ZXJDZXJ0U3RyaW5ncygpOyBlcnIgIT0gbmlsIHsKKwkJcmV0dXJuIGVycgorCX0KKwogCS8vIElk
ZW1wb3RlbnQsIG5vdCBzZWVkZXItZ2F0ZWQ6IGJhZCB2YWx1ZXMgY2FuIHJlLWVudGVyIHZpYSBh
IHJlc3RvcmVkCiAJLy8gYmFja3VwLCBzbyByZS1jaGVjayBvbiBldmVyeSBzdGFydC4KIAlyZXR1
cm4gbm9ybWFsaXplU2V0dGluZ1BhdGhzKCkKZGlmZiAtLWdpdCBhL2ludGVybmFsL2RhdGFiYXNl
L3JlbGF5X2NvbXBhdC5nbyBiL2ludGVybmFsL2RhdGFiYXNlL3JlbGF5X2NvbXBhdC5nbwpuZXcg
ZmlsZSBtb2RlIDEwMDY0NAppbmRleCAwMDAwMDAwLi44YmM5N2FmCi0tLSAvZGV2L251bGwKKysr
IGIvaW50ZXJuYWwvZGF0YWJhc2UvcmVsYXlfY29tcGF0LmdvCkBAIC0wLDAgKzEsNTIgQEAKK3Bh
Y2thZ2UgZGF0YWJhc2UKKworaW1wb3J0ICgKKwkiZW5jb2RpbmcvanNvbiIKKwkibG9nIgorCSJz
dHJpbmdzIgorCisJImdpdGh1Yi5jb20vbWhzYW5hZWkvM3gtdWkvdjMvaW50ZXJuYWwvZGF0YWJh
c2UvbW9kZWwiCispCisKKy8vIG5vcm1hbGl6ZUluYm91bmRQaW5uZWRQZWVyQ2VydFN0cmluZ3Mg
Y29udmVydHMgdGxzU2V0dGluZ3Muc2V0dGluZ3MucGlubmVkUGVlckNlcnRTaGEyNTYKKy8vIHN0
b3JlZCBhcyBhIGNvbW1hIHNlcGFyYXRlZCBzdHJpbmcgKHdyaXR0ZW4gYnkgcGF0Y2hlZCAyLngg
cGFuZWxzKSBpbnRvIHRoZQorLy8gW11zdHJpbmcgc2hhcGUgdjMgZXhwZWN0cy4gSWRlbXBvdGVu
dCwgc28gaXQgcnVucyBvbiBldmVyeSBzdGFydCBhbmQgYWxzbworLy8gZml4ZXMgdmFsdWVzIHRo
YXQgY29tZSBiYWNrIHRocm91Z2ggYSByZXN0b3JlZCBiYWNrdXAuCitmdW5jIG5vcm1hbGl6ZUlu
Ym91bmRQaW5uZWRQZWVyQ2VydFN0cmluZ3MoKSBlcnJvciB7CisJdmFyIGluYm91bmRzIFtdbW9k
ZWwuSW5ib3VuZAorCWlmIGVyciA6PSBkYi5TZWxlY3QoImlkIiwgInN0cmVhbV9zZXR0aW5ncyIp
LkZpbmQoJmluYm91bmRzKS5FcnJvcjsgZXJyICE9IG5pbCB7CisJCXJldHVybiBlcnIKKwl9CisJ
Zm9yIF8sIGluYm91bmQgOj0gcmFuZ2UgaW5ib3VuZHMgeworCQlpZiAhc3RyaW5ncy5Db250YWlu
cyhpbmJvdW5kLlN0cmVhbVNldHRpbmdzLCAicGlubmVkUGVlckNlcnRTaGEyNTYiKSB7CisJCQlj
b250aW51ZQorCQl9CisJCXZhciBzdHJlYW0gbWFwW3N0cmluZ11hbnkKKwkJaWYgZXJyIDo9IGpz
b24uVW5tYXJzaGFsKFtdYnl0ZShpbmJvdW5kLlN0cmVhbVNldHRpbmdzKSwgJnN0cmVhbSk7IGVy
ciAhPSBuaWwgeworCQkJY29udGludWUKKwkJfQorCQl0bHMsIF8gOj0gc3RyZWFtWyJ0bHNTZXR0
aW5ncyJdLihtYXBbc3RyaW5nXWFueSkKKwkJc2V0dGluZ3MsIF8gOj0gdGxzWyJzZXR0aW5ncyJd
LihtYXBbc3RyaW5nXWFueSkKKwkJcmF3LCBvayA6PSBzZXR0aW5nc1sicGlubmVkUGVlckNlcnRT
aGEyNTYiXS4oc3RyaW5nKQorCQlpZiAhb2sgeworCQkJY29udGludWUKKwkJfQorCQlwaW5zIDo9
IFtdc3RyaW5ne30KKwkJZm9yIF8sIHAgOj0gcmFuZ2Ugc3RyaW5ncy5TcGxpdChyYXcsICIsIikg
eworCQkJaWYgcCA9IHN0cmluZ3MuVHJpbVNwYWNlKHApOyBwICE9ICIiIHsKKwkJCQlwaW5zID0g
YXBwZW5kKHBpbnMsIHApCisJCQl9CisJCX0KKwkJc2V0dGluZ3NbInBpbm5lZFBlZXJDZXJ0U2hh
MjU2Il0gPSBwaW5zCisJCW91dCwgZXJyIDo9IGpzb24uTWFyc2hhbEluZGVudChzdHJlYW0sICIi
LCAiICAiKQorCQlpZiBlcnIgIT0gbmlsIHsKKwkJCWNvbnRpbnVlCisJCX0KKwkJaWYgZXJyIDo9
IGRiLk1vZGVsKCZtb2RlbC5JbmJvdW5ke30pLldoZXJlKCJpZCA9ID8iLCBpbmJvdW5kLklkKS4K
KwkJCVVwZGF0ZSgic3RyZWFtX3NldHRpbmdzIiwgc3RyaW5nKG91dCkpLkVycm9yOyBlcnIgIT0g
bmlsIHsKKwkJCXJldHVybiBlcnIKKwkJfQorCQlsb2cuUHJpbnRmKCJQaW5uZWRQZWVyQ2VydEZp
eDogY29udmVydGVkIHBpbiBzdHJpbmcgdG8gbGlzdCBmb3IgaW5ib3VuZCAlZCIsIGluYm91bmQu
SWQpCisJfQorCXJldHVybiBuaWwKK30KZGlmZiAtLWdpdCBhL2ludGVybmFsL3N1Yi9zZXJ2aWNl
LmdvIGIvaW50ZXJuYWwvc3ViL3NlcnZpY2UuZ28KaW5kZXggYjJhYWFlYS4uZDVkODY2ZiAxMDA2
NDQKLS0tIGEvaW50ZXJuYWwvc3ViL3NlcnZpY2UuZ28KKysrIGIvaW50ZXJuYWwvc3ViL3NlcnZp
Y2UuZ28KQEAgLTk4Miw2ICs5ODIsMTEgQEAgZnVuYyAocyAqU3ViU2VydmljZSkgZ2VuVHVpY0xp
bmsoaW5ib3VuZCAqbW9kZWwuSW5ib3VuZCwgZW1haWwgc3RyaW5nKSBzdHJpbmcgewogCQlwYXJh
bXNbInVkcF9yZWxheV9tb2RlIl0gPSBpbnN0LlVEUFJlbGF5TW9kZQogCX0KIAlwYXJhbXNbImFs
bG93X2luc2VjdXJlIl0gPSAiMCIKKwkvLyBTZWxmLXNpZ25lZCBjZXJ0cyBmcm9tIHRoZSBwcm90
b2NvbCB0ZW1wbGF0ZXMgY2Fubm90IGJlIHZlcmlmaWVkLCBhbmQgVFVJQworCS8vIGxpbmtzIGhh
dmUgbm8gcGluIHBhcmFtZXRlciwgc28gdGhvc2UgbGlua3MgbXVzdCBza2lwIHZlcmlmaWNhdGlv
bi4KKwlpZiBzdHJpbmdzLkNvbnRhaW5zKGluc3QuQ2VydGlmaWNhdGUsICIvY2VydHMvc2VsZnNp
Z25lZC0iKSB7CisJCXBhcmFtc1siYWxsb3dfaW5zZWN1cmUiXSA9ICIxIgorCX0KIAogCXN0cmVh
bSA6PSB1bm1hcnNoYWxTdHJlYW1TZXR0aW5ncyhpbmJvdW5kLlN0cmVhbVNldHRpbmdzKQogCWV4
dGVybmFsUHJveGllcywgXyA6PSBzdHJlYW1bImV4dGVybmFsUHJveHkiXS4oW11hbnkpCmRpZmYg
LS1naXQgYS9pbnRlcm5hbC93ZWIvY29udHJvbGxlci9pbmJvdW5kLmdvIGIvaW50ZXJuYWwvd2Vi
L2NvbnRyb2xsZXIvaW5ib3VuZC5nbwppbmRleCA3ZGI5ODJhLi5iNWU2ZTQxIDEwMDY0NAotLS0g
YS9pbnRlcm5hbC93ZWIvY29udHJvbGxlci9pbmJvdW5kLmdvCisrKyBiL2ludGVybmFsL3dlYi9j
b250cm9sbGVyL2luYm91bmQuZ28KQEAgLTE4OSw2ICsxODksOSBAQCBmdW5jIChhICpJbmJvdW5k
Q29udHJvbGxlcikgYWRkSW5ib3VuZChjICpnaW4uQ29udGV4dCkgewogCQlyZXR1cm4KIAl9CiAJ
anNvbk1zZ09iaihjLCBJMThuV2ViKGMsICJwYWdlcy5pbmJvdW5kcy50b2FzdHMuaW5ib3VuZENy
ZWF0ZVN1Y2Nlc3MiKSwgaW5ib3VuZCwgbmlsKQorCWlmIGluYm91bmQgIT0gbmlsICYmIGluYm91
bmQuTm9kZUlEID09IG5pbCB7CisJCWdvIHNlcnZpY2UuT3BlbkZpcmV3YWxsUG9ydChpbmJvdW5k
Lkxpc3RlbiwgaW5ib3VuZC5Qb3J0LCBzdHJpbmcoaW5ib3VuZC5Qcm90b2NvbCkpCisJfQogCWlm
IG5lZWRSZXN0YXJ0IHsKIAkJYS54cmF5U2VydmljZS5TZXRUb05lZWRSZXN0YXJ0KCkKIAl9CkBA
IC0yNjksNiArMjcyLDkgQEAgZnVuYyAoYSAqSW5ib3VuZENvbnRyb2xsZXIpIHVwZGF0ZUluYm91
bmQoYyAqZ2luLkNvbnRleHQpIHsKIAkJcmV0dXJuCiAJfQogCWpzb25Nc2dPYmooYywgSTE4bldl
YihjLCAicGFnZXMuaW5ib3VuZHMudG9hc3RzLmluYm91bmRVcGRhdGVTdWNjZXNzIiksIGluYm91
bmQsIG5pbCkKKwlpZiBpbmJvdW5kICE9IG5pbCAmJiBpbmJvdW5kLk5vZGVJRCA9PSBuaWwgewor
CQlnbyBzZXJ2aWNlLk9wZW5GaXJld2FsbFBvcnQoaW5ib3VuZC5MaXN0ZW4sIGluYm91bmQuUG9y
dCwgc3RyaW5nKGluYm91bmQuUHJvdG9jb2wpKQorCX0KIAlpZiBuZWVkUmVzdGFydCB7CiAJCWEu
eHJheVNlcnZpY2UuU2V0VG9OZWVkUmVzdGFydCgpCiAJfQpkaWZmIC0tZ2l0IGEvaW50ZXJuYWwv
d2ViL2NvbnRyb2xsZXIva2l0X2RvbWFpbi5nbyBiL2ludGVybmFsL3dlYi9jb250cm9sbGVyL2tp
dF9kb21haW4uZ28KbmV3IGZpbGUgbW9kZSAxMDA2NDQKaW5kZXggMDAwMDAwMC4uNDI5NTMyNQot
LS0gL2Rldi9udWxsCisrKyBiL2ludGVybmFsL3dlYi9jb250cm9sbGVyL2tpdF9kb21haW4uZ28K
QEAgLTAsMCArMSw0OCBAQAorcGFja2FnZSBjb250cm9sbGVyCisKK2ltcG9ydCAoCisJImVycm9y
cyIKKworCSJnaXRodWIuY29tL2dpbi1nb25pYy9naW4iCisKKwkiZ2l0aHViLmNvbS9taHNhbmFl
aS8zeC11aS92My9pbnRlcm5hbC93ZWIvc2VydmljZSIKKykKKworLy8ga2l0RmFpbCByZXBvcnRz
IGEgZmFpbHVyZSB3aXRoIHRoZSBlcnJvciB0ZXh0IGFsb25lIGFzIHRoZSBtZXNzYWdlLgorZnVu
YyBraXRGYWlsKGMgKmdpbi5Db250ZXh0LCBlcnIgZXJyb3IpIHsganNvbk1zZyhjLCBlcnIuRXJy
b3IoKSwgZXJyb3JzLk5ldygiIikpIH0KKworZnVuYyAoYSAqU2VydmVyQ29udHJvbGxlcikga2l0
U2VydmVySVAoKSBzdHJpbmcgeworCWlmIHN0IDo9IGEuc2VydmVyU2VydmljZS5DdXJyZW50U3Rh
dHVzKCk7IHN0ICE9IG5pbCB7CisJCXJldHVybiBzdC5QdWJsaWNJUC5JUHY0CisJfQorCXJldHVy
biAiIgorfQorCisvLyBnZXRLaXREb21haW4gcmV0dXJucyB0aGUgcGFuZWwgZG9tYWluLCBpdHMg
Y2VydGlmaWNhdGUgYW5kIHRoZSBsYXN0IGNoYW5nZSBqb2IuCitmdW5jIChhICpTZXJ2ZXJDb250
cm9sbGVyKSBnZXRLaXREb21haW4oYyAqZ2luLkNvbnRleHQpIHsKKwlqc29uT2JqKGMsICgmc2Vy
dmljZS5LaXREb21haW5TZXJ2aWNle30pLkluZm8oYS5raXRTZXJ2ZXJJUCgpKSwgbmlsKQorfQor
CisvLyBjaGVja0tpdERvbWFpbiByZXNvbHZlcyBhIGRvbWFpbiBhbmQgdGVsbHMgd2hldGhlciBp
dCBwb2ludHMgYXQgdGhpcyBzZXJ2ZXIuCitmdW5jIChhICpTZXJ2ZXJDb250cm9sbGVyKSBjaGVj
a0tpdERvbWFpbihjICpnaW4uQ29udGV4dCkgeworCXJlcywgZXJyIDo9ICgmc2VydmljZS5LaXRE
b21haW5TZXJ2aWNle30pLkNoZWNrKGMuUG9zdEZvcm0oImRvbWFpbiIpLCBhLmtpdFNlcnZlcklQ
KCkpCisJaWYgZXJyICE9IG5pbCB7CisJCWtpdEZhaWwoYywgZXJyKQorCQlyZXR1cm4KKwl9CisJ
anNvbk9iaihjLCByZXMsIG5pbCkKK30KKworLy8gc2V0S2l0RG9tYWluIHF1ZXVlcyBhIGRvbWFp
biBjaGFuZ2UgZm9yIHRoZSB4LXVpLWtpdCByb290IGhlbHBlci4KK2Z1bmMgKGEgKlNlcnZlckNv
bnRyb2xsZXIpIHNldEtpdERvbWFpbihjICpnaW4uQ29udGV4dCkgeworCWRvbWFpbiA6PSBjLlBv
c3RGb3JtKCJkb21haW4iKQorCWlmIGRvbWFpbiA9PSAiIiB7CisJCWtpdEZhaWwoYywgZXJyb3Jz
Lk5ldygi6K+36L6T5YWl5Z+f5ZCNIikpCisJCXJldHVybgorCX0KKwlpZiBlcnIgOj0gKCZzZXJ2
aWNlLktpdERvbWFpblNlcnZpY2V7fSkuU3VibWl0KGRvbWFpbik7IGVyciAhPSBuaWwgeworCQlr
aXRGYWlsKGMsIGVycikKKwkJcmV0dXJuCisJfQorCWpzb25Nc2coYywgIuW3suaPkOS6pCIsIG5p
bCkKK30KZGlmZiAtLWdpdCBhL2ludGVybmFsL3dlYi9jb250cm9sbGVyL2xlZ2FjeV9pbXBvcnQu
Z28gYi9pbnRlcm5hbC93ZWIvY29udHJvbGxlci9sZWdhY3lfaW1wb3J0LmdvCm5ldyBmaWxlIG1v
ZGUgMTAwNjQ0CmluZGV4IDAwMDAwMDAuLmExMTE1NzMKLS0tIC9kZXYvbnVsbAorKysgYi9pbnRl
cm5hbC93ZWIvY29udHJvbGxlci9sZWdhY3lfaW1wb3J0LmdvCkBAIC0wLDAgKzEsMzUgQEAKK3Bh
Y2thZ2UgY29udHJvbGxlcgorCitpbXBvcnQgKAorCSJ0aW1lIgorCisJImdpdGh1Yi5jb20vZ2lu
LWdvbmljL2dpbiIKKworCSJnaXRodWIuY29tL21oc2FuYWVpLzN4LXVpL3YzL2ludGVybmFsL2xv
Z2dlciIKKwkiZ2l0aHViLmNvbS9taHNhbmFlaS8zeC11aS92My9pbnRlcm5hbC93ZWIvc2Vydmlj
ZSIKKykKKworLy8gaW1wb3J0TGVnYWN5REIgaW1wb3J0cyBhIGRhdGFiYXNlIGZyb20gYW4gb2xk
ZXIgcGFuZWwgYW5kIG1ha2VzIGl0IHJ1biBvbiB0aGlzCisvLyBtYWNoaW5lIGluIG9uZSBzdGVw
OiB0aGUgcmVndWxhciBpbXBvcnQgKHdpdGggaXRzIDIueCBkYXRhIG1pZ3JhdGlvbikgdGFraW5n
IHRoZQorLy8gb2xkIHBhbmVsJ3MgYWRkcmVzcyBhbmQgbG9naW5zLCB0aGVuIG1pc3NpbmcgY2Vy
dGlmaWNhdGUgZmlsZXMgYXJlIHJlcGxhY2VkIGFuZAorLy8gdGhlIGluYm91bmQsIHBhbmVsIGFu
ZCBzdWJzY3JpcHRpb24gcG9ydHMgYXJlIGFsbG93ZWQgaW4gdGhlIGhvc3QgZmlyZXdhbGwuCitm
dW5jIChhICpTZXJ2ZXJDb250cm9sbGVyKSBpbXBvcnRMZWdhY3lEQihjICpnaW4uQ29udGV4dCkg
eworCWZpbGUsIF8sIGVyciA6PSBjLlJlcXVlc3QuRm9ybUZpbGUoImRiIikKKwlpZiBlcnIgIT0g
bmlsIHsKKwkJanNvbk1zZyhjLCBJMThuV2ViKGMsICJwYWdlcy5pbmRleC5yZWFkRGF0YWJhc2VF
cnJvciIpLCBlcnIpCisJCXJldHVybgorCX0KKwlkZWZlciBmaWxlLkNsb3NlKCkKKwlrZWVwSG9z
dFNldHRpbmdzIDo9IGMuUmVxdWVzdC5Gb3JtVmFsdWUoImtlZXBIb3N0U2V0dGluZ3MiKSA9PSAi
dHJ1ZSIKKwlpZiBlcnIgOj0gYS5zZXJ2ZXJTZXJ2aWNlLkltcG9ydERCKGZpbGUsIGtlZXBIb3N0
U2V0dGluZ3MpOyBlcnIgIT0gbmlsIHsKKwkJanNvbk1zZyhjLCBJMThuV2ViKGMsICJwYWdlcy5p
bmRleC5pbXBvcnREYXRhYmFzZUVycm9yIiksIGVycikKKwkJcmV0dXJuCisJfQorCXJlcG9ydCwg
ZXJyIDo9ICgmc2VydmljZS5SZWxheVNlcnZpY2V7fSkuUmVwYWlyQWZ0ZXJJbXBvcnQoKQorCWlm
IGVyciAhPSBuaWwgeworCQlsb2dnZXIuV2FybmluZ2YoImxlZ2FjeSBpbXBvcnQ6IHJlcGFpciBm
YWlsZWQ6ICV2IiwgZXJyKQorCQlyZXBvcnQgPSAmc2VydmljZS5MZWdhY3lJbXBvcnRSZXBvcnR7
fQorCX0KKwlfID0gYS5wYW5lbFNlcnZpY2UuUmVzdGFydFBhbmVsKDMgKiB0aW1lLlNlY29uZCkK
Kwlqc29uT2JqKGMsIHJlcG9ydCwgbmlsKQorfQpkaWZmIC0tZ2l0IGEvaW50ZXJuYWwvd2ViL2Nv
bnRyb2xsZXIvcmVsYXkuZ28gYi9pbnRlcm5hbC93ZWIvY29udHJvbGxlci9yZWxheS5nbwpuZXcg
ZmlsZSBtb2RlIDEwMDY0NAppbmRleCAwMDAwMDAwLi4yZTc2YmI3Ci0tLSAvZGV2L251bGwKKysr
IGIvaW50ZXJuYWwvd2ViL2NvbnRyb2xsZXIvcmVsYXkuZ28KQEAgLTAsMCArMSw1NiBAQAorcGFj
a2FnZSBjb250cm9sbGVyCisKK2ltcG9ydCAoCisJInN0cmNvbnYiCisJInN0cmluZ3MiCisKKwki
Z2l0aHViLmNvbS9naW4tZ29uaWMvZ2luIgorKQorCisvLyBpbml0UmVsYXlSb3V0ZXMgcmVnaXN0
ZXJzIHRoZSBvbmUtY2xpY2sgcmVsYXkgLyBwcm90b2NvbC10ZW1wbGF0ZSBoZWxwZXJzCisvLyB1
bmRlciAvcGFuZWwvYXBpL3hyYXkvcmVsYXkuCitmdW5jIChhICpYcmF5U2V0dGluZ0NvbnRyb2xs
ZXIpIGluaXRSZWxheVJvdXRlcyhnICpnaW4uUm91dGVyR3JvdXApIHsKKwlyIDo9IGcuR3JvdXAo
Ii9yZWxheSIpCisJci5QT1NUKCIvcGVlckNlcnQiLCBhLnJlbGF5UGVlckNlcnQpCisJci5QT1NU
KCIvc2VsZlNpZ25lZENlcnQiLCBhLnJlbGF5U2VsZlNpZ25lZENlcnQpCisJci5QT1NUKCIvZnJl
ZVBvcnRzIiwgYS5yZWxheUZyZWVQb3J0cykKK30KKworLy8gcmVsYXlQZWVyQ2VydCByZXBvcnRz
IHRoZSByZW1vdGUgY2VydGlmaWNhdGUgaGFzaCBhbmQgdHJ1c3QgZm9yIGFuIFNOSSwgdXNlZCB0
bworLy8gcmVwbGFjZSBhIGxpbmsncyByZW1vdmVkIGFsbG93SW5zZWN1cmUgd2l0aCBwaW5uZWRQ
ZWVyQ2VydFNoYTI1NiB3aGVuIG5lZWRlZC4KK2Z1bmMgKGEgKlhyYXlTZXR0aW5nQ29udHJvbGxl
cikgcmVsYXlQZWVyQ2VydChjICpnaW4uQ29udGV4dCkgeworCXBvcnQsIF8gOj0gc3RyY29udi5B
dG9pKGMuUG9zdEZvcm0oInBvcnQiKSkKKwl2YXIgYWxwbiBbXXN0cmluZworCWlmIHYgOj0gYy5Q
b3N0Rm9ybSgiYWxwbiIpOyB2ICE9ICIiIHsKKwkJYWxwbiA9IHN0cmluZ3MuU3BsaXQodiwgIiwi
KQorCX0KKwlpbmZvLCBlcnIgOj0gYS5SZWxheVNlcnZpY2UuRmV0Y2hQZWVyQ2VydChjLlBvc3RG
b3JtKCJhZGRyZXNzIiksIHBvcnQsIGMuUG9zdEZvcm0oInNuaSIpLCBhbHBuKQorCWlmIGVyciAh
PSBuaWwgeworCQlqc29uTXNnKGMsICJwZWVyIGNlcnQiLCBlcnIpCisJCXJldHVybgorCX0KKwlq
c29uT2JqKGMsIGluZm8sIG5pbCkKK30KKworLy8gcmVsYXlTZWxmU2lnbmVkQ2VydCBjcmVhdGVz
IGEgc2VsZi1zaWduZWQgY2VydGlmaWNhdGUgKGlubGluZSBQRU0gcGx1cyBmaWxlcykuCitmdW5j
IChhICpYcmF5U2V0dGluZ0NvbnRyb2xsZXIpIHJlbGF5U2VsZlNpZ25lZENlcnQoYyAqZ2luLkNv
bnRleHQpIHsKKwljZXJ0LCBlcnIgOj0gYS5SZWxheVNlcnZpY2UuR2VuU2VsZlNpZ25lZENlcnQo
Yy5Qb3N0Rm9ybSgic25pIikpCisJaWYgZXJyICE9IG5pbCB7CisJCWpzb25Nc2coYywgInNlbGYt
c2lnbmVkIGNlcnQiLCBlcnIpCisJCXJldHVybgorCX0KKwlqc29uT2JqKGMsIGNlcnQsIG5pbCkK
K30KKworLy8gcmVsYXlGcmVlUG9ydHMgcmV0dXJucyByYW5kb20gcG9ydHMgdGhhdCBhcmUgZnJl
ZSBvbiB0aGlzIHNlcnZlcjsgImV4Y2x1ZGUiCisvLyBpcyBhIGNvbW1hIHNlcGFyYXRlZCBsaXN0
IG9mIHBvcnRzIGFscmVhZHkgdGFrZW4gYnkgaW5ib3VuZHMuCitmdW5jIChhICpYcmF5U2V0dGlu
Z0NvbnRyb2xsZXIpIHJlbGF5RnJlZVBvcnRzKGMgKmdpbi5Db250ZXh0KSB7CisJbiwgXyA6PSBz
dHJjb252LkF0b2koYy5Qb3N0Rm9ybSgiY291bnQiKSkKKwlleGNsdWRlIDo9IG1hcFtpbnRdYm9v
bHt9CisJZm9yIF8sIHYgOj0gcmFuZ2Ugc3RyaW5ncy5TcGxpdChjLlBvc3RGb3JtKCJleGNsdWRl
IiksICIsIikgeworCQlpZiBwLCBlcnIgOj0gc3RyY29udi5BdG9pKHN0cmluZ3MuVHJpbVNwYWNl
KHYpKTsgZXJyID09IG5pbCB7CisJCQlleGNsdWRlW3BdID0gdHJ1ZQorCQl9CisJfQorCWpzb25P
YmooYywgYS5SZWxheVNlcnZpY2UuRnJlZVBvcnRzKG4sIGV4Y2x1ZGUpLCBuaWwpCit9CmRpZmYg
LS1naXQgYS9pbnRlcm5hbC93ZWIvY29udHJvbGxlci9zZXJ2ZXIuZ28gYi9pbnRlcm5hbC93ZWIv
Y29udHJvbGxlci9zZXJ2ZXIuZ28KaW5kZXggYTdhMTM4NC4uMTY4Yzc2NyAxMDA2NDQKLS0tIGEv
aW50ZXJuYWwvd2ViL2NvbnRyb2xsZXIvc2VydmVyLmdvCisrKyBiL2ludGVybmFsL3dlYi9jb250
cm9sbGVyL3NlcnZlci5nbwpAQCAtNzgsNiArNzgsMTAgQEAgZnVuYyAoYSAqU2VydmVyQ29udHJv
bGxlcikgaW5pdFJvdXRlcihnICpnaW4uUm91dGVyR3JvdXApIHsKIAlnLlBPU1QoIi94cmF5bG9n
cy86Y291bnQiLCBhLmdldFhyYXlMb2dzKQogCWcuUE9TVCgiL2FtbmV6aWF3Z2xvZ3MvOmNvdW50
IiwgYS5nZXRBbW5lemlhV0dMb2dzKQogCWcuUE9TVCgiL2ltcG9ydERCIiwgYS5pbXBvcnREQikK
KwlnLlBPU1QoIi9pbXBvcnRMZWdhY3lEQiIsIGEuaW1wb3J0TGVnYWN5REIpCisJZy5HRVQoIi9r
aXREb21haW4iLCBhLmdldEtpdERvbWFpbikKKwlnLlBPU1QoIi9raXREb21haW5DaGVjayIsIGEu
Y2hlY2tLaXREb21haW4pCisJZy5QT1NUKCIva2l0RG9tYWluIiwgYS5zZXRLaXREb21haW4pCiAJ
Zy5QT1NUKCIvZ2V0TmV3RWNoQ2VydCIsIGEuZ2V0TmV3RWNoQ2VydCkKIAlnLlBPU1QoIi9nZXRD
ZXJ0SGFzaCIsIGEuZ2V0Q2VydEhhc2gpCiAJZy5QT1NUKCIvZ2V0UmVtb3RlQ2VydEhhc2giLCBh
LmdldFJlbW90ZUNlcnRIYXNoKQpkaWZmIC0tZ2l0IGEvaW50ZXJuYWwvd2ViL2NvbnRyb2xsZXIv
eHJheV9zZXR0aW5nLmdvIGIvaW50ZXJuYWwvd2ViL2NvbnRyb2xsZXIveHJheV9zZXR0aW5nLmdv
CmluZGV4IDE2ZWE1ZmIuLjJkYjc5NGIgMTAwNjQ0Ci0tLSBhL2ludGVybmFsL3dlYi9jb250cm9s
bGVyL3hyYXlfc2V0dGluZy5nbworKysgYi9pbnRlcm5hbC93ZWIvY29udHJvbGxlci94cmF5X3Nl
dHRpbmcuZ28KQEAgLTMwLDYgKzMwLDcgQEAgdHlwZSBYcmF5U2V0dGluZ0NvbnRyb2xsZXIgc3Ry
dWN0IHsKIAlQaWFTZXJ2aWNlICAgICAgICAgICAgICAgICAgaW50ZWdyYXRpb24uUGlhU2Vydmlj
ZQogCU91dGJvdW5kU3Vic2NyaXB0aW9uU2VydmljZSBzZXJ2aWNlLk91dGJvdW5kU3Vic2NyaXB0
aW9uU2VydmljZQogCUdlb2RhdGFTZXJ2aWNlICAgICAgICAgICAgICBzZXJ2aWNlLkdlb2RhdGFT
ZXJ2aWNlCisJUmVsYXlTZXJ2aWNlICAgICAgICAgICAgICAgIHNlcnZpY2UuUmVsYXlTZXJ2aWNl
CiB9CiAKIC8vIE5ld1hyYXlTZXR0aW5nQ29udHJvbGxlciBjcmVhdGVzIGEgbmV3IFhyYXlTZXR0
aW5nQ29udHJvbGxlciBhbmQgaW5pdGlhbGl6ZXMgaXRzIHJvdXRlcy4KQEAgLTUzLDYgKzU0LDcg
QEAgZnVuYyAoYSAqWHJheVNldHRpbmdDb250cm9sbGVyKSBpbml0Um91dGVyKGcgKmdpbi5Sb3V0
ZXJHcm91cCkgewogCWcuUE9TVCgiL3VwZGF0ZSIsIGEudXBkYXRlU2V0dGluZykKIAlnLlBPU1Qo
Ii9yZXNldE91dGJvdW5kc1RyYWZmaWMiLCBhLnJlc2V0T3V0Ym91bmRzVHJhZmZpYykKIAlnLlBP
U1QoIi90ZXN0T3V0Ym91bmQiLCBhLnRlc3RPdXRib3VuZCkKKwlhLmluaXRSZWxheVJvdXRlcyhn
KQogCWcuUE9TVCgiL3Rlc3RPdXRib3VuZHMiLCBhLnRlc3RPdXRib3VuZHMpCiAJZy5QT1NUKCIv
YmFsYW5jZXJTdGF0dXMiLCBhLmJhbGFuY2VyU3RhdHVzKQogCWcuUE9TVCgiL2JhbGFuY2VyT3Zl
cnJpZGUiLCBhLmJhbGFuY2VyT3ZlcnJpZGUpCmRpZmYgLS1naXQgYS9pbnRlcm5hbC93ZWIvc2Vy
dmljZS9raXRfZG9tYWluLmdvIGIvaW50ZXJuYWwvd2ViL3NlcnZpY2Uva2l0X2RvbWFpbi5nbwpu
ZXcgZmlsZSBtb2RlIDEwMDY0NAppbmRleCAwMDAwMDAwLi42OTg0MzYzCi0tLSAvZGV2L251bGwK
KysrIGIvaW50ZXJuYWwvd2ViL3NlcnZpY2Uva2l0X2RvbWFpbi5nbwpAQCAtMCwwICsxLDE1MiBA
QAorcGFja2FnZSBzZXJ2aWNlCisKK2ltcG9ydCAoCisJImNvbnRleHQiCisJImNyeXB0by94NTA5
IgorCSJlbmNvZGluZy9qc29uIgorCSJlbmNvZGluZy9wZW0iCisJImVycm9ycyIKKwkibmV0Igor
CSJvcyIKKwkicGF0aC9maWxlcGF0aCIKKwkicmVnZXhwIgorCSJzdHJpbmdzIgorCSJ0aW1lIgor
CisJImdpdGh1Yi5jb20vbWhzYW5hZWkvM3gtdWkvdjMvaW50ZXJuYWwvY29uZmlnIgorKQorCisv
LyBUaGUgcGFuZWwgcnVucyBzYW5kYm94ZWQgKHJlYWQtb25seSAvcm9vdCwgbm8gcG9ydCA4MCks
IHNvIGl0IGNhbm5vdCBpc3N1ZSBhCisvLyBjZXJ0aWZpY2F0ZSBpdHNlbGYuIEl0IGhhbmRzIHRo
ZSBkb21haW4gdG8gdGhlIHgtdWkta2l0IHJvb3QgaGVscGVyIGluc3RlYWQ6CisvLyBpdCB3cml0
ZXMgPGRiIGZvbGRlcj4va2l0L3JlcXVlc3QsIGEgc3lzdGVtZCBwYXRoIHVuaXQgc3RhcnRzCisv
LyBgeC11aS1raXQgd2ViLWRvbWFpbmAsIGFuZCB0aGF0IHdyaXRlcyA8ZGIgZm9sZGVyPi9raXQv
c3RhdHVzLmpzb24uCisKKy8vIEtpdENlcnREaXIgaXMgd2hlcmUgeC11aS1raXQga2VlcHMgdGhl
IHBhbmVsL2RvbWFpbiBjZXJ0aWZpY2F0ZS4KK2NvbnN0IEtpdENlcnREaXIgPSAiL3Jvb3QveWdr
a2tjYSIKKwordmFyIGRvbWFpblJlID0gcmVnZXhwLk11c3RDb21waWxlKGBeKD9pKVthLXowLTld
KFthLXowLTktXXswLDYxfVthLXowLTldKT8oXC5bYS16MC05XShbYS16MC05LV17MCw2MX1bYS16
MC05XSk/KSskYCkKKworLy8gS2l0Sm9iIGlzIHRoZSBzdGF0ZSBvZiB0aGUgbGFzdCBkb21haW4g
Y2hhbmdlLCBhcyB3cml0dGVuIGJ5IHRoZSByb290IGhlbHBlci4KK3R5cGUgS2l0Sm9iIHN0cnVj
dCB7CisJU3RhdGUgICBzdHJpbmcgYGpzb246InN0YXRlImAgLy8gIiIsIHF1ZXVlZCwgcnVubmlu
Zywgb2ssIGZhaWwKKwlEb21haW4gIHN0cmluZyBganNvbjoiZG9tYWluImAKKwlNZXNzYWdlIHN0
cmluZyBganNvbjoibWVzc2FnZSJgCisJTG9nICAgICBzdHJpbmcgYGpzb246ImxvZyJgCisJVGlt
ZSAgICBpbnQ2NCAgYGpzb246InRpbWUiYAorfQorCisvLyBLaXREb21haW5JbmZvIGRlc2NyaWJl
cyB0aGUgcGFuZWwgZG9tYWluIGFuZCBpdHMgY2VydGlmaWNhdGUuCit0eXBlIEtpdERvbWFpbklu
Zm8gc3RydWN0IHsKKwlBdmFpbGFibGUgICAgYm9vbCAgICAgYGpzb246ImF2YWlsYWJsZSJgCisJ
RG9tYWluICAgICAgIHN0cmluZyAgIGBqc29uOiJkb21haW4iYAorCUNlcnRTdWJqZWN0ICBzdHJp
bmcgICBganNvbjoiY2VydFN1YmplY3QiYAorCUNlcnRJc3N1ZXIgICBzdHJpbmcgICBganNvbjoi
Y2VydElzc3VlciJgCisJQ2VydE5hbWVzICAgIFtdc3RyaW5nIGBqc29uOiJjZXJ0TmFtZXMiYAor
CUNlcnROb3RBZnRlciBpbnQ2NCAgICBganNvbjoiY2VydE5vdEFmdGVyImAKKwlUcnVzdGVkICAg
ICAgYm9vbCAgICAgYGpzb246InRydXN0ZWQiYAorCVNlcnZlcklQICAgICBzdHJpbmcgICBganNv
bjoic2VydmVySXAiYAorCUpvYiAgICAgICAgICBLaXRKb2IgICBganNvbjoiam9iImAKK30KKwor
Ly8gS2l0RG9tYWluQ2hlY2sgaXMgdGhlIEROUyBjaGVjayBmb3IgYSBkb21haW4gYmVmb3JlIGl0
IGlzIHN1Ym1pdHRlZC4KK3R5cGUgS2l0RG9tYWluQ2hlY2sgc3RydWN0IHsKKwlEb21haW4gICBz
dHJpbmcgICBganNvbjoiZG9tYWluImAKKwlSZXNvbHZlZCBbXXN0cmluZyBganNvbjoicmVzb2x2
ZWQiYAorCVNlcnZlcklQIHN0cmluZyAgIGBqc29uOiJzZXJ2ZXJJcCJgCisJTWF0Y2ggICAgYm9v
bCAgICAgYGpzb246Im1hdGNoImAKK30KKwordHlwZSBLaXREb21haW5TZXJ2aWNlIHN0cnVjdHt9
CisKK2Z1bmMga2l0RGlyKCkgc3RyaW5nIHsgcmV0dXJuIGZpbGVwYXRoLkpvaW4oY29uZmlnLkdl
dERCRm9sZGVyUGF0aCgpLCAia2l0IikgfQorCisvLyBOb3JtYWxpemVEb21haW4gbG93ZXItY2Fz
ZXMgYW5kIHZhbGlkYXRlcyBhIGRvbWFpbiBuYW1lLgorZnVuYyBOb3JtYWxpemVEb21haW4oZCBz
dHJpbmcpIChzdHJpbmcsIGVycm9yKSB7CisJZCA9IHN0cmluZ3MuVG9Mb3dlcihzdHJpbmdzLlRy
aW1TcGFjZShkKSkKKwlkID0gc3RyaW5ncy5UcmltU3VmZml4KHN0cmluZ3MuVHJpbVByZWZpeChz
dHJpbmdzLlRyaW1QcmVmaXgoZCwgImh0dHBzOi8vIiksICJodHRwOi8vIiksICIvIikKKwlpZiBs
ZW4oZCkgPiAyNTMgfHwgIWRvbWFpblJlLk1hdGNoU3RyaW5nKGQpIHsKKwkJcmV0dXJuICIiLCBl
cnJvcnMuTmV3KCLln5/lkI3moLzlvI/kuI3mraPnoa7vvIzkvovlpoIgcGFuZWwuZXhhbXBsZS5j
b20iKQorCX0KKwlyZXR1cm4gZCwgbmlsCit9CisKK2Z1bmMgcmVhZEtpdEpvYigpIEtpdEpvYiB7
CisJdmFyIGpvYiBLaXRKb2IKKwlpZiBiLCBlcnIgOj0gb3MuUmVhZEZpbGUoZmlsZXBhdGguSm9p
bihraXREaXIoKSwgInN0YXR1cy5qc29uIikpOyBlcnIgPT0gbmlsIHsKKwkJXyA9IGpzb24uVW5t
YXJzaGFsKGIsICZqb2IpCisJfQorCS8vIEEgcmVxdWVzdCB0aGUgaGVscGVyIGhhcyBub3QgcGlj
a2VkIHVwIHlldC4KKwlpZiBiLCBlcnIgOj0gb3MuUmVhZEZpbGUoZmlsZXBhdGguSm9pbihraXRE
aXIoKSwgInJlcXVlc3QiKSk7IGVyciA9PSBuaWwgeworCQlpZiBkIDo9IHN0cmluZ3MuVHJpbVNw
YWNlKHN0cmluZyhiKSk7IGQgIT0gIiIgJiYgam9iLlN0YXRlICE9ICJydW5uaW5nIiB7CisJCQlq
b2IgPSBLaXRKb2J7U3RhdGU6ICJxdWV1ZWQiLCBEb21haW46IGR9CisJCX0KKwl9CisJcmV0dXJu
IGpvYgorfQorCisvLyBJbmZvIHJlcG9ydHMgdGhlIGN1cnJlbnQgZG9tYWluLCBjZXJ0aWZpY2F0
ZSBhbmQgdGhlIGxhc3Qgam9iLgorZnVuYyAocyAqS2l0RG9tYWluU2VydmljZSkgSW5mbyhzZXJ2
ZXJJUCBzdHJpbmcpICpLaXREb21haW5JbmZvIHsKKwlpbmZvIDo9ICZLaXREb21haW5JbmZve1Nl
cnZlcklQOiBzZXJ2ZXJJUCwgSm9iOiByZWFkS2l0Sm9iKCl9CisJaWYgc3QsIGVyciA6PSBvcy5T
dGF0KGZpbGVwYXRoLkpvaW4oa2l0RGlyKCksICJlbmFibGVkIikpOyBlcnIgPT0gbmlsICYmICFz
dC5Jc0RpcigpIHsKKwkJaW5mby5BdmFpbGFibGUgPSB0cnVlCisJfQorCWlmIGIsIGVyciA6PSBv
cy5SZWFkRmlsZShmaWxlcGF0aC5Kb2luKEtpdENlcnREaXIsICJjYS5sb2ciKSk7IGVyciA9PSBu
aWwgeworCQlpbmZvLkRvbWFpbiA9IHN0cmluZ3MuVHJpbVNwYWNlKHN0cmluZ3MuU3BsaXROKHN0
cmluZyhiKSwgIlxuIiwgMilbMF0pCisJfQorCWlmIGIsIGVyciA6PSBvcy5SZWFkRmlsZShmaWxl
cGF0aC5Kb2luKEtpdENlcnREaXIsICJjZXJ0LmNydCIpKTsgZXJyID09IG5pbCB7CisJCWlmIGJs
aywgXyA6PSBwZW0uRGVjb2RlKGIpOyBibGsgIT0gbmlsIHsKKwkJCWlmIGMsIGVyciA6PSB4NTA5
LlBhcnNlQ2VydGlmaWNhdGUoYmxrLkJ5dGVzKTsgZXJyID09IG5pbCB7CisJCQkJaW5mby5DZXJ0
U3ViamVjdCA9IGMuU3ViamVjdC5Db21tb25OYW1lCisJCQkJaW5mby5DZXJ0SXNzdWVyID0gYy5J
c3N1ZXIuQ29tbW9uTmFtZQorCQkJCWlmIGluZm8uQ2VydElzc3VlciA9PSAiIiAmJiBsZW4oYy5J
c3N1ZXIuT3JnYW5pemF0aW9uKSA+IDAgeworCQkJCQlpbmZvLkNlcnRJc3N1ZXIgPSBjLklzc3Vl
ci5Pcmdhbml6YXRpb25bMF0KKwkJCQl9CisJCQkJaW5mby5DZXJ0TmFtZXMgPSBjLkROU05hbWVz
CisJCQkJaW5mby5DZXJ0Tm90QWZ0ZXIgPSBjLk5vdEFmdGVyLlVuaXgoKQorCQkJCXNlbGZTaWdu
ZWQgOj0gYy5TdWJqZWN0LlN0cmluZygpID09IGMuSXNzdWVyLlN0cmluZygpCisJCQkJaW5mby5U
cnVzdGVkID0gIXNlbGZTaWduZWQgJiYgdGltZS5Ob3coKS5CZWZvcmUoYy5Ob3RBZnRlcikgJiYK
KwkJCQkJaW5mby5Eb21haW4gIT0gIiIgJiYgYy5WZXJpZnlIb3N0bmFtZShpbmZvLkRvbWFpbikg
PT0gbmlsCisJCQl9CisJCX0KKwl9CisJcmV0dXJuIGluZm8KK30KKworLy8gQ2hlY2sgcmVzb2x2
ZXMgYSBkb21haW4gYW5kIGNvbXBhcmVzIGl0IHdpdGggdGhlIHNlcnZlcidzIHB1YmxpYyBJUHY0
LgorZnVuYyAocyAqS2l0RG9tYWluU2VydmljZSkgQ2hlY2soZG9tYWluLCBzZXJ2ZXJJUCBzdHJp
bmcpICgqS2l0RG9tYWluQ2hlY2ssIGVycm9yKSB7CisJZCwgZXJyIDo9IE5vcm1hbGl6ZURvbWFp
bihkb21haW4pCisJaWYgZXJyICE9IG5pbCB7CisJCXJldHVybiBuaWwsIGVycgorCX0KKwlvdXQg
Oj0gJktpdERvbWFpbkNoZWNre0RvbWFpbjogZCwgU2VydmVySVA6IHNlcnZlcklQLCBSZXNvbHZl
ZDogW11zdHJpbmd7fX0KKwljdHgsIGNhbmNlbCA6PSBjb250ZXh0LldpdGhUaW1lb3V0KGNvbnRl
eHQuQmFja2dyb3VuZCgpLCA1KnRpbWUuU2Vjb25kKQorCWRlZmVyIGNhbmNlbCgpCisJaXBzLCBf
IDo9IG5ldC5EZWZhdWx0UmVzb2x2ZXIuTG9va3VwSVAoY3R4LCAiaXA0IiwgZCkKKwlmb3IgXywg
aXAgOj0gcmFuZ2UgaXBzIHsKKwkJb3V0LlJlc29sdmVkID0gYXBwZW5kKG91dC5SZXNvbHZlZCwg
aXAuU3RyaW5nKCkpCisJCWlmIHNlcnZlcklQICE9ICIiICYmIGlwLlN0cmluZygpID09IHNlcnZl
cklQIHsKKwkJCW91dC5NYXRjaCA9IHRydWUKKwkJfQorCX0KKwlyZXR1cm4gb3V0LCBuaWwKK30K
KworLy8gU3VibWl0IGFza3MgdGhlIHJvb3QgaGVscGVyIHRvIHN3aXRjaCB0aGUgcGFuZWwgdG8g
YSBkb21haW4uCitmdW5jIChzICpLaXREb21haW5TZXJ2aWNlKSBTdWJtaXQoZG9tYWluIHN0cmlu
ZykgZXJyb3IgeworCWQsIGVyciA6PSBOb3JtYWxpemVEb21haW4oZG9tYWluKQorCWlmIGVyciAh
PSBuaWwgeworCQlyZXR1cm4gZXJyCisJfQorCWlmIF8sIGVyciA6PSBvcy5TdGF0KGZpbGVwYXRo
LkpvaW4oa2l0RGlyKCksICJlbmFibGVkIikpOyBlcnIgIT0gbmlsIHsKKwkJcmV0dXJuIGVycm9y
cy5OZXcoIuayoeacieajgOa1i+WIsCB4LXVpLWtpdCDnmoTln5/lkI3mnI3liqHvvIzor7flhYjl
nKjmnI3liqHlmajkuIrov5DooYzkuIDmrKHvvJp4LXVpLWtpdCBlbmFibGUtd2ViLWRvbWFpbiIp
CisJfQorCWlmIGpvYiA6PSByZWFkS2l0Sm9iKCk7IGpvYi5TdGF0ZSA9PSAicnVubmluZyIgJiYg
dGltZS5Ob3coKS5Vbml4KCktam9iLlRpbWUgPCA2MDAgeworCQlyZXR1cm4gZXJyb3JzLk5ldygi
5LiK5LiA5qyh55qE5Z+f5ZCN5L+u5pS56L+Y5Zyo6L+b6KGM5Lit77yM6K+356iN562JIikKKwl9
CisJXyA9IG9zLlJlbW92ZShmaWxlcGF0aC5Kb2luKGtpdERpcigpLCAic3RhdHVzLmpzb24iKSkK
Kwl0bXAgOj0gZmlsZXBhdGguSm9pbihraXREaXIoKSwgIi5yZXF1ZXN0LnRtcCIpCisJaWYgZXJy
IDo9IG9zLldyaXRlRmlsZSh0bXAsIFtdYnl0ZShkKyJcbiIpLCAwbzYwMCk7IGVyciAhPSBuaWwg
eworCQlyZXR1cm4gZXJyCisJfQorCXJldHVybiBvcy5SZW5hbWUodG1wLCBmaWxlcGF0aC5Kb2lu
KGtpdERpcigpLCAicmVxdWVzdCIpKQorfQpkaWZmIC0tZ2l0IGEvaW50ZXJuYWwvd2ViL3NlcnZp
Y2UvbGVnYWN5X2ltcG9ydC5nbyBiL2ludGVybmFsL3dlYi9zZXJ2aWNlL2xlZ2FjeV9pbXBvcnQu
Z28KbmV3IGZpbGUgbW9kZSAxMDA2NDQKaW5kZXggMDAwMDAwMC4uMWY2YjU5MAotLS0gL2Rldi9u
dWxsCisrKyBiL2ludGVybmFsL3dlYi9zZXJ2aWNlL2xlZ2FjeV9pbXBvcnQuZ28KQEAgLTAsMCAr
MSwyMDcgQEAKK3BhY2thZ2Ugc2VydmljZQorCitpbXBvcnQgKAorCSJjcnlwdG8vc2hhMjU2Igor
CSJlbmNvZGluZy9oZXgiCisJImVuY29kaW5nL2pzb24iCisJIm5ldCIKKwkib3MiCisJInBhdGgv
ZmlsZXBhdGgiCisJInN0cmNvbnYiCisJInN0cmluZ3MiCisKKwkiZ2l0aHViLmNvbS9taHNhbmFl
aS8zeC11aS92My9pbnRlcm5hbC9jb25maWciCisJImdpdGh1Yi5jb20vbWhzYW5hZWkvM3gtdWkv
djMvaW50ZXJuYWwvZGF0YWJhc2UiCisJImdpdGh1Yi5jb20vbWhzYW5hZWkvM3gtdWkvdjMvaW50
ZXJuYWwvZGF0YWJhc2UvbW9kZWwiCisJImdpdGh1Yi5jb20vbWhzYW5hZWkvM3gtdWkvdjMvaW50
ZXJuYWwvbG9nZ2VyIgorKQorCisvLyBMZWdhY3lJbXBvcnRSZXBvcnQgc3VtbWFyaXplcyB3aGF0
IFJlcGFpckFmdGVySW1wb3J0IGNoYW5nZWQuCit0eXBlIExlZ2FjeUltcG9ydFJlcG9ydCBzdHJ1
Y3QgeworCUluYm91bmRzICAgICBpbnQgICAgICBganNvbjoiaW5ib3VuZHMiYAorCUNlcnRzQ3Jl
YXRlZCBbXXN0cmluZyBganNvbjoiY2VydHNDcmVhdGVkImAKKwlQb3J0c09wZW5lZCAgW11zdHJp
bmcgYGpzb246InBvcnRzT3BlbmVkImAKKwlQYW5lbFBvcnQgICAgaW50ICAgICAgYGpzb246InBh
bmVsUG9ydCJgCisJUGFuZWxQYXRoICAgIHN0cmluZyAgIGBqc29uOiJwYW5lbFBhdGgiYAorCVBh
bmVsVExTICAgICBib29sICAgICBganNvbjoicGFuZWxUbHMiYAorfQorCitjb25zdCBsZWdhY3lE
ZWZhdWx0Q04gPSAid3d3LmJpbmcuY29tIgorCitmdW5jIGZpbGVFeGlzdHMocCBzdHJpbmcpIGJv
b2wgeworCXN0LCBlcnIgOj0gb3MuU3RhdChwKQorCXJldHVybiBlcnIgPT0gbmlsICYmICFzdC5J
c0RpcigpCit9CisKKy8vIHJlcGxhY2VtZW50UGFpciByZXR1cm5zIGEgZnJlc2ggY2VydGlmaWNh
dGUgdW5kZXIgPGRiIGZvbGRlcj4vY2VydHMvaW1wb3J0ZWQtKgorLy8gZm9yIGEgcmVmZXJlbmNl
ZCBwYWlyIHRoYXQgaXMgbWlzc2luZyBvbiBkaXNrLiBUaGUgcGFuZWwgY2Fubm90IHdyaXRlIG91
dHNpZGUKKy8vIGl0cyBvd24gZm9sZGVycyAoc3lzdGVtZCBzYW5kYm94KSwgc28gdGhlIGluYm91
bmQgaXMgcmVwb2ludGVkIGluc3RlYWQgb2YgdGhlCisvLyBvbGQgcGF0aCAoZS5nLiAvcm9vdC95
Z2tra2NhKSBiZWluZyByZWNyZWF0ZWQuIFBhaXJzIGFyZSBnZW5lcmF0ZWQgb25jZS4KK2Z1bmMg
cmVwbGFjZW1lbnRQYWlyKGNhY2hlIG1hcFtzdHJpbmddWzJdc3RyaW5nLCByZXBvcnQgKkxlZ2Fj
eUltcG9ydFJlcG9ydCwgY2YsIGtmLCBjbiBzdHJpbmcpIChzdHJpbmcsIHN0cmluZywgYm9vbCkg
eworCWtleSA6PSBjZiArICJceDAwIiArIGtmCisJaWYgZ290LCBvayA6PSBjYWNoZVtrZXldOyBv
ayB7CisJCXJldHVybiBnb3RbMF0sIGdvdFsxXSwgdHJ1ZQorCX0KKwlpZiBjbiA9PSAiIiB7CisJ
CWNuID0gbGVnYWN5RGVmYXVsdENOCisJfQorCW91dCwgZXJyIDo9IG5ld1NlbGZTaWduZWQoY24p
CisJaWYgZXJyICE9IG5pbCB7CisJCWxvZ2dlci5XYXJuaW5nZigibGVnYWN5IGltcG9ydDogY2Vy
dGlmaWNhdGUgZm9yICVzIGZhaWxlZDogJXYiLCBjZiwgZXJyKQorCQlyZXR1cm4gIiIsICIiLCBm
YWxzZQorCX0KKwlzdW0gOj0gc2hhMjU2LlN1bTI1NihbXWJ5dGUoa2V5KSkKKwlkaXIgOj0gZmls
ZXBhdGguSm9pbihjb25maWcuR2V0REJGb2xkZXJQYXRoKCksICJjZXJ0cyIsICJpbXBvcnRlZC0i
K2hleC5FbmNvZGVUb1N0cmluZyhzdW1bOl0pWzoxMl0pCisJb3V0LkNlcnRGaWxlID0gZmlsZXBh
dGguSm9pbihkaXIsICJmdWxsY2hhaW4ucGVtIikKKwlvdXQuS2V5RmlsZSA9IGZpbGVwYXRoLkpv
aW4oZGlyLCAicHJpdmtleS5wZW0iKQorCWlmIGVyciA6PSB3cml0ZUNlcnRQYWlyKG91dCk7IGVy
ciAhPSBuaWwgeworCQlsb2dnZXIuV2FybmluZ2YoImxlZ2FjeSBpbXBvcnQ6IHdyaXRpbmcgY2Vy
dGlmaWNhdGUgZm9yICVzIGZhaWxlZDogJXYiLCBjZiwgZXJyKQorCQlyZXR1cm4gIiIsICIiLCBm
YWxzZQorCX0KKwljYWNoZVtrZXldID0gWzJdc3RyaW5ne291dC5DZXJ0RmlsZSwgb3V0LktleUZp
bGV9CisJcmVwb3J0LkNlcnRzQ3JlYXRlZCA9IGFwcGVuZChyZXBvcnQuQ2VydHNDcmVhdGVkLCBj
ZisiIC0+ICIrb3V0LkNlcnRGaWxlKyIgKENOPSIrY24rIikiKQorCXJldHVybiBvdXQuQ2VydEZp
bGUsIG91dC5LZXlGaWxlLCB0cnVlCit9CisKK2Z1bmMgYXNNYXAodiBhbnkpIG1hcFtzdHJpbmdd
YW55IHsKKwltLCBfIDo9IHYuKG1hcFtzdHJpbmddYW55KQorCXJldHVybiBtCit9CisKK2Z1bmMg
c2V0dGluZ1ZhbHVlKGtleSBzdHJpbmcpIHN0cmluZyB7CisJdmFyIHJvdyBtb2RlbC5TZXR0aW5n
CisJaWYgZXJyIDo9IGRhdGFiYXNlLkdldERCKCkuTW9kZWwoJm1vZGVsLlNldHRpbmd7fSkuV2hl
cmUoImtleSA9ID8iLCBrZXkpLkZpcnN0KCZyb3cpLkVycm9yOyBlcnIgIT0gbmlsIHsKKwkJcmV0
dXJuICIiCisJfQorCXJldHVybiByb3cuVmFsdWUKK30KKworZnVuYyBzZXRTZXR0aW5nVmFsdWUo
a2V5LCB2YWx1ZSBzdHJpbmcpIHsKKwlkYiA6PSBkYXRhYmFzZS5HZXREQigpCisJcmVzIDo9IGRi
Lk1vZGVsKCZtb2RlbC5TZXR0aW5ne30pLldoZXJlKCJrZXkgPSA/Iiwga2V5KS5VcGRhdGUoInZh
bHVlIiwgdmFsdWUpCisJaWYgcmVzLkVycm9yID09IG5pbCAmJiByZXMuUm93c0FmZmVjdGVkID09
IDAgeworCQlkYi5DcmVhdGUoJm1vZGVsLlNldHRpbmd7S2V5OiBrZXksIFZhbHVlOiB2YWx1ZX0p
CisJfQorfQorCisvLyBSZXBhaXJBZnRlckltcG9ydCBtYWtlcyBhbiBpbXBvcnRlZCAodHlwaWNh
bGx5IDIueCkgZGF0YWJhc2UgdXNhYmxlIG9uIHRoaXMKKy8vIG1hY2hpbmU6IGNlcnRpZmljYXRl
IGZpbGVzIHRoZSBpbmJvdW5kcyBvciB0aGUgcGFuZWwgcmVmZXJlbmNlIGJ1dCB0aGF0IGRvIG5v
dAorLy8gZXhpc3QgaGVyZSBhcmUgcmVwbGFjZWQgd2l0aCBzZWxmLXNpZ25lZCBvbmVzIChDTiA9
IHRoZSBpbmJvdW5kJ3MgU05JKSwgYW5kIHRoZQorLy8gaW5ib3VuZCwgcGFuZWwgYW5kIHN1YnNj
cmlwdGlvbiBwb3J0cyBhcmUgYWxsb3dlZCBpbiB0aGUgaG9zdCBmaXJld2FsbC4KK2Z1bmMgKHMg
KlJlbGF5U2VydmljZSkgUmVwYWlyQWZ0ZXJJbXBvcnQoKSAoKkxlZ2FjeUltcG9ydFJlcG9ydCwg
ZXJyb3IpIHsKKwlkYiA6PSBkYXRhYmFzZS5HZXREQigpCisJcmVwb3J0IDo9ICZMZWdhY3lJbXBv
cnRSZXBvcnR7Q2VydHNDcmVhdGVkOiBbXXN0cmluZ3t9LCBQb3J0c09wZW5lZDogW11zdHJpbmd7
fX0KKwljYWNoZSA6PSBtYXBbc3RyaW5nXVsyXXN0cmluZ3t9CisKKwl2YXIgaW5ib3VuZHMgW11t
b2RlbC5JbmJvdW5kCisJaWYgZXJyIDo9IGRiLk1vZGVsKCZtb2RlbC5JbmJvdW5ke30pLkZpbmQo
JmluYm91bmRzKS5FcnJvcjsgZXJyICE9IG5pbCB7CisJCXJldHVybiBuaWwsIGVycgorCX0KKwly
ZXBvcnQuSW5ib3VuZHMgPSBsZW4oaW5ib3VuZHMpCisKKwlmb3IgXywgaWIgOj0gcmFuZ2UgaW5i
b3VuZHMgeworCQl1cGRhdGVzIDo9IG1hcFtzdHJpbmddYW55e30KKworCQl2YXIgc3RyZWFtIG1h
cFtzdHJpbmddYW55CisJCWlmIGpzb24uVW5tYXJzaGFsKFtdYnl0ZShpYi5TdHJlYW1TZXR0aW5n
cyksICZzdHJlYW0pID09IG5pbCAmJiBzdHJlYW0gIT0gbmlsIHsKKwkJCXRscyA6PSBhc01hcChz
dHJlYW1bInRsc1NldHRpbmdzIl0pCisJCQlzbmksIF8gOj0gdGxzWyJzZXJ2ZXJOYW1lIl0uKHN0
cmluZykKKwkJCWNoYW5nZWQgOj0gZmFsc2UKKwkJCWNlcnRzLCBfIDo9IHRsc1siY2VydGlmaWNh
dGVzIl0uKFtdYW55KQorCQkJZm9yIF8sIGl0ZW0gOj0gcmFuZ2UgY2VydHMgeworCQkJCWMgOj0g
YXNNYXAoaXRlbSkKKwkJCQlpZiBjID09IG5pbCB7CisJCQkJCWNvbnRpbnVlCisJCQkJfQorCQkJ
CWNmLCBfIDo9IGNbImNlcnRpZmljYXRlRmlsZSJdLihzdHJpbmcpCisJCQkJa2YsIF8gOj0gY1si
a2V5RmlsZSJdLihzdHJpbmcpCisJCQkJaWYgY2YgPT0gIiIgfHwga2YgPT0gIiIgfHwgKGZpbGVF
eGlzdHMoY2YpICYmIGZpbGVFeGlzdHMoa2YpKSB7CisJCQkJCWNvbnRpbnVlCisJCQkJfQorCQkJ
CWlmIGlubGluZSwgXyA6PSBjWyJjZXJ0aWZpY2F0ZSJdLihbXWFueSk7IGxlbihpbmxpbmUpID4g
MCAmJiBjWyJ1c2VGaWxlIl0gPT0gZmFsc2UgeworCQkJCQljb250aW51ZQorCQkJCX0KKwkJCQlp
ZiBuY2YsIG5rZiwgb2sgOj0gcmVwbGFjZW1lbnRQYWlyKGNhY2hlLCByZXBvcnQsIGNmLCBrZiwg
c25pKTsgb2sgeworCQkJCQljWyJjZXJ0aWZpY2F0ZUZpbGUiXSwgY1sia2V5RmlsZSJdID0gbmNm
LCBua2YKKwkJCQkJY2hhbmdlZCA9IHRydWUKKwkJCQl9CisJCQl9CisJCQlpZiBjaGFuZ2VkIHsK
KwkJCQlpZiBiLCBlcnIgOj0ganNvbi5NYXJzaGFsSW5kZW50KHN0cmVhbSwgIiIsICIgICIpOyBl
cnIgPT0gbmlsIHsKKwkJCQkJdXBkYXRlc1sic3RyZWFtX3NldHRpbmdzIl0gPSBzdHJpbmcoYikK
KwkJCQl9CisJCQl9CisJCX0KKworCQlpZiBpYi5Qcm90b2NvbCA9PSBtb2RlbC5UVUlDIHsKKwkJ
CXZhciBzZXR0aW5ncyBtYXBbc3RyaW5nXWFueQorCQkJaWYganNvbi5Vbm1hcnNoYWwoW11ieXRl
KGliLlNldHRpbmdzKSwgJnNldHRpbmdzKSA9PSBuaWwgJiYgc2V0dGluZ3MgIT0gbmlsIHsKKwkJ
CQlzcnYgOj0gYXNNYXAoc2V0dGluZ3NbInNlcnZlciJdKQorCQkJCWlmIHNydiA9PSBuaWwgewor
CQkJCQlzcnYgPSBzZXR0aW5ncworCQkJCX0KKwkJCQljZiwgXyA6PSBzcnZbImNlcnRpZmljYXRl
Il0uKHN0cmluZykKKwkJCQlrZiwgXyA6PSBzcnZbInByaXZhdGVfa2V5Il0uKHN0cmluZykKKwkJ
CQlzbmksIF8gOj0gc3J2WyJzbmkiXS4oc3RyaW5nKQorCQkJCWlmIGNmICE9ICIiICYmIGtmICE9
ICIiICYmICEoZmlsZUV4aXN0cyhjZikgJiYgZmlsZUV4aXN0cyhrZikpIHsKKwkJCQkJaWYgbmNm
LCBua2YsIG9rIDo9IHJlcGxhY2VtZW50UGFpcihjYWNoZSwgcmVwb3J0LCBjZiwga2YsIHNuaSk7
IG9rIHsKKwkJCQkJCXNydlsiY2VydGlmaWNhdGUiXSwgc3J2WyJwcml2YXRlX2tleSJdID0gbmNm
LCBua2YKKwkJCQkJCWlmIGIsIGVyciA6PSBqc29uLk1hcnNoYWxJbmRlbnQoc2V0dGluZ3MsICIi
LCAiICAiKTsgZXJyID09IG5pbCB7CisJCQkJCQkJdXBkYXRlc1sic2V0dGluZ3MiXSA9IHN0cmlu
ZyhiKQorCQkJCQkJfQorCQkJCQl9CisJCQkJfQorCQkJfQorCQl9CisKKwkJaWYgbGVuKHVwZGF0
ZXMpID4gMCB7CisJCQlpZiBlcnIgOj0gZGIuTW9kZWwoJm1vZGVsLkluYm91bmR7fSkuV2hlcmUo
ImlkID0gPyIsIGliLklkKS5VcGRhdGVzKHVwZGF0ZXMpLkVycm9yOyBlcnIgIT0gbmlsIHsKKwkJ
CQlsb2dnZXIuV2FybmluZ2YoImxlZ2FjeSBpbXBvcnQ6IHVwZGF0aW5nIGluYm91bmQgJWQgZmFp
bGVkOiAldiIsIGliLklkLCBlcnIpCisJCQl9CisJCX0KKwkJaWYgaWIuRW5hYmxlICYmIGliLk5v
ZGVJRCA9PSBuaWwgeworCQkJcmVwb3J0LlBvcnRzT3BlbmVkID0gYXBwZW5kKHJlcG9ydC5Qb3J0
c09wZW5lZCwgT3BlbkZpcmV3YWxsUG9ydChpYi5MaXN0ZW4sIGliLlBvcnQsIHN0cmluZyhpYi5Q
cm90b2NvbCkpLi4uKQorCQl9CisJfQorCisJLy8gUGFuZWwgYW5kIHN1YnNjcmlwdGlvbiBjZXJ0
aWZpY2F0ZXMgdGhhdCBwb2ludCBhdCBmaWxlcyB0aGlzIG1hY2hpbmUgbGFja3MuCisJZm9yIF8s
IHBhaXIgOj0gcmFuZ2UgW11bMl1zdHJpbmd7eyJ3ZWJDZXJ0RmlsZSIsICJ3ZWJLZXlGaWxlIn0s
IHsic3ViQ2VydEZpbGUiLCAic3ViS2V5RmlsZSJ9fSB7CisJCWNmLCBrZiA6PSBzZXR0aW5nVmFs
dWUocGFpclswXSksIHNldHRpbmdWYWx1ZShwYWlyWzFdKQorCQlpZiBjZiA9PSAiIiB8fCBrZiA9
PSAiIiB8fCAoZmlsZUV4aXN0cyhjZikgJiYgZmlsZUV4aXN0cyhrZikpIHsKKwkJCWNvbnRpbnVl
CisJCX0KKwkJY24gOj0gc2V0dGluZ1ZhbHVlKCJ3ZWJEb21haW4iKQorCQlpZiBuZXQuUGFyc2VJ
UChjbikgIT0gbmlsIHsKKwkJCWNuID0gIiIKKwkJfQorCQlpZiBuY2YsIG5rZiwgb2sgOj0gcmVw
bGFjZW1lbnRQYWlyKGNhY2hlLCByZXBvcnQsIGNmLCBrZiwgY24pOyBvayB7CisJCQlzZXRTZXR0
aW5nVmFsdWUocGFpclswXSwgbmNmKQorCQkJc2V0U2V0dGluZ1ZhbHVlKHBhaXJbMV0sIG5rZikK
KwkJfQorCX0KKworCXJlcG9ydC5QYW5lbFBvcnQsIF8gPSBzdHJjb252LkF0b2koc2V0dGluZ1Zh
bHVlKCJ3ZWJQb3J0IikpCisJaWYgcmVwb3J0LlBhbmVsUG9ydCA9PSAwIHsKKwkJcmVwb3J0LlBh
bmVsUG9ydCA9IDIwNTMKKwl9CisJcmVwb3J0LlBhbmVsUGF0aCA9IHNldHRpbmdWYWx1ZSgid2Vi
QmFzZVBhdGgiKQorCWlmIHJlcG9ydC5QYW5lbFBhdGggPT0gIiIgeworCQlyZXBvcnQuUGFuZWxQ
YXRoID0gIi8iCisJfQorCWlmICFzdHJpbmdzLkhhc1ByZWZpeChyZXBvcnQuUGFuZWxQYXRoLCAi
LyIpIHsKKwkJcmVwb3J0LlBhbmVsUGF0aCA9ICIvIiArIHJlcG9ydC5QYW5lbFBhdGgKKwl9CisJ
aWYgIXN0cmluZ3MuSGFzU3VmZml4KHJlcG9ydC5QYW5lbFBhdGgsICIvIikgeworCQlyZXBvcnQu
UGFuZWxQYXRoICs9ICIvIgorCX0KKwlyZXBvcnQuUGFuZWxUTFMgPSBzZXR0aW5nVmFsdWUoIndl
YkNlcnRGaWxlIikgIT0gIiIgJiYgZmlsZUV4aXN0cyhzZXR0aW5nVmFsdWUoIndlYkNlcnRGaWxl
IikpCisJcmVwb3J0LlBvcnRzT3BlbmVkID0gYXBwZW5kKHJlcG9ydC5Qb3J0c09wZW5lZCwgT3Bl
bkZpcmV3YWxsUG9ydCgiIiwgcmVwb3J0LlBhbmVsUG9ydCwgInRjcCIpLi4uKQorCWlmIHNldHRp
bmdWYWx1ZSgic3ViRW5hYmxlIikgIT0gImZhbHNlIiB7CisJCWlmIHAsIGVyciA6PSBzdHJjb252
LkF0b2koc2V0dGluZ1ZhbHVlKCJzdWJQb3J0IikpOyBlcnIgPT0gbmlsIHsKKwkJCXJlcG9ydC5Q
b3J0c09wZW5lZCA9IGFwcGVuZChyZXBvcnQuUG9ydHNPcGVuZWQsIE9wZW5GaXJld2FsbFBvcnQo
IiIsIHAsICJ0Y3AiKS4uLikKKwkJfQorCX0KKwlsb2dnZXIuSW5mb2YoImxlZ2FjeSBpbXBvcnQ6
ICVkIGluYm91bmRzLCAlZCBjZXJ0aWZpY2F0ZXMgY3JlYXRlZCwgJWQgZmlyZXdhbGwgcnVsZXMi
LAorCQlyZXBvcnQuSW5ib3VuZHMsIGxlbihyZXBvcnQuQ2VydHNDcmVhdGVkKSwgbGVuKHJlcG9y
dC5Qb3J0c09wZW5lZCkpCisJcmV0dXJuIHJlcG9ydCwgbmlsCit9CmRpZmYgLS1naXQgYS9pbnRl
cm5hbC93ZWIvc2VydmljZS9yZWxheS5nbyBiL2ludGVybmFsL3dlYi9zZXJ2aWNlL3JlbGF5Lmdv
Cm5ldyBmaWxlIG1vZGUgMTAwNjQ0CmluZGV4IDAwMDAwMDAuLjkwMTA2NmIKLS0tIC9kZXYvbnVs
bAorKysgYi9pbnRlcm5hbC93ZWIvc2VydmljZS9yZWxheS5nbwpAQCAtMCwwICsxLDI2NiBAQAor
cGFja2FnZSBzZXJ2aWNlCisKK2ltcG9ydCAoCisJImNvbnRleHQiCisJImNyeXB0by9lY2RzYSIK
KwkiY3J5cHRvL2VsbGlwdGljIgorCSJjcnlwdG8vcmFuZCIKKwkiY3J5cHRvL3NoYTI1NiIKKwki
Y3J5cHRvL3RscyIKKwkiY3J5cHRvL3g1MDkiCisJImNyeXB0by94NTA5L3BraXgiCisJImVuY29k
aW5nL2hleCIKKwkiZW5jb2RpbmcvcGVtIgorCSJlcnJvcnMiCisJImZtdCIKKwkibWF0aC9iaWci
CisJbXJhbmQgIm1hdGgvcmFuZC92MiIKKwkibmV0IgorCSJvcyIKKwkib3MvZXhlYyIKKwkicGF0
aC9maWxlcGF0aCIKKwkic3RyY29udiIKKwkic3RyaW5ncyIKKwkidGltZSIKKworCSJnaXRodWIu
Y29tL21oc2FuYWVpLzN4LXVpL3YzL2ludGVybmFsL2NvbmZpZyIKKwkiZ2l0aHViLmNvbS9taHNh
bmFlaS8zeC11aS92My9pbnRlcm5hbC9sb2dnZXIiCisJImdpdGh1Yi5jb20vbWhzYW5hZWkvM3gt
dWkvdjMvaW50ZXJuYWwvdXRpbC9uZXRzYWZlIgorKQorCisvLyBSZWxheVNlcnZpY2UgYmFja3Mg
dGhlIG9uZS1jbGljayByZWxheSBhbmQgcHJvdG9jb2wtdGVtcGxhdGUgdG9vbHM6IHJlbW90ZQor
Ly8gY2VydGlmaWNhdGUgY2hlY2tzLCBzZWxmLXNpZ25lZCBjZXJ0aWZpY2F0ZXMsIGZyZWUgcG9y
dHMgYW5kIGZpcmV3YWxsIHJ1bGVzLgordHlwZSBSZWxheVNlcnZpY2Ugc3RydWN0e30KKworLy8g
UGVlckNlcnRJbmZvIGRlc2NyaWJlcyB0aGUgVExTIGNlcnRpZmljYXRlIGEgcmVtb3RlIHNlcnZl
ciBwcmVzZW50cyBmb3IgYW4gU05JLgordHlwZSBQZWVyQ2VydEluZm8gc3RydWN0IHsKKwlTaGEy
NTYgICAgc3RyaW5nIGBqc29uOiJzaGEyNTYiYAorCVN1YmplY3QgICBzdHJpbmcgYGpzb246InN1
YmplY3QiYAorCUlzc3VlciAgICBzdHJpbmcgYGpzb246Imlzc3VlciJgCisJRE5TTmFtZXMgIHN0
cmluZyBganNvbjoiZG5zTmFtZXMiYAorCU5vdEFmdGVyICBpbnQ2NCAgYGpzb246Im5vdEFmdGVy
ImAKKwlWYWxpZCAgICAgYm9vbCAgIGBqc29uOiJ2YWxpZCJgCisJVmVyaWZ5RXJyIHN0cmluZyBg
anNvbjoidmVyaWZ5RXJyImAKK30KKworLy8gRmV0Y2hQZWVyQ2VydCBoYW5kc2hha2VzICh3aXRo
b3V0IHZlcmlmaWNhdGlvbikgd2l0aCBhZGRyZXNzOnBvcnQgdXNpbmcKKy8vIHNlcnZlck5hbWUg
YXMgU05JLCBhbmQgcmVwb3J0cyB0aGUgbGVhZiBoYXNoIHBsdXMgd2hldGhlciB0aGUgY2hhaW4g
aXMgdHJ1c3RlZAorLy8gZm9yIHRoYXQgbmFtZS4gQSB0cnVzdGVkIGNlcnRpZmljYXRlIG5lZWRz
IG5vIHBpbiwgc28gaXQgc3Vydml2ZXMgcmVuZXdhbHMuCitmdW5jIChzICpSZWxheVNlcnZpY2Up
IEZldGNoUGVlckNlcnQoYWRkcmVzcyBzdHJpbmcsIHBvcnQgaW50LCBzZXJ2ZXJOYW1lIHN0cmlu
ZywgYWxwbiBbXXN0cmluZykgKCpQZWVyQ2VydEluZm8sIGVycm9yKSB7CisJYWRkcmVzcyA9IHN0
cmluZ3MuVHJpbVNwYWNlKGFkZHJlc3MpCisJaWYgYWRkcmVzcyA9PSAiIiB8fCBwb3J0IDw9IDAg
fHwgcG9ydCA+IDY1NTM1IHsKKwkJcmV0dXJuIG5pbCwgZXJyb3JzLk5ldygiaW52YWxpZCBhZGRy
ZXNzIG9yIHBvcnQiKQorCX0KKwlzbmkgOj0gc3RyaW5ncy5UcmltU3BhY2Uoc2VydmVyTmFtZSkK
KwlpZiBzbmkgPT0gIiIgJiYgbmV0LlBhcnNlSVAoYWRkcmVzcykgPT0gbmlsIHsKKwkJc25pID0g
YWRkcmVzcworCX0KKwl2YXIgcHJvdG9zIFtdc3RyaW5nCisJZm9yIF8sIHAgOj0gcmFuZ2UgYWxw
biB7CisJCXAgPSBzdHJpbmdzLlRyaW1TcGFjZShwKQorCQlpZiBwICE9ICIiICYmIHAgIT0gImgz
IiB7CisJCQlwcm90b3MgPSBhcHBlbmQocHJvdG9zLCBwKQorCQl9CisJfQorCWN0eCwgY2FuY2Vs
IDo9IGNvbnRleHQuV2l0aFRpbWVvdXQobmV0c2FmZS5Db250ZXh0V2l0aEFsbG93UHJpdmF0ZShj
b250ZXh0LkJhY2tncm91bmQoKSwgZmFsc2UpLCAxMCp0aW1lLlNlY29uZCkKKwlkZWZlciBjYW5j
ZWwoKQorCXJhdywgZXJyIDo9IG5ldHNhZmUuU1NSRkd1YXJkZWREaWFsQ29udGV4dChjdHgsICJ0
Y3AiLCBuZXQuSm9pbkhvc3RQb3J0KGFkZHJlc3MsIHN0cmNvbnYuSXRvYShwb3J0KSkpCisJaWYg
ZXJyICE9IG5pbCB7CisJCXJldHVybiBuaWwsIGZtdC5FcnJvcmYoImRpYWwgJXM6JWQgZmFpbGVk
OiAldyIsIGFkZHJlc3MsIHBvcnQsIGVycikKKwl9CisJZGVmZXIgcmF3LkNsb3NlKCkKKwlfID0g
cmF3LlNldERlYWRsaW5lKHRpbWUuTm93KCkuQWRkKDEwICogdGltZS5TZWNvbmQpKQorCWNvbm4g
Oj0gdGxzLkNsaWVudChyYXcsICZ0bHMuQ29uZmlne1NlcnZlck5hbWU6IHNuaSwgSW5zZWN1cmVT
a2lwVmVyaWZ5OiB0cnVlLCBOZXh0UHJvdG9zOiBwcm90b3N9KQorCWlmIGVyciA6PSBjb25uLkhh
bmRzaGFrZUNvbnRleHQoY3R4KTsgZXJyICE9IG5pbCB7CisJCXJldHVybiBuaWwsIGZtdC5FcnJv
cmYoInRscyBoYW5kc2hha2Ugd2l0aCAlczolZCBmYWlsZWQ6ICV3IiwgYWRkcmVzcywgcG9ydCwg
ZXJyKQorCX0KKwljZXJ0cyA6PSBjb25uLkNvbm5lY3Rpb25TdGF0ZSgpLlBlZXJDZXJ0aWZpY2F0
ZXMKKwlpZiBsZW4oY2VydHMpID09IDAgeworCQlyZXR1cm4gbmlsLCBlcnJvcnMuTmV3KCJzZXJ2
ZXIgc2VudCBubyBjZXJ0aWZpY2F0ZSIpCisJfQorCWxlYWYgOj0gY2VydHNbMF0KKwlzdW0gOj0g
c2hhMjU2LlN1bTI1NihsZWFmLlJhdykKKwlpbmZvIDo9ICZQZWVyQ2VydEluZm97CisJCVNoYTI1
NjogICBoZXguRW5jb2RlVG9TdHJpbmcoc3VtWzpdKSwKKwkJU3ViamVjdDogIGxlYWYuU3ViamVj
dC5Db21tb25OYW1lLAorCQlJc3N1ZXI6ICAgbGVhZi5Jc3N1ZXIuQ29tbW9uTmFtZSwKKwkJRE5T
TmFtZXM6IHN0cmluZ3MuSm9pbihsZWFmLkROU05hbWVzLCAiLCIpLAorCQlOb3RBZnRlcjogbGVh
Zi5Ob3RBZnRlci5Vbml4TWlsbGkoKSwKKwl9CisJb3B0cyA6PSB4NTA5LlZlcmlmeU9wdGlvbnN7
RE5TTmFtZTogc25pLCBJbnRlcm1lZGlhdGVzOiB4NTA5Lk5ld0NlcnRQb29sKCl9CisJZm9yIF8s
IGMgOj0gcmFuZ2UgY2VydHNbMTpdIHsKKwkJb3B0cy5JbnRlcm1lZGlhdGVzLkFkZENlcnQoYykK
Kwl9CisJaWYgXywgZXJyIDo9IGxlYWYuVmVyaWZ5KG9wdHMpOyBlcnIgPT0gbmlsIHsKKwkJaW5m
by5WYWxpZCA9IHRydWUKKwl9IGVsc2UgeworCQlpbmZvLlZlcmlmeUVyciA9IGVyci5FcnJvcigp
CisJfQorCXJldHVybiBpbmZvLCBuaWwKK30KKworLy8gU2VsZlNpZ25lZENlcnQgaXMgYSBnZW5l
cmF0ZWQgY2VydGlmaWNhdGUgZm9yIFRMUyBpbmJvdW5kcyB3aXRob3V0IGEgcmVhbCBkb21haW4u
CisvLyBDZXJ0RmlsZS9LZXlGaWxlIGhvbGQgdGhlIHNhbWUgbWF0ZXJpYWwgb24gZGlzayBmb3Ig
ZmlsZS1vbmx5IGNvbnN1bWVycyAoVFVJQykuCit0eXBlIFNlbGZTaWduZWRDZXJ0IHN0cnVjdCB7
CisJQ2VydCAgICAgc3RyaW5nIGBqc29uOiJjZXJ0ImAKKwlLZXkgICAgICBzdHJpbmcgYGpzb246
ImtleSJgCisJU2hhMjU2ICAgc3RyaW5nIGBqc29uOiJzaGEyNTYiYAorCUNlcnRGaWxlIHN0cmlu
ZyBganNvbjoiY2VydEZpbGUiYAorCUtleUZpbGUgIHN0cmluZyBganNvbjoia2V5RmlsZSJgCit9
CisKKy8vIEdlblNlbGZTaWduZWRDZXJ0IGNyZWF0ZXMgYSAxMC15ZWFyIEVDRFNBIFAtMjU2IGNl
cnRpZmljYXRlIGZvciBzZXJ2ZXJOYW1lCisvLyBhbmQgYWxzbyB3cml0ZXMgaXQgdW5kZXIgPGRi
IGZvbGRlcj4vY2VydHMvc2VsZnNpZ25lZC08aWQ+Ly4KK2Z1bmMgKHMgKlJlbGF5U2VydmljZSkg
R2VuU2VsZlNpZ25lZENlcnQoc2VydmVyTmFtZSBzdHJpbmcpICgqU2VsZlNpZ25lZENlcnQsIGVy
cm9yKSB7CisJc2VydmVyTmFtZSA9IHN0cmluZ3MuVHJpbVNwYWNlKHNlcnZlck5hbWUpCisJaWYg
c2VydmVyTmFtZSA9PSAiIiB8fCBzdHJpbmdzLkNvbnRhaW5zQW55KHNlcnZlck5hbWUsICIvXFwg
XHQiKSB7CisJCXJldHVybiBuaWwsIGVycm9ycy5OZXcoImludmFsaWQgc2VydmVyIG5hbWUiKQor
CX0KKwlvdXQsIGVyciA6PSBuZXdTZWxmU2lnbmVkKHNlcnZlck5hbWUpCisJaWYgZXJyICE9IG5p
bCB7CisJCXJldHVybiBuaWwsIGVycgorCX0KKwlkaXIgOj0gZmlsZXBhdGguSm9pbihjb25maWcu
R2V0REJGb2xkZXJQYXRoKCksICJjZXJ0cyIsICJzZWxmc2lnbmVkLSIrb3V0LlNoYTI1Nls6MTJd
KQorCW91dC5DZXJ0RmlsZSA9IGZpbGVwYXRoLkpvaW4oZGlyLCAiZnVsbGNoYWluLnBlbSIpCisJ
b3V0LktleUZpbGUgPSBmaWxlcGF0aC5Kb2luKGRpciwgInByaXZrZXkucGVtIikKKwlpZiBlcnIg
Oj0gd3JpdGVDZXJ0UGFpcihvdXQpOyBlcnIgIT0gbmlsIHsKKwkJcmV0dXJuIG5pbCwgZXJyCisJ
fQorCXJldHVybiBvdXQsIG5pbAorfQorCisvLyB3cml0ZUNlcnRQYWlyIHN0b3JlcyB0aGUgUEVN
cyBhdCBvdXQuQ2VydEZpbGUgLyBvdXQuS2V5RmlsZSAoa2V5IDA2MDApLgorZnVuYyB3cml0ZUNl
cnRQYWlyKG91dCAqU2VsZlNpZ25lZENlcnQpIGVycm9yIHsKKwlmb3IgXywgZGlyIDo9IHJhbmdl
IFtdc3RyaW5ne2ZpbGVwYXRoLkRpcihvdXQuQ2VydEZpbGUpLCBmaWxlcGF0aC5EaXIob3V0Lktl
eUZpbGUpfSB7CisJCWlmIGVyciA6PSBvcy5Na2RpckFsbChkaXIsIDBvNzAwKTsgZXJyICE9IG5p
bCB7CisJCQlyZXR1cm4gZm10LkVycm9yZigiY3JlYXRlIGNlcnQgZGlyOiAldyIsIGVycikKKwkJ
fQorCX0KKwlpZiBlcnIgOj0gb3MuV3JpdGVGaWxlKG91dC5DZXJ0RmlsZSwgW11ieXRlKG91dC5D
ZXJ0KyJcbiIpLCAwbzY0NCk7IGVyciAhPSBuaWwgeworCQlyZXR1cm4gZXJyCisJfQorCXJldHVy
biBvcy5Xcml0ZUZpbGUob3V0LktleUZpbGUsIFtdYnl0ZShvdXQuS2V5KyJcbiIpLCAwbzYwMCkK
K30KKworLy8gbmV3U2VsZlNpZ25lZCBidWlsZHMgdGhlIGNlcnRpZmljYXRlIGluIG1lbW9yeTsg
ZmlsZSBwYXRocyBhcmUgbGVmdCBlbXB0eS4KK2Z1bmMgbmV3U2VsZlNpZ25lZChzZXJ2ZXJOYW1l
IHN0cmluZykgKCpTZWxmU2lnbmVkQ2VydCwgZXJyb3IpIHsKKwlwcml2LCBlcnIgOj0gZWNkc2Eu
R2VuZXJhdGVLZXkoZWxsaXB0aWMuUDI1NigpLCByYW5kLlJlYWRlcikKKwlpZiBlcnIgIT0gbmls
IHsKKwkJcmV0dXJuIG5pbCwgZXJyCisJfQorCXNlcmlhbCwgZXJyIDo9IHJhbmQuSW50KHJhbmQu
UmVhZGVyLCBuZXcoYmlnLkludCkuTHNoKGJpZy5OZXdJbnQoMSksIDEyMCkpCisJaWYgZXJyICE9
IG5pbCB7CisJCXJldHVybiBuaWwsIGVycgorCX0KKwlub3cgOj0gdGltZS5Ob3coKQorCXRtcGwg
Oj0gJng1MDkuQ2VydGlmaWNhdGV7CisJCVNlcmlhbE51bWJlcjogICAgICAgICAgc2VyaWFsLAor
CQlTdWJqZWN0OiAgICAgICAgICAgICAgIHBraXguTmFtZXtDb21tb25OYW1lOiBzZXJ2ZXJOYW1l
fSwKKwkJTm90QmVmb3JlOiAgICAgICAgICAgICBub3cuQWRkKC0yNCAqIHRpbWUuSG91ciksCisJ
CU5vdEFmdGVyOiAgICAgICAgICAgICAgbm93LkFkZERhdGUoMTAsIDAsIDApLAorCQlLZXlVc2Fn
ZTogICAgICAgICAgICAgIHg1MDkuS2V5VXNhZ2VEaWdpdGFsU2lnbmF0dXJlLAorCQlFeHRLZXlV
c2FnZTogICAgICAgICAgIFtdeDUwOS5FeHRLZXlVc2FnZXt4NTA5LkV4dEtleVVzYWdlU2VydmVy
QXV0aH0sCisJCUJhc2ljQ29uc3RyYWludHNWYWxpZDogdHJ1ZSwKKwl9CisJaWYgaXAgOj0gbmV0
LlBhcnNlSVAoc2VydmVyTmFtZSk7IGlwICE9IG5pbCB7CisJCXRtcGwuSVBBZGRyZXNzZXMgPSBb
XW5ldC5JUHtpcH0KKwl9IGVsc2UgeworCQl0bXBsLkROU05hbWVzID0gW11zdHJpbmd7c2VydmVy
TmFtZX0KKwl9CisJZGVyLCBlcnIgOj0geDUwOS5DcmVhdGVDZXJ0aWZpY2F0ZShyYW5kLlJlYWRl
ciwgdG1wbCwgdG1wbCwgJnByaXYuUHVibGljS2V5LCBwcml2KQorCWlmIGVyciAhPSBuaWwgewor
CQlyZXR1cm4gbmlsLCBlcnIKKwl9CisJa2V5RGVyLCBlcnIgOj0geDUwOS5NYXJzaGFsRUNQcml2
YXRlS2V5KHByaXYpCisJaWYgZXJyICE9IG5pbCB7CisJCXJldHVybiBuaWwsIGVycgorCX0KKwlz
dW0gOj0gc2hhMjU2LlN1bTI1NihkZXIpCisJcmV0dXJuICZTZWxmU2lnbmVkQ2VydHsKKwkJQ2Vy
dDogICBzdHJpbmdzLlRyaW1TcGFjZShzdHJpbmcocGVtLkVuY29kZVRvTWVtb3J5KCZwZW0uQmxv
Y2t7VHlwZTogIkNFUlRJRklDQVRFIiwgQnl0ZXM6IGRlcn0pKSksCisJCUtleTogICAgc3RyaW5n
cy5UcmltU3BhY2Uoc3RyaW5nKHBlbS5FbmNvZGVUb01lbW9yeSgmcGVtLkJsb2Nre1R5cGU6ICJF
QyBQUklWQVRFIEtFWSIsIEJ5dGVzOiBrZXlEZXJ9KSkpLAorCQlTaGEyNTY6IGhleC5FbmNvZGVU
b1N0cmluZyhzdW1bOl0pLAorCX0sIG5pbAorfQorCisvLyBGcmVlUG9ydHMgcmV0dXJucyB1cCB0
byBuIHJhbmRvbSBwb3J0cyBpbiBbMjAwMDAsIDYwMDAwXSB0aGF0IGFyZSBmcmVlIGZvcgorLy8g
Ym90aCBUQ1AgYW5kIFVEUCByaWdodCBub3cgYW5kIG5vdCBsaXN0ZWQgaW4gZXhjbHVkZS4KK2Z1
bmMgKHMgKlJlbGF5U2VydmljZSkgRnJlZVBvcnRzKG4gaW50LCBleGNsdWRlIG1hcFtpbnRdYm9v
bCkgW11pbnQgeworCWlmIG4gPCAxIHsKKwkJbiA9IDEKKwl9CisJaWYgbiA+IDEwIHsKKwkJbiA9
IDEwCisJfQorCXBvcnRzIDo9IG1ha2UoW11pbnQsIDAsIG4pCisJdHJpZWQgOj0gbWFwW2ludF1i
b29se30KKwlmb3IgYXR0ZW1wdHMgOj0gMDsgbGVuKHBvcnRzKSA8IG4gJiYgYXR0ZW1wdHMgPCA1
MDA7IGF0dGVtcHRzKysgeworCQlwIDo9IDIwMDAwICsgbXJhbmQuSW50Tig0MDAwMSkKKwkJaWYg
dHJpZWRbcF0gfHwgZXhjbHVkZVtwXSB7CisJCQljb250aW51ZQorCQl9CisJCXRyaWVkW3BdID0g
dHJ1ZQorCQlsLCBlcnIgOj0gbmV0Lkxpc3RlbigidGNwIiwgIjoiK3N0cmNvbnYuSXRvYShwKSkK
KwkJaWYgZXJyICE9IG5pbCB7CisJCQljb250aW51ZQorCQl9CisJCWwuQ2xvc2UoKQorCQl1LCBl
cnIgOj0gbmV0Lkxpc3RlblBhY2tldCgidWRwIiwgIjoiK3N0cmNvbnYuSXRvYShwKSkKKwkJaWYg
ZXJyICE9IG5pbCB7CisJCQljb250aW51ZQorCQl9CisJCXUuQ2xvc2UoKQorCQlwb3J0cyA9IGFw
cGVuZChwb3J0cywgcCkKKwl9CisJcmV0dXJuIHBvcnRzCit9CisKKy8vIE9wZW5GaXJld2FsbFBv
cnQgYWxsb3dzIGFuIGluYm91bmQgcG9ydCBpbiB0aGUgaG9zdCBmaXJld2FsbCAodWZ3LCB3aGlj
aCB0aGUKKy8vIEJUL2FhUGFuZWwgZmlyZXdhbGwgZHJpdmVzIG9uIERlYmlhbi9VYnVudHUsIG9y
IGZpcmV3YWxsZCkuIEJlc3QgZWZmb3J0OiBpdAorLy8gZG9lcyBub3RoaW5nIHdpdGhvdXQgYW4g
YWN0aXZlIGZpcmV3YWxsIG9yIGZvciBsb29wYmFjay1vbmx5IGluYm91bmRzLgorLy8gVURQLWJh
c2VkIHByb3RvY29scyAoSHlzdGVyaWEyLCBUVUlDLCBXaXJlR3VhcmQuLi4pIGFsc28gZ2V0IHRo
ZSBVRFAgcnVsZS4KK2Z1bmMgT3BlbkZpcmV3YWxsUG9ydChsaXN0ZW4gc3RyaW5nLCBwb3J0IGlu
dCwgcHJvdG9jb2wgc3RyaW5nKSBbXXN0cmluZyB7CisJdmFyIG9wZW5lZCBbXXN0cmluZworCWlm
IHBvcnQgPD0gMCB8fCBwb3J0ID4gNjU1MzUgeworCQlyZXR1cm4gbmlsCisJfQorCWlmIGlwIDo9
IG5ldC5QYXJzZUlQKHN0cmluZ3MuVHJpbVNwYWNlKGxpc3RlbikpOyBpcCAhPSBuaWwgJiYgaXAu
SXNMb29wYmFjaygpIHsKKwkJcmV0dXJuIG5pbAorCX0KKwlwcm90b3MgOj0gW11zdHJpbmd7InRj
cCJ9CisJc3dpdGNoIHN0cmluZ3MuVG9Mb3dlcihwcm90b2NvbCkgeworCWNhc2UgImh5c3Rlcmlh
IiwgInR1aWMiLCAid2lyZWd1YXJkIiwgImFtbmV6aWF3ZyIsICJtYXNxdWUiOgorCQlwcm90b3Mg
PSBbXXN0cmluZ3sidWRwIn0KKwljYXNlICJzaGFkb3dzb2NrcyIsICJtaXhlZCIsICJ0dW5uZWwi
OgorCQlwcm90b3MgPSBbXXN0cmluZ3sidGNwIiwgInVkcCJ9CisJfQorCXAgOj0gc3RyY29udi5J
dG9hKHBvcnQpCisJaWYgdWZ3LCBlcnIgOj0gZXhlYy5Mb29rUGF0aCgidWZ3Iik7IGVyciA9PSBu
aWwgeworCQlpZiBvdXQsIGVyciA6PSBleGVjLkNvbW1hbmQodWZ3LCAic3RhdHVzIikuT3V0cHV0
KCk7IGVyciA9PSBuaWwgJiYgc3RyaW5ncy5Db250YWlucyhzdHJpbmcob3V0KSwgIlN0YXR1czog
YWN0aXZlIikgeworCQkJZm9yIF8sIHByb3RvIDo9IHJhbmdlIHByb3RvcyB7CisJCQkJaWYgb3V0
LCBlcnIgOj0gZXhlYy5Db21tYW5kKHVmdywgImFsbG93IiwgcCsiLyIrcHJvdG8pLkNvbWJpbmVk
T3V0cHV0KCk7IGVyciAhPSBuaWwgeworCQkJCQlsb2dnZXIuV2FybmluZ2YoImZpcmV3YWxsOiB1
ZncgYWxsb3cgJXMvJXMgZmFpbGVkOiAldiAlcyIsIHAsIHByb3RvLCBlcnIsIHN0cmluZ3MuVHJp
bVNwYWNlKHN0cmluZyhvdXQpKSkKKwkJCQl9IGVsc2UgeworCQkJCQlvcGVuZWQgPSBhcHBlbmQo
b3BlbmVkLCBwKyIvIitwcm90bykKKwkJCQkJbG9nZ2VyLkluZm9mKCJmaXJld2FsbDogdWZ3IGFs
bG93ZWQgJXMvJXMiLCBwLCBwcm90bykKKwkJCQl9CisJCQl9CisJCX0KKwl9CisJaWYgZncsIGVy
ciA6PSBleGVjLkxvb2tQYXRoKCJmaXJld2FsbC1jbWQiKTsgZXJyID09IG5pbCAmJiBleGVjLkNv
bW1hbmQoZncsICItLXN0YXRlIikuUnVuKCkgPT0gbmlsIHsKKwkJY2hhbmdlZCA6PSBmYWxzZQor
CQlmb3IgXywgcHJvdG8gOj0gcmFuZ2UgcHJvdG9zIHsKKwkJCWlmIG91dCwgZXJyIDo9IGV4ZWMu
Q29tbWFuZChmdywgIi0tcGVybWFuZW50IiwgIi0tYWRkLXBvcnQ9IitwKyIvIitwcm90bykuQ29t
YmluZWRPdXRwdXQoKTsgZXJyICE9IG5pbCB7CisJCQkJbG9nZ2VyLldhcm5pbmdmKCJmaXJld2Fs
bDogZmlyZXdhbGxkIGFkZC1wb3J0ICVzLyVzIGZhaWxlZDogJXYgJXMiLCBwLCBwcm90bywgZXJy
LCBzdHJpbmdzLlRyaW1TcGFjZShzdHJpbmcob3V0KSkpCisJCQl9IGVsc2UgeworCQkJCWNoYW5n
ZWQgPSB0cnVlCisJCQkJb3BlbmVkID0gYXBwZW5kKG9wZW5lZCwgcCsiLyIrcHJvdG8pCisJCQkJ
bG9nZ2VyLkluZm9mKCJmaXJld2FsbDogZmlyZXdhbGxkIGFsbG93ZWQgJXMvJXMiLCBwLCBwcm90
bykKKwkJCX0KKwkJfQorCQlpZiBjaGFuZ2VkIHsKKwkJCV8gPSBleGVjLkNvbW1hbmQoZncsICIt
LXJlbG9hZCIpLlJ1bigpCisJCX0KKwl9CisJcmV0dXJuIG9wZW5lZAorfQpkaWZmIC0tZ2l0IGEv
aW50ZXJuYWwvd2ViL3RyYW5zbGF0aW9uL2VuLVVTLmpzb24gYi9pbnRlcm5hbC93ZWIvdHJhbnNs
YXRpb24vZW4tVVMuanNvbgppbmRleCAzOGEzYzY3Li44OWYxYjQ3IDEwMDY0NAotLS0gYS9pbnRl
cm5hbC93ZWIvdHJhbnNsYXRpb24vZW4tVVMuanNvbgorKysgYi9pbnRlcm5hbC93ZWIvdHJhbnNs
YXRpb24vZW4tVVMuanNvbgpAQCAtMjkyLDcgKzI5MiwzOCBAQAogICAgICAgImltcG9ydEtlZXBI
b3N0U2V0dGluZ3MiOiAiS2VlcCB0aGlzIG1hY2hpbmUncyBzZXR0aW5ncyIsCiAgICAgICAiaW1w
b3J0S2VlcEhvc3RTZXR0aW5nc0Rlc2MiOiAiS2VlcHMgdGhpcyBwYW5lbCdzIGxpc3RlbiBhZGRy
ZXNzZXMsIHBvcnRzLCBiYXNlIHBhdGgsIGNlcnRpZmljYXRlcyBhbmQgbm9kZSBpZGVudGl0eSBp
bnN0ZWFkIG9mIHRha2luZyB0aGVtIGZyb20gdGhlIHVwbG9hZGVkIGZpbGUuIiwKICAgICAgICJs
b2dMaW5lcyI6ICJOdW1iZXIgb2YgbGluZXMiLAotICAgICAgInRpbWVSYW5nZSI6ICJUaW1lIHJh
bmdlIgorICAgICAgInRpbWVSYW5nZSI6ICJUaW1lIHJhbmdlIiwKKyAgICAgICJsZWdhY3lJbXBv
cnQiOiAiSW1wb3J0IGZyb20gb2xkZXIgcGFuZWwgKDIueCkiLAorICAgICAgImxlZ2FjeUltcG9y
dERlc2MiOiAiVXBsb2FkIHgtdWkuZGIgZnJvbSBhbiBvbGRlciAzeC11aS94LXVpIHBhbmVsLiBE
YXRhIGlzIG1pZ3JhdGVkLCB0aGUgb2xkIHBhbmVsIHBvcnQsIHBhdGggYW5kIGxvZ2lucyBhcmUg
dXNlZCwgbWlzc2luZyBjZXJ0aWZpY2F0ZSBmaWxlcyBhcmUgcmVjcmVhdGVkIChuYW1lZCBhZnRl
ciBlYWNoIG5vZGUncyBTTkkpIGFuZCBhbGwgbm9kZSBwb3J0cyBhcmUgb3BlbmVkLiBBZnRlcndh
cmRzIHlvdSBhcmUgdGFrZW4gdG8gdGhlIG9sZCBwYW5lbCBhZGRyZXNzLiIsCisgICAgICAibGVn
YWN5SW1wb3J0RG9uZSI6ICJJbXBvcnRlZCB7aW5ib3VuZHN9IGluYm91bmRzLCByZWNyZWF0ZWQg
e2NlcnRzfSBjZXJ0aWZpY2F0ZXMsIG9wZW5lZCB7cG9ydHN9IHBvcnRzLiBSZXN0YXJ0aW5nLCB0
aGVuIG9wZW5pbmcge3VybH0g4oCmIiwKKyAgICAgICJraXREb21haW4iOiB7CisgICAgICAgICJ0
aXRsZSI6ICJQYW5lbCBkb21haW4gLyBjZXJ0aWZpY2F0ZSIsCisgICAgICAgICJjdXJyZW50Ijog
IkN1cnJlbnQgZG9tYWluIiwKKyAgICAgICAgIm5vbmUiOiAiTm90IHNldCIsCisgICAgICAgICJj
ZXJ0IjogIkNlcnRpZmljYXRlIiwKKyAgICAgICAgImNlcnRUcnVzdGVkIjogIlRydXN0ZWQgKHtp
c3N1ZXJ9KSIsCisgICAgICAgICJjZXJ0U2VsZiI6ICJTZWxmLXNpZ25lZCIsCisgICAgICAgICJj
ZXJ0TWlzc2luZyI6ICJOb25lIiwKKyAgICAgICAgImV4cGlyZXMiOiAiZXhwaXJlcyB7ZGF0ZX0i
LAorICAgICAgICAic2VydmVySXAiOiAiU2VydmVyIElQIiwKKyAgICAgICAgInVuYXZhaWxhYmxl
IjogIlRoZSB4LXVpLWtpdCBkb21haW4gc2VydmljZSBpcyBub3QgaW5zdGFsbGVkLiBSdW4gb25j
ZSBvbiB0aGUgc2VydmVyOiB4LXVpLWtpdCBlbmFibGUtd2ViLWRvbWFpbiIsCisgICAgICAgICJu
ZXdEb21haW4iOiAiTmV3IGRvbWFpbiIsCisgICAgICAgICJwbGFjZWhvbGRlciI6ICJlLmcuIHBh
bmVsLmV4YW1wbGUuY29tIiwKKyAgICAgICAgImNoZWNrIjogIkNoZWNrIEROUyIsCisgICAgICAg
ICJtYXRjaCI6ICJ7ZG9tYWlufSBwb2ludHMgdG8gdGhpcyBzZXJ2ZXIgKHtpcH0pLiBSZWFkeSB0
byBpc3N1ZSBhIGNlcnRpZmljYXRlLiIsCisgICAgICAgICJtaXNtYXRjaCI6ICJ7ZG9tYWlufSBw
b2ludHMgdG8ge3Jlc29sdmVkfSwgbm90IHRoaXMgc2VydmVyICh7aXB9KS4gQWRkIGFuIEEgcmVj
b3JkIHdpdGggdmFsdWUge2lwfSBhbmQgY2hlY2sgYWdhaW4gaW4gYSBmZXcgbWludXRlcy4iLAor
ICAgICAgICAidW5yZXNvbHZlZCI6ICJ7ZG9tYWlufSBkb2VzIG5vdCByZXNvbHZlIHlldC4gQWRk
IGFuIEEgcmVjb3JkIHdpdGggdmFsdWUge2lwfSBhbmQgY2hlY2sgYWdhaW4gaW4gYSBmZXcgbWlu
dXRlcy4iLAorICAgICAgICAiYXBwbHkiOiAiSXNzdWUgY2VydGlmaWNhdGUgYW5kIHN3aXRjaCIs
CisgICAgICAgICJhcHBseUhpbnQiOiAiSXNzdWVzIGEgTGV0J3MgRW5jcnlwdCBjZXJ0aWZpY2F0
ZSAoYXV0by1yZW5ld2VkKSBmb3IgdGhlIG5ldyBkb21haW4sIHRoZW4gcmVzdGFydHMgdGhlIHBh
bmVsICh+MTAgcykuIFBvcnQgODAgbXVzdCBiZSBvcGVuIGluIHRoZSBwcm92aWRlciBmaXJld2Fs
bC4iLAorICAgICAgICAicXVldWVkIjogIlN1Ym1pdHRlZCwgd2FpdGluZyBmb3IgdGhlIHNlcnZl
cuKApiIsCisgICAgICAgICJydW5uaW5nIjogIklzc3VpbmcgYSBjZXJ0aWZpY2F0ZSBmb3Ige2Rv
bWFpbn0gKDMwIHMg4oCTIDIgbWluKeKApiIsCisgICAgICAgICJvayI6ICJTd2l0Y2hlZCB0byB7
ZG9tYWlufS4gTmV3IHBhbmVsIGFkZHJlc3M6IiwKKyAgICAgICAgImZhaWwiOiAiRmFpbGVkOiB7
bXNnfSIsCisgICAgICAgICJsb2ciOiAiTG9nIiwKKyAgICAgICAgIm9wZW4iOiAiT3BlbiBuZXcg
YWRkcmVzcyIsCisgICAgICAgICJub3RlIjogIk5vZGVzIHRoYXQgdXNlIHRoaXMgY2VydGlmaWNh
dGUgc3dpdGNoIHRvIHRoZSBuZXcgb25lIHRvbzsgY2xpZW50cyB0aGF0IHNraXAgY2VydGlmaWNh
dGUgdmVyaWZpY2F0aW9uIGtlZXAgd29ya2luZy4gVXBkYXRlIHRoZSBzZXJ2ZXIgYWRkcmVzcyBp
biBjbGllbnRzIHRvIHRoZSBuZXcgZG9tYWluIHlvdXJzZWxmLiIKKyAgICAgIH0sCisgICAgICAi
a2l0RG9tYWluQnRuIjogIkRvbWFpbiIKICAgICB9LAogICAgICJpbmJvdW5kcyI6IHsKICAgICAg
ICJ0b3RhbERvd25VcCI6ICJUb3RhbCBTZW50L1JlY2VpdmVkIiwKQEAgLTc4NSw3ICs4MTYsMjcg
QEAKICAgICAgICAgInBlZXJOdW1iZXIiOiAiUGVlciB7bn0iLAogICAgICAgICAicGVlck51bWJl
ckNvbmZpZyI6ICJQZWVyIHtufSBjb25maWciCiAgICAgICB9LAotICAgICAgInNuaWZmaW5nRGVz
dE92ZXJyaWRlIjogIkRlc3RpbmF0aW9uIG92ZXJyaWRlIgorICAgICAgInNuaWZmaW5nRGVzdE92
ZXJyaWRlIjogIkRlc3RpbmF0aW9uIG92ZXJyaWRlIiwKKyAgICAgICJ0cGwiOiB7CisgICAgICAg
ICJ0aXRsZSI6ICJQcm90b2NvbCBUZW1wbGF0ZXMiLAorICAgICAgICAidGVtcGxhdGUiOiAiVGVt
cGxhdGUiLAorICAgICAgICAiYWxsIjogIkFsbCBwcm90b2NvbHMiLAorICAgICAgICAic2VsZlNp
Z25lZCI6ICJzZWxmLXNpZ25lZCIsCisgICAgICAgICJ1bnN1cHBvcnRlZCI6ICJub3Qgc3VwcG9y
dGVkIGJ5IHRoaXMgcGFuZWwiLAorICAgICAgICAicmVtYXJrIjogIlJlbWFyayBwcmVmaXgiLAor
ICAgICAgICAicmFuZG9tUG9ydCI6ICJQaWNrIG5ldyBmcmVlIHBvcnRzIiwKKyAgICAgICAgInBv
cnRVc2VkIjogIlBvcnQgYWxyZWFkeSBpbiB1c2UiLAorICAgICAgICAicmVhbGl0eVRhcmdldCI6
ICJSZWFsaXR5IHRhcmdldCIsCisgICAgICAgICJzY2FuIjogIlNjYW4iLAorICAgICAgICAic2Nh
bkJlc3QiOiAiQmVzdCByZWFjaGFibGUgdGFyZ2V0IiwKKyAgICAgICAgInNjYW5GYWlsZWQiOiAi
Tm8gcmVhY2hhYmxlIFJlYWxpdHkgdGFyZ2V0IGZvdW5kIGF1dG9tYXRpY2FsbHk7IGVudGVyIG9u
ZSBhcyBob3N0OjQ0My4iLAorICAgICAgICAiY2VydFNuaSI6ICJDZXJ0aWZpY2F0ZSBkb21haW4g
KFNOSSkiLAorICAgICAgICAiYW55dGxzSGludCI6ICJBbnlUTFMgaXMgYSBzaW5nLWJveCBwcm90
b2NvbDsgdGhpcyBwYW5lbCdzIGNvcmVzIGNhbm5vdCBzZXJ2ZSBpdCBhcyBhbiBpbmJvdW5kLiIs
CisgICAgICAgICJmaXJld2FsbCI6ICJQb3J0cyBhcmUgb3BlbmVkIGluIHVmdy9maXJld2FsbGQg
YXV0b21hdGljYWxseS4gQWxzbyBhbGxvdyB0aGVtIGluIHRoZSBjbG91ZCBzZWN1cml0eSBncm91
cDoiLAorICAgICAgICAic2VsZlNpZ25lZEhpbnQiOiAiU2VsZi1zaWduZWQgY2VydGlmaWNhdGVz
OiBUcm9qYW4vSHlzdGVyaWEyIGxpbmtzIGNhcnJ5IHRoZSBjZXJ0aWZpY2F0ZSBmaW5nZXJwcmlu
dCAocGNzL3BpblNIQTI1NikgZm9yIGN1cnJlbnQgY2xpZW50czsgVFVJQyBsaW5rcyBza2lwIHZl
cmlmaWNhdGlvbi4gT2xkZXIgY2xpZW50cyBtYXkgbmVlZCBjZXJ0aWZpY2F0ZSB2ZXJpZmljYXRp
b24gdHVybmVkIG9mZiBtYW51YWxseS4iLAorICAgICAgICAiY3JlYXRlIjogIkNyZWF0ZSIsCisg
ICAgICAgICJkb25lIjogIkluYm91bmRzIGNyZWF0ZWQ6IHtjb3VudH0iCisgICAgICB9CiAgICAg
fSwKICAgICAiY2xpZW50cyI6IHsKICAgICAgICJ0YWJCYXNpY3MiOiAiQmFzaWNzIiwKQEAgLTI0
OTIsNyArMjU0MywzMiBAQAogICAgICAgImRlZmF1bHRPdXRib3VuZERlc2MiOiAiVHJhZmZpYyB0
aGF0IGRvZXMgbm90IG1hdGNoIGFueSByb3V0aW5nIHJ1bGUgdXNlcyB0aGlzIG91dGJvdW5kIChY
cmF5IHVzZXMgdGhlIGZpcnN0IG91dGJvdW5kIGluIHRoZSBsaXN0KS4iLAogICAgICAgInJvdXRp
bmdTY3JpcHQiOiAiUm91dGluZyBTY3JpcHQiLAogICAgICAgInJvdXRpbmdTY3JpcHREZXNjIjog
IlBhdGggdG8gYSAubHVhIGZpbGUgZGVmaW5pbmcgSGFuZGxlUm91dGUsIGFic29sdXRlIG9yIHJl
bGF0aXZlIHRvIHRoZSBYcmF5IGJpbiBmb2xkZXIuIFRoZSBzY3JpcHQgdGhlbiBwaWNrcyBldmVy
eSByb3V0ZSBhbmQgWHJheSBpZ25vcmVzIGFsbCByb3V0aW5nIHJ1bGVzLCB0aGUgcGFuZWwncyBh
cGkgcnVsZSBpbmNsdWRlZDogc2VuZCB0aGUgYXBpIGluYm91bmQgdG8gdGhlIGFwaSBvdXRib3Vu
ZCBvciB0cmFmZmljIHN0YXRzIGFuZCBsaXZlIGNsaWVudCBjaGFuZ2VzIHN0b3AuIFhyYXkgd2ls
bCBub3Qgc3RhcnQgaWYgdGhlIGZpbGUgaXMgbWlzc2luZyBvciBpbnZhbGlkLiIsCi0gICAgICAi
cm91dGluZ1NjcmlwdEFjdGl2ZSI6ICJBIHJvdXRpbmcgc2NyaXB0IGlzIHNldCB1bmRlciB7c2Vj
dGlvbn0sIHNvIFhyYXkgaWdub3JlcyB0aGVzZSBydWxlcy4iCisgICAgICAicm91dGluZ1Njcmlw
dEFjdGl2ZSI6ICJBIHJvdXRpbmcgc2NyaXB0IGlzIHNldCB1bmRlciB7c2VjdGlvbn0sIHNvIFhy
YXkgaWdub3JlcyB0aGVzZSBydWxlcy4iLAorICAgICAgInJlbGF5IjogeworICAgICAgICAidGl0
bGUiOiAiT25lLWNsaWNrIFJlbGF5IiwKKyAgICAgICAgImFkZCI6ICJBZGQgUmVsYXkiLAorICAg
ICAgICAiZGVzYyI6ICJQYXN0ZSB0aGUgbGFuZGluZyBub2RlJ3Mgc2hhcmUgbGluayBhbmQgY2hv
b3NlIHdoaWNoIGluYm91bmRzIG9uIHRoaXMgc2VydmVyIGZvcndhcmQgdG8gaXQuIEFuIG91dGJv
dW5kIGFuZCBhIHJvdXRpbmcgcnVsZSBhcmUgY3JlYXRlZCwgc2F2ZWQsIGFuZCBYcmF5IHJlc3Rh
cnRzLiIsCisgICAgICAgICJsaW5rIjogIkxhbmRpbmcgbGluayIsCisgICAgICAgICJiYWRMaW5r
IjogIlVucmVjb2duaXplZCBsaW5rIiwKKyAgICAgICAgImNlcnQiOiAiQ2VydGlmaWNhdGUiLAor
ICAgICAgICAiaW5zZWN1cmVIaW50IjogIlRoaXMgbGluayBza2lwcyBjZXJ0aWZpY2F0ZSB2ZXJp
ZmljYXRpb24gKGFsbG93SW5zZWN1cmUpLCB3aGljaCBYcmF5IG5vIGxvbmdlciBzdXBwb3J0cy4g
VGhlIGNlcnRpZmljYXRlIHdhcyBjaGVja2VkOiBhIHRydXN0ZWQgb25lIGlzIHZlcmlmaWVkIG5v
cm1hbGx5LCBvdGhlcndpc2UgaXRzIFNIQTI1NiBmaW5nZXJwcmludCBpcyBwaW5uZWQuIiwKKyAg
ICAgICAgImluc2VjdXJlVWRwSGludCI6ICJUaGlzIFVEUCBsaW5rIHNraXBzIGNlcnRpZmljYXRl
IHZlcmlmaWNhdGlvbiwgd2hpY2ggWHJheSBubyBsb25nZXIgc3VwcG9ydHMsIGFuZCBpdHMgY2Vy
dGlmaWNhdGUgY2Fubm90IGJlIGZldGNoZWQgb3ZlciBUQ1AuIFBhc3RlIHRoZSBzZXJ2ZXIgY2Vy
dGlmaWNhdGUncyBTSEEyNTYgZmluZ2VycHJpbnQgYmVsb3cuIiwKKyAgICAgICAgImZldGNoQ2Vy
dCI6ICJDaGVjayBjZXJ0aWZpY2F0ZSIsCisgICAgICAgICJjZXJ0VmFsaWQiOiAiVHJ1c3RlZCBj
ZXJ0aWZpY2F0ZSIsCisgICAgICAgICJjZXJ0UGlubmVkIjogIkZpbmdlcnByaW50IHBpbm5lZCIs
CisgICAgICAgICJjZXJ0RXhwaXJlIjogImV4cGlyZXMiLAorICAgICAgICAicGluUGxhY2Vob2xk
ZXIiOiAiQ2VydGlmaWNhdGUgU0hBMjU2IGZpbmdlcnByaW50IChlbXB0eSA9IG5vcm1hbCB2ZXJp
ZmljYXRpb24pIiwKKyAgICAgICAgImR1cFRhZyI6ICJUaGlzIHRhZyBhbHJlYWR5IGV4aXN0cyIs
CisgICAgICAgICJpbmJvdW5kcyI6ICJSZWxheSBpbmJvdW5kcyIsCisgICAgICAgICJpbmJvdW5k
c0hpbnQiOiAiSW5ib3VuZHMgdGhhdCBmb3J3YXJkIHRvIHRoZSBsYW5kaW5nIG5vZGUiLAorICAg
ICAgICAicmVwbGFjZUhpbnQiOiAiTW92ZWQgZnJvbToiLAorICAgICAgICAidGVzdCI6ICJUZXN0
IiwKKyAgICAgICAgInRlc3ROb3ciOiAiVGVzdCBub3ciLAorICAgICAgICAiZmFpbCI6ICJGYWls
ZWQiLAorICAgICAgICAiY29uZmlnUmVqZWN0ZWQiOiAiWHJheSByZWplY3RzIHRoaXMgb3V0Ym91
bmQsIHNvIG5vdGhpbmcgd2FzIHNhdmVkIChzYXZpbmcgaXQgd291bGQgc3RvcCBYcmF5KS4gU2Vl
IHRoZSBlcnJvciBiZWxvdy4iLAorICAgICAgICAiYWRkZWRCdXRGYWlsZWQiOiAiUmVsYXkgYWRk
ZWQsIGJ1dCB0aGUgbGFuZGluZyBub2RlIGlzIG5vdCByZWFjaGFibGUgeWV0LiBDaGVjayB0aGUg
dGVzdCByZXN1bHQuIiwKKyAgICAgICAgImFkZGVkIjogIlJlbGF5IGFkZGVkIgorICAgICAgfQog
ICAgIH0sCiAgICAgInNwb25zb3JzIjogewogICAgICAgInRpdGxlIjogIlNwb25zb3JzIiwKZGlm
ZiAtLWdpdCBhL2ludGVybmFsL3dlYi90cmFuc2xhdGlvbi96aC1DTi5qc29uIGIvaW50ZXJuYWwv
d2ViL3RyYW5zbGF0aW9uL3poLUNOLmpzb24KaW5kZXggMGVmNjAyOC4uNGFhODlmYiAxMDA2NDQK
LS0tIGEvaW50ZXJuYWwvd2ViL3RyYW5zbGF0aW9uL3poLUNOLmpzb24KKysrIGIvaW50ZXJuYWwv
d2ViL3RyYW5zbGF0aW9uL3poLUNOLmpzb24KQEAgLTI5Miw3ICsyOTIsMzggQEAKICAgICAgICJp
bXBvcnRLZWVwSG9zdFNldHRpbmdzIjogIuS/neeVmeacrOacuuiuvue9riIsCiAgICAgICAiaW1w
b3J0S2VlcEhvc3RTZXR0aW5nc0Rlc2MiOiAi5L+d55WZ5pys6Z2i5p2/55qE55uR5ZCs5Zyw5Z2A
44CB56uv5Y+j44CB5Z+656GA6Lev5b6E44CB6K+B5Lmm5ZKM6IqC54K56Lqr5Lu977yM6ICM5LiN
5piv5L2/55So5LiK5Lyg5paH5Lu25Lit55qE5YC844CCIiwKICAgICAgICJsb2dMaW5lcyI6ICLo
oYzmlbAiLAotICAgICAgInRpbWVSYW5nZSI6ICLml7bpl7TojIPlm7QiCisgICAgICAidGltZVJh
bmdlIjogIuaXtumXtOiMg+WbtCIsCisgICAgICAibGVnYWN5SW1wb3J0IjogIuiAgeeJiOacrOWv
vOWFpe+8iDIueCDpnaLmnb/nmoQgeC11aS5kYu+8iSIsCisgICAgICAibGVnYWN5SW1wb3J0RGVz
YyI6ICLkuIrkvKDogIHniYggM3gtdWkgLyB4LXVpIOmdouadv+eahCB4LXVpLmRi77ya6Ieq5Yqo
6L+B56e75pWw5o2u77yM5L2/55So6ICB6Z2i5p2/55qE56uv5Y+j44CB6Lev5b6E5ZKM6LSm5Y+3
5a+G56CB77yM6KGl6b2Q57y65aSx55qE6K+B5Lmm77yI5ZCN56ew55So6IqC54K555qEIFNOSe+8
ie+8jOW5tuaUvuihjOaJgOacieiKgueCueerr+WPo+OAguWujOaIkOWQjuiHquWKqOi3s+i9rOWI
sOiAgemdouadv+WcsOWdgOOAgiIsCisgICAgICAibGVnYWN5SW1wb3J0RG9uZSI6ICLlt7Llr7zl
haUge2luYm91bmRzfSDkuKrlhaXnq5nvvIzooaXpvZAge2NlcnRzfSDlvKDor4HkuabvvIzmlL7o
oYwge3BvcnRzfSDkuKrnq6/lj6PjgILpnaLmnb/ph43lkK/kuK3vvIznqI3lkI7ot7PovazliLAg
e3VybH0g4oCmIiwKKyAgICAgICJraXREb21haW4iOiB7CisgICAgICAgICJ0aXRsZSI6ICLpnaLm
nb/ln5/lkI0gLyDor4HkuaYiLAorICAgICAgICAiY3VycmVudCI6ICLlvZPliY3ln5/lkI0iLAor
ICAgICAgICAibm9uZSI6ICLmnKrorr7nva4iLAorICAgICAgICAiY2VydCI6ICLor4HkuaYiLAor
ICAgICAgICAiY2VydFRydXN0ZWQiOiAi5q2j5byP6K+B5Lmm77yIe2lzc3Vlcn3vvIkiLAorICAg
ICAgICAiY2VydFNlbGYiOiAi6Ieq562+6K+B5LmmIiwKKyAgICAgICAgImNlcnRNaXNzaW5nIjog
IuayoeacieivgeS5piIsCisgICAgICAgICJleHBpcmVzIjogIuWIsOacnyB7ZGF0ZX0iLAorICAg
ICAgICAic2VydmVySXAiOiAi5pys5py6IElQIiwKKyAgICAgICAgInVuYXZhaWxhYmxlIjogIuay
oeacieajgOa1i+WIsCB4LXVpLWtpdCDnmoTln5/lkI3mnI3liqHjgILor7flnKjmnI3liqHlmajk
uIrov5DooYzkuIDmrKHvvJp4LXVpLWtpdCBlbmFibGUtd2ViLWRvbWFpbiIsCisgICAgICAgICJu
ZXdEb21haW4iOiAi5paw5Z+f5ZCNIiwKKyAgICAgICAgInBsYWNlaG9sZGVyIjogIuS+i+WmgiBw
YW5lbC5leGFtcGxlLmNvbSIsCisgICAgICAgICJjaGVjayI6ICLmo4Dmn6Xop6PmnpAiLAorICAg
ICAgICAibWF0Y2giOiAie2RvbWFpbn0g5bey6Kej5p6Q5Yiw5pys5py6IHtpcH3vvIzlj6/ku6Xn
lLPor7for4HkuabjgIIiLAorICAgICAgICAibWlzbWF0Y2giOiAie2RvbWFpbn0g6Kej5p6Q5Yiw
IHtyZXNvbHZlZH3vvIzkuI3mmK/mnKzmnLoge2lwfeOAguivt+WFiOWIsOWfn+WQjeWQjuWPsOa3
u+WKoCBBIOiusOW9le+8muS4u+acuuiusOW9leWhq+Wfn+WQjeWJjee8gO+8jOiusOW9leWAvOWh
qyB7aXB977yM562J5Yeg5YiG6ZKf5YaN5qOA5p+l44CCIiwKKyAgICAgICAgInVucmVzb2x2ZWQi
OiAie2RvbWFpbn0g6L+Y5rKh5pyJ6Kej5p6Q44CC6K+35YWI5Yiw5Z+f5ZCN5ZCO5Y+w5re75Yqg
IEEg6K6w5b2V77yM6K6w5b2V5YC85aGr5pys5py6IElQIHtpcH3vvIznrYnlh6DliIbpkp/lho3m
o4Dmn6XjgIIiLAorICAgICAgICAiYXBwbHkiOiAi55Sz6K+36K+B5Lmm5bm25YiH5o2iIiwKKyAg
ICAgICAgImFwcGx5SGludCI6ICLkvJrnlKggTGV0J3MgRW5jcnlwdCDkuLrmlrDln5/lkI3nlLPo
r7fmraPlvI/or4HkuabvvIjoh6rliqjnu63mnJ/vvInvvIzpnaLmnb/pmo/lkI7ph43lkK/nuqYg
MTAg56eS44CC6ZyA6KaB5LqR5pyN5Yqh5ZWG5a6J5YWo57uE5pS+6KGMIDgwIOerr+WPo+OAgiIs
CisgICAgICAgICJxdWV1ZWQiOiAi5bey5o+Q5Lqk77yM562J5b6F5pyN5Yqh5Zmo5aSE55CG4oCm
IiwKKyAgICAgICAgInJ1bm5pbmciOiAi5q2j5Zyo5Li6IHtkb21haW59IOeUs+ivt+ivgeS5pu+8
iOe6piAzMCDnp5J+MiDliIbpkp/vvInigKYiLAorICAgICAgICAib2siOiAi5bey5YiH5o2i5Yiw
IHtkb21haW5944CC5paw55qE566h55CG5Zyw5Z2A77yaIiwKKyAgICAgICAgImZhaWwiOiAi5rKh
5pyJ5oiQ5Yqf77yae21zZ30iLAorICAgICAgICAibG9nIjogIuivpue7huaXpeW/lyIsCisgICAg
ICAgICJvcGVuIjogIuaJk+W8gOaWsOWcsOWdgCIsCisgICAgICAgICJub3RlIjogIuS9v+eUqOi/
meW8oOivgeS5pueahOiKgueCueS5n+S8muS4gOi1t+aNouaIkOaWsOivgeS5pu+8jOWuouaIt+er
r+W8gOS6huOAjOWFgeiuuOS4jeWuieWFqOOAjeeahOS4jeWPl+W9seWTje+8m+WuouaIt+err+mH
jOWhq+eahOacjeWKoeWZqOWcsOWdgOmcgOimgeS9oOiHquW3seaUueaIkOaWsOWfn+WQjeOAgiIK
KyAgICAgIH0sCisgICAgICAia2l0RG9tYWluQnRuIjogIuWfn+WQjeivgeS5piIKICAgICB9LAog
ICAgICJpbmJvdW5kcyI6IHsKICAgICAgICJ0b3RhbERvd25VcCI6ICLmgLvkuIrkvKAgLyDkuIvo
vb0iLApAQCAtNzg1LDcgKzgxNiwyNyBAQAogICAgICAgICAicGVlck51bWJlckNvbmZpZyI6ICJQ
ZWVyIHtufSDphY3nva4iCiAgICAgICB9LAogICAgICAgInNuaWZmaW5nRGVzdE92ZXJyaWRlIjog
Iuebruagh+imhuebliIsCi0gICAgICAiYWR2YW5jZWRUaXRsZSI6ICLpq5jnuqforr7nva4iCisg
ICAgICAiYWR2YW5jZWRUaXRsZSI6ICLpq5jnuqforr7nva4iLAorICAgICAgInRwbCI6IHsKKyAg
ICAgICAgInRpdGxlIjogIuS4gOmUruWNj+iuruaooeadvyIsCisgICAgICAgICJ0ZW1wbGF0ZSI6
ICLmqKHmnb8iLAorICAgICAgICAiYWxsIjogIuWFqOmDqOWNj+iuriIsCisgICAgICAgICJzZWxm
U2lnbmVkIjogIuiHquetvuivgeS5piIsCisgICAgICAgICJ1bnN1cHBvcnRlZCI6ICLmnKzpnaLm
nb/kuI3mlK/mjIEiLAorICAgICAgICAicmVtYXJrIjogIuWkh+azqOWJjee8gCIsCisgICAgICAg
ICJyYW5kb21Qb3J0IjogIumHjeaWsOmaj+acuuepuumXsuerr+WPoyIsCisgICAgICAgICJwb3J0
VXNlZCI6ICLnq6/lj6Plt7LooqvljaDnlKgiLAorICAgICAgICAicmVhbGl0eVRhcmdldCI6ICJS
ZWFsaXR5IOebruagh+e9keermSIsCisgICAgICAgICJzY2FuIjogIuaJq+aPjyIsCisgICAgICAg
ICJzY2FuQmVzdCI6ICLmnIDkvbPlj6/nlKjnm67moIciLAorICAgICAgICAic2NhbkZhaWxlZCI6
ICLmsqHmnInoh6rliqjmib7liLDlj6/nlKjnmoQgUmVhbGl0eSDnm67moIfvvIzor7fmiYvliqjl
oavlhpnvvIzmoLzlvI8g5Z+f5ZCNOjQ0M+OAgiIsCisgICAgICAgICJjZXJ0U25pIjogIuivgeS5
puWfn+WQje+8iFNOSe+8iSIsCisgICAgICAgICJhbnl0bHNIaW50IjogIkFueVRMUyDmmK8gc2lu
Zy1ib3gg55qE5Y2P6K6u77yM5pys6Z2i5p2/55qE5YaF5qC45LiN6IO95oqK5a6D5b2T5YWl56uZ
5L2/55So44CCIiwKKyAgICAgICAgImZpcmV3YWxsIjogIuS8muiHquWKqOWcqCB1ZncvZmlyZXdh
bGxkIOaUvuihjOerr+WPo+OAguS6keacjeWKoeWVhuWuieWFqOe7hOi/mOmcgOaJi+WKqOaUvuih
jO+8miIsCisgICAgICAgICJzZWxmU2lnbmVkSGludCI6ICLoh6rnrb7or4HkuabvvJpUcm9qYW4g
LyBIeXN0ZXJpYTIg55qE5YiG5Lqr6ZO+5o6l5bim5pyJ6K+B5Lmm5oyH57q577yIcGNzIC8gcGlu
U0hBMjU277yJ77yM5paw54mI5a6i5oi356uv5Y+v55u05o6l5L2/55So77ybVFVJQyDpk77mjqXk
vJrot7Pov4for4Hkuabpqozor4HjgILml6flrqLmiLfnq6/lj6/og73pnIDopoHmiYvliqjlvIDl
kK/jgIzot7Pov4for4Hkuabpqozor4HjgI3jgIIiLAorICAgICAgICAiY3JlYXRlIjogIuS4gOmU
ruWIm+W7uiIsCisgICAgICAgICJkb25lIjogIuW3suWIm+W7uiB7Y291bnR9IOS4quWFpeermSIK
KyAgICAgIH0KICAgICB9LAogICAgICJjbGllbnRzIjogewogICAgICAgInRhYkJhc2ljcyI6ICLl
n7rmnKwiLApAQCAtMjM3MSw3ICsyNDIyLDMyIEBACiAgICAgICAiZGVmYXVsdE91dGJvdW5kRGVz
YyI6ICLmnKrljLnphY3ku7vkvZXot6/nlLHop4TliJnnmoTmtYHph4/otbDmraTlh7rnq5nvvIjl
iJfooajkuK3nmoTnrKzkuIDkuKrlh7rnq5nvvInjgIIiLAogICAgICAgInJvdXRpbmdTY3JpcHQi
OiAi6Lev55Sx6ISa5pysIiwKICAgICAgICJyb3V0aW5nU2NyaXB0RGVzYyI6ICLlrprkuYnkuoYg
SGFuZGxlUm91dGUg55qEIC5sdWEg5paH5Lu26Lev5b6E77yM5Y+v5Li657ud5a+56Lev5b6E5oiW
55u45a+55LqOIFhyYXkgYmluIOebruW9leeahOi3r+W+hOOAguiuvue9ruWQjueUseiEmuacrOmA
ieaLqeaJgOaciei3r+eUse+8jFhyYXkg5Lya5b+955Wl5YWo6YOo6Lev55Sx6KeE5YiZ77yM5YyF
5ous6Z2i5p2/55qEIGFwaSDop4TliJnvvJror7fmioogYXBpIOWFpeermei3r+eUseWIsCBhcGkg
5Ye656uZ77yM5ZCm5YiZ5rWB6YeP57uf6K6h5ZKM5a6i5oi356uv5Y+Y5pu055qE5a6e5pe255Sf
5pWI6YO95Lya5YGc5q2i44CC5paH5Lu25LiN5a2Y5Zyo5oiW5peg5pWI5pe2IFhyYXkg5peg5rOV
5ZCv5Yqo44CCIiwKLSAgICAgICJyb3V0aW5nU2NyaXB0QWN0aXZlIjogIuW3suWcqOKAnHtzZWN0
aW9ufeKAneS4reiuvue9rui3r+eUseiEmuacrO+8jOWboOatpCBYcmF5IOS8muW/veeVpei/meS6
m+inhOWImeOAgiIKKyAgICAgICJyb3V0aW5nU2NyaXB0QWN0aXZlIjogIuW3suWcqOKAnHtzZWN0
aW9ufeKAneS4reiuvue9rui3r+eUseiEmuacrO+8jOWboOatpCBYcmF5IOS8muW/veeVpei/meS6
m+inhOWImeOAgiIsCisgICAgICAicmVsYXkiOiB7CisgICAgICAgICJ0aXRsZSI6ICLkuIDplK7k
uK3ovawiLAorICAgICAgICAiYWRkIjogIua3u+WKoOS4rei9rCIsCisgICAgICAgICJkZXNjIjog
IueymOi0tOiQveWcsOacuueahOWIhuS6q+mTvuaOpe+8jOmAieaLqeacrOacuuWTquS6m+WFpeer
mei9rOWPkei/h+WOu+OAguS8muiHquWKqOWIm+W7uuWHuuermeWSjOi3r+eUseinhOWIme+8jOS/
neWtmOW5tumHjeWQryBYcmF544CCIiwKKyAgICAgICAgImxpbmsiOiAi6JC95Zyw5py66ZO+5o6l
IiwKKyAgICAgICAgImJhZExpbmsiOiAi5peg5rOV6K+G5Yir55qE6ZO+5o6lIiwKKyAgICAgICAg
ImNlcnQiOiAi6K+B5LmmIiwKKyAgICAgICAgImluc2VjdXJlSGludCI6ICLov5nkuKrpk77mjqXo
poHmsYLot7Pov4for4Hkuabpqozor4HvvIhhbGxvd0luc2VjdXJl77yJ77yM5paw54mIIFhyYXkg
5bey5LiN5pSv5oyB44CC5bey6Ieq5Yqo5qOA5p+l6K+B5Lmm77ya6K+B5Lmm5pyJ5pWI5bCx5q2j
5bi46aqM6K+B77yM5peg5pWI5YiZ5pS555So6K+B5Lmm5oyH57q55Zu65a6a44CCIiwKKyAgICAg
ICAgImluc2VjdXJlVWRwSGludCI6ICLov5nkuKogVURQIOmTvuaOpeimgeaxgui3s+i/h+ivgeS5
pumqjOivge+8jOaWsOeJiCBYcmF5IOW3suS4jeaUr+aMge+8jOiAjOS4lCBVRFAg5Y2P6K6u5peg
5rOV6Ieq5Yqo6K+75Y+W6K+B5Lmm44CC6K+35Zyo5LiL5pa557KY6LS06JC95Zyw5py66K+B5Lmm
55qEIFNIQTI1NiDmjIfnurnjgIIiLAorICAgICAgICAiZmV0Y2hDZXJ0IjogIuajgOafpeivgeS5
piIsCisgICAgICAgICJjZXJ0VmFsaWQiOiAi6K+B5Lmm5pyJ5pWIIiwKKyAgICAgICAgImNlcnRQ
aW5uZWQiOiAi5bey5Zu65a6a5oyH57q5IiwKKyAgICAgICAgImNlcnRFeHBpcmUiOiAi5Yiw5pyf
IiwKKyAgICAgICAgInBpblBsYWNlaG9sZGVyIjogIuivgeS5piBTSEEyNTYg5oyH57q577yI55WZ
56m6ID0g5q2j5bi46aqM6K+B6K+B5Lmm77yJIiwKKyAgICAgICAgImR1cFRhZyI6ICLor6XmoIfn
rb7lt7LlrZjlnKgiLAorICAgICAgICAiaW5ib3VuZHMiOiAi5Lit6L2s5YWl56uZIiwKKyAgICAg
ICAgImluYm91bmRzSGludCI6ICLpgInmi6nopoHovazlj5HliLDokL3lnLDmnLrnmoTlhaXnq5ki
LAorICAgICAgICAicmVwbGFjZUhpbnQiOiAi5bCG5LuO5Y6f5Lit6L2s5pS56LWw5paw6JC95Zyw
77yaIiwKKyAgICAgICAgInRlc3QiOiAi5rWL6K+VIiwKKyAgICAgICAgInRlc3ROb3ciOiAi56uL
5Y2z5rWL6K+VIiwKKyAgICAgICAgImZhaWwiOiAi5aSx6LSlIiwKKyAgICAgICAgImNvbmZpZ1Jl
amVjdGVkIjogIlhyYXkg5LiN5o6l5Y+X6L+Z5Liq5Ye656uZ6YWN572u77yM5bey6Zi75q2i5L+d
5a2Y77yI5ZCm5YiZ5Lya5a+86Ie0IFhyYXkg5peg5rOV5ZCv5Yqo77yJ44CC6ZSZ6K+v6KeB5LiL
5pa544CCIiwKKyAgICAgICAgImFkZGVkQnV0RmFpbGVkIjogIuS4rei9rOW3sua3u+WKoO+8jOS9
huaaguaXtui/nuS4jemAmuiQveWcsOacuu+8jOivt+afpeeci+a1i+ivlee7k+aenOOAgiIsCisg
ICAgICAgICJhZGRlZCI6ICLkuK3ovazlt7Lmt7vliqAiCisgICAgICB9CiAgICAgfSwKICAgICAi
aG9zdHMiOiB7CiAgICAgICAiYWRkSG9zdCI6ICLmt7vliqDkuLvmnLoiLApkaWZmIC0tZ2l0IGEv
aW50ZXJuYWwvd2ViL3RyYW5zbGF0aW9uL3poLVRXLmpzb24gYi9pbnRlcm5hbC93ZWIvdHJhbnNs
YXRpb24vemgtVFcuanNvbgppbmRleCBlNzdiMzdhLi44Y2I4NWQ1IDEwMDY0NAotLS0gYS9pbnRl
cm5hbC93ZWIvdHJhbnNsYXRpb24vemgtVFcuanNvbgorKysgYi9pbnRlcm5hbC93ZWIvdHJhbnNs
YXRpb24vemgtVFcuanNvbgpAQCAtMjkyLDcgKzI5MiwzOCBAQAogICAgICAgImltcG9ydEtlZXBI
b3N0U2V0dGluZ3MiOiAi5L+d55WZ5pys5qmf6Kit5a6aIiwKICAgICAgICJpbXBvcnRLZWVwSG9z
dFNldHRpbmdzRGVzYyI6ICLkv53nlZnmnKzpnaLmnb/nmoTnm6Pogb3kvY3lnYDjgIHpgKPmjqXl
n6DjgIHln7rnpI7ot6/lvpHjgIHmhpHorYnoiIfnr4Dpu57ouqvliIbvvIzogIzkuI3mmK/kvb/n
lKjkuIrlgrPmqpTmoYjkuK3nmoTlgLzjgIIiLAogICAgICAgImxvZ0xpbmVzIjogIuihjOaVuCIs
Ci0gICAgICAidGltZVJhbmdlIjogIuaZgumWk+evhOWcjSIKKyAgICAgICJ0aW1lUmFuZ2UiOiAi
5pmC6ZaT56+E5ZyNIiwKKyAgICAgICJsZWdhY3lJbXBvcnQiOiAi6IiK54mI5pys5Yyv5YWl77yI
Mi54IOmdouadv+eahCB4LXVpLmRi77yJIiwKKyAgICAgICJsZWdhY3lJbXBvcnREZXNjIjogIuS4
iuWCs+iIiueJiCAzeC11aSAvIHgtdWkg6Z2i5p2/55qEIHgtdWkuZGLvvJroh6rli5Xpgbfnp7vo
s4fmlpnvvIzkvb/nlKjoiIrpnaLmnb/nmoTln6DjgIHot6/lvpHlkozluLPomZ/lr4bnorzvvIzo
o5zpvYrnvLrlpLHnmoTmhpHorYnvvIjlkI3nqLHnlKjnr4Dpu57nmoQgU05J77yJ77yM5Lim5pS+
6KGM5omA5pyJ56+A6bue5Z+g44CC5a6M5oiQ5b6M6Ieq5YuV6Lez6L2J5Yiw6IiK6Z2i5p2/5L2N
5Z2A44CCIiwKKyAgICAgICJsZWdhY3lJbXBvcnREb25lIjogIuW3suWMr+WFpSB7aW5ib3VuZHN9
IOWAi+WFpeerme+8jOijnOm9iiB7Y2VydHN9IOW8teaGkeitie+8jOaUvuihjCB7cG9ydHN9IOWA
i+WfoOOAgumdouadv+mHjeWVn+S4re+8jOeojeW+jOi3s+i9ieWIsCB7dXJsfSDigKYiLAorICAg
ICAgImtpdERvbWFpbiI6IHsKKyAgICAgICAgInRpdGxlIjogIumdouadv+Wfn+WQjSAvIOitieab
uCIsCisgICAgICAgICJjdXJyZW50IjogIuW9k+WJjeWfn+WQjSIsCisgICAgICAgICJub25lIjog
Iuacquioree9riIsCisgICAgICAgICJjZXJ0IjogIuitieabuCIsCisgICAgICAgICJjZXJ0VHJ1
c3RlZCI6ICLmraPlvI/orYnmm7jvvIh7aXNzdWVyfe+8iSIsCisgICAgICAgICJjZXJ0U2VsZiI6
ICLoh6rnsL3orYnmm7giLAorICAgICAgICAiY2VydE1pc3NpbmciOiAi5rKS5pyJ6K2J5pu4IiwK
KyAgICAgICAgImV4cGlyZXMiOiAi5Yiw5pyfIHtkYXRlfSIsCisgICAgICAgICJzZXJ2ZXJJcCI6
ICLmnKzmqZ8gSVAiLAorICAgICAgICAidW5hdmFpbGFibGUiOiAi5rKS5pyJ5qqi5ris5YiwIHgt
dWkta2l0IOeahOWfn+WQjeacjeWLmeOAguiri+WcqOacjeWLmeWZqOS4iumBi+ihjOS4gOasoe+8
mngtdWkta2l0IGVuYWJsZS13ZWItZG9tYWluIiwKKyAgICAgICAgIm5ld0RvbWFpbiI6ICLmlrDl
n5/lkI0iLAorICAgICAgICAicGxhY2Vob2xkZXIiOiAi5L6L5aaCIHBhbmVsLmV4YW1wbGUuY29t
IiwKKyAgICAgICAgImNoZWNrIjogIuaqouafpeino+aekCIsCisgICAgICAgICJtYXRjaCI6ICJ7
ZG9tYWlufSDlt7Lop6PmnpDliLDmnKzmqZ8ge2lwfe+8jOWPr+S7peeUs+iri+itieabuOOAgiIs
CisgICAgICAgICJtaXNtYXRjaCI6ICJ7ZG9tYWlufSDop6PmnpDliLAge3Jlc29sdmVkfe+8jOS4
jeaYr+acrOapnyB7aXB944CC6KuL5YWI5Yiw5Z+f5ZCN5b6M5Y+w5re75YqgIEEg6KiY6YyE77ya
5Li75qmf6KiY6YyE5aGr5Z+f5ZCN5YmN57a077yM6KiY6YyE5YC85aGrIHtpcH3vvIznrYnlub7l
iIbpkJjlho3mqqLmn6XjgIIiLAorICAgICAgICAidW5yZXNvbHZlZCI6ICJ7ZG9tYWlufSDpgoTm
spLmnInop6PmnpDjgILoq4vlhYjliLDln5/lkI3lvozlj7Dmt7vliqAgQSDoqJjpjITvvIzoqJjp
jITlgLzloavmnKzmqZ8gSVAge2lwfe+8jOetieW5vuWIhumQmOWGjeaqouafpeOAgiIsCisgICAg
ICAgICJhcHBseSI6ICLnlLPoq4vorYnmm7jlubbliIfmj5siLAorICAgICAgICAiYXBwbHlIaW50
IjogIuS8mueUqCBMZXQncyBFbmNyeXB0IOeCuuaWsOWfn+WQjeeUs+iri+ato+W8j+itieabuO+8
iOiHquWLlee6jOacn++8ie+8jOmdouadv+maj+W+jOmHjeWVn+e0hCAxMCDnp5LjgILpnIDopoHp
m7LmnI3li5nllYblronlhajntYTmlL7ooYwgODAg56uv5Y+j44CCIiwKKyAgICAgICAgInF1ZXVl
ZCI6ICLlt7Lmj5DkuqTvvIznrYnlvoXmnI3li5nlmajomZXnkIbigKYiLAorICAgICAgICAicnVu
bmluZyI6ICLmraPlnKjngroge2RvbWFpbn0g55Sz6KuL6K2J5pu477yI57SEIDMwIOenkn4yIOWI
humQmO+8ieKApiIsCisgICAgICAgICJvayI6ICLlt7LliIfmj5vliLAge2RvbWFpbn3jgILmlrDn
moTnrqHnkIblnLDlnYDvvJoiLAorICAgICAgICAiZmFpbCI6ICLmspLmnInmiJDlip/vvJp7bXNn
fSIsCisgICAgICAgICJsb2ciOiAi6Kmz57Sw5pel6KqMIiwKKyAgICAgICAgIm9wZW4iOiAi5omT
6ZaL5paw5Zyw5Z2AIiwKKyAgICAgICAgIm5vdGUiOiAi5L2/55So6YCZ5by16K2J5pu455qE56+A
6bue5Lmf5pyD5LiA6LW35o+b5oiQ5paw6K2J5pu477yM5a6i5oi256uv6ZaL5LqG44CM5YWB6Kix
5LiN5a6J5YWo44CN55qE5LiN5Y+X5b2x6Z+/77yb5a6i5oi256uv6KOh5aGr55qE5Ly65pyN5Zmo
5Zyw5Z2A6ZyA6KaB5L2g6Ieq5bex5pS55oiQ5paw5Z+f5ZCN44CCIgorICAgICAgfSwKKyAgICAg
ICJraXREb21haW5CdG4iOiAi5Z+f5ZCN6K2J5pu4IgogICAgIH0sCiAgICAgImluYm91bmRzIjog
ewogICAgICAgInRvdGFsRG93blVwIjogIue4veS4iuWCsyAvIOS4i+i8iSIsCkBAIC03ODUsNyAr
ODE2LDI3IEBACiAgICAgICAgICJwZWVyTnVtYmVyQ29uZmlnIjogIlBlZXIge259IOioreWumiIK
ICAgICAgIH0sCiAgICAgICAic25pZmZpbmdEZXN0T3ZlcnJpZGUiOiAi55uu5qiZ6KaG5a+rIiwK
LSAgICAgICJhZHZhbmNlZFRpdGxlIjogIumAsumajuioreWumiIKKyAgICAgICJhZHZhbmNlZFRp
dGxlIjogIumAsumajuioreWumiIsCisgICAgICAidHBsIjogeworICAgICAgICAidGl0bGUiOiAi
5LiA6Y215Y2U6K2w5qih5p2/IiwKKyAgICAgICAgInRlbXBsYXRlIjogIuaooeadvyIsCisgICAg
ICAgICJhbGwiOiAi5YWo6YOo5Y2U6K2wIiwKKyAgICAgICAgInNlbGZTaWduZWQiOiAi6Ieq57C9
5oaR6K2JIiwKKyAgICAgICAgInVuc3VwcG9ydGVkIjogIuacrOmdouadv+S4jeaUr+aPtCIsCisg
ICAgICAgICJyZW1hcmsiOiAi5YKZ6Ki75YmN57a0IiwKKyAgICAgICAgInJhbmRvbVBvcnQiOiAi
6YeN5paw6Zqo5qmf56m66ZaS5Z+gIiwKKyAgICAgICAgInBvcnRVc2VkIjogIuWfoOW3suiiq+S9
lOeUqCIsCisgICAgICAgICJyZWFsaXR5VGFyZ2V0IjogIlJlYWxpdHkg55uu5qiZ57ay56uZIiwK
KyAgICAgICAgInNjYW4iOiAi5o6D5o+PIiwKKyAgICAgICAgInNjYW5CZXN0IjogIuacgOS9s+WP
r+eUqOebruaomSIsCisgICAgICAgICJzY2FuRmFpbGVkIjogIuaykuacieiHquWLleaJvuWIsOWP
r+eUqOeahCBSZWFsaXR5IOebruaome+8jOiri+aJi+WLleWhq+Wvq++8jOagvOW8jyDntrLln586
NDQz44CCIiwKKyAgICAgICAgImNlcnRTbmkiOiAi5oaR6K2J57ay5Z+f77yIU05J77yJIiwKKyAg
ICAgICAgImFueXRsc0hpbnQiOiAiQW55VExTIOaYryBzaW5nLWJveCDnmoTljZTorbDvvIzmnKzp
naLmnb/nmoTmoLjlv4PkuI3og73miorlroPnlbblhaXnq5nkvb/nlKjjgIIiLAorICAgICAgICAi
ZmlyZXdhbGwiOiAi5pyD6Ieq5YuV5ZyoIHVmdy9maXJld2FsbGQg5pS+6KGM5Z+g44CC6Zuy56uv
5pyN5YuZ5ZWG5a6J5YWo57WE6YKE6ZyA5omL5YuV5pS+6KGM77yaIiwKKyAgICAgICAgInNlbGZT
aWduZWRIaW50IjogIuiHquewveaGkeitie+8mlRyb2phbiAvIEh5c3RlcmlhMiDnmoTliIbkuqvp
gKPntZDluLbmnInmhpHorYnmjIfntIvvvIhwY3MgLyBwaW5TSEEyNTbvvInvvIzmlrDniYjlrqLm
iLbnq6/lj6/nm7TmjqXkvb/nlKjvvJtUVUlDIOmAo+e1kOacg+i3s+mBjuaGkeitiempl+itieOA
guiIiuWuouaItuerr+WPr+iDvemcgOimgeaJi+WLlemWi+WVn+OAjOi3s+mBjuaGkeitiempl+it
ieOAjeOAgiIsCisgICAgICAgICJjcmVhdGUiOiAi5LiA6Y215bu656uLIiwKKyAgICAgICAgImRv
bmUiOiAi5bey5bu656uLIHtjb3VudH0g5YCL5YWl56uZIgorICAgICAgfQogICAgIH0sCiAgICAg
ImNsaWVudHMiOiB7CiAgICAgICAidGFiQmFzaWNzIjogIuWfuuacrCIsCkBAIC0yMzcxLDcgKzI0
MjIsMzIgQEAKICAgICAgICJkZWZhdWx0T3V0Ym91bmREZXNjIjogIuacquespuWQiOS7u+S9lei3
r+eUseimj+WJh+eahOa1gemHj+i1sOatpOWHuuerme+8iOa4heWWruS4reeahOesrOS4gOWAi+WH
uuerme+8ieOAgiIsCiAgICAgICAicm91dGluZ1NjcmlwdCI6ICLot6/nlLHohbPmnKwiLAogICAg
ICAgInJvdXRpbmdTY3JpcHREZXNjIjogIuWumue+qeS6hiBIYW5kbGVSb3V0ZSDnmoQgLmx1YSDm
qpTmoYjot6/lvpHvvIzlj6/ngrrntZXlsI3ot6/lvpHmiJbnm7jlsI3mlrwgWHJheSBiaW4g6LOH
5paZ5aS+55qE6Lev5b6R44CC6Kit5a6a5b6M55Sx6IWz5pys6YG45pOH5omA5pyJ6Lev55Sx77yM
WHJheSDmnIPlv73nlaXlhajpg6jot6/nlLHopo/liYfvvIzljIXmi6zpnaLmnb/nmoQgYXBpIOim
j+WJh++8muiri+WwhyBhcGkg5YWl56uZ6Lev55Sx5YiwIGFwaSDlh7rnq5nvvIzlkKbliYfmtYHp
h4/ntbHoqIjoiIfnlKjmiLbnq6/orormm7TnmoTljbPmmYLlpZfnlKjpg73mnIPlgZzmraLjgILm
qpTmoYjkuI3lrZjlnKjmiJbnhKHmlYjmmYIgWHJheSDnhKHms5XllZ/li5XjgIIiLAotICAgICAg
InJvdXRpbmdTY3JpcHRBY3RpdmUiOiAi5bey5Zyo44CMe3NlY3Rpb25944CN5Lit6Kit5a6a6Lev
55Sx6IWz5pys77yM5Zug5q2kIFhyYXkg5pyD5b+955Wl6YCZ5Lqb6KaP5YmH44CCIgorICAgICAg
InJvdXRpbmdTY3JpcHRBY3RpdmUiOiAi5bey5Zyo44CMe3NlY3Rpb25944CN5Lit6Kit5a6a6Lev
55Sx6IWz5pys77yM5Zug5q2kIFhyYXkg5pyD5b+955Wl6YCZ5Lqb6KaP5YmH44CCIiwKKyAgICAg
ICJyZWxheSI6IHsKKyAgICAgICAgInRpdGxlIjogIuS4gOmNteS4rei9iSIsCisgICAgICAgICJh
ZGQiOiAi5paw5aKe5Lit6L2JIiwKKyAgICAgICAgImRlc2MiOiAi6LK85LiK6JC95Zyw5qmf55qE
5YiG5Lqr6YCj57WQ77yM6YG45pOH5pys5qmf5ZOq5Lqb5YWl56uZ6L2J55m86YGO5Y6744CC5pyD
6Ieq5YuV5bu656uL5Ye656uZ5ZKM6Lev55Sx6KaP5YmH77yM5YSy5a2Y5Lim6YeN5ZWfIFhyYXnj
gIIiLAorICAgICAgICAibGluayI6ICLokL3lnLDmqZ/pgKPntZAiLAorICAgICAgICAiYmFkTGlu
ayI6ICLnhKHms5XorZjliKXnmoTpgKPntZAiLAorICAgICAgICAiY2VydCI6ICLmhpHorYkiLAor
ICAgICAgICAiaW5zZWN1cmVIaW50IjogIumAmeWAi+mAo+e1kOimgeaxgui3s+mBjuaGkeitiemp
l+itie+8iGFsbG93SW5zZWN1cmXvvInvvIzmlrDniYggWHJheSDlt7LkuI3mlK/mj7TjgILlt7Lo
h6rli5XmqqLmn6XmhpHorYnvvJrmhpHorYnmnInmlYjlsLHmraPluLjpqZforYnvvIznhKHmlYjl
iYfmlLnnlKjmhpHorYnmjIfntIvlm7rlrprjgIIiLAorICAgICAgICAiaW5zZWN1cmVVZHBIaW50
IjogIumAmeWAiyBVRFAg6YCj57WQ6KaB5rGC6Lez6YGO5oaR6K2J6amX6K2J77yM5paw54mIIFhy
YXkg5bey5LiN5pSv5o+077yM6ICM5LiUIFVEUCDljZTorbDnhKHms5Xoh6rli5XoroDlj5bmhpHo
rYnjgILoq4vlnKjkuIvmlrnosrzkuIrokL3lnLDmqZ/mhpHorYnnmoQgU0hBMjU2IOaMh+e0i+OA
giIsCisgICAgICAgICJmZXRjaENlcnQiOiAi5qqi5p+l5oaR6K2JIiwKKyAgICAgICAgImNlcnRW
YWxpZCI6ICLmhpHorYnmnInmlYgiLAorICAgICAgICAiY2VydFBpbm5lZCI6ICLlt7Llm7rlrprm
jIfntIsiLAorICAgICAgICAiY2VydEV4cGlyZSI6ICLliLDmnJ8iLAorICAgICAgICAicGluUGxh
Y2Vob2xkZXIiOiAi5oaR6K2JIFNIQTI1NiDmjIfntIvvvIjnlZnnqbogPSDmraPluLjpqZforYnm
hpHorYnvvIkiLAorICAgICAgICAiZHVwVGFnIjogIuipsuaomeexpOW3suWtmOWcqCIsCisgICAg
ICAgICJpbmJvdW5kcyI6ICLkuK3ovYnlhaXnq5kiLAorICAgICAgICAiaW5ib3VuZHNIaW50Ijog
IumBuOaTh+imgei9ieeZvOWIsOiQveWcsOapn+eahOWFpeermSIsCisgICAgICAgICJyZXBsYWNl
SGludCI6ICLlsIflvp7ljp/kuK3ovYnmlLnotbDmlrDokL3lnLDvvJoiLAorICAgICAgICAidGVz
dCI6ICLmuKzoqaYiLAorICAgICAgICAidGVzdE5vdyI6ICLnq4vljbPmuKzoqaYiLAorICAgICAg
ICAiZmFpbCI6ICLlpLHmlZciLAorICAgICAgICAiY29uZmlnUmVqZWN0ZWQiOiAiWHJheSDkuI3m
jqXlj5fpgJnlgIvlh7rnq5noqK3lrprvvIzlt7LpmLvmraLlhLLlrZjvvIjlkKbliYfmnIPlsI7o
h7QgWHJheSDnhKHms5XllZ/li5XvvInjgILpjK/oqqTopovkuIvmlrnjgIIiLAorICAgICAgICAi
YWRkZWRCdXRGYWlsZWQiOiAi5Lit6L2J5bey5paw5aKe77yM5L2G5pqr5pmC6YCj5LiN6YCa6JC9
5Zyw5qmf77yM6KuL5p+l55yL5ris6Kmm57WQ5p6c44CCIiwKKyAgICAgICAgImFkZGVkIjogIuS4
rei9ieW3suaWsOWiniIKKyAgICAgIH0KICAgICB9LAogICAgICJob3N0cyI6IHsKICAgICAgICJh
ZGRIb3N0IjogIuaWsOWiniBIb3N0IiwKZGlmZiAtLWdpdCBhL21haW4uZ28gYi9tYWluLmdvCmlu
ZGV4IGEyZmJkY2UuLmM3MTg1MTEgMTAwNjQ0Ci0tLSBhL21haW4uZ28KKysrIGIvbWFpbi5nbwpA
QCAtMTM2LDcgKzEzNiw5IEBAIGZ1bmMgcnVuV2ViU2VydmVyKCkgewogCWdsb2JhbC5TZXRTdWJT
ZXJ2ZXIoc3ViU2VydmVyKQogCWVyciA9IHN1YlNlcnZlci5TdGFydCgpCiAJaWYgZXJyICE9IG5p
bCB7Ci0JCWxvZy5GYXRhbGYoIkVycm9yIHN0YXJ0aW5nIHN1YiBzZXJ2ZXI6ICV2IiwgZXJyKQor
CQkvLyBBIGJ1c3kgc3Vic2NyaXB0aW9uIHBvcnQgKGUuZy4gdGFrZW4gYnkgYW5vdGhlciBwYW5l
bCkgbXVzdCBub3QgdGFrZSB0aGUKKwkJLy8gd2hvbGUgcGFuZWwgZG93bjsgc3Vic2NyaXB0aW9u
cyBzdGF5IG9mZiB1bnRpbCB0aGUgcG9ydCBpcyBjaGFuZ2VkLgorCQlsb2cuUHJpbnRmKCJFcnJv
ciBzdGFydGluZyBzdWIgc2VydmVyIChwYW5lbCBrZWVwcyBydW5uaW5nKTogJXYiLCBlcnIpCiAJ
fQogCiAJc2lnQ2ggOj0gbWFrZShjaGFuIG9zLlNpZ25hbCwgOCkKQEAgLTE5OCw5ICsyMDAsMTAg
QEAgZnVuYyBydW5XZWJTZXJ2ZXIoKSB7CiAJCQlnbG9iYWwuU2V0U3ViU2VydmVyKHN1YlNlcnZl
cikKIAkJCWVyciA9IHN1YlNlcnZlci5TdGFydCgpCiAJCQlpZiBlcnIgIT0gbmlsIHsKLQkJCQls
b2cuRmF0YWxmKCJFcnJvciByZXN0YXJ0aW5nIHN1YiBzZXJ2ZXI6ICV2IiwgZXJyKQorCQkJCWxv
Zy5QcmludGYoIkVycm9yIHJlc3RhcnRpbmcgc3ViIHNlcnZlciAocGFuZWwga2VlcHMgcnVubmlu
Zyk6ICV2IiwgZXJyKQorCQkJfSBlbHNlIHsKKwkJCQlsb2cuUHJpbnRsbigiU3ViIHNlcnZlciBy
ZXN0YXJ0ZWQgc3VjY2Vzc2Z1bGx5LiIpCiAJCQl9Ci0JCQlsb2cuUHJpbnRsbigiU3ViIHNlcnZl
ciByZXN0YXJ0ZWQgc3VjY2Vzc2Z1bGx5LiIpCiAJCWNhc2Ugc3lzLlNJR1VTUjE6CiAJCQlsb2dn
ZXIuSW5mbygiUmVjZWl2ZWQgVVNSMSBzaWduYWwsIHJlc3RhcnRpbmcgeHJheS1jb3JlLi4uIikK
IAkJCWVyciA6PSBzZXJ2ZXIuUmVzdGFydFhyYXkoKQo=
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
  command -v systemctl >/dev/null || { red "本脚本需要 systemd"; exit 1; }
  [ -x "$XUI_DIR/x-ui" ] || { red "这台机器还没有装 x-ui，请用：x-ui-kit install"; exit 1; }
  detect_arch
  green "==> 1/3 准备新版程序"
  install_self
  obtain_binary
  green "==> 2/3 替换程序（数据库、端口、账号、节点都不动）"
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
  green "升级完成。管理地址：$(panel_scheme)://$(panel_host):${PANEL_PORT}/${PANEL_PATH}/"
  yellow "  * 浏览器按 Ctrl+F5 强制刷新，面板首页会多出「域名证书」按钮"
}

cmd_install() {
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

  green "==> 3/5 换上带新功能的程序"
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
  echo
  green "══════════════════════════════════════════════════════"
  green "  安装完成：3x-ui ${XUI_VER} + 一键中转 / 一键协议模板"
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
  *)
    sed -n '2,16p' "$0" | sed 's/^# \{0,1\}//'
    ;;
esac
