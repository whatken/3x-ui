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
KIT_VER="2026.12.11.2"
KIT_DIR="$DB_DIR/kit"
BIN_CACHE="/root/.x-ui-kit-bin"
KIT_REPO="whatken/3x-ui"
KIT_BRANCH="x-ui-kit"
KIT_RAW="https://raw.githubusercontent.com/$KIT_REPO/$KIT_BRANCH/x-ui-kit.sh"
KIT_BIN_URL="https://raw.githubusercontent.com/$KIT_REPO/$KIT_BRANCH/bin"
PREBUILT_SHA_AMD64="2ee3bdc905868b0525e36e976cd935906b10fb56639176dcf63fe5f629282093"
PREBUILT_SHA_ARM64="c97810391969d14ba2b134a2147c5347093f877890e3bd9d927cd23235ab2fae"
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
IC0tZ2l0IGEvZnJvbnRlbmQvc3JjL2xheW91dHMvQXBwU2lkZWJhci50c3ggYi9mcm9udGVuZC9z
cmMvbGF5b3V0cy9BcHBTaWRlYmFyLnRzeAppbmRleCBlODZjYzI2Li4xZDhhNWY1IDEwMDY0NAot
LS0gYS9mcm9udGVuZC9zcmMvbGF5b3V0cy9BcHBTaWRlYmFyLnRzeAorKysgYi9mcm9udGVuZC9z
cmMvbGF5b3V0cy9BcHBTaWRlYmFyLnRzeApAQCAtMTMsNyArMTMsNiBAQCBpbXBvcnQgewogICBE
YXRhYmFzZU91dGxpbmVkLAogICBEaXNjb3JkT3V0bGluZWQsCiAgIEdpdGh1Yk91dGxpbmVkLAot
ICBIZWFydE91dGxpbmVkLAogICBMb2dvdXRPdXRsaW5lZCwKICAgTWFpbE91dGxpbmVkLAogICBN
ZW51T3V0bGluZWQsCkBAIC0zNyw3ICszNiw2IEBAIGltcG9ydCB7IHVzZUNvbW1hbmRQYWxldHRl
IH0gZnJvbSAnQC9jb21wb25lbnRzL2NvbW1hbmQtcGFsZXR0ZS91c2VDb21tYW5kUGFsZXR0CiBp
bXBvcnQgeyBQQU5FTF9ST1VURVMgfSBmcm9tICdAL3JvdXRlcy9wYW5lbFJvdXRlcyc7CiBpbXBv
cnQgJy4vQXBwU2lkZWJhci5jc3MnOwogCi1jb25zdCBET05BVEVfVVJMID0gJ2h0dHBzOi8vZG9u
YXRlLnNhbmFlaS5kZXYvJzsKIC8vIFRoZSBwYWxldHRlIGxpc3RlbnMgZm9yIEN0cmwgYXMgd2Vs
bCBhcyBDbWQsIHNvIHRoZSBjaGlwIG11c3Qgbm90IHNob3cgYQogLy8gTWFjIGdseXBoIHRvIHRo
ZSBMaW51eCBhbmQgV2luZG93cyBvcGVyYXRvcnMgd2hvIGFyZSBtb3N0IG9mIHRoaXMgcGFuZWwn
cy4KIGNvbnN0IFNIT1JUQ1VUX01PRElGSUVSID0gL01hY3xpUGhvbmV8aVBhZHxpUG9kLy50ZXN0
KG5hdmlnYXRvci51c2VyQWdlbnQpID8gJ+KMmCcgOiAnQ3RybCc7CkBAIC01MCwyMCArNDgsNiBA
QCBjb25zdCBTSURFQkFSX1BJTk5FRF9LRVkgPSAnc2lkZWJhci1waW5uZWQnOwogCiBsZXQgaG92
ZXJlZEFjcm9zc1JlbW91bnRzID0gZmFsc2U7CiAKLWZ1bmN0aW9uIERvbmF0ZUJ1dHRvbih7IGFy
aWFMYWJlbCB9OiB7IGFyaWFMYWJlbDogc3RyaW5nIH0pIHsKLSAgcmV0dXJuICgKLSAgICA8YQot
ICAgICAgaHJlZj17RE9OQVRFX1VSTH0KLSAgICAgIHRhcmdldD0iX2JsYW5rIgotICAgICAgcmVs
PSJub29wZW5lciBub3JlZmVycmVyIgotICAgICAgY2xhc3NOYW1lPSJzaWRlYmFyLWRvbmF0ZSIK
LSAgICAgIGFyaWEtbGFiZWw9e2FyaWFMYWJlbH0KLSAgICAgIHRpdGxlPXthcmlhTGFiZWx9Ci0g
ICAgPgotICAgICAgPEhlYXJ0T3V0bGluZWQgYXJpYS1oaWRkZW4gLz4KLSAgICA8L2E+Ci0gICk7
Ci19CiAKIGZ1bmN0aW9uIERvY3NCdXR0b24oeyBhcmlhTGFiZWwgfTogeyBhcmlhTGFiZWw6IHN0
cmluZyB9KSB7CiAgIHJldHVybiAoCkBAIC0zODIsNyArMzY2LDYgQEAgZXhwb3J0IGRlZmF1bHQg
ZnVuY3Rpb24gQXBwU2lkZWJhcigpIHsKICAgICAgICAgICAgICAgICB7cGlubmVkID8gPFB1c2hw
aW5GaWxsZWQgYXJpYS1oaWRkZW4gLz4gOiA8UHVzaHBpbk91dGxpbmVkIGFyaWEtaGlkZGVuIC8+
fQogICAgICAgICAgICAgICA8L2J1dHRvbj4KICAgICAgICAgICAgICAgPERvY3NCdXR0b24gYXJp
YUxhYmVsPXt0KCdtZW51LmRvY3MnKSB8fCAnRG9jdW1lbnRhdGlvbid9IC8+Ci0gICAgICAgICAg
ICAgIDxEb25hdGVCdXR0b24gYXJpYUxhYmVsPXt0KCdtZW51LmRvbmF0ZScpIHx8ICdEb25hdGUn
fSAvPgogICAgICAgICAgICAgICA8VGhlbWVDeWNsZUJ1dHRvbgogICAgICAgICAgICAgICAgIGlk
PSJ0aGVtZS1jeWNsZSIKICAgICAgICAgICAgICAgICBpc0Rhcms9e2lzRGFya30KQEAgLTQ1OSw3
ICs0NDIsNiBAQCBleHBvcnQgZGVmYXVsdCBmdW5jdGlvbiBBcHBTaWRlYmFyKCkgewogICAgICAg
ICAgIDwvZGl2PgogICAgICAgICAgIDxkaXYgY2xhc3NOYW1lPSJkcmF3ZXItaGVhZGVyLWFjdGlv
bnMiPgogICAgICAgICAgICAgPERvY3NCdXR0b24gYXJpYUxhYmVsPXt0KCdtZW51LmRvY3MnKSB8
fCAnRG9jdW1lbnRhdGlvbid9IC8+Ci0gICAgICAgICAgICA8RG9uYXRlQnV0dG9uIGFyaWFMYWJl
bD17dCgnbWVudS5kb25hdGUnKSB8fCAnRG9uYXRlJ30gLz4KICAgICAgICAgICAgIDxUaGVtZUN5
Y2xlQnV0dG9uCiAgICAgICAgICAgICAgIGlkPSJ0aGVtZS1jeWNsZS1kcmF3ZXIiCiAgICAgICAg
ICAgICAgIGlzRGFyaz17aXNEYXJrfQpkaWZmIC0tZ2l0IGEvZnJvbnRlbmQvc3JjL2xpYi94cmF5
L2luYm91bmQtbGluay50cyBiL2Zyb250ZW5kL3NyYy9saWIveHJheS9pbmJvdW5kLWxpbmsudHMK
aW5kZXggZTUwZjRjZi4uMjE5MDg1YyAxMDA2NDQKLS0tIGEvZnJvbnRlbmQvc3JjL2xpYi94cmF5
L2luYm91bmQtbGluay50cworKysgYi9mcm9udGVuZC9zcmMvbGliL3hyYXkvaW5ib3VuZC1saW5r
LnRzCkBAIC05ODksNyArOTg5LDEwIEBAIGV4cG9ydCBmdW5jdGlvbiBnZW5UdWljTGluayhpbnB1
dDogR2VuVHVpY0xpbmtJbnB1dCk6IHN0cmluZyB7CiAgICAgKHNlcnZlci51ZHBfcmVsYXlfbW9k
ZSBhcyBzdHJpbmcpIHx8IChyYXdTZXR0aW5ncy51ZHBfcmVsYXlfbW9kZSBhcyBzdHJpbmcpIHx8
ICduYXRpdmUnOwogICB1cmwuc2VhcmNoUGFyYW1zLnNldCgndWRwX3JlbGF5X21vZGUnLCB1ZHBS
ZWxheSk7CiAKLSAgY29uc3QgYWxsb3dJbnNlY3VyZSA9IGV4dGVybmFsUHJveHk/LmFsbG93SW5z
ZWN1cmUgPyAnMScgOiAnMCc7CisgIC8vIFNlbGYtc2lnbmVkIGNlcnRzIGZyb20gdGhlIHByb3Rv
Y29sIHRlbXBsYXRlcyBjYW5ub3QgYmUgdmVyaWZpZWQsIGFuZCBUVUlDCisgIC8vIGxpbmtzIGhh
dmUgbm8gcGluIHBhcmFtZXRlciwgc28gdGhvc2UgbGlua3MgbXVzdCBza2lwIHZlcmlmaWNhdGlv
bi4KKyAgY29uc3Qgc2VsZlNpZ25lZCA9IFN0cmluZyhzZXJ2ZXIuY2VydGlmaWNhdGUgPz8gJycp
LmluY2x1ZGVzKCcvY2VydHMvc2VsZnNpZ25lZC0nKTsKKyAgY29uc3QgYWxsb3dJbnNlY3VyZSA9
IGV4dGVybmFsUHJveHk/LmFsbG93SW5zZWN1cmUgfHwgc2VsZlNpZ25lZCA/ICcxJyA6ICcwJzsK
ICAgdXJsLnNlYXJjaFBhcmFtcy5zZXQoJ2FsbG93X2luc2VjdXJlJywgYWxsb3dJbnNlY3VyZSk7
CiAKICAgaWYgKHJlbWFyaykgewpkaWZmIC0tZ2l0IGEvZnJvbnRlbmQvc3JjL3BhZ2VzL2luYm91
bmRzL0luYm91bmRUZW1wbGF0ZU1vZGFsLnRzeCBiL2Zyb250ZW5kL3NyYy9wYWdlcy9pbmJvdW5k
cy9JbmJvdW5kVGVtcGxhdGVNb2RhbC50c3gKbmV3IGZpbGUgbW9kZSAxMDA2NDQKaW5kZXggMDAw
MDAwMC4uZjZlYzhkMAotLS0gL2Rldi9udWxsCisrKyBiL2Zyb250ZW5kL3NyYy9wYWdlcy9pbmJv
dW5kcy9JbmJvdW5kVGVtcGxhdGVNb2RhbC50c3gKQEAgLTAsMCArMSw1MjMgQEAKK2ltcG9ydCB7
IHVzZUNhbGxiYWNrLCB1c2VFZmZlY3QsIHVzZVN0YXRlIH0gZnJvbSAncmVhY3QnOworaW1wb3J0
IHsgdXNlVHJhbnNsYXRpb24gfSBmcm9tICdyZWFjdC1pMThuZXh0JzsKK2ltcG9ydCB7CisgIEFs
ZXJ0LAorICBCdXR0b24sCisgIEZvcm0sCisgIElucHV0LAorICBJbnB1dE51bWJlciwKKyAgbWVz
c2FnZSwKKyAgTW9kYWwsCisgIFNlbGVjdCwKKyAgU3BhY2UsCisgIFRhZywKKyAgVG9vbHRpcCwK
KyAgVHlwb2dyYXBoeSwKK30gZnJvbSAnYW50ZCc7CitpbXBvcnQgeyBSYWRhckNoYXJ0T3V0bGlu
ZWQsIFN5bmNPdXRsaW5lZCB9IGZyb20gJ0BhbnQtZGVzaWduL2ljb25zJzsKKworaW1wb3J0IHsg
SHR0cFV0aWwsIFJhbmRvbVV0aWwgfSBmcm9tICdAL3V0aWxzJzsKK2ltcG9ydCB7CisgIGNyZWF0
ZURlZmF1bHRIeXN0ZXJpYUNsaWVudCwKKyAgY3JlYXRlRGVmYXVsdEh5c3RlcmlhSW5ib3VuZFNl
dHRpbmdzLAorICBjcmVhdGVEZWZhdWx0VHJvamFuQ2xpZW50LAorICBjcmVhdGVEZWZhdWx0VHJv
amFuSW5ib3VuZFNldHRpbmdzLAorICBjcmVhdGVEZWZhdWx0VHVpY0NsaWVudCwKKyAgY3JlYXRl
RGVmYXVsdFR1aWNJbmJvdW5kU2V0dGluZ3MsCisgIGNyZWF0ZURlZmF1bHRWbGVzc0NsaWVudCwK
KyAgY3JlYXRlRGVmYXVsdFZsZXNzSW5ib3VuZFNldHRpbmdzLAorfSBmcm9tICdAL2xpYi94cmF5
L2luYm91bmQtZGVmYXVsdHMnOworaW1wb3J0IHsKKyAgY3JlYXRlSHlzdGVyaWFUbHNTZXR0aW5n
c1dpdGhEZWZhdWx0Q2VydCwKKyAgY3JlYXRlVGxzU2V0dGluZ3NXaXRoRGVmYXVsdENlcnQsCit9
IGZyb20gJ0AvbGliL3hyYXkvaW5ib3VuZC10bHMtZGVmYXVsdHMnOworaW1wb3J0IHsgZm9ybVZh
bHVlc1RvV2lyZVBheWxvYWQsIHJhd0luYm91bmRUb0Zvcm1WYWx1ZXMgfSBmcm9tICdAL2xpYi94
cmF5L2luYm91bmQtZm9ybS1hZGFwdGVyJzsKK2ltcG9ydCB7IGNvbXBvc2VJbmJvdW5kVGFnIH0g
ZnJvbSAnQC9saWIveHJheS9pbmJvdW5kLXRhZyc7CitpbXBvcnQgeyBJbmJvdW5kRm9ybVNjaGVt
YSB9IGZyb20gJ0Avc2NoZW1hcy9mb3Jtcy9pbmJvdW5kLWZvcm0nOworaW1wb3J0IHsgU25pZmZp
bmdTY2hlbWEgfSBmcm9tICdAL3NjaGVtYXMvcHJpbWl0aXZlcy9zbmlmZmluZyc7CitpbXBvcnQg
eyBUY3BTdHJlYW1TZXR0aW5nc1NjaGVtYSB9IGZyb20gJ0Avc2NoZW1hcy9wcm90b2NvbHMvc3Ry
ZWFtL3RjcCc7CitpbXBvcnQgeyBIeXN0ZXJpYVN0cmVhbVNldHRpbmdzU2NoZW1hIH0gZnJvbSAn
QC9zY2hlbWFzL3Byb3RvY29scy9zdHJlYW0vaHlzdGVyaWEnOworaW1wb3J0IHsgUmVhbGl0eVN0
cmVhbVNldHRpbmdzU2NoZW1hIH0gZnJvbSAnQC9zY2hlbWFzL3Byb3RvY29scy9zZWN1cml0eS9y
ZWFsaXR5JzsKK2ltcG9ydCB0eXBlIHsgUmVhbGl0eVNjYW5SZXN1bHQgfSBmcm9tICdAL2dlbmVy
YXRlZC90eXBlcyc7CisKK3R5cGUgUmF3ID0gUmVjb3JkPHN0cmluZywgdW5rbm93bj47CisKK3R5
cGUgSXRlbUtleSA9ICd2bGVzc19yZWFsaXR5JyB8ICd0cm9qYW5fdGxzJyB8ICdoeXN0ZXJpYTIn
IHwgJ3R1aWMnOwordHlwZSBUZW1wbGF0ZUtleSA9ICdhbGwnIHwgSXRlbUtleSB8ICdhbnl0bHMn
OworCitpbnRlcmZhY2UgVGVtcGxhdGVJdGVtIHsKKyAga2V5OiBJdGVtS2V5OworICBsYWJlbDog
c3RyaW5nOworICByZW1hcms6IHN0cmluZzsKKyAgcHJvdG9jb2w6IHN0cmluZzsKKyAgcG9ydDog
bnVtYmVyOworfQorCitpbnRlcmZhY2UgU2VsZlNpZ25lZENlcnQgeworICBjZXJ0OiBzdHJpbmc7
CisgIGtleTogc3RyaW5nOworICBzaGEyNTY6IHN0cmluZzsKKyAgY2VydEZpbGU6IHN0cmluZzsK
KyAga2V5RmlsZTogc3RyaW5nOworfQorCitpbnRlcmZhY2UgSW5ib3VuZFRlbXBsYXRlTW9kYWxQ
cm9wcyB7CisgIG9wZW46IGJvb2xlYW47CisgIG9uQ2xvc2U6ICgpID0+IHZvaWQ7CisgIHVzZWRQ
b3J0czogbnVtYmVyW107CisgIG9uQ3JlYXRlZDogKCkgPT4gdm9pZDsKK30KKworY29uc3QgSVRF
TVM6IFJlY29yZDxJdGVtS2V5LCBPbWl0PFRlbXBsYXRlSXRlbSwgJ3BvcnQnPj4gPSB7CisgIHZs
ZXNzX3JlYWxpdHk6IHsKKyAgICBrZXk6ICd2bGVzc19yZWFsaXR5JywKKyAgICBsYWJlbDogJ1ZM
RVNTICsgUmVhbGl0eSAoVmlzaW9uKScsCisgICAgcmVtYXJrOiAnVkxFU1MtUmVhbGl0eScsCisg
ICAgcHJvdG9jb2w6ICd2bGVzcycsCisgIH0sCisgIHRyb2phbl90bHM6IHsga2V5OiAndHJvamFu
X3RscycsIGxhYmVsOiAnVHJvamFuJywgcmVtYXJrOiAnVHJvamFuLVRMUycsIHByb3RvY29sOiAn
dHJvamFuJyB9LAorICBoeXN0ZXJpYTI6IHsga2V5OiAnaHlzdGVyaWEyJywgbGFiZWw6ICdIeXN0
ZXJpYTInLCByZW1hcms6ICdIeXN0ZXJpYTInLCBwcm90b2NvbDogJ2h5c3RlcmlhJyB9LAorICB0
dWljOiB7IGtleTogJ3R1aWMnLCBsYWJlbDogJ1RVSUMgdjUnLCByZW1hcms6ICdUVUlDJywgcHJv
dG9jb2w6ICd0dWljJyB9LAorfTsKKworY29uc3QgQUxMX0tFWVM6IEl0ZW1LZXlbXSA9IFsndmxl
c3NfcmVhbGl0eScsICd0cm9qYW5fdGxzJywgJ2h5c3RlcmlhMicsICd0dWljJ107Citjb25zdCBT
RUxGX1NJR05FRDogSXRlbUtleVtdID0gWyd0cm9qYW5fdGxzJywgJ2h5c3RlcmlhMicsICd0dWlj
J107CisKK2Z1bmN0aW9uIHBlbUxpbmVzKHBlbTogc3RyaW5nKTogc3RyaW5nW10geworICByZXR1
cm4gcGVtLnNwbGl0KCdcbicpLmZpbHRlcigobGluZSkgPT4gbGluZS50cmltKCkgIT09ICcnKTsK
K30KKworLy8gSW5saW5lIGNlcnRpZmljYXRlLCB0aGUgc2FtZSBzaGFwZSB0aGUgVExTIGZvcm0g
cHJvZHVjZXMgd2l0aCAidXNlRmlsZSIgb2ZmLgorZnVuY3Rpb24gd2l0aElubGluZUNlcnQodGxz
OiBSYXcsIGNlcnQ6IFNlbGZTaWduZWRDZXJ0LCBzbmk6IHN0cmluZyk6IFJhdyB7CisgIGNvbnN0
IGNlcnRzID0gQXJyYXkuaXNBcnJheSh0bHMuY2VydGlmaWNhdGVzKSA/ICh0bHMuY2VydGlmaWNh
dGVzIGFzIFJhd1tdKSA6IFtdOworICBjb25zdCBiYXNlID0gY2VydHNbMF0gPz8ge307CisgIHRs
cy5jZXJ0aWZpY2F0ZXMgPSBbCisgICAgeworICAgICAgLi4uYmFzZSwKKyAgICAgIHVzZUZpbGU6
IGZhbHNlLAorICAgICAgY2VydGlmaWNhdGVGaWxlOiAnJywKKyAgICAgIGtleUZpbGU6ICcnLAor
ICAgICAgY2VydGlmaWNhdGU6IHBlbUxpbmVzKGNlcnQuY2VydCksCisgICAgICBrZXk6IHBlbUxp
bmVzKGNlcnQua2V5KSwKKyAgICB9LAorICBdOworICB0bHMuc2VydmVyTmFtZSA9IHNuaTsKKyAg
Y29uc3Qgc2V0dGluZ3MgPQorICAgIHRscy5zZXR0aW5ncyAmJiB0eXBlb2YgdGxzLnNldHRpbmdz
ID09PSAnb2JqZWN0JyAmJiAhQXJyYXkuaXNBcnJheSh0bHMuc2V0dGluZ3MpCisgICAgICA/IHsg
Li4uKHRscy5zZXR0aW5ncyBhcyBSYXcpIH0KKyAgICAgIDoge307CisgIC8vIENsaWVudHMgcGlu
IHRoZSBzZWxmLXNpZ25lZCBjZXJ0aWZpY2F0ZSAoc2hhcmUtbGluayAicGNzIikgaW5zdGVhZCBv
ZiBhbGxvd0luc2VjdXJlLgorICBzZXR0aW5ncy5waW5uZWRQZWVyQ2VydFNoYTI1NiA9IFtjZXJ0
LnNoYTI1Nl07CisgIHRscy5zZXR0aW5ncyA9IHNldHRpbmdzOworICByZXR1cm4gdGxzOworfQor
CitleHBvcnQgaW50ZXJmYWNlIFRlbXBsYXRlQ29udGV4dCB7CisgIHJlYWxpdHlUYXJnZXQ6IHN0
cmluZzsKKyAgcmVhbGl0eU5hbWVzOiBzdHJpbmdbXTsKKyAgc25pOiBzdHJpbmc7CisgIGtleXM/
OiB7IHByaXZhdGVLZXk6IHN0cmluZzsgcHVibGljS2V5OiBzdHJpbmcgfTsKKyAgY2VydD86IFNl
bGZTaWduZWRDZXJ0OworfQorCisvLyBCdWlsZHMgc2V0dGluZ3Mvc3RyZWFtU2V0dGluZ3MgZm9y
IG9uZSB0ZW1wbGF0ZSwgbWlycm9yaW5nIHdoYXQgdGhlIGluYm91bmQKKy8vIGZvcm0gc2V0cyB3
aGVuIHRoYXQgcHJvdG9jb2wgYW5kIHNlY3VyaXR5IGFyZSBwaWNrZWQgYnkgaGFuZC4KK2V4cG9y
dCBmdW5jdGlvbiBidWlsZFRlbXBsYXRlSW5ib3VuZChrZXk6IEl0ZW1LZXksIGN0eDogVGVtcGxh
dGVDb250ZXh0KTogUmF3IHsKKyAgY29uc3QgdGNwID0gVGNwU3RyZWFtU2V0dGluZ3NTY2hlbWEu
cGFyc2UoeyBoZWFkZXI6IHsgdHlwZTogJ25vbmUnIH0gfSk7CisgIGlmIChrZXkgPT09ICd2bGVz
c19yZWFsaXR5JykgeworICAgIGlmICghY3R4LmtleXMpIHRocm93IG5ldyBFcnJvcigneDI1NTE5
Jyk7CisgICAgY29uc3QgcmVhbGl0eSA9IFJlYWxpdHlTdHJlYW1TZXR0aW5nc1NjaGVtYS5wYXJz
ZSh7fSkgYXMgUmF3OworICAgIGNvbnN0IGhvc3QgPSBjdHgucmVhbGl0eVRhcmdldC5zcGxpdCgn
OicpWzBdID8/ICcnOworICAgIHJlYWxpdHkudGFyZ2V0ID0gY3R4LnJlYWxpdHlUYXJnZXQ7Cisg
ICAgcmVhbGl0eS5zZXJ2ZXJOYW1lcyA9IGN0eC5yZWFsaXR5TmFtZXMubGVuZ3RoID4gMCA/IGN0
eC5yZWFsaXR5TmFtZXMgOiBbaG9zdF07CisgICAgcmVhbGl0eS5zaG9ydElkcyA9IFJhbmRvbVV0
aWwucmFuZG9tU2hvcnRJZHMoKQorICAgICAgLnNwbGl0KCcsJykKKyAgICAgIC5tYXAoKHMpID0+
IHMudHJpbSgpKQorICAgICAgLmZpbHRlcihCb29sZWFuKTsKKyAgICByZWFsaXR5LnByaXZhdGVL
ZXkgPSBjdHgua2V5cy5wcml2YXRlS2V5OworICAgIGNvbnN0IGNsaWVudFNpZGUgPSB7IC4uLihy
ZWFsaXR5LnNldHRpbmdzIGFzIFJhdykgfTsKKyAgICBjbGllbnRTaWRlLnB1YmxpY0tleSA9IGN0
eC5rZXlzLnB1YmxpY0tleTsKKyAgICBjbGllbnRTaWRlLnNwaWRlclggPSBgLyR7UmFuZG9tVXRp
bC5yYW5kb21TZXEoMTUpfWA7CisgICAgcmVhbGl0eS5zZXR0aW5ncyA9IGNsaWVudFNpZGU7Cisg
ICAgcmV0dXJuIHsKKyAgICAgIHNldHRpbmdzOiB7CisgICAgICAgIC4uLmNyZWF0ZURlZmF1bHRW
bGVzc0luYm91bmRTZXR0aW5ncygpLAorICAgICAgICBjbGllbnRzOiBbY3JlYXRlRGVmYXVsdFZs
ZXNzQ2xpZW50KHsgZmxvdzogJ3h0bHMtcnByeC12aXNpb24nIH0pXSwKKyAgICAgIH0sCisgICAg
ICBzdHJlYW1TZXR0aW5nczogeyBuZXR3b3JrOiAndGNwJywgc2VjdXJpdHk6ICdyZWFsaXR5Jywg
dGNwU2V0dGluZ3M6IHRjcCwgcmVhbGl0eVNldHRpbmdzOiByZWFsaXR5IH0sCisgICAgfTsKKyAg
fQorICBjb25zdCBjZXJ0ID0gY3R4LmNlcnQ7CisgIGlmICghY2VydCkgdGhyb3cgbmV3IEVycm9y
KCdjZXJ0aWZpY2F0ZScpOworICBpZiAoa2V5ID09PSAndHJvamFuX3RscycpIHsKKyAgICByZXR1
cm4geworICAgICAgc2V0dGluZ3M6IHsgLi4uY3JlYXRlRGVmYXVsdFRyb2phbkluYm91bmRTZXR0
aW5ncygpLCBjbGllbnRzOiBbY3JlYXRlRGVmYXVsdFRyb2phbkNsaWVudCgpXSB9LAorICAgICAg
c3RyZWFtU2V0dGluZ3M6IHsKKyAgICAgICAgbmV0d29yazogJ3RjcCcsCisgICAgICAgIHNlY3Vy
aXR5OiAndGxzJywKKyAgICAgICAgdGNwU2V0dGluZ3M6IHRjcCwKKyAgICAgICAgdGxzU2V0dGlu
Z3M6IHdpdGhJbmxpbmVDZXJ0KGNyZWF0ZVRsc1NldHRpbmdzV2l0aERlZmF1bHRDZXJ0KCd0Y3An
KSwgY2VydCwgY3R4LnNuaSksCisgICAgICB9LAorICAgIH07CisgIH0KKyAgaWYgKGtleSA9PT0g
J2h5c3RlcmlhMicpIHsKKyAgICByZXR1cm4geworICAgICAgc2V0dGluZ3M6IHsKKyAgICAgICAg
Li4uY3JlYXRlRGVmYXVsdEh5c3RlcmlhSW5ib3VuZFNldHRpbmdzKCksCisgICAgICAgIGNsaWVu
dHM6IFtjcmVhdGVEZWZhdWx0SHlzdGVyaWFDbGllbnQoKV0sCisgICAgICB9LAorICAgICAgc3Ry
ZWFtU2V0dGluZ3M6IHsKKyAgICAgICAgbmV0d29yazogJ2h5c3RlcmlhJywKKyAgICAgICAgc2Vj
dXJpdHk6ICd0bHMnLAorICAgICAgICBoeXN0ZXJpYVNldHRpbmdzOiBIeXN0ZXJpYVN0cmVhbVNl
dHRpbmdzU2NoZW1hLnBhcnNlKHt9KSwKKyAgICAgICAgdGxzU2V0dGluZ3M6IHdpdGhJbmxpbmVD
ZXJ0KGNyZWF0ZUh5c3RlcmlhVGxzU2V0dGluZ3NXaXRoRGVmYXVsdENlcnQoKSwgY2VydCwgY3R4
LnNuaSksCisgICAgICAgIGZpbmFsbWFzazogeworICAgICAgICAgIHRjcDogW10sCisgICAgICAg
ICAgdWRwOiBbeyB0eXBlOiAnc2FsYW1hbmRlcicsIHNldHRpbmdzOiB7IHBhc3N3b3JkOiBSYW5k
b21VdGlsLnJhbmRvbUxvd2VyQW5kTnVtKDE2KSB9IH1dLAorICAgICAgICB9LAorICAgICAgfSwK
KyAgICB9OworICB9CisgIC8vIFRVSUMgcnVucyBvdXRzaWRlIFhyYXkgYW5kIHJlYWRzIGl0cyBj
ZXJ0aWZpY2F0ZSBmcm9tIGZpbGVzLgorICBjb25zdCB0dWljID0gY3JlYXRlRGVmYXVsdFR1aWNJ
bmJvdW5kU2V0dGluZ3MoKSBhcyB1bmtub3duIGFzIFJhdzsKKyAgdHVpYy5zZXJ2ZXIgPSB7Cisg
ICAgLi4uKHR1aWMuc2VydmVyIGFzIFJhdyksCisgICAgY2VydGlmaWNhdGU6IGNlcnQuY2VydEZp
bGUsCisgICAgcHJpdmF0ZV9rZXk6IGNlcnQua2V5RmlsZSwKKyAgICBzbmk6IGN0eC5zbmksCisg
IH07CisgIHR1aWMuY2xpZW50cyA9IFtjcmVhdGVEZWZhdWx0VHVpY0NsaWVudCgpXTsKKyAgcmV0
dXJuIHsKKyAgICBzZXR0aW5nczogdHVpYywKKyAgICBzdHJlYW1TZXR0aW5nczogeyBuZXR3b3Jr
OiAndGNwJywgc2VjdXJpdHk6ICdub25lJywgdGNwU2V0dGluZ3M6IHRjcCB9LAorICB9OworfQor
CisvLyBSdW5zIHRoZSBidWlsdCBpbmJvdW5kIHRocm91Z2ggdGhlIHNhbWUgc2NoZW1hIGFuZCB3
aXJlIGFkYXB0ZXIgYXMgdGhlIGZvcm0uCitleHBvcnQgZnVuY3Rpb24gdGVtcGxhdGVQYXlsb2Fk
KAorICBpdGVtOiBQaWNrPFRlbXBsYXRlSXRlbSwgJ3Byb3RvY29sJyB8ICdwb3J0Jz4sCisgIGJ1
aWx0OiBSYXcsCisgIHJlbWFyazogc3RyaW5nLAorKTogeyBwYXlsb2FkPzogUmV0dXJuVHlwZTx0
eXBlb2YgZm9ybVZhbHVlc1RvV2lyZVBheWxvYWQ+OyBlcnJvcj86IHN0cmluZzsgaXNzdWVzPzog
dW5rbm93biB9IHsKKyAgY29uc3Qgc2V0dGluZ3MgPSBidWlsdC5zZXR0aW5ncyBhcyBSYXc7Cisg
IGNvbnN0IHN0cmVhbVNldHRpbmdzID0gYnVpbHQuc3RyZWFtU2V0dGluZ3MgYXMgUmF3OworICBj
b25zdCB2YWx1ZXMgPSByYXdJbmJvdW5kVG9Gb3JtVmFsdWVzKHsKKyAgICBwcm90b2NvbDogaXRl
bS5wcm90b2NvbCwKKyAgICBzZXR0aW5ncywKKyAgICBzdHJlYW1TZXR0aW5ncywKKyAgICBzbmlm
ZmluZzogU25pZmZpbmdTY2hlbWEucGFyc2Uoe30pLAorICAgIHBvcnQ6IGl0ZW0ucG9ydCwKKyAg
ICBsaXN0ZW46ICcnLAorICAgIHRhZzogY29tcG9zZUluYm91bmRUYWcoeworICAgICAgcG9ydDog
aXRlbS5wb3J0LAorICAgICAgbm9kZUlkOiBudWxsLAorICAgICAgcHJvdG9jb2w6IGl0ZW0ucHJv
dG9jb2wsCisgICAgICBzdHJlYW1TZXR0aW5ncywKKyAgICAgIHNldHRpbmdzLAorICAgIH0pLAor
ICAgIHJlbWFyaywKKyAgICBlbmFibGU6IHRydWUsCisgICAgdHJhZmZpY1Jlc2V0OiAnbmV2ZXIn
LAorICAgIHNoYXJlQWRkclN0cmF0ZWd5OiAnbGlzdGVuJywKKyAgfSk7CisgIGNvbnN0IHBhcnNl
ZCA9IEluYm91bmRGb3JtU2NoZW1hLnNhZmVQYXJzZSh2YWx1ZXMpOworICBpZiAoIXBhcnNlZC5z
dWNjZXNzKSB7CisgICAgY29uc3QgaXNzdWUgPSBwYXJzZWQuZXJyb3IuaXNzdWVzWzBdOworICAg
IHJldHVybiB7CisgICAgICBlcnJvcjogYCR7aXNzdWU/LnBhdGguam9pbignLicpID8/ICcnfSAk
e2lzc3VlPy5tZXNzYWdlID8/ICcnfWAudHJpbSgpLAorICAgICAgaXNzdWVzOiBwYXJzZWQuZXJy
b3IuaXNzdWVzLAorICAgIH07CisgIH0KKyAgcmV0dXJuIHsgcGF5bG9hZDogZm9ybVZhbHVlc1Rv
V2lyZVBheWxvYWQocGFyc2VkLmRhdGEpIH07Cit9CisKK2V4cG9ydCBkZWZhdWx0IGZ1bmN0aW9u
IEluYm91bmRUZW1wbGF0ZU1vZGFsKHsKKyAgb3BlbiwKKyAgb25DbG9zZSwKKyAgdXNlZFBvcnRz
LAorICBvbkNyZWF0ZWQsCit9OiBJbmJvdW5kVGVtcGxhdGVNb2RhbFByb3BzKSB7CisgIGNvbnN0
IHsgdCB9ID0gdXNlVHJhbnNsYXRpb24oKTsKKyAgY29uc3QgW21lc3NhZ2VBcGksIGNvbnRleHRI
b2xkZXJdID0gbWVzc2FnZS51c2VNZXNzYWdlKCk7CisgIGNvbnN0IFt0ZW1wbGF0ZSwgc2V0VGVt
cGxhdGVdID0gdXNlU3RhdGU8VGVtcGxhdGVLZXk+KCdhbGwnKTsKKyAgY29uc3QgW3JlbWFya1By
ZWZpeCwgc2V0UmVtYXJrUHJlZml4XSA9IHVzZVN0YXRlKCcnKTsKKyAgY29uc3QgW2l0ZW1zLCBz
ZXRJdGVtc10gPSB1c2VTdGF0ZTxUZW1wbGF0ZUl0ZW1bXT4oW10pOworICBjb25zdCBbcG9ydExv
YWRpbmcsIHNldFBvcnRMb2FkaW5nXSA9IHVzZVN0YXRlKGZhbHNlKTsKKyAgY29uc3QgW3JlYWxp
dHlUYXJnZXQsIHNldFJlYWxpdHlUYXJnZXRdID0gdXNlU3RhdGUoJycpOworICBjb25zdCBbcmVh
bGl0eU5hbWVzLCBzZXRSZWFsaXR5TmFtZXNdID0gdXNlU3RhdGU8c3RyaW5nW10+KFtdKTsKKyAg
Y29uc3QgW3NjYW4sIHNldFNjYW5dID0gdXNlU3RhdGU8UmVhbGl0eVNjYW5SZXN1bHQgfCBudWxs
PihudWxsKTsKKyAgY29uc3QgW3NjYW5uaW5nLCBzZXRTY2FubmluZ10gPSB1c2VTdGF0ZShmYWxz
ZSk7CisgIGNvbnN0IFtzbmksIHNldFNuaV0gPSB1c2VTdGF0ZSgnd3d3LmJpbmcuY29tJyk7Cisg
IGNvbnN0IFtjcmVhdGluZywgc2V0Q3JlYXRpbmddID0gdXNlU3RhdGUoZmFsc2UpOworCisgIGNv
bnN0IHJhbmRvbVBvcnRzID0gdXNlQ2FsbGJhY2soCisgICAgYXN5bmMgKGxpc3Q6IFRlbXBsYXRl
SXRlbVtdKSA9PiB7CisgICAgICBzZXRQb3J0TG9hZGluZyh0cnVlKTsKKyAgICAgIGNvbnN0IG1z
ZyA9IGF3YWl0IEh0dHBVdGlsLnBvc3Q8bnVtYmVyW10+KAorICAgICAgICAnL3BhbmVsL2FwaS94
cmF5L3JlbGF5L2ZyZWVQb3J0cycsCisgICAgICAgIHsgY291bnQ6IGxpc3QubGVuZ3RoLCBleGNs
dWRlOiB1c2VkUG9ydHMuam9pbignLCcpIH0sCisgICAgICAgIHsgc2lsZW50OiB0cnVlIH0sCisg
ICAgICApOworICAgICAgc2V0UG9ydExvYWRpbmcoZmFsc2UpOworICAgICAgY29uc3QgcG9ydHMg
PSBtc2cuc3VjY2VzcyAmJiBBcnJheS5pc0FycmF5KG1zZy5vYmopID8gbXNnLm9iaiA6IFtdOwor
ICAgICAgc2V0SXRlbXMoCisgICAgICAgIGxpc3QubWFwKChpdGVtLCBpKSA9PiAoeworICAgICAg
ICAgIC4uLml0ZW0sCisgICAgICAgICAgcG9ydDogcG9ydHNbaV0gPz8gUmFuZG9tVXRpbC5yYW5k
b21JbnRlZ2VyKDIwMDAwLCA2MDAwMCksCisgICAgICAgIH0pKSwKKyAgICAgICk7CisgICAgfSwK
KyAgICBbdXNlZFBvcnRzXSwKKyAgKTsKKworICBjb25zdCBzY2FuUmVhbGl0eSA9IHVzZUNhbGxi
YWNrKGFzeW5jICgpID0+IHsKKyAgICBzZXRTY2FubmluZyh0cnVlKTsKKyAgICBjb25zdCBtc2cg
PSBhd2FpdCBIdHRwVXRpbC5wb3N0PFJlYWxpdHlTY2FuUmVzdWx0W10+KAorICAgICAgJy9wYW5l
bC9hcGkvc2VydmVyL3NjYW5SZWFsaXR5VGFyZ2V0cycsCisgICAgICB7fSwKKyAgICAgIHsgc2ls
ZW50OiB0cnVlIH0sCisgICAgKTsKKyAgICBzZXRTY2FubmluZyhmYWxzZSk7CisgICAgY29uc3Qg
cmVzdWx0cyA9IG1zZy5zdWNjZXNzICYmIEFycmF5LmlzQXJyYXkobXNnLm9iaikgPyBtc2cub2Jq
IDogW107CisgICAgY29uc3QgYmVzdCA9IHJlc3VsdHMuZmluZCgocikgPT4gci5mZWFzaWJsZSkg
Pz8gbnVsbDsKKyAgICBzZXRTY2FuKGJlc3QpOworICAgIGlmIChiZXN0KSB7CisgICAgICBzZXRS
ZWFsaXR5VGFyZ2V0KGJlc3QudGFyZ2V0KTsKKyAgICAgIGNvbnN0IG5hbWVzID0KKyAgICAgICAg
KGJlc3QuY2VydFZhbGlkIHx8IGJlc3QuY2VydENoYWluVmFsaWQpICYmIGJlc3Quc2VydmVyTmFt
ZXM/Lmxlbmd0aAorICAgICAgICAgID8gYmVzdC5zZXJ2ZXJOYW1lcworICAgICAgICAgIDogW2Jl
c3QuaG9zdF07CisgICAgICBzZXRSZWFsaXR5TmFtZXMobmFtZXMpOworICAgICAgc2V0U25pKG5h
bWVzWzBdID8/ICd3d3cuYmluZy5jb20nKTsKKyAgICB9IGVsc2UgeworICAgICAgbWVzc2FnZUFw
aS53YXJuaW5nKHQoJ3BhZ2VzLmluYm91bmRzLnRwbC5zY2FuRmFpbGVkJykpOworICAgIH0KKyAg
fSwgW21lc3NhZ2VBcGksIHRdKTsKKworICB1c2VFZmZlY3QoKCkgPT4geworICAgIGlmICghb3Bl
bikgcmV0dXJuOworICAgIHNldFRlbXBsYXRlKCdhbGwnKTsKKyAgICBzZXRSZW1hcmtQcmVmaXgo
JycpOworICAgIHNldFNjYW4obnVsbCk7CisgICAgc2V0UmVhbGl0eVRhcmdldCgnJyk7CisgICAg
c2V0UmVhbGl0eU5hbWVzKFtdKTsKKyAgICBzZXRTbmkoJ3d3dy5iaW5nLmNvbScpOworICAgIHZv
aWQgcmFuZG9tUG9ydHMoQUxMX0tFWVMubWFwKChrKSA9PiAoeyAuLi5JVEVNU1trXSwgcG9ydDog
MCB9KSkpOworICAgIHZvaWQgc2NhblJlYWxpdHkoKTsKKyAgICAvKiBlc2xpbnQtZGlzYWJsZS1u
ZXh0LWxpbmUgcmVhY3QtaG9va3MvZXhoYXVzdGl2ZS1kZXBzICovCisgIH0sIFtvcGVuXSk7CisK
KyAgY29uc3Qgb25UZW1wbGF0ZUNoYW5nZSA9IChuZXh0OiBUZW1wbGF0ZUtleSkgPT4geworICAg
IHNldFRlbXBsYXRlKG5leHQpOworICAgIGlmIChuZXh0ID09PSAnYW55dGxzJykgeworICAgICAg
c2V0SXRlbXMoW10pOworICAgICAgcmV0dXJuOworICAgIH0KKyAgICBjb25zdCBrZXlzID0gbmV4
dCA9PT0gJ2FsbCcgPyBBTExfS0VZUyA6IFtuZXh0XTsKKyAgICB2b2lkIHJhbmRvbVBvcnRzKGtl
eXMubWFwKChrKSA9PiAoeyAuLi5JVEVNU1trXSwgcG9ydDogMCB9KSkpOworICB9OworCisgIGNv
bnN0IGhhc1JlYWxpdHkgPSBpdGVtcy5zb21lKChpKSA9PiBpLmtleSA9PT0gJ3ZsZXNzX3JlYWxp
dHknKTsKKyAgY29uc3QgaGFzU2VsZlNpZ25lZCA9IGl0ZW1zLnNvbWUoKGkpID0+IFNFTEZfU0lH
TkVELmluY2x1ZGVzKGkua2V5KSk7CisgIGNvbnN0IHBvcnRDb25mbGljdCA9IChpdGVtOiBUZW1w
bGF0ZUl0ZW0pID0+CisgICAgdXNlZFBvcnRzLmluY2x1ZGVzKGl0ZW0ucG9ydCkgfHwgaXRlbXMu
ZmlsdGVyKChpKSA9PiBpLnBvcnQgPT09IGl0ZW0ucG9ydCkubGVuZ3RoID4gMTsKKyAgY29uc3Qg
cmVhbGl0eU9rID0gIWhhc1JlYWxpdHkgfHwgL15bXlxzOi9dKzpcZCskLy50ZXN0KHJlYWxpdHlU
YXJnZXQpOworICBjb25zdCBpc1ZhbGlkID0KKyAgICBpdGVtcy5sZW5ndGggPiAwICYmCisgICAg
aXRlbXMuZXZlcnkoKGkpID0+IGkucG9ydCA+IDAgJiYgaS5wb3J0IDw9IDY1NTM1ICYmICFwb3J0
Q29uZmxpY3QoaSkpICYmCisgICAgcmVhbGl0eU9rICYmCisgICAgKCFoYXNTZWxmU2lnbmVkIHx8
IHNuaS50cmltKCkgIT09ICcnKTsKKworICBjb25zdCBidWlsZEluYm91bmQgPSBhc3luYyAoaXRl
bTogVGVtcGxhdGVJdGVtKTogUHJvbWlzZTxSYXc+ID0+IHsKKyAgICBjb25zdCBjdHg6IFRlbXBs
YXRlQ29udGV4dCA9IHsgcmVhbGl0eVRhcmdldCwgcmVhbGl0eU5hbWVzLCBzbmk6IHNuaS50cmlt
KCkgfTsKKyAgICBpZiAoaXRlbS5rZXkgPT09ICd2bGVzc19yZWFsaXR5JykgeworICAgICAgY29u
c3Qga2V5cyA9IGF3YWl0IEh0dHBVdGlsLmdldDx7IHByaXZhdGVLZXk6IHN0cmluZzsgcHVibGlj
S2V5OiBzdHJpbmcgfT4oCisgICAgICAgICcvcGFuZWwvYXBpL3NlcnZlci9nZXROZXdYMjU1MTlD
ZXJ0JywKKyAgICAgICAgdW5kZWZpbmVkLAorICAgICAgICB7IHNpbGVudDogdHJ1ZSB9LAorICAg
ICAgKTsKKyAgICAgIGlmICgha2V5cy5zdWNjZXNzIHx8ICFrZXlzLm9iaikgdGhyb3cgbmV3IEVy
cm9yKCd4MjU1MTknKTsKKyAgICAgIGN0eC5rZXlzID0ga2V5cy5vYmo7CisgICAgfSBlbHNlIHsK
KyAgICAgIGNvbnN0IGNlcnRNc2cgPSBhd2FpdCBIdHRwVXRpbC5wb3N0PFNlbGZTaWduZWRDZXJ0
PigKKyAgICAgICAgJy9wYW5lbC9hcGkveHJheS9yZWxheS9zZWxmU2lnbmVkQ2VydCcsCisgICAg
ICAgIHsgc25pOiBjdHguc25pIH0sCisgICAgICAgIHsgc2lsZW50OiB0cnVlIH0sCisgICAgICAp
OworICAgICAgaWYgKCFjZXJ0TXNnLnN1Y2Nlc3MgfHwgIWNlcnRNc2cub2JqKSB0aHJvdyBuZXcg
RXJyb3IoY2VydE1zZy5tc2cgfHwgJ2NlcnRpZmljYXRlJyk7CisgICAgICBjdHguY2VydCA9IGNl
cnRNc2cub2JqOworICAgIH0KKyAgICByZXR1cm4gYnVpbGRUZW1wbGF0ZUluYm91bmQoaXRlbS5r
ZXksIGN0eCk7CisgIH07CisKKyAgY29uc3Qgb25DcmVhdGUgPSBhc3luYyAoKSA9PiB7CisgICAg
aWYgKCFpc1ZhbGlkKSByZXR1cm47CisgICAgc2V0Q3JlYXRpbmcodHJ1ZSk7CisgICAgbGV0IGNy
ZWF0ZWQgPSAwOworICAgIHRyeSB7CisgICAgICBmb3IgKGNvbnN0IGl0ZW0gb2YgaXRlbXMpIHsK
KyAgICAgICAgdHJ5IHsKKyAgICAgICAgICBjb25zdCBidWlsdCA9IGF3YWl0IGJ1aWxkSW5ib3Vu
ZChpdGVtKTsKKyAgICAgICAgICBjb25zdCByZW1hcmsgPSByZW1hcmtQcmVmaXgudHJpbSgpCisg
ICAgICAgICAgICA/IGAke3JlbWFya1ByZWZpeC50cmltKCl9LSR7aXRlbS5yZW1hcmt9YAorICAg
ICAgICAgICAgOiBpdGVtLnJlbWFyazsKKyAgICAgICAgICBjb25zdCByZXN1bHQgPSB0ZW1wbGF0
ZVBheWxvYWQoaXRlbSwgYnVpbHQsIHJlbWFyayk7CisgICAgICAgICAgaWYgKCFyZXN1bHQucGF5
bG9hZCkgeworICAgICAgICAgICAgY29uc29sZS5lcnJvcignW0luYm91bmRUZW1wbGF0ZU1vZGFs
XSB2YWxpZGF0aW9uIGZhaWxlZCcsIHJlc3VsdC5pc3N1ZXMpOworICAgICAgICAgICAgbWVzc2Fn
ZUFwaS5lcnJvcihgJHtpdGVtLmxhYmVsfTogJHtyZXN1bHQuZXJyb3J9YCk7CisgICAgICAgICAg
ICBjb250aW51ZTsKKyAgICAgICAgICB9CisgICAgICAgICAgY29uc3QgcGF5bG9hZCA9IHJlc3Vs
dC5wYXlsb2FkOworICAgICAgICAgIGNvbnN0IG1zZyA9IGF3YWl0IEh0dHBVdGlsLnBvc3QoJy9w
YW5lbC9hcGkvaW5ib3VuZHMvYWRkJywgcGF5bG9hZCwgeyBzaWxlbnRTdWNjZXNzOiB0cnVlIH0p
OworICAgICAgICAgIGlmIChtc2cuc3VjY2VzcykgY3JlYXRlZCsrOworICAgICAgICB9IGNhdGNo
IChlKSB7CisgICAgICAgICAgY29uc29sZS5lcnJvcignW0luYm91bmRUZW1wbGF0ZU1vZGFsXScs
IGUpOworICAgICAgICAgIG1lc3NhZ2VBcGkuZXJyb3IoYCR7aXRlbS5sYWJlbH06ICR7KGUgYXMg
RXJyb3IpLm1lc3NhZ2V9YCk7CisgICAgICAgIH0KKyAgICAgIH0KKyAgICB9IGZpbmFsbHkgewor
ICAgICAgc2V0Q3JlYXRpbmcoZmFsc2UpOworICAgIH0KKyAgICBpZiAoY3JlYXRlZCA+IDApIHsK
KyAgICAgIG1lc3NhZ2VBcGkuc3VjY2Vzcyh0KCdwYWdlcy5pbmJvdW5kcy50cGwuZG9uZScsIHsg
Y291bnQ6IGNyZWF0ZWQgfSkpOworICAgICAgb25DcmVhdGVkKCk7CisgICAgICBvbkNsb3NlKCk7
CisgICAgfQorICB9OworCisgIGNvbnN0IHRlbXBsYXRlT3B0aW9ucyA9IFsKKyAgICB7IHZhbHVl
OiAnYWxsJywgbGFiZWw6IGDimIUgJHt0KCdwYWdlcy5pbmJvdW5kcy50cGwuYWxsJyl9YCB9LAor
ICAgIHsgdmFsdWU6ICd2bGVzc19yZWFsaXR5JywgbGFiZWw6IElURU1TLnZsZXNzX3JlYWxpdHku
bGFiZWwgfSwKKyAgICB7IHZhbHVlOiAndHJvamFuX3RscycsIGxhYmVsOiBgVHJvamFuICgke3Qo
J3BhZ2VzLmluYm91bmRzLnRwbC5zZWxmU2lnbmVkJyl9KWAgfSwKKyAgICB7IHZhbHVlOiAnaHlz
dGVyaWEyJywgbGFiZWw6IGBIeXN0ZXJpYTIgKCR7dCgncGFnZXMuaW5ib3VuZHMudHBsLnNlbGZT
aWduZWQnKX0pYCB9LAorICAgIHsgdmFsdWU6ICd0dWljJywgbGFiZWw6IGBUVUlDICgke3QoJ3Bh
Z2VzLmluYm91bmRzLnRwbC5zZWxmU2lnbmVkJyl9KWAgfSwKKyAgICB7CisgICAgICB2YWx1ZTog
J2FueXRscycsCisgICAgICBsYWJlbDogYEFueVRMUyAoJHt0KCdwYWdlcy5pbmJvdW5kcy50cGwu
dW5zdXBwb3J0ZWQnKX0pYCwKKyAgICAgIGRpc2FibGVkOiB0cnVlLAorICAgIH0sCisgIF07CisK
KyAgcmV0dXJuICgKKyAgICA8TW9kYWwKKyAgICAgIG9wZW49e29wZW59CisgICAgICB0aXRsZT17
dCgncGFnZXMuaW5ib3VuZHMudHBsLnRpdGxlJyl9CisgICAgICBvbkNhbmNlbD17b25DbG9zZX0K
KyAgICAgIG9uT2s9eygpID0+IHZvaWQgb25DcmVhdGUoKX0KKyAgICAgIG9rVGV4dD17dCgncGFn
ZXMuaW5ib3VuZHMudHBsLmNyZWF0ZScpfQorICAgICAgY2FuY2VsVGV4dD17dCgnY2xvc2UnKX0K
KyAgICAgIG9rQnV0dG9uUHJvcHM9e3sgZGlzYWJsZWQ6ICFpc1ZhbGlkIHx8IHBvcnRMb2FkaW5n
IH19CisgICAgICBjb25maXJtTG9hZGluZz17Y3JlYXRpbmd9CisgICAgICBtYXNrQ2xvc2FibGU9
e2ZhbHNlfQorICAgICAgZGVzdHJveU9uSGlkZGVuCisgICAgPgorICAgICAge2NvbnRleHRIb2xk
ZXJ9CisgICAgICA8Rm9ybSBsYXlvdXQ9InZlcnRpY2FsIj4KKyAgICAgICAgPEZvcm0uSXRlbSBs
YWJlbD17dCgncGFnZXMuaW5ib3VuZHMudHBsLnRlbXBsYXRlJyl9PgorICAgICAgICAgIDxTZWxl
Y3QKKyAgICAgICAgICAgIHZhbHVlPXt0ZW1wbGF0ZX0KKyAgICAgICAgICAgIG9uQ2hhbmdlPXso
djogVGVtcGxhdGVLZXkpID0+IG9uVGVtcGxhdGVDaGFuZ2Uodil9CisgICAgICAgICAgICBvcHRp
b25zPXt0ZW1wbGF0ZU9wdGlvbnN9CisgICAgICAgICAgLz4KKyAgICAgICAgPC9Gb3JtLkl0ZW0+
CisgICAgICAgIDxGb3JtLkl0ZW0gbGFiZWw9e3QoJ3BhZ2VzLmluYm91bmRzLnRwbC5yZW1hcmsn
KX0+CisgICAgICAgICAgPElucHV0CisgICAgICAgICAgICB2YWx1ZT17cmVtYXJrUHJlZml4fQor
ICAgICAgICAgICAgcGxhY2Vob2xkZXI9IkhLIgorICAgICAgICAgICAgb25DaGFuZ2U9eyhlKSA9
PiBzZXRSZW1hcmtQcmVmaXgoZS50YXJnZXQudmFsdWUpfQorICAgICAgICAgIC8+CisgICAgICAg
IDwvRm9ybS5JdGVtPgorCisgICAgICAgIHtpdGVtcy5tYXAoKGl0ZW0sIGlkeCkgPT4gKAorICAg
ICAgICAgIDxGb3JtLkl0ZW0KKyAgICAgICAgICAgIGtleT17aXRlbS5rZXl9CisgICAgICAgICAg
ICBsYWJlbD17aXRlbS5sYWJlbH0KKyAgICAgICAgICAgIHZhbGlkYXRlU3RhdHVzPXtwb3J0Q29u
ZmxpY3QoaXRlbSkgPyAnZXJyb3InIDogdW5kZWZpbmVkfQorICAgICAgICAgICAgaGVscD17cG9y
dENvbmZsaWN0KGl0ZW0pID8gdCgncGFnZXMuaW5ib3VuZHMudHBsLnBvcnRVc2VkJykgOiB1bmRl
ZmluZWR9CisgICAgICAgICAgPgorICAgICAgICAgICAgPFNwYWNlPgorICAgICAgICAgICAgICA8
VHlwb2dyYXBoeS5UZXh0Pnt0KCdwYWdlcy5pbmJvdW5kcy5wb3J0Jyl9PC9UeXBvZ3JhcGh5LlRl
eHQ+CisgICAgICAgICAgICAgIDxJbnB1dE51bWJlcgorICAgICAgICAgICAgICAgIG1pbj17MX0K
KyAgICAgICAgICAgICAgICBtYXg9ezY1NTM1fQorICAgICAgICAgICAgICAgIHZhbHVlPXtpdGVt
LnBvcnR9CisgICAgICAgICAgICAgICAgb25DaGFuZ2U9eyh2KSA9PgorICAgICAgICAgICAgICAg
ICAgc2V0SXRlbXMoKHByZXYpID0+CisgICAgICAgICAgICAgICAgICAgIHByZXYubWFwKChwLCBp
KSA9PiAoaSA9PT0gaWR4ID8geyAuLi5wLCBwb3J0OiBOdW1iZXIodikgfHwgMCB9IDogcCkpLAor
ICAgICAgICAgICAgICAgICAgKQorICAgICAgICAgICAgICAgIH0KKyAgICAgICAgICAgICAgLz4K
KyAgICAgICAgICAgICAgPFRvb2x0aXAgdGl0bGU9e3QoJ3BhZ2VzLmluYm91bmRzLnRwbC5yYW5k
b21Qb3J0Jyl9PgorICAgICAgICAgICAgICAgIDxCdXR0b24KKyAgICAgICAgICAgICAgICAgIHNp
emU9InNtYWxsIgorICAgICAgICAgICAgICAgICAgaWNvbj17PFN5bmNPdXRsaW5lZCBhcmlhLWhp
ZGRlbiAvPn0KKyAgICAgICAgICAgICAgICAgIGxvYWRpbmc9e3BvcnRMb2FkaW5nfQorICAgICAg
ICAgICAgICAgICAgb25DbGljaz17KCkgPT4gdm9pZCByYW5kb21Qb3J0cyhpdGVtcyl9CisgICAg
ICAgICAgICAgICAgLz4KKyAgICAgICAgICAgICAgPC9Ub29sdGlwPgorICAgICAgICAgICAgPC9T
cGFjZT4KKyAgICAgICAgICA8L0Zvcm0uSXRlbT4KKyAgICAgICAgKSl9CisKKyAgICAgICAge2hh
c1JlYWxpdHkgJiYgKAorICAgICAgICAgIDxGb3JtLkl0ZW0gbGFiZWw9e3QoJ3BhZ2VzLmluYm91
bmRzLnRwbC5yZWFsaXR5VGFyZ2V0Jyl9PgorICAgICAgICAgICAgPFNwYWNlLkNvbXBhY3Qgc3R5
bGU9e3sgd2lkdGg6ICcxMDAlJyB9fT4KKyAgICAgICAgICAgICAgPElucHV0CisgICAgICAgICAg
ICAgICAgdmFsdWU9e3JlYWxpdHlUYXJnZXR9CisgICAgICAgICAgICAgICAgcGxhY2Vob2xkZXI9
Ind3dy5leGFtcGxlLmNvbTo0NDMiCisgICAgICAgICAgICAgICAgb25DaGFuZ2U9eyhlKSA9PiB7
CisgICAgICAgICAgICAgICAgICBzZXRSZWFsaXR5VGFyZ2V0KGUudGFyZ2V0LnZhbHVlLnRyaW0o
KSk7CisgICAgICAgICAgICAgICAgICBzZXRSZWFsaXR5TmFtZXMoW10pOworICAgICAgICAgICAg
ICAgICAgc2V0U2NhbihudWxsKTsKKyAgICAgICAgICAgICAgICB9fQorICAgICAgICAgICAgICAv
PgorICAgICAgICAgICAgICA8QnV0dG9uCisgICAgICAgICAgICAgICAgaWNvbj17PFJhZGFyQ2hh
cnRPdXRsaW5lZCBhcmlhLWhpZGRlbiAvPn0KKyAgICAgICAgICAgICAgICBsb2FkaW5nPXtzY2Fu
bmluZ30KKyAgICAgICAgICAgICAgICBvbkNsaWNrPXsoKSA9PiB2b2lkIHNjYW5SZWFsaXR5KCl9
CisgICAgICAgICAgICAgID4KKyAgICAgICAgICAgICAgICB7dCgncGFnZXMuaW5ib3VuZHMudHBs
LnNjYW4nKX0KKyAgICAgICAgICAgICAgPC9CdXR0b24+CisgICAgICAgICAgICA8L1NwYWNlLkNv
bXBhY3Q+CisgICAgICAgICAgICB7c2NhbiAmJiAoCisgICAgICAgICAgICAgIDxTcGFjZSBzaXpl
PXs0fSBzdHlsZT17eyBtYXJnaW5Ub3A6IDYgfX0gd3JhcD4KKyAgICAgICAgICAgICAgICA8VGFn
IGNvbG9yPSJncmVlbiI+e3QoJ3BhZ2VzLmluYm91bmRzLnRwbC5zY2FuQmVzdCcpfTwvVGFnPgor
ICAgICAgICAgICAgICAgIDxUeXBvZ3JhcGh5LlRleHQgdHlwZT0ic2Vjb25kYXJ5Ij4KKyAgICAg
ICAgICAgICAgICAgIHtzY2FuLmhvc3R9IMK3IHtzY2FuLmxhdGVuY3lNc30gbXMgwrcge3NjYW4u
dGxzVmVyc2lvbn0KKyAgICAgICAgICAgICAgICA8L1R5cG9ncmFwaHkuVGV4dD4KKyAgICAgICAg
ICAgICAgPC9TcGFjZT4KKyAgICAgICAgICAgICl9CisgICAgICAgICAgPC9Gb3JtLkl0ZW0+Cisg
ICAgICAgICl9CisKKyAgICAgICAge2hhc1NlbGZTaWduZWQgJiYgKAorICAgICAgICAgIDxGb3Jt
Lkl0ZW0gbGFiZWw9e3QoJ3BhZ2VzLmluYm91bmRzLnRwbC5jZXJ0U25pJyl9PgorICAgICAgICAg
ICAgPElucHV0IHZhbHVlPXtzbml9IG9uQ2hhbmdlPXsoZSkgPT4gc2V0U25pKGUudGFyZ2V0LnZh
bHVlLnRyaW0oKSl9IC8+CisgICAgICAgICAgPC9Gb3JtLkl0ZW0+CisgICAgICAgICl9CisKKyAg
ICAgICAge3RlbXBsYXRlID09PSAnYW55dGxzJyAmJiAoCisgICAgICAgICAgPEFsZXJ0IHR5cGU9
Indhcm5pbmciIHNob3dJY29uIHRpdGxlPXt0KCdwYWdlcy5pbmJvdW5kcy50cGwuYW55dGxzSGlu
dCcpfSAvPgorICAgICAgICApfQorICAgICAgICB7aXRlbXMubGVuZ3RoID4gMCAmJiB0ZW1wbGF0
ZSAhPT0gJ2FueXRscycgJiYgKAorICAgICAgICAgIDxBbGVydAorICAgICAgICAgICAgdHlwZT0i
aW5mbyIKKyAgICAgICAgICAgIHNob3dJY29uCisgICAgICAgICAgICB0aXRsZT17dCgncGFnZXMu
aW5ib3VuZHMudHBsLmZpcmV3YWxsJyl9CisgICAgICAgICAgICBkZXNjcmlwdGlvbj17aXRlbXMK
KyAgICAgICAgICAgICAgLm1hcCgoaSkgPT4gYCR7aS5wb3J0fS8ke2kua2V5ID09PSAnaHlzdGVy
aWEyJyB8fCBpLmtleSA9PT0gJ3R1aWMnID8gJ3VkcCcgOiAndGNwJ31gKQorICAgICAgICAgICAg
ICAuam9pbignLCAnKX0KKyAgICAgICAgICAvPgorICAgICAgICApfQorICAgICAgICB7aGFzU2Vs
ZlNpZ25lZCAmJiB0ZW1wbGF0ZSAhPT0gJ2FueXRscycgJiYgKAorICAgICAgICAgIDxBbGVydAor
ICAgICAgICAgICAgdHlwZT0id2FybmluZyIKKyAgICAgICAgICAgIHNob3dJY29uCisgICAgICAg
ICAgICBzdHlsZT17eyBtYXJnaW5Ub3A6IDggfX0KKyAgICAgICAgICAgIHRpdGxlPXt0KCdwYWdl
cy5pbmJvdW5kcy50cGwuc2VsZlNpZ25lZEhpbnQnKX0KKyAgICAgICAgICAvPgorICAgICAgICAp
fQorICAgICAgPC9Gb3JtPgorICAgIDwvTW9kYWw+CisgICk7Cit9CmRpZmYgLS1naXQgYS9mcm9u
dGVuZC9zcmMvcGFnZXMvaW5ib3VuZHMvSW5ib3VuZHNQYWdlLnRzeCBiL2Zyb250ZW5kL3NyYy9w
YWdlcy9pbmJvdW5kcy9JbmJvdW5kc1BhZ2UudHN4CmluZGV4IGZmMWQ1NDYuLjczZjViMWQgMTAw
NjQ0Ci0tLSBhL2Zyb250ZW5kL3NyYy9wYWdlcy9pbmJvdW5kcy9JbmJvdW5kc1BhZ2UudHN4Cisr
KyBiL2Zyb250ZW5kL3NyYy9wYWdlcy9pbmJvdW5kcy9JbmJvdW5kc1BhZ2UudHN4CkBAIC00OCw2
ICs0OCw3IEBAIGNvbnN0IFByb21wdE1vZGFsID0gbGF6eSgoKSA9PiBpbXBvcnQoJ0AvY29tcG9u
ZW50cy9mZWVkYmFjay9Qcm9tcHRNb2RhbCcpKTsKIGltcG9ydCB7IHVzZUluYm91bmRzIH0gZnJv
bSAnLi91c2VJbmJvdW5kcyc7CiBpbXBvcnQgeyBJbmJvdW5kTGlzdCB9IGZyb20gJy4vbGlzdCc7
CiBpbXBvcnQgeyBMYXp5TW91bnQgfSBmcm9tICdAL2NvbXBvbmVudHMvdXRpbGl0eSc7CitpbXBv
cnQgSW5ib3VuZFRlbXBsYXRlTW9kYWwgZnJvbSAnLi9JbmJvdW5kVGVtcGxhdGVNb2RhbCc7CiBj
b25zdCBJbmJvdW5kRm9ybU1vZGFsID0gbGF6eSgoKSA9PiBpbXBvcnQoJy4vZm9ybS9JbmJvdW5k
Rm9ybU1vZGFsJykpOwogY29uc3QgQ2xvbmVJbmJvdW5kTW9kYWwgPSBsYXp5KCgpID0+IGltcG9y
dCgnLi9DbG9uZUluYm91bmRNb2RhbCcpKTsKIGNvbnN0IEluYm91bmRJbmZvTW9kYWwgPSBsYXp5
KCgpID0+IGltcG9ydCgnLi9pbmZvL0luYm91bmRJbmZvTW9kYWwnKSk7CkBAIC00NTcsNiArNDU4
LDEzIEBAIGV4cG9ydCBkZWZhdWx0IGZ1bmN0aW9uIEluYm91bmRzUGFnZSgpIHsKICAgICB9KTsK
ICAgfSwgW29wZW5Qcm9tcHQsIHJlZnJlc2gsIHRdKTsKIAorICBjb25zdCBbdGVtcGxhdGVPcGVu
LCBzZXRUZW1wbGF0ZU9wZW5dID0gdXNlU3RhdGUoZmFsc2UpOworICBjb25zdCBvbk9wZW5UZW1w
bGF0ZSA9IHVzZUNhbGxiYWNrKCgpID0+IHNldFRlbXBsYXRlT3Blbih0cnVlKSwgW10pOworICBj
b25zdCB0ZW1wbGF0ZVVzZWRQb3J0cyA9IHVzZU1lbW8oCisgICAgKCkgPT4gKGRiSW5ib3VuZHMg
fHwgW10pLm1hcCgoaWIpID0+IE51bWJlcihpYi5wb3J0KSkuZmlsdGVyKChwKSA9PiBwID4gMCks
CisgICAgW2RiSW5ib3VuZHNdLAorICApOworCiAgIGNvbnN0IG9uQWRkSW5ib3VuZCA9IHVzZUNh
bGxiYWNrKCgpID0+IHsKICAgICBzZXRGb3JtTW9kZSgnYWRkJyk7CiAgICAgc2V0Rm9ybURiSW5i
b3VuZChudWxsKTsKQEAgLTc5Nyw2ICs4MDUsNyBAQCBleHBvcnQgZGVmYXVsdCBmdW5jdGlvbiBJ
bmJvdW5kc1BhZ2UoKSB7CiAgICAgICAgICAgICAgICAgICAgICAgaGFzQWN0aXZlTm9kZT17c2hv
d05vZGVJbmZvfQogICAgICAgICAgICAgICAgICAgICAgIGhvc3RzPXtob3N0c30KICAgICAgICAg
ICAgICAgICAgICAgICBvbkFkZEluYm91bmQ9e29uQWRkSW5ib3VuZH0KKyAgICAgICAgICAgICAg
ICAgICAgICBvbk9wZW5UZW1wbGF0ZT17b25PcGVuVGVtcGxhdGV9CiAgICAgICAgICAgICAgICAg
ICAgICAgb25HZW5lcmFsQWN0aW9uPXtvbkdlbmVyYWxBY3Rpb259CiAgICAgICAgICAgICAgICAg
ICAgICAgb25Sb3dBY3Rpb249eyh7IGtleSwgZGJJbmJvdW5kIH0pID0+CiAgICAgICAgICAgICAg
ICAgICAgICAgICBvblJvd0FjdGlvbih7IGtleSwgZGJJbmJvdW5kOiBkYkluYm91bmQgYXMgdW5r
bm93biBhcyBEQkluYm91bmQgfSkKQEAgLTgxMCw2ICs4MTksMTQgQEAgZXhwb3J0IGRlZmF1bHQg
ZnVuY3Rpb24gSW5ib3VuZHNQYWdlKCkgewogICAgICAgICAgIDwvTGF5b3V0LkNvbnRlbnQ+CiAg
ICAgICAgIDwvTGF5b3V0PgogCisgICAgICAgIDxMYXp5TW91bnQgd2hlbj17dGVtcGxhdGVPcGVu
fT4KKyAgICAgICAgICA8SW5ib3VuZFRlbXBsYXRlTW9kYWwKKyAgICAgICAgICAgIG9wZW49e3Rl
bXBsYXRlT3Blbn0KKyAgICAgICAgICAgIG9uQ2xvc2U9eygpID0+IHNldFRlbXBsYXRlT3Blbihm
YWxzZSl9CisgICAgICAgICAgICB1c2VkUG9ydHM9e3RlbXBsYXRlVXNlZFBvcnRzfQorICAgICAg
ICAgICAgb25DcmVhdGVkPXtyZWZyZXNofQorICAgICAgICAgIC8+CisgICAgICAgIDwvTGF6eU1v
dW50PgogICAgICAgICA8TGF6eU1vdW50IHdoZW49e2Zvcm1PcGVufT4KICAgICAgICAgICA8SW5i
b3VuZEZvcm1Nb2RhbAogICAgICAgICAgICAgb3Blbj17Zm9ybU9wZW59CmRpZmYgLS1naXQgYS9m
cm9udGVuZC9zcmMvcGFnZXMvaW5ib3VuZHMvbGlzdC9JbmJvdW5kTGlzdC50c3ggYi9mcm9udGVu
ZC9zcmMvcGFnZXMvaW5ib3VuZHMvbGlzdC9JbmJvdW5kTGlzdC50c3gKaW5kZXggYmFkOTE0NC4u
YjlmZWFjMCAxMDA2NDQKLS0tIGEvZnJvbnRlbmQvc3JjL3BhZ2VzL2luYm91bmRzL2xpc3QvSW5i
b3VuZExpc3QudHN4CisrKyBiL2Zyb250ZW5kL3NyYy9wYWdlcy9pbmJvdW5kcy9saXN0L0luYm91
bmRMaXN0LnRzeApAQCAtMjUsNiArMjUsNyBAQCBpbXBvcnQgewogICBJbmZvQ2lyY2xlT3V0bGlu
ZWQsCiAgIERlbGV0ZU91dGxpbmVkLAogICBTZWFyY2hPdXRsaW5lZCwKKyAgVGh1bmRlcmJvbHRP
dXRsaW5lZCwKIH0gZnJvbSAnQGFudC1kZXNpZ24vaWNvbnMnOwogCiBpbXBvcnQgeyBIdHRwVXRp
bCB9IGZyb20gJ0AvdXRpbHMnOwpAQCAtNjEsNiArNjIsNyBAQCBleHBvcnQgZGVmYXVsdCBmdW5j
dGlvbiBJbmJvdW5kTGlzdCh7CiAgIGhhc0FjdGl2ZU5vZGUsCiAgIGhvc3RzLAogICBvbkFkZElu
Ym91bmQsCisgIG9uT3BlblRlbXBsYXRlLAogICBvbkdlbmVyYWxBY3Rpb24sCiAgIG9uUm93QWN0
aW9uLAogICBvbkJ1bGtEZWxldGUsCkBAIC0yMzAsNiArMjMyLDE2IEBAIGV4cG9ydCBkZWZhdWx0
IGZ1bmN0aW9uIEluYm91bmRMaXN0KHsKICAgICAgICAgICA+CiAgICAgICAgICAgICB7IWlzTW9i
aWxlICYmIHQoJ3BhZ2VzLmluYm91bmRzLmFkZEluYm91bmQnKX0KICAgICAgICAgICA8L0J1dHRv
bj4KKyAgICAgICAgICB7b25PcGVuVGVtcGxhdGUgJiYgKAorICAgICAgICAgICAgPEJ1dHRvbgor
ICAgICAgICAgICAgICB0eXBlPSJwcmltYXJ5IgorICAgICAgICAgICAgICBvbkNsaWNrPXtvbk9w
ZW5UZW1wbGF0ZX0KKyAgICAgICAgICAgICAgaWNvbj17PFRodW5kZXJib2x0T3V0bGluZWQgYXJp
YS1oaWRkZW4gLz59CisgICAgICAgICAgICAgIGFyaWEtbGFiZWw9e3QoJ3BhZ2VzLmluYm91bmRz
LnRwbC50aXRsZScpfQorICAgICAgICAgICAgPgorICAgICAgICAgICAgICB7IWlzTW9iaWxlICYm
IHQoJ3BhZ2VzLmluYm91bmRzLnRwbC50aXRsZScpfQorICAgICAgICAgICAgPC9CdXR0b24+Cisg
ICAgICAgICAgKX0KICAgICAgICAgICA8RHJvcGRvd24gdHJpZ2dlcj17WydjbGljayddfSBtZW51
PXtnZW5lcmFsQWN0aW9uc01lbnV9PgogICAgICAgICAgICAgPEJ1dHRvbgogICAgICAgICAgICAg
ICB0eXBlPSJwcmltYXJ5IgpkaWZmIC0tZ2l0IGEvZnJvbnRlbmQvc3JjL3BhZ2VzL2luYm91bmRz
L2xpc3QvdHlwZXMudHMgYi9mcm9udGVuZC9zcmMvcGFnZXMvaW5ib3VuZHMvbGlzdC90eXBlcy50
cwppbmRleCBhYjc2ZTMzLi5iMThjY2Y1IDEwMDY0NAotLS0gYS9mcm9udGVuZC9zcmMvcGFnZXMv
aW5ib3VuZHMvbGlzdC90eXBlcy50cworKysgYi9mcm9udGVuZC9zcmMvcGFnZXMvaW5ib3VuZHMv
bGlzdC90eXBlcy50cwpAQCAtODAsNiArODAsNyBAQCBleHBvcnQgaW50ZXJmYWNlIEluYm91bmRM
aXN0UHJvcHMgewogICBoYXNBY3RpdmVOb2RlOiBib29sZWFuOwogICBob3N0czogSG9zdFJlY29y
ZFtdOwogICBvbkFkZEluYm91bmQ6ICgpID0+IHZvaWQ7CisgIG9uT3BlblRlbXBsYXRlPzogKCkg
PT4gdm9pZDsKICAgb25HZW5lcmFsQWN0aW9uOiAoa2V5OiBHZW5lcmFsQWN0aW9uKSA9PiB2b2lk
OwogICBvblJvd0FjdGlvbjogKGFjdGlvbjogeyBrZXk6IFJvd0FjdGlvbjsgZGJJbmJvdW5kOiBE
QkluYm91bmRSZWNvcmQgfSkgPT4gdm9pZDsKICAgb25CdWxrRGVsZXRlOiAoaWRzOiBudW1iZXJb
XSkgPT4gUHJvbWlzZTxib29sZWFuPjsKZGlmZiAtLWdpdCBhL2Zyb250ZW5kL3NyYy9wYWdlcy9p
bmRleC9CYWNrdXBNb2RhbC50c3ggYi9mcm9udGVuZC9zcmMvcGFnZXMvaW5kZXgvQmFja3VwTW9k
YWwudHN4CmluZGV4IDQ3M2QzMDUuLjNmNmJhYTQgMTAwNjQ0Ci0tLSBhL2Zyb250ZW5kL3NyYy9w
YWdlcy9pbmRleC9CYWNrdXBNb2RhbC50c3gKKysrIGIvZnJvbnRlbmQvc3JjL3BhZ2VzL2luZGV4
L0JhY2t1cE1vZGFsLnRzeApAQCAtMSw3ICsxLDcgQEAKIGltcG9ydCB7IHVzZVN0YXRlIH0gZnJv
bSAncmVhY3QnOwogaW1wb3J0IHsgdXNlVHJhbnNsYXRpb24gfSBmcm9tICdyZWFjdC1pMThuZXh0
JzsKIGltcG9ydCB7IEJ1dHRvbiwgQ2hlY2tib3gsIE1vZGFsIH0gZnJvbSAnYW50ZCc7Ci1pbXBv
cnQgeyBEb3dubG9hZE91dGxpbmVkLCBVcGxvYWRPdXRsaW5lZCB9IGZyb20gJ0BhbnQtZGVzaWdu
L2ljb25zJzsKK2ltcG9ydCB7IERvd25sb2FkT3V0bGluZWQsIEhpc3RvcnlPdXRsaW5lZCwgVXBs
b2FkT3V0bGluZWQgfSBmcm9tICdAYW50LWRlc2lnbi9pY29ucyc7CiAKIGltcG9ydCB7IEh0dHBV
dGlsLCBQcm9taXNlVXRpbCB9IGZyb20gJ0AvdXRpbHMnOwogaW1wb3J0ICcuL0JhY2t1cE1vZGFs
LmNzcyc7CkBAIC0xMSw2ICsxMSwxNSBAQCBpbnRlcmZhY2UgQnVzeUV2ZW50IHsKICAgdGlwPzog
c3RyaW5nOwogfQogCitpbnRlcmZhY2UgTGVnYWN5SW1wb3J0UmVwb3J0IHsKKyAgaW5ib3VuZHM6
IG51bWJlcjsKKyAgY2VydHNDcmVhdGVkOiBzdHJpbmdbXTsKKyAgcG9ydHNPcGVuZWQ6IHN0cmlu
Z1tdOworICBwYW5lbFBvcnQ6IG51bWJlcjsKKyAgcGFuZWxQYXRoOiBzdHJpbmc7CisgIHBhbmVs
VGxzOiBib29sZWFuOworfQorCiBpbnRlcmZhY2UgQmFja3VwTW9kYWxQcm9wcyB7CiAgIG9wZW46
IGJvb2xlYW47CiAgIGJhc2VQYXRoOiBzdHJpbmc7CkBAIC02Nyw2ICs3Niw1MyBAQCBleHBvcnQg
ZGVmYXVsdCBmdW5jdGlvbiBCYWNrdXBNb2RhbCh7CiAgICAgZmlsZUlucHV0LmNsaWNrKCk7CiAg
IH0KIAorICAvLyBPbmUtc3RlcCBpbXBvcnQgb2YgYW4gb2xkZXIgcGFuZWwncyB4LXVpLmRiOiB0
YWtlcyB0aGUgb2xkIHBhbmVsIGFkZHJlc3MgYW5kCisgIC8vIGxvZ2lucywgcmVwbGFjZXMgbWlz
c2luZyBjZXJ0aWZpY2F0ZSBmaWxlcyBhbmQgb3BlbnMgdGhlIHBvcnRzLCB0aGVuIGZvbGxvd3Mg
dGhlIHBhbmVsLgorICBmdW5jdGlvbiBpbXBvcnRMZWdhY3lEYigpIHsKKyAgICBjb25zdCBmaWxl
SW5wdXQgPSBkb2N1bWVudC5jcmVhdGVFbGVtZW50KCdpbnB1dCcpOworICAgIGZpbGVJbnB1dC50
eXBlID0gJ2ZpbGUnOworICAgIGZpbGVJbnB1dC5hY2NlcHQgPSAnLmRiJzsKKyAgICBmaWxlSW5w
dXQuYWRkRXZlbnRMaXN0ZW5lcignY2hhbmdlJywgYXN5bmMgKGUpID0+IHsKKyAgICAgIGNvbnN0
IGRiRmlsZSA9IChlLnRhcmdldCBhcyBIVE1MSW5wdXRFbGVtZW50KS5maWxlcz8uWzBdOworICAg
ICAgaWYgKCFkYkZpbGUpIHJldHVybjsKKworICAgICAgY29uc3QgZm9ybURhdGEgPSBuZXcgRm9y
bURhdGEoKTsKKyAgICAgIGZvcm1EYXRhLmFwcGVuZCgnZGInLCBkYkZpbGUpOworICAgICAgZm9y
bURhdGEuYXBwZW5kKCdrZWVwSG9zdFNldHRpbmdzJywgJ2ZhbHNlJyk7CisKKyAgICAgIG9uQ2xv
c2UoKTsKKyAgICAgIG9uQnVzeSh7IGJ1c3k6IHRydWUsIHRpcDogYCR7dCgncGFnZXMuaW5kZXgu
bGVnYWN5SW1wb3J0Jyl94oCmYCB9KTsKKworICAgICAgY29uc3QgdXBsb2FkID0gYXdhaXQgSHR0
cFV0aWwucG9zdDxMZWdhY3lJbXBvcnRSZXBvcnQ+KAorICAgICAgICAnL3BhbmVsL2FwaS9zZXJ2
ZXIvaW1wb3J0TGVnYWN5REInLAorICAgICAgICBmb3JtRGF0YSwKKyAgICAgICAgeyBoZWFkZXJz
OiB7ICdDb250ZW50LVR5cGUnOiAnbXVsdGlwYXJ0L2Zvcm0tZGF0YScgfSB9LAorICAgICAgKTsK
KyAgICAgIGlmICghdXBsb2FkPy5zdWNjZXNzKSB7CisgICAgICAgIG9uQnVzeSh7IGJ1c3k6IGZh
bHNlIH0pOworICAgICAgICByZXR1cm47CisgICAgICB9CisgICAgICBjb25zdCByID0gdXBsb2Fk
Lm9iajsKKyAgICAgIGNvbnN0IHBvcnQgPSByPy5wYW5lbFBvcnQgfHwgTnVtYmVyKHdpbmRvdy5s
b2NhdGlvbi5wb3J0KSB8fCAwOworICAgICAgY29uc3QgcGF0aCA9IHI/LnBhbmVsUGF0aCB8fCAn
Lyc7CisgICAgICBjb25zdCBzY2hlbWUgPSByPy5wYW5lbFRscyA/ICdodHRwcycgOiAnaHR0cCc7
CisgICAgICBjb25zdCB0YXJnZXQgPSBgJHtzY2hlbWV9Oi8vJHt3aW5kb3cubG9jYXRpb24uaG9z
dG5hbWV9JHtwb3J0ID8gYDoke3BvcnR9YCA6ICcnfSR7cGF0aH1gOworICAgICAgb25CdXN5KHsK
KyAgICAgICAgYnVzeTogdHJ1ZSwKKyAgICAgICAgdGlwOiB0KCdwYWdlcy5pbmRleC5sZWdhY3lJ
bXBvcnREb25lJywgeworICAgICAgICAgIGluYm91bmRzOiByPy5pbmJvdW5kcyA/PyAwLAorICAg
ICAgICAgIGNlcnRzOiByPy5jZXJ0c0NyZWF0ZWQ/Lmxlbmd0aCA/PyAwLAorICAgICAgICAgIHBv
cnRzOiByPy5wb3J0c09wZW5lZD8ubGVuZ3RoID8/IDAsCisgICAgICAgICAgdXJsOiB0YXJnZXQs
CisgICAgICAgIH0pLAorICAgICAgfSk7CisgICAgICAvLyBUaGUgcGFuZWwgcmVzdGFydHMgb24g
dGhlIGltcG9ydGVkIHBvcnQvcGF0aDsgZ2l2ZSBpdCB0aW1lLCB0aGVuIGZvbGxvdyBpdC4KKyAg
ICAgIGF3YWl0IFByb21pc2VVdGlsLnNsZWVwKDkwMDApOworICAgICAgd2luZG93LmxvY2F0aW9u
LmhyZWYgPSB0YXJnZXQ7CisgICAgfSk7CisgICAgZmlsZUlucHV0LmNsaWNrKCk7CisgIH0KKwog
ICByZXR1cm4gKAogICAgIDxNb2RhbCBvcGVuPXtvcGVufSB0aXRsZT17dCgncGFnZXMuaW5kZXgu
YmFja3VwVGl0bGUnKX0gZm9vdGVyPXtudWxsfSBvbkNhbmNlbD17b25DbG9zZX0+CiAgICAgICB7
aXNQb3N0Z3JlcyAmJiAoCkBAIC0xMjQsNiArMTgwLDIxIEBAIGV4cG9ydCBkZWZhdWx0IGZ1bmN0
aW9uIEJhY2t1cE1vZGFsKHsKICAgICAgICAgICAvPgogICAgICAgICA8L2Rpdj4KIAorICAgICAg
ICB7IWlzUG9zdGdyZXMgJiYgKAorICAgICAgICAgIDxkaXYgY2xhc3NOYW1lPSJiYWNrdXAtaXRl
bSI+CisgICAgICAgICAgICA8ZGl2IGNsYXNzTmFtZT0iYmFja3VwLW1ldGEiPgorICAgICAgICAg
ICAgICA8ZGl2IGNsYXNzTmFtZT0iYmFja3VwLXRpdGxlIj57dCgncGFnZXMuaW5kZXgubGVnYWN5
SW1wb3J0Jyl9PC9kaXY+CisgICAgICAgICAgICAgIDxkaXYgY2xhc3NOYW1lPSJiYWNrdXAtZGVz
Y3JpcHRpb24iPnt0KCdwYWdlcy5pbmRleC5sZWdhY3lJbXBvcnREZXNjJyl9PC9kaXY+CisgICAg
ICAgICAgICA8L2Rpdj4KKyAgICAgICAgICAgIDxCdXR0b24KKyAgICAgICAgICAgICAgdHlwZT0i
cHJpbWFyeSIKKyAgICAgICAgICAgICAgYXJpYS1sYWJlbD17dCgncGFnZXMuaW5kZXgubGVnYWN5
SW1wb3J0Jyl9CisgICAgICAgICAgICAgIG9uQ2xpY2s9e2ltcG9ydExlZ2FjeURifQorICAgICAg
ICAgICAgICBpY29uPXs8SGlzdG9yeU91dGxpbmVkIGFyaWEtaGlkZGVuIC8+fQorICAgICAgICAg
ICAgLz4KKyAgICAgICAgICA8L2Rpdj4KKyAgICAgICAgKX0KKwogICAgICAgICA8ZGl2IGNsYXNz
TmFtZT0iYmFja3VwLWl0ZW0iPgogICAgICAgICAgIDxkaXYgY2xhc3NOYW1lPSJiYWNrdXAtbWV0
YSI+CiAgICAgICAgICAgICA8Q2hlY2tib3gKZGlmZiAtLWdpdCBhL2Zyb250ZW5kL3NyYy9wYWdl
cy9pbmRleC9Eb21haW5Nb2RhbC50c3ggYi9mcm9udGVuZC9zcmMvcGFnZXMvaW5kZXgvRG9tYWlu
TW9kYWwudHN4Cm5ldyBmaWxlIG1vZGUgMTAwNjQ0CmluZGV4IDAwMDAwMDAuLjY2MzY2NDMKLS0t
IC9kZXYvbnVsbAorKysgYi9mcm9udGVuZC9zcmMvcGFnZXMvaW5kZXgvRG9tYWluTW9kYWwudHN4
CkBAIC0wLDAgKzEsMzUzIEBACitpbXBvcnQgeyB1c2VDYWxsYmFjaywgdXNlRWZmZWN0LCB1c2VS
ZWYsIHVzZVN0YXRlIH0gZnJvbSAicmVhY3QiOworaW1wb3J0IHsgdXNlVHJhbnNsYXRpb24gfSBm
cm9tICJyZWFjdC1pMThuZXh0IjsKK2ltcG9ydCB7CisgIEFsZXJ0LAorICBCdXR0b24sCisgIERl
c2NyaXB0aW9ucywKKyAgSW5wdXQsCisgIE1vZGFsLAorICBTcGFjZSwKKyAgU3BpbiwKKyAgVGFn
LAorICBUeXBvZ3JhcGh5LAorfSBmcm9tICJhbnRkIjsKK2ltcG9ydCB7CisgIEdsb2JhbE91dGxp
bmVkLAorICBTYWZldHlDZXJ0aWZpY2F0ZU91dGxpbmVkLAorICBTZWFyY2hPdXRsaW5lZCwKK30g
ZnJvbSAiQGFudC1kZXNpZ24vaWNvbnMiOworCitpbXBvcnQgeyBIdHRwVXRpbCB9IGZyb20gIkAv
dXRpbHMiOworCitpbnRlcmZhY2UgS2l0Sm9iIHsKKyAgc3RhdGU6ICIiIHwgInF1ZXVlZCIgfCAi
cnVubmluZyIgfCAib2siIHwgImZhaWwiOworICBkb21haW46IHN0cmluZzsKKyAgbWVzc2FnZTog
c3RyaW5nOworICBsb2c6IHN0cmluZzsKKyAgdGltZTogbnVtYmVyOworfQorCitpbnRlcmZhY2Ug
S2l0RG9tYWluSW5mbyB7CisgIGF2YWlsYWJsZTogYm9vbGVhbjsKKyAgZG9tYWluOiBzdHJpbmc7
CisgIGNlcnRTdWJqZWN0OiBzdHJpbmc7CisgIGNlcnRJc3N1ZXI6IHN0cmluZzsKKyAgY2VydE5h
bWVzOiBzdHJpbmdbXSB8IG51bGw7CisgIGNlcnROb3RBZnRlcjogbnVtYmVyOworICB0cnVzdGVk
OiBib29sZWFuOworICBzZXJ2ZXJJcDogc3RyaW5nOworICBqb2I6IEtpdEpvYjsKK30KKworaW50
ZXJmYWNlIEtpdERvbWFpbkNoZWNrIHsKKyAgZG9tYWluOiBzdHJpbmc7CisgIHJlc29sdmVkOiBz
dHJpbmdbXTsKKyAgc2VydmVySXA6IHN0cmluZzsKKyAgbWF0Y2g6IGJvb2xlYW47Cit9CisKK2lu
dGVyZmFjZSBEb21haW5Nb2RhbFByb3BzIHsKKyAgb3BlbjogYm9vbGVhbjsKKyAgb25DbG9zZTog
KCkgPT4gdm9pZDsKK30KKworLy8gVGhlIFVSTCB0aGUgcGFuZWwgd2lsbCBhbnN3ZXIgb24gb25j
ZSBpdCBzZXJ2ZXMgdGhlIGdpdmVuIGRvbWFpbi4KK2V4cG9ydCBmdW5jdGlvbiBwYW5lbFVybEZv
cihkb21haW46IHN0cmluZyk6IHN0cmluZyB7CisgIGNvbnN0IHBvcnQgPSB3aW5kb3cubG9jYXRp
b24ucG9ydCA/IGA6JHt3aW5kb3cubG9jYXRpb24ucG9ydH1gIDogIiI7CisgIGNvbnN0IGJhc2Ug
PSB3aW5kb3cuWF9VSV9CQVNFX1BBVEggfHwgIi8iOworICByZXR1cm4gYGh0dHBzOi8vJHtkb21h
aW59JHtwb3J0fSR7YmFzZS5zdGFydHNXaXRoKCIvIikgPyBiYXNlIDogYC8ke2Jhc2V9YH1gOwor
fQorCitleHBvcnQgZGVmYXVsdCBmdW5jdGlvbiBEb21haW5Nb2RhbCh7IG9wZW4sIG9uQ2xvc2Ug
fTogRG9tYWluTW9kYWxQcm9wcykgeworICBjb25zdCB7IHQgfSA9IHVzZVRyYW5zbGF0aW9uKCk7
CisgIGNvbnN0IFtpbmZvLCBzZXRJbmZvXSA9IHVzZVN0YXRlPEtpdERvbWFpbkluZm8gfCBudWxs
PihudWxsKTsKKyAgY29uc3QgW2RvbWFpbiwgc2V0RG9tYWluXSA9IHVzZVN0YXRlKCIiKTsKKyAg
Y29uc3QgW2NoZWNrLCBzZXRDaGVja10gPSB1c2VTdGF0ZTxLaXREb21haW5DaGVjayB8IG51bGw+
KG51bGwpOworICBjb25zdCBbY2hlY2tpbmcsIHNldENoZWNraW5nXSA9IHVzZVN0YXRlKGZhbHNl
KTsKKyAgY29uc3QgW3N1Ym1pdHRpbmcsIHNldFN1Ym1pdHRpbmddID0gdXNlU3RhdGUoZmFsc2Up
OworICBjb25zdCBbd2F0Y2hpbmcsIHNldFdhdGNoaW5nXSA9IHVzZVN0YXRlKGZhbHNlKTsKKyAg
Y29uc3QgdGltZXIgPSB1c2VSZWY8bnVtYmVyIHwgdW5kZWZpbmVkPih1bmRlZmluZWQpOworCisg
IGNvbnN0IGxvYWQgPSB1c2VDYWxsYmFjayhhc3luYyAoKSA9PiB7CisgICAgLy8gVGhlIHBhbmVs
IHJlc3RhcnRzIGF0IHRoZSBlbmQgb2YgYSBjaGFuZ2UsIHNvIGZhaWxlZCBwb2xscyBhcmUgZXhw
ZWN0ZWQuCisgICAgY29uc3QgbXNnID0gYXdhaXQgSHR0cFV0aWwuZ2V0PEtpdERvbWFpbkluZm8+
KAorICAgICAgIi9wYW5lbC9hcGkvc2VydmVyL2tpdERvbWFpbiIsCisgICAgICB1bmRlZmluZWQs
CisgICAgICB7CisgICAgICAgIHNpbGVudDogdHJ1ZSwKKyAgICAgIH0sCisgICAgKTsKKyAgICBp
ZiAobXNnPy5zdWNjZXNzICYmIG1zZy5vYmopIHsKKyAgICAgIHNldEluZm8obXNnLm9iaik7Cisg
ICAgICByZXR1cm4gbXNnLm9iajsKKyAgICB9CisgICAgcmV0dXJuIG51bGw7CisgIH0sIFtdKTsK
KworICB1c2VFZmZlY3QoKCkgPT4geworICAgIGlmICghb3BlbikgcmV0dXJuOworICAgIHZvaWQg
bG9hZCgpOworICB9LCBbb3BlbiwgbG9hZF0pOworCisgIC8vIFBvbGwgd2hpbGUgYSBjaGFuZ2Ug
aXMgcXVldWVkIG9yIHJ1bm5pbmcuCisgIHVzZUVmZmVjdCgoKSA9PiB7CisgICAgY29uc3Qgc3Rh
dGUgPSBpbmZvPy5qb2I/LnN0YXRlOworICAgIGNvbnN0IGJ1c3kgPSBzdGF0ZSA9PT0gInF1ZXVl
ZCIgfHwgc3RhdGUgPT09ICJydW5uaW5nIjsKKyAgICBpZiAoIW9wZW4gfHwgIShidXN5IHx8IHdh
dGNoaW5nKSkgcmV0dXJuOworICAgIHRpbWVyLmN1cnJlbnQgPSB3aW5kb3cuc2V0VGltZW91dChh
c3luYyAoKSA9PiB7CisgICAgICBjb25zdCBuZXh0ID0gYXdhaXQgbG9hZCgpOworICAgICAgY29u
c3QgcyA9IG5leHQ/LmpvYj8uc3RhdGU7CisgICAgICBpZiAocyA9PT0gIm9rIiB8fCBzID09PSAi
ZmFpbCIpIHNldFdhdGNoaW5nKGZhbHNlKTsKKyAgICAgIGVsc2UgaWYgKCFuZXh0KSBzZXRJbmZv
KChjdXIpID0+IChjdXIgPyB7IC4uLmN1ciB9IDogY3VyKSk7IC8vIHJldHJ5IHdoaWxlIHRoZSBw
YW5lbCByZXN0YXJ0cworICAgIH0sIDMwMDApOworICAgIHJldHVybiAoKSA9PiB3aW5kb3cuY2xl
YXJUaW1lb3V0KHRpbWVyLmN1cnJlbnQpOworICB9LCBbb3BlbiwgaW5mbywgd2F0Y2hpbmcsIGxv
YWRdKTsKKworICBhc3luYyBmdW5jdGlvbiBydW5DaGVjaygpIHsKKyAgICBpZiAoIWRvbWFpbi50
cmltKCkpIHJldHVybjsKKyAgICBzZXRDaGVja2luZyh0cnVlKTsKKyAgICBjb25zdCBtc2cgPSBh
d2FpdCBIdHRwVXRpbC5wb3N0PEtpdERvbWFpbkNoZWNrPigKKyAgICAgICIvcGFuZWwvYXBpL3Nl
cnZlci9raXREb21haW5DaGVjayIsCisgICAgICB7CisgICAgICAgIGRvbWFpbjogZG9tYWluLnRy
aW0oKSwKKyAgICAgIH0sCisgICAgKTsKKyAgICBzZXRDaGVja2luZyhmYWxzZSk7CisgICAgc2V0
Q2hlY2sobXNnPy5zdWNjZXNzICYmIG1zZy5vYmogPyBtc2cub2JqIDogbnVsbCk7CisgIH0KKwor
ICBhc3luYyBmdW5jdGlvbiBhcHBseSgpIHsKKyAgICBpZiAoIWNoZWNrPy5tYXRjaCkgcmV0dXJu
OworICAgIHNldFN1Ym1pdHRpbmcodHJ1ZSk7CisgICAgY29uc3QgbXNnID0gYXdhaXQgSHR0cFV0
aWwucG9zdCgKKyAgICAgICIvcGFuZWwvYXBpL3NlcnZlci9raXREb21haW4iLAorICAgICAgeyBk
b21haW46IGNoZWNrLmRvbWFpbiB9LAorICAgICAgeworICAgICAgICBzaWxlbnRTdWNjZXNzOiB0
cnVlLAorICAgICAgfSwKKyAgICApOworICAgIHNldFN1Ym1pdHRpbmcoZmFsc2UpOworICAgIGlm
IChtc2c/LnN1Y2Nlc3MpIHsKKyAgICAgIHNldFdhdGNoaW5nKHRydWUpOworICAgICAgc2V0SW5m
bygoY3VyKSA9PgorICAgICAgICBjdXIKKyAgICAgICAgICA/IHsKKyAgICAgICAgICAgICAgLi4u
Y3VyLAorICAgICAgICAgICAgICBqb2I6IHsKKyAgICAgICAgICAgICAgICBzdGF0ZTogInF1ZXVl
ZCIsCisgICAgICAgICAgICAgICAgZG9tYWluOiBjaGVjay5kb21haW4sCisgICAgICAgICAgICAg
ICAgbWVzc2FnZTogIiIsCisgICAgICAgICAgICAgICAgbG9nOiAiIiwKKyAgICAgICAgICAgICAg
ICB0aW1lOiAwLAorICAgICAgICAgICAgICB9LAorICAgICAgICAgICAgfQorICAgICAgICAgIDog
Y3VyLAorICAgICAgKTsKKyAgICB9CisgIH0KKworICBjb25zdCBqb2IgPSBpbmZvPy5qb2I7Cisg
IGNvbnN0IGJ1c3kgPQorICAgIGpvYj8uc3RhdGUgPT09ICJxdWV1ZWQiIHx8IGpvYj8uc3RhdGUg
PT09ICJydW5uaW5nIiB8fCBzdWJtaXR0aW5nOworICBjb25zdCBpcCA9IGNoZWNrPy5zZXJ2ZXJJ
cCB8fCBpbmZvPy5zZXJ2ZXJJcCB8fCAiPyI7CisKKyAgbGV0IGNlcnRUYWcgPSA8VGFnPnt0KCJw
YWdlcy5pbmRleC5raXREb21haW4uY2VydE1pc3NpbmciKX08L1RhZz47CisgIGlmIChpbmZvPy5j
ZXJ0Tm90QWZ0ZXIpIHsKKyAgICBjb25zdCBkYXRlID0gbmV3IERhdGUoaW5mby5jZXJ0Tm90QWZ0
ZXIgKiAxMDAwKS50b0xvY2FsZURhdGVTdHJpbmcoKTsKKyAgICBjZXJ0VGFnID0gKAorICAgICAg
PFNwYWNlIHNpemU9ezR9IHdyYXA+CisgICAgICAgIHtpbmZvLnRydXN0ZWQgPyAoCisgICAgICAg
ICAgPFRhZyBjb2xvcj0ic3VjY2VzcyI+CisgICAgICAgICAgICB7dCgicGFnZXMuaW5kZXgua2l0
RG9tYWluLmNlcnRUcnVzdGVkIiwgeworICAgICAgICAgICAgICBpc3N1ZXI6IGluZm8uY2VydElz
c3VlciwKKyAgICAgICAgICAgIH0pfQorICAgICAgICAgIDwvVGFnPgorICAgICAgICApIDogKAor
ICAgICAgICAgIDxUYWcgY29sb3I9Indhcm5pbmciPnt0KCJwYWdlcy5pbmRleC5raXREb21haW4u
Y2VydFNlbGYiKX08L1RhZz4KKyAgICAgICAgKX0KKyAgICAgICAgPFR5cG9ncmFwaHkuVGV4dCB0
eXBlPSJzZWNvbmRhcnkiPgorICAgICAgICAgIHt0KCJwYWdlcy5pbmRleC5raXREb21haW4uZXhw
aXJlcyIsIHsgZGF0ZSB9KX0KKyAgICAgICAgPC9UeXBvZ3JhcGh5LlRleHQ+CisgICAgICA8L1Nw
YWNlPgorICAgICk7CisgIH0KKworICByZXR1cm4gKAorICAgIDxNb2RhbAorICAgICAgb3Blbj17
b3Blbn0KKyAgICAgIHRpdGxlPXsKKyAgICAgICAgPFNwYWNlPgorICAgICAgICAgIDxTYWZldHlD
ZXJ0aWZpY2F0ZU91dGxpbmVkIC8+CisgICAgICAgICAge3QoInBhZ2VzLmluZGV4LmtpdERvbWFp
bi50aXRsZSIpfQorICAgICAgICA8L1NwYWNlPgorICAgICAgfQorICAgICAgZm9vdGVyPXtudWxs
fQorICAgICAgb25DYW5jZWw9e29uQ2xvc2V9CisgICAgICB3aWR0aD17NTYwfQorICAgICAgZGVz
dHJveU9uSGlkZGVuCisgICAgPgorICAgICAgeyFpbmZvID8gKAorICAgICAgICA8ZGl2IHN0eWxl
PXt7IHRleHRBbGlnbjogImNlbnRlciIsIHBhZGRpbmc6IDI0IH19PgorICAgICAgICAgIDxTcGlu
IC8+CisgICAgICAgIDwvZGl2PgorICAgICAgKSA6ICgKKyAgICAgICAgPFNwYWNlIGRpcmVjdGlv
bj0idmVydGljYWwiIHNpemU9Im1pZGRsZSIgc3R5bGU9e3sgd2lkdGg6ICIxMDAlIiB9fT4KKyAg
ICAgICAgICA8RGVzY3JpcHRpb25zIHNpemU9InNtYWxsIiBjb2x1bW49ezF9IGJvcmRlcmVkPgor
ICAgICAgICAgICAgPERlc2NyaXB0aW9ucy5JdGVtIGxhYmVsPXt0KCJwYWdlcy5pbmRleC5raXRE
b21haW4uY3VycmVudCIpfT4KKyAgICAgICAgICAgICAge2luZm8uZG9tYWluID8gKAorICAgICAg
ICAgICAgICAgIDxUeXBvZ3JhcGh5LlRleHQgc3Ryb25nPntpbmZvLmRvbWFpbn08L1R5cG9ncmFw
aHkuVGV4dD4KKyAgICAgICAgICAgICAgKSA6ICgKKyAgICAgICAgICAgICAgICB0KCJwYWdlcy5p
bmRleC5raXREb21haW4ubm9uZSIpCisgICAgICAgICAgICAgICl9CisgICAgICAgICAgICA8L0Rl
c2NyaXB0aW9ucy5JdGVtPgorICAgICAgICAgICAgPERlc2NyaXB0aW9ucy5JdGVtIGxhYmVsPXt0
KCJwYWdlcy5pbmRleC5raXREb21haW4uY2VydCIpfT4KKyAgICAgICAgICAgICAge2NlcnRUYWd9
CisgICAgICAgICAgICA8L0Rlc2NyaXB0aW9ucy5JdGVtPgorICAgICAgICAgICAgPERlc2NyaXB0
aW9ucy5JdGVtIGxhYmVsPXt0KCJwYWdlcy5pbmRleC5raXREb21haW4uc2VydmVySXAiKX0+Cisg
ICAgICAgICAgICAgIDxUeXBvZ3JhcGh5LlRleHQgY29weWFibGU+e2luZm8uc2VydmVySXAgfHwg
Ii0ifTwvVHlwb2dyYXBoeS5UZXh0PgorICAgICAgICAgICAgPC9EZXNjcmlwdGlvbnMuSXRlbT4K
KyAgICAgICAgICA8L0Rlc2NyaXB0aW9ucz4KKworICAgICAgICAgIHshaW5mby5hdmFpbGFibGUg
JiYgKAorICAgICAgICAgICAgPEFsZXJ0CisgICAgICAgICAgICAgIHR5cGU9Indhcm5pbmciCisg
ICAgICAgICAgICAgIHNob3dJY29uCisgICAgICAgICAgICAgIHRpdGxlPXt0KCJwYWdlcy5pbmRl
eC5raXREb21haW4udW5hdmFpbGFibGUiKX0KKyAgICAgICAgICAgIC8+CisgICAgICAgICAgKX0K
KworICAgICAgICAgIHtqb2I/LnN0YXRlID09PSAicXVldWVkIiAmJiAoCisgICAgICAgICAgICA8
QWxlcnQKKyAgICAgICAgICAgICAgdHlwZT0iaW5mbyIKKyAgICAgICAgICAgICAgc2hvd0ljb24K
KyAgICAgICAgICAgICAgaWNvbj17PFNwaW4gc2l6ZT0ic21hbGwiIC8+fQorICAgICAgICAgICAg
ICB0aXRsZT17dCgicGFnZXMuaW5kZXgua2l0RG9tYWluLnF1ZXVlZCIpfQorICAgICAgICAgICAg
Lz4KKyAgICAgICAgICApfQorICAgICAgICAgIHtqb2I/LnN0YXRlID09PSAicnVubmluZyIgJiYg
KAorICAgICAgICAgICAgPEFsZXJ0CisgICAgICAgICAgICAgIHR5cGU9ImluZm8iCisgICAgICAg
ICAgICAgIHNob3dJY29uCisgICAgICAgICAgICAgIGljb249ezxTcGluIHNpemU9InNtYWxsIiAv
Pn0KKyAgICAgICAgICAgICAgdGl0bGU9e3QoInBhZ2VzLmluZGV4LmtpdERvbWFpbi5ydW5uaW5n
IiwgeyBkb21haW46IGpvYi5kb21haW4gfSl9CisgICAgICAgICAgICAvPgorICAgICAgICAgICl9
CisgICAgICAgICAge2pvYj8uc3RhdGUgPT09ICJvayIgJiYgKAorICAgICAgICAgICAgPEFsZXJ0
CisgICAgICAgICAgICAgIHR5cGU9InN1Y2Nlc3MiCisgICAgICAgICAgICAgIHNob3dJY29uCisg
ICAgICAgICAgICAgIHRpdGxlPXt0KCJwYWdlcy5pbmRleC5raXREb21haW4ub2siLCB7IGRvbWFp
bjogam9iLmRvbWFpbiB9KX0KKyAgICAgICAgICAgICAgZGVzY3JpcHRpb249eworICAgICAgICAg
ICAgICAgIDxTcGFjZSBkaXJlY3Rpb249InZlcnRpY2FsIiBzaXplPXs0fT4KKyAgICAgICAgICAg
ICAgICAgIDxUeXBvZ3JhcGh5LlRleHQgY29weWFibGUgY29kZT4KKyAgICAgICAgICAgICAgICAg
ICAge3BhbmVsVXJsRm9yKGpvYi5kb21haW4pfQorICAgICAgICAgICAgICAgICAgPC9UeXBvZ3Jh
cGh5LlRleHQ+CisgICAgICAgICAgICAgICAgICA8QnV0dG9uCisgICAgICAgICAgICAgICAgICAg
IHR5cGU9InByaW1hcnkiCisgICAgICAgICAgICAgICAgICAgIHNpemU9InNtYWxsIgorICAgICAg
ICAgICAgICAgICAgICBocmVmPXtwYW5lbFVybEZvcihqb2IuZG9tYWluKX0KKyAgICAgICAgICAg
ICAgICAgICAgaWNvbj17PEdsb2JhbE91dGxpbmVkIC8+fQorICAgICAgICAgICAgICAgICAgPgor
ICAgICAgICAgICAgICAgICAgICB7dCgicGFnZXMuaW5kZXgua2l0RG9tYWluLm9wZW4iKX0KKyAg
ICAgICAgICAgICAgICAgIDwvQnV0dG9uPgorICAgICAgICAgICAgICAgIDwvU3BhY2U+CisgICAg
ICAgICAgICAgIH0KKyAgICAgICAgICAgIC8+CisgICAgICAgICAgKX0KKyAgICAgICAgICB7am9i
Py5zdGF0ZSA9PT0gImZhaWwiICYmICgKKyAgICAgICAgICAgIDxBbGVydAorICAgICAgICAgICAg
ICB0eXBlPSJlcnJvciIKKyAgICAgICAgICAgICAgc2hvd0ljb24KKyAgICAgICAgICAgICAgdGl0
bGU9e3QoInBhZ2VzLmluZGV4LmtpdERvbWFpbi5mYWlsIiwgeyBtc2c6IGpvYi5tZXNzYWdlIH0p
fQorICAgICAgICAgICAgLz4KKyAgICAgICAgICApfQorICAgICAgICAgIHtqb2I/LmxvZyAmJiAo
am9iLnN0YXRlID09PSAib2siIHx8IGpvYi5zdGF0ZSA9PT0gImZhaWwiKSAmJiAoCisgICAgICAg
ICAgICA8ZGV0YWlscz4KKyAgICAgICAgICAgICAgPHN1bW1hcnk+e3QoInBhZ2VzLmluZGV4Lmtp
dERvbWFpbi5sb2ciKX08L3N1bW1hcnk+CisgICAgICAgICAgICAgIDxwcmUKKyAgICAgICAgICAg
ICAgICBzdHlsZT17eworICAgICAgICAgICAgICAgICAgbWF4SGVpZ2h0OiAyMDAsCisgICAgICAg
ICAgICAgICAgICBvdmVyZmxvdzogImF1dG8iLAorICAgICAgICAgICAgICAgICAgZm9udFNpemU6
IDEyLAorICAgICAgICAgICAgICAgICAgd2hpdGVTcGFjZTogInByZS13cmFwIiwKKyAgICAgICAg
ICAgICAgICB9fQorICAgICAgICAgICAgICA+CisgICAgICAgICAgICAgICAge2pvYi5sb2d9Cisg
ICAgICAgICAgICAgIDwvcHJlPgorICAgICAgICAgICAgPC9kZXRhaWxzPgorICAgICAgICAgICl9
CisKKyAgICAgICAgICA8ZGl2PgorICAgICAgICAgICAgPFR5cG9ncmFwaHkuVGV4dCBzdHJvbmc+
CisgICAgICAgICAgICAgIHt0KCJwYWdlcy5pbmRleC5raXREb21haW4ubmV3RG9tYWluIil9Cisg
ICAgICAgICAgICA8L1R5cG9ncmFwaHkuVGV4dD4KKyAgICAgICAgICAgIDxTcGFjZS5Db21wYWN0
IHN0eWxlPXt7IHdpZHRoOiAiMTAwJSIsIG1hcmdpblRvcDogNiB9fT4KKyAgICAgICAgICAgICAg
PElucHV0CisgICAgICAgICAgICAgICAgdmFsdWU9e2RvbWFpbn0KKyAgICAgICAgICAgICAgICBk
aXNhYmxlZD17YnVzeSB8fCAhaW5mby5hdmFpbGFibGV9CisgICAgICAgICAgICAgICAgcGxhY2Vo
b2xkZXI9e3QoInBhZ2VzLmluZGV4LmtpdERvbWFpbi5wbGFjZWhvbGRlciIpfQorICAgICAgICAg
ICAgICAgIHByZWZpeD17PEdsb2JhbE91dGxpbmVkIC8+fQorICAgICAgICAgICAgICAgIG9uQ2hh
bmdlPXsoZSkgPT4geworICAgICAgICAgICAgICAgICAgc2V0RG9tYWluKGUudGFyZ2V0LnZhbHVl
KTsKKyAgICAgICAgICAgICAgICAgIHNldENoZWNrKG51bGwpOworICAgICAgICAgICAgICAgIH19
CisgICAgICAgICAgICAgICAgb25QcmVzc0VudGVyPXtydW5DaGVja30KKyAgICAgICAgICAgICAg
Lz4KKyAgICAgICAgICAgICAgPEJ1dHRvbgorICAgICAgICAgICAgICAgIGljb249ezxTZWFyY2hP
dXRsaW5lZCAvPn0KKyAgICAgICAgICAgICAgICBsb2FkaW5nPXtjaGVja2luZ30KKyAgICAgICAg
ICAgICAgICBkaXNhYmxlZD17YnVzeSB8fCAhaW5mby5hdmFpbGFibGUgfHwgIWRvbWFpbi50cmlt
KCl9CisgICAgICAgICAgICAgICAgb25DbGljaz17cnVuQ2hlY2t9CisgICAgICAgICAgICAgID4K
KyAgICAgICAgICAgICAgICB7dCgicGFnZXMuaW5kZXgua2l0RG9tYWluLmNoZWNrIil9CisgICAg
ICAgICAgICAgIDwvQnV0dG9uPgorICAgICAgICAgICAgPC9TcGFjZS5Db21wYWN0PgorICAgICAg
ICAgIDwvZGl2PgorCisgICAgICAgICAge2NoZWNrICYmICgKKyAgICAgICAgICAgIDxBbGVydAor
ICAgICAgICAgICAgICB0eXBlPXtjaGVjay5tYXRjaCA/ICJzdWNjZXNzIiA6ICJ3YXJuaW5nIn0K
KyAgICAgICAgICAgICAgc2hvd0ljb24KKyAgICAgICAgICAgICAgdGl0bGU9eworICAgICAgICAg
ICAgICAgIGNoZWNrLm1hdGNoCisgICAgICAgICAgICAgICAgICA/IHQoInBhZ2VzLmluZGV4Lmtp
dERvbWFpbi5tYXRjaCIsIHsKKyAgICAgICAgICAgICAgICAgICAgICBkb21haW46IGNoZWNrLmRv
bWFpbiwKKyAgICAgICAgICAgICAgICAgICAgICBpcCwKKyAgICAgICAgICAgICAgICAgICAgfSkK
KyAgICAgICAgICAgICAgICAgIDogY2hlY2sucmVzb2x2ZWQubGVuZ3RoCisgICAgICAgICAgICAg
ICAgICAgID8gdCgicGFnZXMuaW5kZXgua2l0RG9tYWluLm1pc21hdGNoIiwgeworICAgICAgICAg
ICAgICAgICAgICAgICAgZG9tYWluOiBjaGVjay5kb21haW4sCisgICAgICAgICAgICAgICAgICAg
ICAgICByZXNvbHZlZDogY2hlY2sucmVzb2x2ZWQuam9pbigiLCAiKSwKKyAgICAgICAgICAgICAg
ICAgICAgICAgIGlwLAorICAgICAgICAgICAgICAgICAgICAgIH0pCisgICAgICAgICAgICAgICAg
ICAgIDogdCgicGFnZXMuaW5kZXgua2l0RG9tYWluLnVucmVzb2x2ZWQiLCB7CisgICAgICAgICAg
ICAgICAgICAgICAgICBkb21haW46IGNoZWNrLmRvbWFpbiwKKyAgICAgICAgICAgICAgICAgICAg
ICAgIGlwLAorICAgICAgICAgICAgICAgICAgICAgIH0pCisgICAgICAgICAgICAgIH0KKyAgICAg
ICAgICAgIC8+CisgICAgICAgICAgKX0KKworICAgICAgICAgIDxCdXR0b24KKyAgICAgICAgICAg
IHR5cGU9InByaW1hcnkiCisgICAgICAgICAgICBibG9jaworICAgICAgICAgICAgaWNvbj17PFNh
ZmV0eUNlcnRpZmljYXRlT3V0bGluZWQgLz59CisgICAgICAgICAgICBkaXNhYmxlZD17IWNoZWNr
Py5tYXRjaCB8fCBidXN5fQorICAgICAgICAgICAgbG9hZGluZz17YnVzeX0KKyAgICAgICAgICAg
IG9uQ2xpY2s9e2FwcGx5fQorICAgICAgICAgID4KKyAgICAgICAgICAgIHt0KCJwYWdlcy5pbmRl
eC5raXREb21haW4uYXBwbHkiKX0KKyAgICAgICAgICA8L0J1dHRvbj4KKyAgICAgICAgICA8VHlw
b2dyYXBoeS5QYXJhZ3JhcGgKKyAgICAgICAgICAgIHR5cGU9InNlY29uZGFyeSIKKyAgICAgICAg
ICAgIHN0eWxlPXt7IG1hcmdpbkJvdHRvbTogMCwgZm9udFNpemU6IDEyIH19CisgICAgICAgICAg
PgorICAgICAgICAgICAge3QoInBhZ2VzLmluZGV4LmtpdERvbWFpbi5hcHBseUhpbnQiKX0KKyAg
ICAgICAgICAgIDxiciAvPgorICAgICAgICAgICAge3QoInBhZ2VzLmluZGV4LmtpdERvbWFpbi5u
b3RlIil9CisgICAgICAgICAgPC9UeXBvZ3JhcGh5LlBhcmFncmFwaD4KKyAgICAgICAgPC9TcGFj
ZT4KKyAgICAgICl9CisgICAgPC9Nb2RhbD4KKyAgKTsKK30KZGlmZiAtLWdpdCBhL2Zyb250ZW5k
L3NyYy9wYWdlcy9pbmRleC9JbmRleFBhZ2UudHN4IGIvZnJvbnRlbmQvc3JjL3BhZ2VzL2luZGV4
L0luZGV4UGFnZS50c3gKaW5kZXggYzZkNGZlZi4uYmIzNzM4MiAxMDA2NDQKLS0tIGEvZnJvbnRl
bmQvc3JjL3BhZ2VzL2luZGV4L0luZGV4UGFnZS50c3gKKysrIGIvZnJvbnRlbmQvc3JjL3BhZ2Vz
L2luZGV4L0luZGV4UGFnZS50c3gKQEAgLTIyLDcgKzIyLDYgQEAgaW1wb3J0IHsgdXNlU3RhdHVz
UXVlcnkgfSBmcm9tICdAL2FwaS9xdWVyaWVzL3VzZVN0YXR1c1F1ZXJ5JzsKIGltcG9ydCB7IHVz
ZU1lZGlhUXVlcnkgfSBmcm9tICdAL2hvb2tzL3VzZU1lZGlhUXVlcnknOwogaW1wb3J0IEFwcFNp
ZGViYXIgZnJvbSAnQC9sYXlvdXRzL0FwcFNpZGViYXInOwogaW1wb3J0IHsgTGF6eU1vdW50IH0g
ZnJvbSAnQC9jb21wb25lbnRzL3V0aWxpdHknOwotaW1wb3J0IFNwb25zb3JTbG90IGZyb20gJ0Av
Y29tcG9uZW50cy9zcG9uc29yL1Nwb25zb3JTbG90JzsKIGltcG9ydCB7IHNldE1lc3NhZ2VJbnN0
YW5jZSB9IGZyb20gJ0AvdXRpbHMvbWVzc2FnZUJ1cyc7CiBpbXBvcnQgT3ZlcnZpZXdBY3Rpb25C
YXIgZnJvbSAnLi9PdmVydmlld0FjdGlvbkJhcic7CiBpbXBvcnQgVml0YWxUaWxlIGZyb20gJy4v
Vml0YWxUaWxlJzsKQEAgLTM1LDYgKzM0LDcgQEAgY29uc3QgSnNvbkVkaXRvciA9IGxhenkoKCkg
PT4gaW1wb3J0KCdAL2NvbXBvbmVudHMvZm9ybS9Kc29uRWRpdG9yJykpOwogY29uc3QgUGFuZWxV
cGRhdGVNb2RhbCA9IGxhenkoKCkgPT4gaW1wb3J0KCcuL1BhbmVsVXBkYXRlTW9kYWwnKSk7CiBj
b25zdCBMb2dNb2RhbCA9IGxhenkoKCkgPT4gaW1wb3J0KCcuL0xvZ01vZGFsJykpOwogY29uc3Qg
QmFja3VwTW9kYWwgPSBsYXp5KCgpID0+IGltcG9ydCgnLi9CYWNrdXBNb2RhbCcpKTsKK2NvbnN0
IERvbWFpbk1vZGFsID0gbGF6eSgoKSA9PiBpbXBvcnQoJy4vRG9tYWluTW9kYWwnKSk7CiBjb25z
dCBTeXN0ZW1IaXN0b3J5TW9kYWwgPSBsYXp5KCgpID0+IGltcG9ydCgnLi9TeXN0ZW1IaXN0b3J5
TW9kYWwnKSk7CiBjb25zdCBYcmF5TWV0cmljc01vZGFsID0gbGF6eSgoKSA9PiBpbXBvcnQoJy4v
WHJheU1ldHJpY3NNb2RhbCcpKTsKIGNvbnN0IFhyYXlMb2dNb2RhbCA9IGxhenkoKCkgPT4gaW1w
b3J0KCcuL1hyYXlMb2dNb2RhbCcpKTsKQEAgLTY1LDYgKzY1LDcgQEAgZXhwb3J0IGRlZmF1bHQg
ZnVuY3Rpb24gSW5kZXhQYWdlKCkgewogICBjb25zdCBbc2hvd0lwLCBzZXRTaG93SXBdID0gdXNl
U3RhdGUoZmFsc2UpOwogICBjb25zdCBbbG9nc09wZW4sIHNldExvZ3NPcGVuXSA9IHVzZVN0YXRl
KGZhbHNlKTsKICAgY29uc3QgW2JhY2t1cE9wZW4sIHNldEJhY2t1cE9wZW5dID0gdXNlU3RhdGUo
ZmFsc2UpOworICBjb25zdCBbZG9tYWluT3Blbiwgc2V0RG9tYWluT3Blbl0gPSB1c2VTdGF0ZShm
YWxzZSk7CiAgIGNvbnN0IFtwYW5lbFVwZGF0ZU9wZW4sIHNldFBhbmVsVXBkYXRlT3Blbl0gPSB1
c2VTdGF0ZShmYWxzZSk7CiAgIGNvbnN0IFtzeXNIaXN0b3J5T3Blbiwgc2V0U3lzSGlzdG9yeU9w
ZW5dID0gdXNlU3RhdGUoZmFsc2UpOwogICBjb25zdCBbeHJheU1ldHJpY3NPcGVuLCBzZXRYcmF5
TWV0cmljc09wZW5dID0gdXNlU3RhdGUoZmFsc2UpOwpAQCAtMjA4LDEzICsyMDksMTMgQEAgZXhw
b3J0IGRlZmF1bHQgZnVuY3Rpb24gSW5kZXhQYWdlKCkgewogICAgICAgICAgICAgICAgICAgICBv
bk9wZW5BbW5lemlhV0dMb2dzPXsoKSA9PiBzZXRBbW5lemlhd2dMb2dzT3Blbih0cnVlKX0KICAg
ICAgICAgICAgICAgICAgICAgb25PcGVuQ29uZmlnPXtvcGVuQ29uZmlnfQogICAgICAgICAgICAg
ICAgICAgICBvbk9wZW5CYWNrdXA9eygpID0+IHNldEJhY2t1cE9wZW4odHJ1ZSl9CisgICAgICAg
ICAgICAgICAgICAgIG9uT3BlbkRvbWFpbj17KCkgPT4gc2V0RG9tYWluT3Blbih0cnVlKX0KICAg
ICAgICAgICAgICAgICAgICAgb25PcGVuU3lzdGVtSGlzdG9yeT17KCkgPT4gc2V0U3lzSGlzdG9y
eU9wZW4odHJ1ZSl9CiAgICAgICAgICAgICAgICAgICAgIG9uT3BlblhyYXlNZXRyaWNzPXsoKSA9
PiBzZXRYcmF5TWV0cmljc09wZW4odHJ1ZSl9CiAgICAgICAgICAgICAgICAgICAgIG9uT3BlblBh
bmVsVXBkYXRlPXsoKSA9PiBzZXRQYW5lbFVwZGF0ZU9wZW4odHJ1ZSl9CiAgICAgICAgICAgICAg
ICAgICAgIG9uT3BlblZlcnNpb25Td2l0Y2g9eygpID0+IHNldFZlcnNpb25PcGVuKHRydWUpfQog
ICAgICAgICAgICAgICAgICAgLz4KIAotICAgICAgICAgICAgICAgICAgPFNwb25zb3JTbG90IHNs
b3Q9ImRhc2hib2FyZCIgLz4KIAogICAgICAgICAgICAgICAgICAge2hlYWx0aCAmJiAoCiAgICAg
ICAgICAgICAgICAgICAgIDxkaXYgY2xhc3NOYW1lPSJvdi1oZWFsdGgiIHN0eWxlPXt7IGNvbG9y
OiBoZWFsdGguY29sb3IgfX0+CkBAIC0zMjcsNiArMzI4LDkgQEAgZXhwb3J0IGRlZmF1bHQgZnVu
Y3Rpb24gSW5kZXhQYWdlKCkgewogICAgICAgICAgICAgb25CdXN5PXtzZXRCdXN5fQogICAgICAg
ICAgIC8+CiAgICAgICAgIDwvTGF6eU1vdW50PgorICAgICAgICA8TGF6eU1vdW50IHdoZW49e2Rv
bWFpbk9wZW59PgorICAgICAgICAgIDxEb21haW5Nb2RhbCBvcGVuPXtkb21haW5PcGVufSBvbkNs
b3NlPXsoKSA9PiBzZXREb21haW5PcGVuKGZhbHNlKX0gLz4KKyAgICAgICAgPC9MYXp5TW91bnQ+
CiAgICAgICAgIDxMYXp5TW91bnQgd2hlbj17c3lzSGlzdG9yeU9wZW59PgogICAgICAgICAgIDxT
eXN0ZW1IaXN0b3J5TW9kYWwKICAgICAgICAgICAgIG9wZW49e3N5c0hpc3RvcnlPcGVufQpkaWZm
IC0tZ2l0IGEvZnJvbnRlbmQvc3JjL3BhZ2VzL2luZGV4L092ZXJ2aWV3QWN0aW9uQmFyLnRzeCBi
L2Zyb250ZW5kL3NyYy9wYWdlcy9pbmRleC9PdmVydmlld0FjdGlvbkJhci50c3gKaW5kZXggOTAw
Y2UxZS4uZWJlYzAzOCAxMDA2NDQKLS0tIGEvZnJvbnRlbmQvc3JjL3BhZ2VzL2luZGV4L092ZXJ2
aWV3QWN0aW9uQmFyLnRzeAorKysgYi9mcm9udGVuZC9zcmMvcGFnZXMvaW5kZXgvT3ZlcnZpZXdB
Y3Rpb25CYXIudHN4CkBAIC0xMyw2ICsxMyw3IEBAIGltcG9ydCB7CiAgIEZpbGVUZXh0T3V0bGlu
ZWQsCiAgIFBvd2Vyb2ZmT3V0bGluZWQsCiAgIFJlbG9hZE91dGxpbmVkLAorICBTYWZldHlDZXJ0
aWZpY2F0ZU91dGxpbmVkLAogfSBmcm9tICdAYW50LWRlc2lnbi9pY29ucyc7CiAKIGltcG9ydCB7
IGZvcm1hdFBhbmVsVmVyc2lvbiB9IGZyb20gJ0AvbGliL3BhbmVsLXZlcnNpb24nOwpAQCAtMzMs
NiArMzQsNyBAQCBpbnRlcmZhY2UgT3ZlcnZpZXdBY3Rpb25CYXJQcm9wcyB7CiAgIG9uT3BlbkFt
bmV6aWFXR0xvZ3M6ICgpID0+IHZvaWQ7CiAgIG9uT3BlbkNvbmZpZzogKCkgPT4gdm9pZDsKICAg
b25PcGVuQmFja3VwOiAoKSA9PiB2b2lkOworICBvbk9wZW5Eb21haW46ICgpID0+IHZvaWQ7CiAg
IG9uT3BlblN5c3RlbUhpc3Rvcnk6ICgpID0+IHZvaWQ7CiAgIG9uT3BlblhyYXlNZXRyaWNzOiAo
KSA9PiB2b2lkOwogICBvbk9wZW5QYW5lbFVwZGF0ZTogKCkgPT4gdm9pZDsKQEAgLTY3LDYgKzY5
LDcgQEAgZXhwb3J0IGRlZmF1bHQgZnVuY3Rpb24gT3ZlcnZpZXdBY3Rpb25CYXIoewogICBvbk9w
ZW5BbW5lemlhV0dMb2dzLAogICBvbk9wZW5Db25maWcsCiAgIG9uT3BlbkJhY2t1cCwKKyAgb25P
cGVuRG9tYWluLAogICBvbk9wZW5TeXN0ZW1IaXN0b3J5LAogICBvbk9wZW5YcmF5TWV0cmljcywK
ICAgb25PcGVuUGFuZWxVcGRhdGUsCkBAIC0xMzIsNiArMTM1LDEyIEBAIGV4cG9ydCBkZWZhdWx0
IGZ1bmN0aW9uIE92ZXJ2aWV3QWN0aW9uQmFyKHsKICAgICAgICAgdGV4dDogdCgncGFnZXMuaW5k
ZXguYmFja3VwVGl0bGUnKSwKICAgICAgICAgb25DbGljazogb25PcGVuQmFja3VwLAogICAgICAg
fSwKKyAgICAgIHsKKyAgICAgICAga2V5OiAnZG9tYWluJywKKyAgICAgICAgaWNvbjogPFNhZmV0
eUNlcnRpZmljYXRlT3V0bGluZWQgYXJpYS1oaWRkZW4gLz4sCisgICAgICAgIHRleHQ6IHQoJ3Bh
Z2VzLmluZGV4LmtpdERvbWFpbkJ0bicpLAorICAgICAgICBvbkNsaWNrOiBvbk9wZW5Eb21haW4s
CisgICAgICB9LAogICAgIF0sCiAgICAgWwogICAgICAgewpkaWZmIC0tZ2l0IGEvZnJvbnRlbmQv
c3JjL3BhZ2VzL2xvZ2luL0xvZ2luUGFnZS50c3ggYi9mcm9udGVuZC9zcmMvcGFnZXMvbG9naW4v
TG9naW5QYWdlLnRzeAppbmRleCBiYzliMWM3Li5iNjM3NWY0IDEwMDY0NAotLS0gYS9mcm9udGVu
ZC9zcmMvcGFnZXMvbG9naW4vTG9naW5QYWdlLnRzeAorKysgYi9mcm9udGVuZC9zcmMvcGFnZXMv
bG9naW4vTG9naW5QYWdlLnRzeApAQCAtMjYsNyArMjYsNiBAQCBpbXBvcnQgeyBGb3JtUHJvdmlk
ZXIsIHVzZUZvcm0gfSBmcm9tICdyZWFjdC1ob29rLWZvcm0nOwogaW1wb3J0IHsgSHR0cFV0aWws
IExhbmd1YWdlTWFuYWdlciB9IGZyb20gJ0AvdXRpbHMnOwogaW1wb3J0IHsgRm9ybUZpZWxkLCBy
aGZab2RWYWxpZGF0ZSB9IGZyb20gJ0AvY29tcG9uZW50cy9mb3JtL3JoZic7CiBpbXBvcnQgeyBz
ZXRNZXNzYWdlSW5zdGFuY2UgfSBmcm9tICdAL3V0aWxzL21lc3NhZ2VCdXMnOwotaW1wb3J0IFNw
b25zb3JTbG90IGZyb20gJ0AvY29tcG9uZW50cy9zcG9uc29yL1Nwb25zb3JTbG90JzsKIGltcG9y
dCB7IHBhdXNlQW5pbWF0aW9uc1VudGlsTGVhdmUsIHVzZVRoZW1lIH0gZnJvbSAnQC9ob29rcy91
c2VUaGVtZSc7CiBpbXBvcnQgeyBMb2dpbkZvcm1TY2hlbWEsIFR3b0ZhY3RvckNvZGVTY2hlbWEs
IHR5cGUgTG9naW5Gb3JtVmFsdWVzIH0gZnJvbSAnQC9zY2hlbWFzL2xvZ2luJzsKIGltcG9ydCAn
Li9Mb2dpblBhZ2UuY3NzJzsKQEAgLTI1NCw3ICsyNTMsNiBAQCBleHBvcnQgZGVmYXVsdCBmdW5j
dGlvbiBMb2dpblBhZ2UoKSB7CiAgICAgICAgICAgICAgICAgICAgIDwvRm9ybS5JdGVtPgogICAg
ICAgICAgICAgICAgICAgPC9Gb3JtPgogICAgICAgICAgICAgICAgIDwvRm9ybVByb3ZpZGVyPgot
ICAgICAgICAgICAgICAgIDxTcG9uc29yU2xvdCBzbG90PSJsb2dpbiIgdmFyaWFudD0iY29tcGFj
dCIgY2xhc3NOYW1lPSJsb2dpbi1zcG9uc29yIiAvPgogICAgICAgICAgICAgICA8L2Rpdj4KICAg
ICAgICAgICAgICl9CiAgICAgICAgICAgPC9kaXY+CmRpZmYgLS1naXQgYS9mcm9udGVuZC9zcmMv
cGFnZXMveHJheS9vdXRib3VuZHMvT3V0Ym91bmRzVGFiLnRzeCBiL2Zyb250ZW5kL3NyYy9wYWdl
cy94cmF5L291dGJvdW5kcy9PdXRib3VuZHNUYWIudHN4CmluZGV4IGI1M2E4NmUuLjA4MjVjY2Qg
MTAwNjQ0Ci0tLSBhL2Zyb250ZW5kL3NyYy9wYWdlcy94cmF5L291dGJvdW5kcy9PdXRib3VuZHNU
YWIudHN4CisrKyBiL2Zyb250ZW5kL3NyYy9wYWdlcy94cmF5L291dGJvdW5kcy9PdXRib3VuZHNU
YWIudHN4CkBAIC0zNSw2ICszNSw3IEBAIGltcG9ydCB7CiAgIFdhcm5pbmdPdXRsaW5lZCwKICAg
RXhwb3J0T3V0bGluZWQsCiAgIEltcG9ydE91dGxpbmVkLAorICBCcmFuY2hlc091dGxpbmVkLAog
fSBmcm9tICdAYW50LWRlc2lnbi9pY29ucyc7CiAKIGltcG9ydCB7IGlzT3V0Ym91bmRQcm90b2Nv
bCB9IGZyb20gJ0Avc2NoZW1hcy9wcmltaXRpdmVzJzsKQEAgLTQ0LDYgKzQ1LDcgQEAgaW1wb3J0
IFByb21wdE1vZGFsIGZyb20gJ0AvY29tcG9uZW50cy9mZWVkYmFjay9Qcm9tcHRNb2RhbCc7CiBp
bXBvcnQgVGV4dE1vZGFsIGZyb20gJ0AvY29tcG9uZW50cy9mZWVkYmFjay9UZXh0TW9kYWwnOwog
CiBpbXBvcnQgT3V0Ym91bmRGb3JtTW9kYWwgZnJvbSAnLi9PdXRib3VuZEZvcm1Nb2RhbCc7Citp
bXBvcnQgUmVsYXlNb2RhbCBmcm9tICcuL1JlbGF5TW9kYWwnOwogaW1wb3J0IHsgcHJvcGFnYXRl
T3V0Ym91bmRUYWdSZW5hbWUgfSBmcm9tICcuLi9iYXNpY3MvaGVscGVycyc7CiBpbXBvcnQgeyBw
bGFuT3V0Ym91bmREZWxldGlvbiwgYXBwbHlPdXRib3VuZERlbGV0aW9uIH0gZnJvbSAnLi4vcmVm
ZXJlbmNlLWNsZWFudXAnOwogaW1wb3J0IERlbGV0aW9uSW1wYWN0TGlzdCBmcm9tICcuLi9EZWxl
dGlvbkltcGFjdExpc3QnOwpAQCAtMTEwLDcgKzExMiw3IEBAIGV4cG9ydCBkZWZhdWx0IGZ1bmN0
aW9uIE91dGJvdW5kc1RhYih7CiAgIG91dGJvdW5kVGVzdFN0YXRlcywKICAgc3Vic2NyaXB0aW9u
VGVzdFN0YXRlcywKICAgdGVzdGluZ0FsbCwKLSAgaW5ib3VuZFRhZ3M6IF9pbmJvdW5kVGFncywK
KyAgaW5ib3VuZFRhZ3MsCiAgIHN1YnNjcmlwdGlvbk91dGJvdW5kcywKICAgc3Vic2NyaXB0aW9u
T3V0Ym91bmRUYWdzLAogICBpc01vYmlsZSwKQEAgLTI5MSw2ICsyOTMsNyBAQCBleHBvcnQgZGVm
YXVsdCBmdW5jdGlvbiBPdXRib3VuZHNUYWIoewogICB9CiAKICAgY29uc3QgW2ltcG9ydE9wZW4s
IHNldEltcG9ydE9wZW5dID0gdXNlU3RhdGUoZmFsc2UpOworICBjb25zdCBbcmVsYXlPcGVuLCBz
ZXRSZWxheU9wZW5dID0gdXNlU3RhdGUoZmFsc2UpOwogICBjb25zdCBbZXhwb3J0T3Blbiwgc2V0
RXhwb3J0T3Blbl0gPSB1c2VTdGF0ZShmYWxzZSk7CiAgIGNvbnN0IFtleHBvcnRDb250ZW50LCBz
ZXRFeHBvcnRDb250ZW50XSA9IHVzZVN0YXRlKCcnKTsKIApAQCAtNTUxLDYgKzU1NCwxMyBAQCBl
eHBvcnQgZGVmYXVsdCBmdW5jdGlvbiBPdXRib3VuZHNUYWIoewogICAgIDw+CiAgICAgICB7bW9k
YWxDb250ZXh0SG9sZGVyfQogICAgICAge21lc3NhZ2VDb250ZXh0SG9sZGVyfQorICAgICAgPFJl
bGF5TW9kYWwKKyAgICAgICAgb3Blbj17cmVsYXlPcGVufQorICAgICAgICBvbkNsb3NlPXsoKSA9
PiBzZXRSZWxheU9wZW4oZmFsc2UpfQorICAgICAgICB0ZW1wbGF0ZVNldHRpbmdzPXt0ZW1wbGF0
ZVNldHRpbmdzfQorICAgICAgICBpbmJvdW5kVGFncz17aW5ib3VuZFRhZ3N9CisgICAgICAgIG9u
RG9uZT17KCkgPT4gb25SZWZyZXNoWHJheURhdGE/LigpfQorICAgICAgLz4KICAgICAgIDxTcGFj
ZSBvcmllbnRhdGlvbj0idmVydGljYWwiIHNpemU9Im1pZGRsZSIgc3R5bGU9e3sgd2lkdGg6ICcx
MDAlJyB9fT4KICAgICAgICAgPFJvdyBndXR0ZXI9e1sxMiwgMTJdfSBhbGlnbj0ibWlkZGxlIiBq
dXN0aWZ5PSJzcGFjZS1iZXR3ZWVuIj4KICAgICAgICAgICA8Q29sIHhzPXsyNH0gc209ezEyfT4K
QEAgLTU1OCw2ICs1NjgsMTMgQEAgZXhwb3J0IGRlZmF1bHQgZnVuY3Rpb24gT3V0Ym91bmRzVGFi
KHsKICAgICAgICAgICAgICAgPEJ1dHRvbiB0eXBlPSJwcmltYXJ5IiBpY29uPXs8UGx1c091dGxp
bmVkIGFyaWEtaGlkZGVuIC8+fSBvbkNsaWNrPXtvcGVuQWRkfT4KICAgICAgICAgICAgICAgICB7
IWlzTW9iaWxlICYmIHQoJ3BhZ2VzLnhyYXkuT3V0Ym91bmRzJyl9CiAgICAgICAgICAgICAgIDwv
QnV0dG9uPgorICAgICAgICAgICAgICA8QnV0dG9uCisgICAgICAgICAgICAgICAgdHlwZT0icHJp
bWFyeSIKKyAgICAgICAgICAgICAgICBpY29uPXs8QnJhbmNoZXNPdXRsaW5lZCBhcmlhLWhpZGRl
biAvPn0KKyAgICAgICAgICAgICAgICBvbkNsaWNrPXsoKSA9PiBzZXRSZWxheU9wZW4odHJ1ZSl9
CisgICAgICAgICAgICAgID4KKyAgICAgICAgICAgICAgICB7IWlzTW9iaWxlICYmIHQoJ3BhZ2Vz
LnhyYXkucmVsYXkudGl0bGUnKX0KKyAgICAgICAgICAgICAgPC9CdXR0b24+CiAgICAgICAgICAg
ICAgIDxCdXR0b24gaWNvbj17PENsb3VkT3V0bGluZWQgYXJpYS1oaWRkZW4gLz59IG9uQ2xpY2s9
e29wZW5TdWJNYW5hZ2VyfT4KICAgICAgICAgICAgICAgICB7dCgncGFnZXMueHJheS5vdXRib3Vu
ZFN1Yi5tYW5hZ2UnKX0KICAgICAgICAgICAgICAgPC9CdXR0b24+CmRpZmYgLS1naXQgYS9mcm9u
dGVuZC9zcmMvcGFnZXMveHJheS9vdXRib3VuZHMvUmVsYXlNb2RhbC50c3ggYi9mcm9udGVuZC9z
cmMvcGFnZXMveHJheS9vdXRib3VuZHMvUmVsYXlNb2RhbC50c3gKbmV3IGZpbGUgbW9kZSAxMDA2
NDQKaW5kZXggMDAwMDAwMC4uZWM5OGJkMgotLS0gL2Rldi9udWxsCisrKyBiL2Zyb250ZW5kL3Ny
Yy9wYWdlcy94cmF5L291dGJvdW5kcy9SZWxheU1vZGFsLnRzeApAQCAtMCwwICsxLDQ0MyBAQAor
aW1wb3J0IHsgdXNlRWZmZWN0LCB1c2VNZW1vLCB1c2VSZWYsIHVzZVN0YXRlIH0gZnJvbSAncmVh
Y3QnOworaW1wb3J0IHsgdXNlVHJhbnNsYXRpb24gfSBmcm9tICdyZWFjdC1pMThuZXh0JzsKK2lt
cG9ydCB7IEFsZXJ0LCBCdXR0b24sIEZvcm0sIElucHV0LCBtZXNzYWdlLCBNb2RhbCwgU2VsZWN0
LCBTcGFjZSwgVGFnLCBUeXBvZ3JhcGh5IH0gZnJvbSAnYW50ZCc7CitpbXBvcnQgeyBTYWZldHlD
ZXJ0aWZpY2F0ZU91dGxpbmVkLCBUaHVuZGVyYm9sdE91dGxpbmVkIH0gZnJvbSAnQGFudC1kZXNp
Z24vaWNvbnMnOworCitpbXBvcnQgeyBIdHRwVXRpbCB9IGZyb20gJ0AvdXRpbHMnOworaW1wb3J0
IHsgcGFyc2VPdXRib3VuZExpbmsgfSBmcm9tICdAL2xpYi94cmF5L291dGJvdW5kLWxpbmstcGFy
c2VyJzsKK2ltcG9ydCB7IGZldGNoWHJheUNvbmZpZyB9IGZyb20gJ0AvaG9va3MvdXNlWHJheVNl
dHRpbmcnOworaW1wb3J0IHR5cGUgeyBYcmF5U2V0dGluZ3NWYWx1ZSB9IGZyb20gJ0AvaG9va3Mv
dXNlWHJheVNldHRpbmcnOworCit0eXBlIFJhdyA9IFJlY29yZDxzdHJpbmcsIHVua25vd24+Owor
CitpbnRlcmZhY2UgUGVlckNlcnRJbmZvIHsKKyAgc2hhMjU2OiBzdHJpbmc7CisgIHN1YmplY3Q6
IHN0cmluZzsKKyAgaXNzdWVyOiBzdHJpbmc7CisgIGRuc05hbWVzOiBzdHJpbmc7CisgIG5vdEFm
dGVyOiBudW1iZXI7CisgIHZhbGlkOiBib29sZWFuOworICB2ZXJpZnlFcnI6IHN0cmluZzsKK30K
KworaW50ZXJmYWNlIFJlbGF5VGVzdFJlc3VsdCB7CisgIHN1Y2Nlc3M6IGJvb2xlYW47CisgIGRl
bGF5OiBudW1iZXI7CisgIGVycm9yPzogc3RyaW5nOworfQorCitpbnRlcmZhY2UgUmVsYXlNb2Rh
bFByb3BzIHsKKyAgb3BlbjogYm9vbGVhbjsKKyAgb25DbG9zZTogKCkgPT4gdm9pZDsKKyAgdGVt
cGxhdGVTZXR0aW5nczogWHJheVNldHRpbmdzVmFsdWUgfCBudWxsOworICBpbmJvdW5kVGFnczog
c3RyaW5nW107CisgIG9uRG9uZTogKCkgPT4gdm9pZDsKK30KKworY29uc3QgYXNSZWNvcmQgPSAo
djogdW5rbm93bik6IFJhdyB8IG51bGwgPT4KKyAgdiAmJiB0eXBlb2YgdiA9PT0gJ29iamVjdCcg
JiYgIUFycmF5LmlzQXJyYXkodikgPyAodiBhcyBSYXcpIDogbnVsbDsKKworZXhwb3J0IGZ1bmN0
aW9uIHJlbGF5U2VydmVyKG91dGJvdW5kOiBSYXcpOiB7IGFkZHJlc3M6IHN0cmluZzsgcG9ydDog
bnVtYmVyIH0gfCBudWxsIHsKKyAgY29uc3Qgc3QgPSBhc1JlY29yZChvdXRib3VuZC5zZXR0aW5n
cyk7CisgIGlmICghc3QpIHJldHVybiBudWxsOworICBpZiAodHlwZW9mIHN0LmFkZHJlc3MgPT09
ICdzdHJpbmcnICYmIHN0LmFkZHJlc3MpIHsKKyAgICByZXR1cm4geyBhZGRyZXNzOiBzdC5hZGRy
ZXNzLCBwb3J0OiBOdW1iZXIoc3QucG9ydCkgfHwgMCB9OworICB9CisgIGZvciAoY29uc3Qga2V5
IG9mIFsndm5leHQnLCAnc2VydmVycyddKSB7CisgICAgY29uc3QgbGlzdCA9IHN0W2tleV07Cisg
ICAgaWYgKEFycmF5LmlzQXJyYXkobGlzdCkgJiYgbGlzdC5sZW5ndGggPiAwKSB7CisgICAgICBj
b25zdCBmaXJzdCA9IGFzUmVjb3JkKGxpc3RbMF0pOworICAgICAgaWYgKGZpcnN0ICYmIHR5cGVv
ZiBmaXJzdC5hZGRyZXNzID09PSAnc3RyaW5nJykgeworICAgICAgICByZXR1cm4geyBhZGRyZXNz
OiBmaXJzdC5hZGRyZXNzLCBwb3J0OiBOdW1iZXIoZmlyc3QucG9ydCkgfHwgMCB9OworICAgICAg
fQorICAgIH0KKyAgfQorICByZXR1cm4gbnVsbDsKK30KKworLy8gWHJheS1jb3JlIGRyb3BwZWQg
YWxsb3dJbnNlY3VyZSwgc28gdGhlIHBhcnNlciBpZ25vcmVzIGl0OyBzdWNoIGxpbmtzIG5lZWQg
YSBwaW4gaW5zdGVhZC4KK2V4cG9ydCBmdW5jdGlvbiBsaW5rU2tpcHNDZXJ0Q2hlY2sobGluazog
c3RyaW5nKTogYm9vbGVhbiB7CisgIHJldHVybiAvWz8mXShhbGxvd0luc2VjdXJlfGluc2VjdXJl
KT0oMXx0cnVlKSg/PSZ8I3wkKS9pLnRlc3QobGluayk7Cit9CisKK2V4cG9ydCBmdW5jdGlvbiBp
c1B1cmVJbmJvdW5kUnVsZShydWxlOiBSYXcpOiBib29sZWFuIHsKKyAgaWYgKCFBcnJheS5pc0Fy
cmF5KHJ1bGUuaW5ib3VuZFRhZykgfHwgdHlwZW9mIHJ1bGUub3V0Ym91bmRUYWcgIT09ICdzdHJp
bmcnKSByZXR1cm4gZmFsc2U7CisgIGlmICghcnVsZS5vdXRib3VuZFRhZyB8fCBydWxlLmJhbGFu
Y2VyVGFnKSByZXR1cm4gZmFsc2U7CisgIHJldHVybiBPYmplY3Qua2V5cyhydWxlKS5ldmVyeSgo
aykgPT4gWyd0eXBlJywgJ2luYm91bmRUYWcnLCAnb3V0Ym91bmRUYWcnLCAncnVsZVRhZyddLmlu
Y2x1ZGVzKGspKTsKK30KKworLy8gQWRkcyB0aGUgb3V0Ym91bmQgYW5kIHJvdXRlcyB0aGUgY2hv
c2VuIGluYm91bmRzIHRvIGl0LCBhZnRlciB0aGUgYXBpL2Jsb2NrZWQKKy8vIHJ1bGVzIHNvIGFk
IGFuZCBwcml2YXRlLUlQIGJsb2NraW5nIHN0aWxsIGFwcGx5IGZpcnN0LgorZXhwb3J0IGZ1bmN0
aW9uIGFwcGx5UmVsYXkoY29uZmlnOiBSYXcsIG91dGJvdW5kOiBSYXcsIGluYm91bmRUYWdzOiBz
dHJpbmdbXSk6IFJhdyB7CisgIGNvbnN0IG5leHQgPSBKU09OLnBhcnNlKEpTT04uc3RyaW5naWZ5
KGNvbmZpZykpIGFzIFJhdzsKKyAgY29uc3Qgb3V0Ym91bmRzID0gQXJyYXkuaXNBcnJheShuZXh0
Lm91dGJvdW5kcykgPyAobmV4dC5vdXRib3VuZHMgYXMgUmF3W10pIDogW107CisgIG91dGJvdW5k
cy5wdXNoKG91dGJvdW5kKTsKKyAgbmV4dC5vdXRib3VuZHMgPSBvdXRib3VuZHM7CisgIGNvbnN0
IHJvdXRpbmcgPSBhc1JlY29yZChuZXh0LnJvdXRpbmcpID8/IHt9OworICBjb25zdCBydWxlczog
UmF3W10gPSBbXTsKKyAgY29uc3QgY3VycmVudCA9IEFycmF5LmlzQXJyYXkocm91dGluZy5ydWxl
cykgPyAocm91dGluZy5ydWxlcyBhcyBSYXdbXSkgOiBbXTsKKyAgZm9yIChjb25zdCByIG9mIGN1
cnJlbnQpIHsKKyAgICBpZiAoaXNQdXJlSW5ib3VuZFJ1bGUocikpIHsKKyAgICAgIGNvbnN0IHJl
c3QgPSAoci5pbmJvdW5kVGFnIGFzIHN0cmluZ1tdKS5maWx0ZXIoKHRhZykgPT4gIWluYm91bmRU
YWdzLmluY2x1ZGVzKHRhZykpOworICAgICAgaWYgKHJlc3QubGVuZ3RoID09PSAwKSBjb250aW51
ZTsKKyAgICAgIHJ1bGVzLnB1c2goeyAuLi5yLCBpbmJvdW5kVGFnOiByZXN0IH0pOworICAgIH0g
ZWxzZSB7CisgICAgICBydWxlcy5wdXNoKHIpOworICAgIH0KKyAgfQorICBsZXQgcG9zID0gMDsK
KyAgcnVsZXMuZm9yRWFjaCgociwgaSkgPT4geworICAgIGlmIChyLm91dGJvdW5kVGFnID09PSAn
YXBpJyB8fCByLm91dGJvdW5kVGFnID09PSAnYmxvY2tlZCcpIHBvcyA9IGkgKyAxOworICB9KTsK
KyAgcnVsZXMuc3BsaWNlKHBvcywgMCwgeyB0eXBlOiAnZmllbGQnLCBpbmJvdW5kVGFnOiBpbmJv
dW5kVGFncywgb3V0Ym91bmRUYWc6IG91dGJvdW5kLnRhZyB9KTsKKyAgcm91dGluZy5ydWxlcyA9
IHJ1bGVzOworICBuZXh0LnJvdXRpbmcgPSByb3V0aW5nOworICByZXR1cm4gbmV4dDsKK30KKwor
ZnVuY3Rpb24gd2l0aFBpbihvdXRib3VuZDogUmF3LCBwaW46IHN0cmluZyk6IFJhdyB7CisgIGNv
bnN0IG5leHQgPSBKU09OLnBhcnNlKEpTT04uc3RyaW5naWZ5KG91dGJvdW5kKSkgYXMgUmF3Owor
ICBjb25zdCB0bHMgPSBhc1JlY29yZChhc1JlY29yZChuZXh0LnN0cmVhbVNldHRpbmdzKT8udGxz
U2V0dGluZ3MpOworICBpZiAodGxzKSB0bHMucGlubmVkUGVlckNlcnRTaGEyNTYgPSBwaW47Cisg
IHJldHVybiBuZXh0OworfQorCitmdW5jdGlvbiBkZWxheUNvbG9yKGQ6IG51bWJlcik6IHN0cmlu
ZyB7CisgIGlmIChkIDwgMCkgcmV0dXJuICdyZWQnOworICBpZiAoZCA8IDMwMCkgcmV0dXJuICdn
cmVlbic7CisgIGlmIChkIDwgODAwKSByZXR1cm4gJ29yYW5nZSc7CisgIHJldHVybiAndm9sY2Fu
byc7Cit9CisKK2V4cG9ydCBkZWZhdWx0IGZ1bmN0aW9uIFJlbGF5TW9kYWwoeworICBvcGVuLAor
ICBvbkNsb3NlLAorICB0ZW1wbGF0ZVNldHRpbmdzLAorICBpbmJvdW5kVGFncywKKyAgb25Eb25l
LAorfTogUmVsYXlNb2RhbFByb3BzKSB7CisgIGNvbnN0IHsgdCB9ID0gdXNlVHJhbnNsYXRpb24o
KTsKKyAgY29uc3QgW21lc3NhZ2VBcGksIGNvbnRleHRIb2xkZXJdID0gbWVzc2FnZS51c2VNZXNz
YWdlKCk7CisgIGNvbnN0IFtsaW5rLCBzZXRMaW5rXSA9IHVzZVN0YXRlKCcnKTsKKyAgY29uc3Qg
W291dGJvdW5kLCBzZXRPdXRib3VuZF0gPSB1c2VTdGF0ZTxSYXcgfCBudWxsPihudWxsKTsKKyAg
Y29uc3QgW3RhZywgc2V0VGFnXSA9IHVzZVN0YXRlKCcnKTsKKyAgY29uc3QgW3NlbGVjdGVkLCBz
ZXRTZWxlY3RlZF0gPSB1c2VTdGF0ZTxzdHJpbmdbXT4oW10pOworICBjb25zdCBbaW5zZWN1cmUs
IHNldEluc2VjdXJlXSA9IHVzZVN0YXRlKGZhbHNlKTsKKyAgY29uc3QgW2NlcnQsIHNldENlcnRd
ID0gdXNlU3RhdGU8UGVlckNlcnRJbmZvIHwgbnVsbD4obnVsbCk7CisgIGNvbnN0IFtjZXJ0TG9h
ZGluZywgc2V0Q2VydExvYWRpbmddID0gdXNlU3RhdGUoZmFsc2UpOworICBjb25zdCBbY2VydEVy
cm9yLCBzZXRDZXJ0RXJyb3JdID0gdXNlU3RhdGUoJycpOworICBjb25zdCBbdGVzdCwgc2V0VGVz
dF0gPSB1c2VTdGF0ZTxSZWxheVRlc3RSZXN1bHQgfCBudWxsPihudWxsKTsKKyAgY29uc3QgW3Rl
c3RpbmcsIHNldFRlc3RpbmddID0gdXNlU3RhdGUoZmFsc2UpOworICBjb25zdCBbc2F2aW5nLCBz
ZXRTYXZpbmddID0gdXNlU3RhdGUoZmFsc2UpOworICBjb25zdCBwYXJzZWRMaW5rUmVmID0gdXNl
UmVmKCcnKTsKKworICBjb25zdCBjb25maWcgPSB0ZW1wbGF0ZVNldHRpbmdzIGFzIHVua25vd24g
YXMgUmF3IHwgbnVsbDsKKworICBjb25zdCBleGlzdGluZ1RhZ3MgPSB1c2VNZW1vKCgpID0+IHsK
KyAgICBjb25zdCBsaXN0ID0gQXJyYXkuaXNBcnJheShjb25maWc/Lm91dGJvdW5kcykgPyAoY29u
ZmlnLm91dGJvdW5kcyBhcyB1bmtub3duW10pIDogW107CisgICAgcmV0dXJuIGxpc3QKKyAgICAg
IC5tYXAoKG8pID0+IGFzUmVjb3JkKG8pPy50YWcpCisgICAgICAuZmlsdGVyKCh2KTogdiBpcyBz
dHJpbmcgPT4gdHlwZW9mIHYgPT09ICdzdHJpbmcnICYmIHYgIT09ICcnKTsKKyAgfSwgW2NvbmZp
Z10pOworCisgIGNvbnN0IHJvdXRlZEluYm91bmRzID0gdXNlTWVtbygoKSA9PiB7CisgICAgY29u
c3QgbWFwOiBSZWNvcmQ8c3RyaW5nLCBzdHJpbmc+ID0ge307CisgICAgY29uc3Qgcm91dGluZyA9
IGFzUmVjb3JkKGNvbmZpZz8ucm91dGluZyk7CisgICAgY29uc3QgcnVsZXMgPSBBcnJheS5pc0Fy
cmF5KHJvdXRpbmc/LnJ1bGVzKSA/IChyb3V0aW5nLnJ1bGVzIGFzIHVua25vd25bXSkgOiBbXTsK
KyAgICBmb3IgKGNvbnN0IGl0ZW0gb2YgcnVsZXMpIHsKKyAgICAgIGNvbnN0IHIgPSBhc1JlY29y
ZChpdGVtKTsKKyAgICAgIGlmICghciB8fCAhaXNQdXJlSW5ib3VuZFJ1bGUocikpIGNvbnRpbnVl
OworICAgICAgZm9yIChjb25zdCBpblRhZyBvZiByLmluYm91bmRUYWcgYXMgc3RyaW5nW10pIHsK
KyAgICAgICAgaWYgKCFtYXBbaW5UYWddKSBtYXBbaW5UYWddID0gci5vdXRib3VuZFRhZyBhcyBz
dHJpbmc7CisgICAgICB9CisgICAgfQorICAgIHJldHVybiBtYXA7CisgIH0sIFtjb25maWddKTsK
KworICB1c2VFZmZlY3QoKCkgPT4geworICAgIGlmICghb3BlbikgcmV0dXJuOworICAgIHNldExp
bmsoJycpOworICAgIHNldE91dGJvdW5kKG51bGwpOworICAgIHNldFRhZygnJyk7CisgICAgc2V0
U2VsZWN0ZWQoW10pOworICAgIHNldEluc2VjdXJlKGZhbHNlKTsKKyAgICBzZXRDZXJ0KG51bGwp
OworICAgIHNldENlcnRFcnJvcignJyk7CisgICAgc2V0VGVzdChudWxsKTsKKyAgICBwYXJzZWRM
aW5rUmVmLmN1cnJlbnQgPSAnJzsKKyAgfSwgW29wZW5dKTsKKworICBjb25zdCBzdHJlYW0gPSBh
c1JlY29yZChvdXRib3VuZD8uc3RyZWFtU2V0dGluZ3MpOworICBjb25zdCB0bHMgPSBzdHJlYW0/
LnNlY3VyaXR5ID09PSAndGxzJyA/IGFzUmVjb3JkKHN0cmVhbS50bHNTZXR0aW5ncykgOiBudWxs
OworICBjb25zdCBpc1VkcCA9IG91dGJvdW5kPy5wcm90b2NvbCA9PT0gJ2h5c3RlcmlhJzsKKyAg
Y29uc3QgcGluID0gdHlwZW9mIHRscz8ucGlubmVkUGVlckNlcnRTaGEyNTYgPT09ICdzdHJpbmcn
ID8gdGxzLnBpbm5lZFBlZXJDZXJ0U2hhMjU2IDogJyc7CisgIGNvbnN0IGR1cGxpY2F0ZVRhZyA9
IHRhZyAhPT0gJycgJiYgZXhpc3RpbmdUYWdzLmluY2x1ZGVzKHRhZyk7CisgIGNvbnN0IGNlcnRP
ayA9ICFpbnNlY3VyZSB8fCAhIWNlcnQ/LnZhbGlkIHx8IHBpbiAhPT0gJyc7CisgIGNvbnN0IGlz
VmFsaWQgPQorICAgICEhb3V0Ym91bmQgJiYgdGFnICE9PSAnJyAmJiAhZHVwbGljYXRlVGFnICYm
IHNlbGVjdGVkLmxlbmd0aCA+IDAgJiYgY2VydE9rICYmICFjZXJ0TG9hZGluZzsKKyAgY29uc3Qg
c2VydmVyID0gb3V0Ym91bmQgPyByZWxheVNlcnZlcihvdXRib3VuZCkgOiBudWxsOworICBjb25z
dCBtb3ZlZEluYm91bmRzID0gc2VsZWN0ZWQKKyAgICAuZmlsdGVyKChpblRhZykgPT4gcm91dGVk
SW5ib3VuZHNbaW5UYWddICYmIHJvdXRlZEluYm91bmRzW2luVGFnXSAhPT0gdGFnKQorICAgIC5t
YXAoKGluVGFnKSA9PiBgJHtpblRhZ30g4oaSICR7cm91dGVkSW5ib3VuZHNbaW5UYWddfWApOwor
CisgIGNvbnN0IGZldGNoQ2VydCA9IGFzeW5jICh0YXJnZXQ6IFJhdykgPT4geworICAgIGNvbnN0
IHNydiA9IHJlbGF5U2VydmVyKHRhcmdldCk7CisgICAgY29uc3QgdGxzU2V0dGluZ3MgPSBhc1Jl
Y29yZChhc1JlY29yZCh0YXJnZXQuc3RyZWFtU2V0dGluZ3MpPy50bHNTZXR0aW5ncyk7CisgICAg
aWYgKCFzcnYgfHwgIXRsc1NldHRpbmdzKSByZXR1cm47CisgICAgc2V0Q2VydExvYWRpbmcodHJ1
ZSk7CisgICAgc2V0Q2VydEVycm9yKCcnKTsKKyAgICBzZXRUZXN0KG51bGwpOworICAgIGNvbnN0
IGFscG4gPSBBcnJheS5pc0FycmF5KHRsc1NldHRpbmdzLmFscG4pID8gKHRsc1NldHRpbmdzLmFs
cG4gYXMgc3RyaW5nW10pLmpvaW4oJywnKSA6ICcnOworICAgIGNvbnN0IG1zZyA9IGF3YWl0IEh0
dHBVdGlsLnBvc3Q8UGVlckNlcnRJbmZvPigKKyAgICAgICcvcGFuZWwvYXBpL3hyYXkvcmVsYXkv
cGVlckNlcnQnLAorICAgICAgeworICAgICAgICBhZGRyZXNzOiBzcnYuYWRkcmVzcywKKyAgICAg
ICAgcG9ydDogc3J2LnBvcnQsCisgICAgICAgIHNuaTogdHlwZW9mIHRsc1NldHRpbmdzLnNlcnZl
ck5hbWUgPT09ICdzdHJpbmcnID8gdGxzU2V0dGluZ3Muc2VydmVyTmFtZSA6ICcnLAorICAgICAg
ICBhbHBuLAorICAgICAgfSwKKyAgICAgIHsgc2lsZW50OiB0cnVlIH0sCisgICAgKTsKKyAgICBz
ZXRDZXJ0TG9hZGluZyhmYWxzZSk7CisgICAgaWYgKG1zZy5zdWNjZXNzICYmIG1zZy5vYmopIHsK
KyAgICAgIGNvbnN0IGluZm8gPSBtc2cub2JqOworICAgICAgc2V0Q2VydChpbmZvKTsKKyAgICAg
IC8vIEEgdHJ1c3RlZCBjZXJ0aWZpY2F0ZSBuZWVkcyBubyBwaW4sIHNvIHRoZSByZWxheSBzdXJ2
aXZlcyB0aGUgc2VydmVyIHJlbmV3aW5nIGl0LgorICAgICAgc2V0T3V0Ym91bmQoKHByZXYpID0+
IChwcmV2ID8gd2l0aFBpbihwcmV2LCBpbmZvLnZhbGlkID8gJycgOiBpbmZvLnNoYTI1NikgOiBw
cmV2KSk7CisgICAgfSBlbHNlIHsKKyAgICAgIHNldENlcnQobnVsbCk7CisgICAgICBzZXRDZXJ0
RXJyb3IobXNnLm1zZyB8fCB0KCdwYWdlcy54cmF5LnJlbGF5LmZhaWwnKSk7CisgICAgfQorICB9
OworCisgIGNvbnN0IHBhcnNlTGluayA9ICh2YWx1ZTogc3RyaW5nKSA9PiB7CisgICAgY29uc3Qg
Zmlyc3QgPSB2YWx1ZS50cmltKCkuc3BsaXQoL1xzKy8pWzBdID8/ICcnOworICAgIGlmIChmaXJz
dCA9PT0gcGFyc2VkTGlua1JlZi5jdXJyZW50KSByZXR1cm47CisgICAgcGFyc2VkTGlua1JlZi5j
dXJyZW50ID0gZmlyc3Q7CisgICAgc2V0Q2VydChudWxsKTsKKyAgICBzZXRDZXJ0RXJyb3IoJycp
OworICAgIHNldFRlc3QobnVsbCk7CisgICAgY29uc3QgcGFyc2VkID0gZmlyc3QgPyBwYXJzZU91
dGJvdW5kTGluayhmaXJzdCkgOiBudWxsOworICAgIHNldE91dGJvdW5kKHBhcnNlZCk7CisgICAg
aWYgKCFwYXJzZWQpIHsKKyAgICAgIHNldEluc2VjdXJlKGZhbHNlKTsKKyAgICAgIHJldHVybjsK
KyAgICB9CisgICAgbGV0IGJhc2UgPSBTdHJpbmcocGFyc2VkLnRhZyA/PyAnJykucmVwbGFjZSgv
XHMrL2csICctJyk7CisgICAgaWYgKCFiYXNlKSBiYXNlID0gYHJlbGF5LSR7U3RyaW5nKHBhcnNl
ZC5wcm90b2NvbCA/PyAnb3V0Jyl9YDsKKyAgICBsZXQgY2FuZGlkYXRlID0gYmFzZTsKKyAgICBm
b3IgKGxldCBpID0gMjsgZXhpc3RpbmdUYWdzLmluY2x1ZGVzKGNhbmRpZGF0ZSk7IGkrKykgY2Fu
ZGlkYXRlID0gYCR7YmFzZX0tJHtpfWA7CisgICAgc2V0VGFnKGNhbmRpZGF0ZSk7CisgICAgY29u
c3QgcGFyc2VkU3RyZWFtID0gYXNSZWNvcmQocGFyc2VkLnN0cmVhbVNldHRpbmdzKTsKKyAgICBj
b25zdCBwYXJzZWRUbHMgPSBwYXJzZWRTdHJlYW0/LnNlY3VyaXR5ID09PSAndGxzJyA/IGFzUmVj
b3JkKHBhcnNlZFN0cmVhbS50bHNTZXR0aW5ncykgOiBudWxsOworICAgIGNvbnN0IGhhc1BpbiA9
CisgICAgICB0eXBlb2YgcGFyc2VkVGxzPy5waW5uZWRQZWVyQ2VydFNoYTI1NiA9PT0gJ3N0cmlu
ZycgJiYgcGFyc2VkVGxzLnBpbm5lZFBlZXJDZXJ0U2hhMjU2ICE9PSAnJzsKKyAgICBjb25zdCBz
a2lwcyA9ICEhcGFyc2VkVGxzICYmIGxpbmtTa2lwc0NlcnRDaGVjayhmaXJzdCkgJiYgIWhhc1Bp
bjsKKyAgICBzZXRJbnNlY3VyZShza2lwcyk7CisgICAgaWYgKHNraXBzICYmIHBhcnNlZC5wcm90
b2NvbCAhPT0gJ2h5c3RlcmlhJykgdm9pZCBmZXRjaENlcnQocGFyc2VkKTsKKyAgfTsKKworICBj
b25zdCBidWlsZE91dGJvdW5kID0gKCk6IFJhdyB8IG51bGwgPT4gKG91dGJvdW5kID8geyAuLi5v
dXRib3VuZCwgdGFnIH0gOiBudWxsKTsKKworICBjb25zdCBydW5UZXN0ID0gYXN5bmMgKCk6IFBy
b21pc2U8UmVsYXlUZXN0UmVzdWx0IHwgbnVsbD4gPT4geworICAgIGNvbnN0IG9iID0gYnVpbGRP
dXRib3VuZCgpOworICAgIGlmICghb2IpIHJldHVybiBudWxsOworICAgIHNldFRlc3RpbmcodHJ1
ZSk7CisgICAgY29uc3QgbXNnID0gYXdhaXQgSHR0cFV0aWwucG9zdDxSZWxheVRlc3RSZXN1bHQ+
KAorICAgICAgJy9wYW5lbC9hcGkveHJheS90ZXN0T3V0Ym91bmQnLAorICAgICAgeyBvdXRib3Vu
ZDogSlNPTi5zdHJpbmdpZnkob2IpLCBtb2RlOiAnaHR0cCcgfSwKKyAgICAgIHsgc2lsZW50OiB0
cnVlIH0sCisgICAgKTsKKyAgICBzZXRUZXN0aW5nKGZhbHNlKTsKKyAgICBjb25zdCByZXN1bHQ6
IFJlbGF5VGVzdFJlc3VsdCA9CisgICAgICBtc2cuc3VjY2VzcyAmJiBtc2cub2JqCisgICAgICAg
ID8gbXNnLm9iagorICAgICAgICA6IHsgc3VjY2VzczogZmFsc2UsIGRlbGF5OiAtMSwgZXJyb3I6
IG1zZy5tc2cgfHwgdCgncGFnZXMueHJheS5yZWxheS5mYWlsJykgfTsKKyAgICBzZXRUZXN0KHJl
c3VsdCk7CisgICAgcmV0dXJuIHJlc3VsdDsKKyAgfTsKKworICBjb25zdCBvbk9rID0gYXN5bmMg
KCkgPT4geworICAgIGNvbnN0IG9iID0gYnVpbGRPdXRib3VuZCgpOworICAgIGlmICghaXNWYWxp
ZCB8fCAhb2IgfHwgIWNvbmZpZykgcmV0dXJuOworICAgIHNldFNhdmluZyh0cnVlKTsKKyAgICB0
cnkgeworICAgICAgY29uc3QgcmVzdWx0ID0gYXdhaXQgcnVuVGVzdCgpOworICAgICAgLy8gQSBj
b25maWcgWHJheSByZWplY3RzIHdvdWxkIHN0b3AgdGhlIHdob2xlIGNvcmUgKGV2ZXJ5IGluYm91
bmQpIGFmdGVyIHRoZSBzYXZlLgorICAgICAgaWYgKHJlc3VsdCAmJiAhcmVzdWx0LnN1Y2Nlc3Mg
JiYgKHJlc3VsdC5lcnJvciA/PyAnJykuc3RhcnRzV2l0aCgnWHJheSBwcm9jZXNzIGV4aXRlZCcp
KSB7CisgICAgICAgIG1lc3NhZ2VBcGkuZXJyb3IodCgncGFnZXMueHJheS5yZWxheS5jb25maWdS
ZWplY3RlZCcpKTsKKyAgICAgICAgcmV0dXJuOworICAgICAgfQorICAgICAgbGV0IHRlc3RVcmwg
PSAnJzsKKyAgICAgIHRyeSB7CisgICAgICAgIHRlc3RVcmwgPSAoYXdhaXQgZmV0Y2hYcmF5Q29u
ZmlnKCkpLm91dGJvdW5kVGVzdFVybCA/PyAnJzsKKyAgICAgIH0gY2F0Y2ggeworICAgICAgICBt
ZXNzYWdlQXBpLmVycm9yKHQoJ3BhZ2VzLnhyYXkucmVsYXkuZmFpbCcpKTsKKyAgICAgICAgcmV0
dXJuOworICAgICAgfQorICAgICAgY29uc3QgbmV4dCA9IGFwcGx5UmVsYXkoY29uZmlnLCBvYiwg
c2VsZWN0ZWQpOworICAgICAgY29uc3QgbXNnID0gYXdhaXQgSHR0cFV0aWwucG9zdCgnL3BhbmVs
L2FwaS94cmF5L3VwZGF0ZScsIHsKKyAgICAgICAgeHJheVNldHRpbmc6IEpTT04uc3RyaW5naWZ5
KG5leHQsIG51bGwsIDIpLAorICAgICAgICBvdXRib3VuZFRlc3RVcmw6IHRlc3RVcmwsCisgICAg
ICB9KTsKKyAgICAgIGlmICghbXNnLnN1Y2Nlc3MpIHJldHVybjsKKyAgICAgIGlmIChyZXN1bHQg
JiYgIXJlc3VsdC5zdWNjZXNzKSBtZXNzYWdlQXBpLndhcm5pbmcodCgncGFnZXMueHJheS5yZWxh
eS5hZGRlZEJ1dEZhaWxlZCcpKTsKKyAgICAgIGVsc2UgbWVzc2FnZUFwaS5zdWNjZXNzKHQoJ3Bh
Z2VzLnhyYXkucmVsYXkuYWRkZWQnKSk7CisgICAgICBvbkRvbmUoKTsKKyAgICAgIG9uQ2xvc2Uo
KTsKKyAgICB9IGZpbmFsbHkgeworICAgICAgc2V0U2F2aW5nKGZhbHNlKTsKKyAgICB9CisgIH07
CisKKyAgcmV0dXJuICgKKyAgICA8TW9kYWwKKyAgICAgIG9wZW49e29wZW59CisgICAgICB0aXRs
ZT17dCgncGFnZXMueHJheS5yZWxheS50aXRsZScpfQorICAgICAgb25DYW5jZWw9e29uQ2xvc2V9
CisgICAgICBvbk9rPXsoKSA9PiB2b2lkIG9uT2soKX0KKyAgICAgIG9rVGV4dD17dCgncGFnZXMu
eHJheS5yZWxheS5hZGQnKX0KKyAgICAgIGNhbmNlbFRleHQ9e3QoJ2Nsb3NlJyl9CisgICAgICBv
a0J1dHRvblByb3BzPXt7IGRpc2FibGVkOiAhaXNWYWxpZCB9fQorICAgICAgY29uZmlybUxvYWRp
bmc9e3NhdmluZ30KKyAgICAgIG1hc2tDbG9zYWJsZT17ZmFsc2V9CisgICAgICBkZXN0cm95T25I
aWRkZW4KKyAgICA+CisgICAgICB7Y29udGV4dEhvbGRlcn0KKyAgICAgIDxBbGVydCB0eXBlPSJp
bmZvIiBzaG93SWNvbiB0aXRsZT17dCgncGFnZXMueHJheS5yZWxheS5kZXNjJyl9IHN0eWxlPXt7
IG1hcmdpbkJvdHRvbTogMTIgfX0gLz4KKyAgICAgIDxGb3JtIGxheW91dD0idmVydGljYWwiPgor
ICAgICAgICA8Rm9ybS5JdGVtIGxhYmVsPXt0KCdwYWdlcy54cmF5LnJlbGF5LmxpbmsnKX0+Cisg
ICAgICAgICAgPElucHV0LlRleHRBcmVhCisgICAgICAgICAgICB2YWx1ZT17bGlua30KKyAgICAg
ICAgICAgIGF1dG9TaXplPXt7IG1pblJvd3M6IDMsIG1heFJvd3M6IDYgfX0KKyAgICAgICAgICAg
IHBsYWNlaG9sZGVyPSJ2bGVzczovLyB2bWVzczovLyB0cm9qYW46Ly8gc3M6Ly8gaHlzdGVyaWEy
Oi8vIgorICAgICAgICAgICAgb25DaGFuZ2U9eyhlKSA9PiB7CisgICAgICAgICAgICAgIHNldExp
bmsoZS50YXJnZXQudmFsdWUpOworICAgICAgICAgICAgICBwYXJzZUxpbmsoZS50YXJnZXQudmFs
dWUpOworICAgICAgICAgICAgfX0KKyAgICAgICAgICAvPgorICAgICAgICAgIHtsaW5rLnRyaW0o
KSAhPT0gJycgJiYgIW91dGJvdW5kICYmICgKKyAgICAgICAgICAgIDxUeXBvZ3JhcGh5LlRleHQg
dHlwZT0iZGFuZ2VyIj57dCgncGFnZXMueHJheS5yZWxheS5iYWRMaW5rJyl9PC9UeXBvZ3JhcGh5
LlRleHQ+CisgICAgICAgICAgKX0KKyAgICAgICAgICB7b3V0Ym91bmQgJiYgKAorICAgICAgICAg
ICAgPFNwYWNlIHNpemU9ezR9IHdyYXAgc3R5bGU9e3sgbWFyZ2luVG9wOiA2IH19PgorICAgICAg
ICAgICAgICA8VGFnIGNvbG9yPSJwdXJwbGUiPntTdHJpbmcob3V0Ym91bmQucHJvdG9jb2wgPz8g
JycpfTwvVGFnPgorICAgICAgICAgICAgICB7dHlwZW9mIHN0cmVhbT8ubmV0d29yayA9PT0gJ3N0
cmluZycgJiYgPFRhZyBjb2xvcj0iYmx1ZSI+e3N0cmVhbS5uZXR3b3JrfTwvVGFnPn0KKyAgICAg
ICAgICAgICAge3R5cGVvZiBzdHJlYW0/LnNlY3VyaXR5ID09PSAnc3RyaW5nJyAmJiBzdHJlYW0u
c2VjdXJpdHkgIT09ICdub25lJyAmJiAoCisgICAgICAgICAgICAgICAgPFRhZyBjb2xvcj0iZ3Jl
ZW4iPntzdHJlYW0uc2VjdXJpdHl9PC9UYWc+CisgICAgICAgICAgICAgICl9CisgICAgICAgICAg
ICAgIHtzZXJ2ZXIgJiYgKAorICAgICAgICAgICAgICAgIDxUeXBvZ3JhcGh5LlRleHQ+CisgICAg
ICAgICAgICAgICAgICB7c2VydmVyLmFkZHJlc3N9OntzZXJ2ZXIucG9ydH0KKyAgICAgICAgICAg
ICAgICA8L1R5cG9ncmFwaHkuVGV4dD4KKyAgICAgICAgICAgICAgKX0KKyAgICAgICAgICAgIDwv
U3BhY2U+CisgICAgICAgICAgKX0KKyAgICAgICAgPC9Gb3JtLkl0ZW0+CisKKyAgICAgICAge3Rs
cyAmJiAoCisgICAgICAgICAgPEZvcm0uSXRlbSBsYWJlbD17dCgncGFnZXMueHJheS5yZWxheS5j
ZXJ0Jyl9PgorICAgICAgICAgICAge2luc2VjdXJlICYmICgKKyAgICAgICAgICAgICAgPEFsZXJ0
CisgICAgICAgICAgICAgICAgdHlwZT0id2FybmluZyIKKyAgICAgICAgICAgICAgICBzaG93SWNv
bgorICAgICAgICAgICAgICAgIHN0eWxlPXt7IG1hcmdpbkJvdHRvbTogNiB9fQorICAgICAgICAg
ICAgICAgIHRpdGxlPXt0KGlzVWRwID8gJ3BhZ2VzLnhyYXkucmVsYXkuaW5zZWN1cmVVZHBIaW50
JyA6ICdwYWdlcy54cmF5LnJlbGF5Lmluc2VjdXJlSGludCcpfQorICAgICAgICAgICAgICAvPgor
ICAgICAgICAgICAgKX0KKyAgICAgICAgICAgIDxTcGFjZSB3cmFwPgorICAgICAgICAgICAgICB7
IWlzVWRwICYmICgKKyAgICAgICAgICAgICAgICA8QnV0dG9uCisgICAgICAgICAgICAgICAgICBz
aXplPSJzbWFsbCIKKyAgICAgICAgICAgICAgICAgIGljb249ezxTYWZldHlDZXJ0aWZpY2F0ZU91
dGxpbmVkIGFyaWEtaGlkZGVuIC8+fQorICAgICAgICAgICAgICAgICAgbG9hZGluZz17Y2VydExv
YWRpbmd9CisgICAgICAgICAgICAgICAgICBvbkNsaWNrPXsoKSA9PiBvdXRib3VuZCAmJiB2b2lk
IGZldGNoQ2VydChvdXRib3VuZCl9CisgICAgICAgICAgICAgICAgPgorICAgICAgICAgICAgICAg
ICAge3QoJ3BhZ2VzLnhyYXkucmVsYXkuZmV0Y2hDZXJ0Jyl9CisgICAgICAgICAgICAgICAgPC9C
dXR0b24+CisgICAgICAgICAgICAgICl9CisgICAgICAgICAgICAgIHtjZXJ0ICYmICgKKyAgICAg
ICAgICAgICAgICA8VGFnIGNvbG9yPXtjZXJ0LnZhbGlkID8gJ2dyZWVuJyA6ICdvcmFuZ2UnfT4K
KyAgICAgICAgICAgICAgICAgIHt0KGNlcnQudmFsaWQgPyAncGFnZXMueHJheS5yZWxheS5jZXJ0
VmFsaWQnIDogJ3BhZ2VzLnhyYXkucmVsYXkuY2VydFBpbm5lZCcpfQorICAgICAgICAgICAgICAg
IDwvVGFnPgorICAgICAgICAgICAgICApfQorICAgICAgICAgICAgPC9TcGFjZT4KKyAgICAgICAg
ICAgIDxJbnB1dAorICAgICAgICAgICAgICBzdHlsZT17eyBtYXJnaW5Ub3A6IDYgfX0KKyAgICAg
ICAgICAgICAgcHJlZml4PSJTSEEyNTYiCisgICAgICAgICAgICAgIHBsYWNlaG9sZGVyPXt0KCdw
YWdlcy54cmF5LnJlbGF5LnBpblBsYWNlaG9sZGVyJyl9CisgICAgICAgICAgICAgIHZhbHVlPXtw
aW59CisgICAgICAgICAgICAgIG9uQ2hhbmdlPXsoZSkgPT4KKyAgICAgICAgICAgICAgICBzZXRP
dXRib3VuZCgocHJldikgPT4gKHByZXYgPyB3aXRoUGluKHByZXYsIGUudGFyZ2V0LnZhbHVlLnRy
aW0oKSkgOiBwcmV2KSkKKyAgICAgICAgICAgICAgfQorICAgICAgICAgICAgLz4KKyAgICAgICAg
ICAgIHtjZXJ0ICYmICgKKyAgICAgICAgICAgICAgPFR5cG9ncmFwaHkuVGV4dCB0eXBlPSJzZWNv
bmRhcnkiIHN0eWxlPXt7IGZvbnRTaXplOiAxMiB9fT4KKyAgICAgICAgICAgICAgICB7Y2VydC5k
bnNOYW1lcyB8fCBjZXJ0LnN1YmplY3R9IMK3IHt0KCdwYWdlcy54cmF5LnJlbGF5LmNlcnRFeHBp
cmUnKX17JyAnfQorICAgICAgICAgICAgICAgIHtuZXcgRGF0ZShjZXJ0Lm5vdEFmdGVyKS50b0xv
Y2FsZURhdGVTdHJpbmcoKX0KKyAgICAgICAgICAgICAgPC9UeXBvZ3JhcGh5LlRleHQ+CisgICAg
ICAgICAgICApfQorICAgICAgICAgICAge2NlcnRFcnJvciAmJiAoCisgICAgICAgICAgICAgIDxk
aXY+CisgICAgICAgICAgICAgICAgPFR5cG9ncmFwaHkuVGV4dCB0eXBlPSJkYW5nZXIiPntjZXJ0
RXJyb3J9PC9UeXBvZ3JhcGh5LlRleHQ+CisgICAgICAgICAgICAgIDwvZGl2PgorICAgICAgICAg
ICAgKX0KKyAgICAgICAgICA8L0Zvcm0uSXRlbT4KKyAgICAgICAgKX0KKworICAgICAgICA8Rm9y
bS5JdGVtCisgICAgICAgICAgbGFiZWw9e3QoJ3BhZ2VzLnhyYXkub3V0Ym91bmQudGFnJyl9Cisg
ICAgICAgICAgdmFsaWRhdGVTdGF0dXM9e2R1cGxpY2F0ZVRhZyA/ICd3YXJuaW5nJyA6IHVuZGVm
aW5lZH0KKyAgICAgICAgICBoZWxwPXtkdXBsaWNhdGVUYWcgPyB0KCdwYWdlcy54cmF5LnJlbGF5
LmR1cFRhZycpIDogdW5kZWZpbmVkfQorICAgICAgICA+CisgICAgICAgICAgPElucHV0IHZhbHVl
PXt0YWd9IHBsYWNlaG9sZGVyPSJyZWxheS11cyIgb25DaGFuZ2U9eyhlKSA9PiBzZXRUYWcoZS50
YXJnZXQudmFsdWUudHJpbSgpKX0gLz4KKyAgICAgICAgPC9Gb3JtLkl0ZW0+CisKKyAgICAgICAg
PEZvcm0uSXRlbQorICAgICAgICAgIGxhYmVsPXt0KCdwYWdlcy54cmF5LnJlbGF5LmluYm91bmRz
Jyl9CisgICAgICAgICAgaGVscD17CisgICAgICAgICAgICBtb3ZlZEluYm91bmRzLmxlbmd0aCA+
IDAKKyAgICAgICAgICAgICAgPyBgJHt0KCdwYWdlcy54cmF5LnJlbGF5LnJlcGxhY2VIaW50Jyl9
ICR7bW92ZWRJbmJvdW5kcy5qb2luKCcsICcpfWAKKyAgICAgICAgICAgICAgOiB1bmRlZmluZWQK
KyAgICAgICAgICB9CisgICAgICAgID4KKyAgICAgICAgICA8U2VsZWN0CisgICAgICAgICAgICBt
b2RlPSJtdWx0aXBsZSIKKyAgICAgICAgICAgIHZhbHVlPXtzZWxlY3RlZH0KKyAgICAgICAgICAg
IG9uQ2hhbmdlPXsodjogc3RyaW5nW10pID0+IHNldFNlbGVjdGVkKHYpfQorICAgICAgICAgICAg
cGxhY2Vob2xkZXI9e3QoJ3BhZ2VzLnhyYXkucmVsYXkuaW5ib3VuZHNIaW50Jyl9CisgICAgICAg
ICAgICBvcHRpb25zPXtpbmJvdW5kVGFncworICAgICAgICAgICAgICAuZmlsdGVyKChpblRhZykg
PT4gaW5UYWcgJiYgaW5UYWcgIT09ICdhcGknKQorICAgICAgICAgICAgICAubWFwKChpblRhZykg
PT4gKHsgbGFiZWw6IGluVGFnLCB2YWx1ZTogaW5UYWcgfSkpfQorICAgICAgICAgIC8+CisgICAg
ICAgIDwvRm9ybS5JdGVtPgorCisgICAgICAgIDxGb3JtLkl0ZW0gbGFiZWw9e3QoJ3BhZ2VzLnhy
YXkucmVsYXkudGVzdCcpfT4KKyAgICAgICAgICA8U3BhY2Ugd3JhcD4KKyAgICAgICAgICAgIDxC
dXR0b24KKyAgICAgICAgICAgICAgaWNvbj17PFRodW5kZXJib2x0T3V0bGluZWQgYXJpYS1oaWRk
ZW4gLz59CisgICAgICAgICAgICAgIGxvYWRpbmc9e3Rlc3Rpbmd9CisgICAgICAgICAgICAgIGRp
c2FibGVkPXshb3V0Ym91bmR9CisgICAgICAgICAgICAgIG9uQ2xpY2s9eygpID0+IHZvaWQgcnVu
VGVzdCgpfQorICAgICAgICAgICAgPgorICAgICAgICAgICAgICB7dCgncGFnZXMueHJheS5yZWxh
eS50ZXN0Tm93Jyl9CisgICAgICAgICAgICA8L0J1dHRvbj4KKyAgICAgICAgICAgIHt0ZXN0ICYm
CisgICAgICAgICAgICAgICh0ZXN0LnN1Y2Nlc3MgPyAoCisgICAgICAgICAgICAgICAgPFRhZyBj
b2xvcj17ZGVsYXlDb2xvcih0ZXN0LmRlbGF5KX0+e3Rlc3QuZGVsYXl9IG1zPC9UYWc+CisgICAg
ICAgICAgICAgICkgOiAoCisgICAgICAgICAgICAgICAgPFRhZyBjb2xvcj0icmVkIj57dCgncGFn
ZXMueHJheS5yZWxheS5mYWlsJyl9PC9UYWc+CisgICAgICAgICAgICAgICkpfQorICAgICAgICAg
IDwvU3BhY2U+CisgICAgICAgICAge3Rlc3QgJiYgIXRlc3Quc3VjY2VzcyAmJiB0ZXN0LmVycm9y
ICYmICgKKyAgICAgICAgICAgIDxkaXY+CisgICAgICAgICAgICAgIDxUeXBvZ3JhcGh5LlRleHQg
dHlwZT0iZGFuZ2VyIiBzdHlsZT17eyB3b3JkQnJlYWs6ICdicmVhay1hbGwnIH19PgorICAgICAg
ICAgICAgICAgIHt0ZXN0LmVycm9yfQorICAgICAgICAgICAgICA8L1R5cG9ncmFwaHkuVGV4dD4K
KyAgICAgICAgICAgIDwvZGl2PgorICAgICAgICAgICl9CisgICAgICAgIDwvRm9ybS5JdGVtPgor
ICAgICAgPC9Gb3JtPgorICAgIDwvTW9kYWw+CisgICk7Cit9CmRpZmYgLS1naXQgYS9mcm9udGVu
ZC9zcmMvcm91dGVzL3BhbmVsUm91dGVzLnRzeCBiL2Zyb250ZW5kL3NyYy9yb3V0ZXMvcGFuZWxS
b3V0ZXMudHN4CmluZGV4IGIwMDNhMTEuLjYzZWEzYmUgMTAwNjQ0Ci0tLSBhL2Zyb250ZW5kL3Ny
Yy9yb3V0ZXMvcGFuZWxSb3V0ZXMudHN4CisrKyBiL2Zyb250ZW5kL3NyYy9yb3V0ZXMvcGFuZWxS
b3V0ZXMudHN4CkBAIC0zLDcgKzMsNiBAQCBpbXBvcnQgdHlwZSB7IENvbXBvbmVudFR5cGUgfSBm
cm9tICdyZWFjdCc7CiBpbXBvcnQgewogICBBcGlPdXRsaW5lZCwKICAgQ2x1c3Rlck91dGxpbmVk
LAotICBDcm93bk91dGxpbmVkLAogICBEYXNoYm9hcmRPdXRsaW5lZCwKICAgRXhwb3J0T3V0bGlu
ZWQsCiAgIEdsb2JhbE91dGxpbmVkLApAQCAtMjQsNyArMjMsNiBAQCBjb25zdCBIb3N0c1BhZ2Ug
PSBsYXp5KCgpID0+IGltcG9ydCgnQC9wYWdlcy9ob3N0cy9Ib3N0c1BhZ2UnKSk7CiBjb25zdCBT
ZXR0aW5nc1BhZ2UgPSBsYXp5KCgpID0+IGltcG9ydCgnQC9wYWdlcy9zZXR0aW5ncy9TZXR0aW5n
c1BhZ2UnKSk7CiBjb25zdCBYcmF5UGFnZSA9IGxhenkoKCkgPT4gaW1wb3J0KCdAL3BhZ2VzL3hy
YXkvWHJheVBhZ2UnKSk7CiBjb25zdCBBcGlEb2NzUGFnZSA9IGxhenkoKCkgPT4gaW1wb3J0KCdA
L3BhZ2VzL2FwaS1kb2NzL0FwaURvY3NQYWdlJykpOwotY29uc3QgU3BvbnNvcnNQYWdlID0gbGF6
eSgoKSA9PiBpbXBvcnQoJ0AvcGFnZXMvc3BvbnNvcnMvU3BvbnNvcnNQYWdlJykpOwogCiBleHBv
cnQgaW50ZXJmYWNlIFBhbmVsUm91dGUgewogICBwYXRoOiBzdHJpbmc7CkBAIC00Nyw3ICs0NSw2
IEBAIGV4cG9ydCBjb25zdCBQQU5FTF9ST1VURVM6IFBhbmVsUm91dGVbXSA9IFsKICAgeyBwYXRo
OiAnL3NldHRpbmdzJywgdGl0bGVLZXk6ICdtZW51LnNldHRpbmdzJywgaWNvbjogU2V0dGluZ091
dGxpbmVkLCBjb21wb25lbnQ6IFNldHRpbmdzUGFnZSB9LAogICB7IHBhdGg6ICcveHJheScsIHRp
dGxlS2V5OiAnbWVudS54cmF5JywgaWNvbjogVG9vbE91dGxpbmVkLCBjb21wb25lbnQ6IFhyYXlQ
YWdlIH0sCiAgIHsgcGF0aDogJy9hcGktZG9jcycsIHRpdGxlS2V5OiAnbWVudS5hcGlEb2NzJywg
aWNvbjogQXBpT3V0bGluZWQsIGNvbXBvbmVudDogQXBpRG9jc1BhZ2UgfSwKLSAgeyBwYXRoOiAn
L3Nwb25zb3JzJywgdGl0bGVLZXk6ICdtZW51LnNwb25zb3JzJywgaWNvbjogQ3Jvd25PdXRsaW5l
ZCwgY29tcG9uZW50OiBTcG9uc29yc1BhZ2UgfSwKIF07CiAKIGV4cG9ydCBjb25zdCBQQU5FTF9S
T1VURV9QQVRIUyA9IFBBTkVMX1JPVVRFUy5tYXAoKHJvdXRlKSA9PiByb3V0ZS5wYXRoKTsKZGlm
ZiAtLWdpdCBhL2Zyb250ZW5kL3NyYy90ZXN0L292ZXJ2aWV3LXVwZGF0ZS10YWcta2V5Ym9hcmQu
dGVzdC50c3ggYi9mcm9udGVuZC9zcmMvdGVzdC9vdmVydmlldy11cGRhdGUtdGFnLWtleWJvYXJk
LnRlc3QudHN4CmluZGV4IDkzZWU2NDUuLmVjZGFlODYgMTAwNjQ0Ci0tLSBhL2Zyb250ZW5kL3Ny
Yy90ZXN0L292ZXJ2aWV3LXVwZGF0ZS10YWcta2V5Ym9hcmQudGVzdC50c3gKKysrIGIvZnJvbnRl
bmQvc3JjL3Rlc3Qvb3ZlcnZpZXctdXBkYXRlLXRhZy1rZXlib2FyZC50ZXN0LnRzeApAQCAtMjgs
NiArMjgsNyBAQCBkZXNjcmliZSgnT3ZlcnZpZXdBY3Rpb25CYXIgdXBkYXRlIHRhZycsICgpID0+
IHsKICAgICAgICAgb25PcGVuQW1uZXppYVdHTG9ncz17bm9vcH0KICAgICAgICAgb25PcGVuQ29u
ZmlnPXtub29wfQogICAgICAgICBvbk9wZW5CYWNrdXA9e25vb3B9CisgICAgICAgIG9uT3BlbkRv
bWFpbj17bm9vcH0KICAgICAgICAgb25PcGVuU3lzdGVtSGlzdG9yeT17bm9vcH0KICAgICAgICAg
b25PcGVuWHJheU1ldHJpY3M9e25vb3B9CiAgICAgICAgIG9uT3BlblBhbmVsVXBkYXRlPXtvbk9w
ZW5QYW5lbFVwZGF0ZX0KZGlmZiAtLWdpdCBhL2ludGVybmFsL2RhdGFiYXNlL2RiLmdvIGIvaW50
ZXJuYWwvZGF0YWJhc2UvZGIuZ28KaW5kZXggMzY1NjkzNi4uZmIzMTEyMiAxMDA2NDQKLS0tIGEv
aW50ZXJuYWwvZGF0YWJhc2UvZGIuZ28KKysrIGIvaW50ZXJuYWwvZGF0YWJhc2UvZGIuZ28KQEAg
LTE3MzcsNiArMTczNywxMCBAQCBmdW5jIHJ1blNlZWRlcnMoaXNVc2Vyc0VtcHR5IGJvb2wpIGVy
cm9yIHsKIAkJcmV0dXJuIGVycgogCX0KIAorCWlmIGVyciA6PSBub3JtYWxpemVJbmJvdW5kUGlu
bmVkUGVlckNlcnRTdHJpbmdzKCk7IGVyciAhPSBuaWwgeworCQlyZXR1cm4gZXJyCisJfQorCiAJ
Ly8gSWRlbXBvdGVudCwgbm90IHNlZWRlci1nYXRlZDogYmFkIHZhbHVlcyBjYW4gcmUtZW50ZXIg
dmlhIGEgcmVzdG9yZWQKIAkvLyBiYWNrdXAsIHNvIHJlLWNoZWNrIG9uIGV2ZXJ5IHN0YXJ0Lgog
CXJldHVybiBub3JtYWxpemVTZXR0aW5nUGF0aHMoKQpkaWZmIC0tZ2l0IGEvaW50ZXJuYWwvZGF0
YWJhc2UvcmVsYXlfY29tcGF0LmdvIGIvaW50ZXJuYWwvZGF0YWJhc2UvcmVsYXlfY29tcGF0Lmdv
Cm5ldyBmaWxlIG1vZGUgMTAwNjQ0CmluZGV4IDAwMDAwMDAuLjhiYzk3YWYKLS0tIC9kZXYvbnVs
bAorKysgYi9pbnRlcm5hbC9kYXRhYmFzZS9yZWxheV9jb21wYXQuZ28KQEAgLTAsMCArMSw1MiBA
QAorcGFja2FnZSBkYXRhYmFzZQorCitpbXBvcnQgKAorCSJlbmNvZGluZy9qc29uIgorCSJsb2ci
CisJInN0cmluZ3MiCisKKwkiZ2l0aHViLmNvbS9taHNhbmFlaS8zeC11aS92My9pbnRlcm5hbC9k
YXRhYmFzZS9tb2RlbCIKKykKKworLy8gbm9ybWFsaXplSW5ib3VuZFBpbm5lZFBlZXJDZXJ0U3Ry
aW5ncyBjb252ZXJ0cyB0bHNTZXR0aW5ncy5zZXR0aW5ncy5waW5uZWRQZWVyQ2VydFNoYTI1Ngor
Ly8gc3RvcmVkIGFzIGEgY29tbWEgc2VwYXJhdGVkIHN0cmluZyAod3JpdHRlbiBieSBwYXRjaGVk
IDIueCBwYW5lbHMpIGludG8gdGhlCisvLyBbXXN0cmluZyBzaGFwZSB2MyBleHBlY3RzLiBJZGVt
cG90ZW50LCBzbyBpdCBydW5zIG9uIGV2ZXJ5IHN0YXJ0IGFuZCBhbHNvCisvLyBmaXhlcyB2YWx1
ZXMgdGhhdCBjb21lIGJhY2sgdGhyb3VnaCBhIHJlc3RvcmVkIGJhY2t1cC4KK2Z1bmMgbm9ybWFs
aXplSW5ib3VuZFBpbm5lZFBlZXJDZXJ0U3RyaW5ncygpIGVycm9yIHsKKwl2YXIgaW5ib3VuZHMg
W11tb2RlbC5JbmJvdW5kCisJaWYgZXJyIDo9IGRiLlNlbGVjdCgiaWQiLCAic3RyZWFtX3NldHRp
bmdzIikuRmluZCgmaW5ib3VuZHMpLkVycm9yOyBlcnIgIT0gbmlsIHsKKwkJcmV0dXJuIGVycgor
CX0KKwlmb3IgXywgaW5ib3VuZCA6PSByYW5nZSBpbmJvdW5kcyB7CisJCWlmICFzdHJpbmdzLkNv
bnRhaW5zKGluYm91bmQuU3RyZWFtU2V0dGluZ3MsICJwaW5uZWRQZWVyQ2VydFNoYTI1NiIpIHsK
KwkJCWNvbnRpbnVlCisJCX0KKwkJdmFyIHN0cmVhbSBtYXBbc3RyaW5nXWFueQorCQlpZiBlcnIg
Oj0ganNvbi5Vbm1hcnNoYWwoW11ieXRlKGluYm91bmQuU3RyZWFtU2V0dGluZ3MpLCAmc3RyZWFt
KTsgZXJyICE9IG5pbCB7CisJCQljb250aW51ZQorCQl9CisJCXRscywgXyA6PSBzdHJlYW1bInRs
c1NldHRpbmdzIl0uKG1hcFtzdHJpbmddYW55KQorCQlzZXR0aW5ncywgXyA6PSB0bHNbInNldHRp
bmdzIl0uKG1hcFtzdHJpbmddYW55KQorCQlyYXcsIG9rIDo9IHNldHRpbmdzWyJwaW5uZWRQZWVy
Q2VydFNoYTI1NiJdLihzdHJpbmcpCisJCWlmICFvayB7CisJCQljb250aW51ZQorCQl9CisJCXBp
bnMgOj0gW11zdHJpbmd7fQorCQlmb3IgXywgcCA6PSByYW5nZSBzdHJpbmdzLlNwbGl0KHJhdywg
IiwiKSB7CisJCQlpZiBwID0gc3RyaW5ncy5UcmltU3BhY2UocCk7IHAgIT0gIiIgeworCQkJCXBp
bnMgPSBhcHBlbmQocGlucywgcCkKKwkJCX0KKwkJfQorCQlzZXR0aW5nc1sicGlubmVkUGVlckNl
cnRTaGEyNTYiXSA9IHBpbnMKKwkJb3V0LCBlcnIgOj0ganNvbi5NYXJzaGFsSW5kZW50KHN0cmVh
bSwgIiIsICIgICIpCisJCWlmIGVyciAhPSBuaWwgeworCQkJY29udGludWUKKwkJfQorCQlpZiBl
cnIgOj0gZGIuTW9kZWwoJm1vZGVsLkluYm91bmR7fSkuV2hlcmUoImlkID0gPyIsIGluYm91bmQu
SWQpLgorCQkJVXBkYXRlKCJzdHJlYW1fc2V0dGluZ3MiLCBzdHJpbmcob3V0KSkuRXJyb3I7IGVy
ciAhPSBuaWwgeworCQkJcmV0dXJuIGVycgorCQl9CisJCWxvZy5QcmludGYoIlBpbm5lZFBlZXJD
ZXJ0Rml4OiBjb252ZXJ0ZWQgcGluIHN0cmluZyB0byBsaXN0IGZvciBpbmJvdW5kICVkIiwgaW5i
b3VuZC5JZCkKKwl9CisJcmV0dXJuIG5pbAorfQpkaWZmIC0tZ2l0IGEvaW50ZXJuYWwvc3ViL3Nl
cnZpY2UuZ28gYi9pbnRlcm5hbC9zdWIvc2VydmljZS5nbwppbmRleCBiMmFhYWVhLi5kNWQ4NjZm
IDEwMDY0NAotLS0gYS9pbnRlcm5hbC9zdWIvc2VydmljZS5nbworKysgYi9pbnRlcm5hbC9zdWIv
c2VydmljZS5nbwpAQCAtOTgyLDYgKzk4MiwxMSBAQCBmdW5jIChzICpTdWJTZXJ2aWNlKSBnZW5U
dWljTGluayhpbmJvdW5kICptb2RlbC5JbmJvdW5kLCBlbWFpbCBzdHJpbmcpIHN0cmluZyB7CiAJ
CXBhcmFtc1sidWRwX3JlbGF5X21vZGUiXSA9IGluc3QuVURQUmVsYXlNb2RlCiAJfQogCXBhcmFt
c1siYWxsb3dfaW5zZWN1cmUiXSA9ICIwIgorCS8vIFNlbGYtc2lnbmVkIGNlcnRzIGZyb20gdGhl
IHByb3RvY29sIHRlbXBsYXRlcyBjYW5ub3QgYmUgdmVyaWZpZWQsIGFuZCBUVUlDCisJLy8gbGlu
a3MgaGF2ZSBubyBwaW4gcGFyYW1ldGVyLCBzbyB0aG9zZSBsaW5rcyBtdXN0IHNraXAgdmVyaWZp
Y2F0aW9uLgorCWlmIHN0cmluZ3MuQ29udGFpbnMoaW5zdC5DZXJ0aWZpY2F0ZSwgIi9jZXJ0cy9z
ZWxmc2lnbmVkLSIpIHsKKwkJcGFyYW1zWyJhbGxvd19pbnNlY3VyZSJdID0gIjEiCisJfQogCiAJ
c3RyZWFtIDo9IHVubWFyc2hhbFN0cmVhbVNldHRpbmdzKGluYm91bmQuU3RyZWFtU2V0dGluZ3Mp
CiAJZXh0ZXJuYWxQcm94aWVzLCBfIDo9IHN0cmVhbVsiZXh0ZXJuYWxQcm94eSJdLihbXWFueSkK
ZGlmZiAtLWdpdCBhL2ludGVybmFsL3dlYi9jb250cm9sbGVyL2luYm91bmQuZ28gYi9pbnRlcm5h
bC93ZWIvY29udHJvbGxlci9pbmJvdW5kLmdvCmluZGV4IDdkYjk4MmEuLmI1ZTZlNDEgMTAwNjQ0
Ci0tLSBhL2ludGVybmFsL3dlYi9jb250cm9sbGVyL2luYm91bmQuZ28KKysrIGIvaW50ZXJuYWwv
d2ViL2NvbnRyb2xsZXIvaW5ib3VuZC5nbwpAQCAtMTg5LDYgKzE4OSw5IEBAIGZ1bmMgKGEgKklu
Ym91bmRDb250cm9sbGVyKSBhZGRJbmJvdW5kKGMgKmdpbi5Db250ZXh0KSB7CiAJCXJldHVybgog
CX0KIAlqc29uTXNnT2JqKGMsIEkxOG5XZWIoYywgInBhZ2VzLmluYm91bmRzLnRvYXN0cy5pbmJv
dW5kQ3JlYXRlU3VjY2VzcyIpLCBpbmJvdW5kLCBuaWwpCisJaWYgaW5ib3VuZCAhPSBuaWwgJiYg
aW5ib3VuZC5Ob2RlSUQgPT0gbmlsIHsKKwkJZ28gc2VydmljZS5PcGVuRmlyZXdhbGxQb3J0KGlu
Ym91bmQuTGlzdGVuLCBpbmJvdW5kLlBvcnQsIHN0cmluZyhpbmJvdW5kLlByb3RvY29sKSkKKwl9
CiAJaWYgbmVlZFJlc3RhcnQgewogCQlhLnhyYXlTZXJ2aWNlLlNldFRvTmVlZFJlc3RhcnQoKQog
CX0KQEAgLTI2OSw2ICsyNzIsOSBAQCBmdW5jIChhICpJbmJvdW5kQ29udHJvbGxlcikgdXBkYXRl
SW5ib3VuZChjICpnaW4uQ29udGV4dCkgewogCQlyZXR1cm4KIAl9CiAJanNvbk1zZ09iaihjLCBJ
MThuV2ViKGMsICJwYWdlcy5pbmJvdW5kcy50b2FzdHMuaW5ib3VuZFVwZGF0ZVN1Y2Nlc3MiKSwg
aW5ib3VuZCwgbmlsKQorCWlmIGluYm91bmQgIT0gbmlsICYmIGluYm91bmQuTm9kZUlEID09IG5p
bCB7CisJCWdvIHNlcnZpY2UuT3BlbkZpcmV3YWxsUG9ydChpbmJvdW5kLkxpc3RlbiwgaW5ib3Vu
ZC5Qb3J0LCBzdHJpbmcoaW5ib3VuZC5Qcm90b2NvbCkpCisJfQogCWlmIG5lZWRSZXN0YXJ0IHsK
IAkJYS54cmF5U2VydmljZS5TZXRUb05lZWRSZXN0YXJ0KCkKIAl9CmRpZmYgLS1naXQgYS9pbnRl
cm5hbC93ZWIvY29udHJvbGxlci9raXRfZG9tYWluLmdvIGIvaW50ZXJuYWwvd2ViL2NvbnRyb2xs
ZXIva2l0X2RvbWFpbi5nbwpuZXcgZmlsZSBtb2RlIDEwMDY0NAppbmRleCAwMDAwMDAwLi40Mjk1
MzI1Ci0tLSAvZGV2L251bGwKKysrIGIvaW50ZXJuYWwvd2ViL2NvbnRyb2xsZXIva2l0X2RvbWFp
bi5nbwpAQCAtMCwwICsxLDQ4IEBACitwYWNrYWdlIGNvbnRyb2xsZXIKKworaW1wb3J0ICgKKwki
ZXJyb3JzIgorCisJImdpdGh1Yi5jb20vZ2luLWdvbmljL2dpbiIKKworCSJnaXRodWIuY29tL21o
c2FuYWVpLzN4LXVpL3YzL2ludGVybmFsL3dlYi9zZXJ2aWNlIgorKQorCisvLyBraXRGYWlsIHJl
cG9ydHMgYSBmYWlsdXJlIHdpdGggdGhlIGVycm9yIHRleHQgYWxvbmUgYXMgdGhlIG1lc3NhZ2Uu
CitmdW5jIGtpdEZhaWwoYyAqZ2luLkNvbnRleHQsIGVyciBlcnJvcikgeyBqc29uTXNnKGMsIGVy
ci5FcnJvcigpLCBlcnJvcnMuTmV3KCIiKSkgfQorCitmdW5jIChhICpTZXJ2ZXJDb250cm9sbGVy
KSBraXRTZXJ2ZXJJUCgpIHN0cmluZyB7CisJaWYgc3QgOj0gYS5zZXJ2ZXJTZXJ2aWNlLkN1cnJl
bnRTdGF0dXMoKTsgc3QgIT0gbmlsIHsKKwkJcmV0dXJuIHN0LlB1YmxpY0lQLklQdjQKKwl9CisJ
cmV0dXJuICIiCit9CisKKy8vIGdldEtpdERvbWFpbiByZXR1cm5zIHRoZSBwYW5lbCBkb21haW4s
IGl0cyBjZXJ0aWZpY2F0ZSBhbmQgdGhlIGxhc3QgY2hhbmdlIGpvYi4KK2Z1bmMgKGEgKlNlcnZl
ckNvbnRyb2xsZXIpIGdldEtpdERvbWFpbihjICpnaW4uQ29udGV4dCkgeworCWpzb25PYmooYywg
KCZzZXJ2aWNlLktpdERvbWFpblNlcnZpY2V7fSkuSW5mbyhhLmtpdFNlcnZlcklQKCkpLCBuaWwp
Cit9CisKKy8vIGNoZWNrS2l0RG9tYWluIHJlc29sdmVzIGEgZG9tYWluIGFuZCB0ZWxscyB3aGV0
aGVyIGl0IHBvaW50cyBhdCB0aGlzIHNlcnZlci4KK2Z1bmMgKGEgKlNlcnZlckNvbnRyb2xsZXIp
IGNoZWNrS2l0RG9tYWluKGMgKmdpbi5Db250ZXh0KSB7CisJcmVzLCBlcnIgOj0gKCZzZXJ2aWNl
LktpdERvbWFpblNlcnZpY2V7fSkuQ2hlY2soYy5Qb3N0Rm9ybSgiZG9tYWluIiksIGEua2l0U2Vy
dmVySVAoKSkKKwlpZiBlcnIgIT0gbmlsIHsKKwkJa2l0RmFpbChjLCBlcnIpCisJCXJldHVybgor
CX0KKwlqc29uT2JqKGMsIHJlcywgbmlsKQorfQorCisvLyBzZXRLaXREb21haW4gcXVldWVzIGEg
ZG9tYWluIGNoYW5nZSBmb3IgdGhlIHgtdWkta2l0IHJvb3QgaGVscGVyLgorZnVuYyAoYSAqU2Vy
dmVyQ29udHJvbGxlcikgc2V0S2l0RG9tYWluKGMgKmdpbi5Db250ZXh0KSB7CisJZG9tYWluIDo9
IGMuUG9zdEZvcm0oImRvbWFpbiIpCisJaWYgZG9tYWluID09ICIiIHsKKwkJa2l0RmFpbChjLCBl
cnJvcnMuTmV3KCLor7fovpPlhaXln5/lkI0iKSkKKwkJcmV0dXJuCisJfQorCWlmIGVyciA6PSAo
JnNlcnZpY2UuS2l0RG9tYWluU2VydmljZXt9KS5TdWJtaXQoZG9tYWluKTsgZXJyICE9IG5pbCB7
CisJCWtpdEZhaWwoYywgZXJyKQorCQlyZXR1cm4KKwl9CisJanNvbk1zZyhjLCAi5bey5o+Q5Lqk
IiwgbmlsKQorfQpkaWZmIC0tZ2l0IGEvaW50ZXJuYWwvd2ViL2NvbnRyb2xsZXIvbGVnYWN5X2lt
cG9ydC5nbyBiL2ludGVybmFsL3dlYi9jb250cm9sbGVyL2xlZ2FjeV9pbXBvcnQuZ28KbmV3IGZp
bGUgbW9kZSAxMDA2NDQKaW5kZXggMDAwMDAwMC4uYTExMTU3MwotLS0gL2Rldi9udWxsCisrKyBi
L2ludGVybmFsL3dlYi9jb250cm9sbGVyL2xlZ2FjeV9pbXBvcnQuZ28KQEAgLTAsMCArMSwzNSBA
QAorcGFja2FnZSBjb250cm9sbGVyCisKK2ltcG9ydCAoCisJInRpbWUiCisKKwkiZ2l0aHViLmNv
bS9naW4tZ29uaWMvZ2luIgorCisJImdpdGh1Yi5jb20vbWhzYW5hZWkvM3gtdWkvdjMvaW50ZXJu
YWwvbG9nZ2VyIgorCSJnaXRodWIuY29tL21oc2FuYWVpLzN4LXVpL3YzL2ludGVybmFsL3dlYi9z
ZXJ2aWNlIgorKQorCisvLyBpbXBvcnRMZWdhY3lEQiBpbXBvcnRzIGEgZGF0YWJhc2UgZnJvbSBh
biBvbGRlciBwYW5lbCBhbmQgbWFrZXMgaXQgcnVuIG9uIHRoaXMKKy8vIG1hY2hpbmUgaW4gb25l
IHN0ZXA6IHRoZSByZWd1bGFyIGltcG9ydCAod2l0aCBpdHMgMi54IGRhdGEgbWlncmF0aW9uKSB0
YWtpbmcgdGhlCisvLyBvbGQgcGFuZWwncyBhZGRyZXNzIGFuZCBsb2dpbnMsIHRoZW4gbWlzc2lu
ZyBjZXJ0aWZpY2F0ZSBmaWxlcyBhcmUgcmVwbGFjZWQgYW5kCisvLyB0aGUgaW5ib3VuZCwgcGFu
ZWwgYW5kIHN1YnNjcmlwdGlvbiBwb3J0cyBhcmUgYWxsb3dlZCBpbiB0aGUgaG9zdCBmaXJld2Fs
bC4KK2Z1bmMgKGEgKlNlcnZlckNvbnRyb2xsZXIpIGltcG9ydExlZ2FjeURCKGMgKmdpbi5Db250
ZXh0KSB7CisJZmlsZSwgXywgZXJyIDo9IGMuUmVxdWVzdC5Gb3JtRmlsZSgiZGIiKQorCWlmIGVy
ciAhPSBuaWwgeworCQlqc29uTXNnKGMsIEkxOG5XZWIoYywgInBhZ2VzLmluZGV4LnJlYWREYXRh
YmFzZUVycm9yIiksIGVycikKKwkJcmV0dXJuCisJfQorCWRlZmVyIGZpbGUuQ2xvc2UoKQorCWtl
ZXBIb3N0U2V0dGluZ3MgOj0gYy5SZXF1ZXN0LkZvcm1WYWx1ZSgia2VlcEhvc3RTZXR0aW5ncyIp
ID09ICJ0cnVlIgorCWlmIGVyciA6PSBhLnNlcnZlclNlcnZpY2UuSW1wb3J0REIoZmlsZSwga2Vl
cEhvc3RTZXR0aW5ncyk7IGVyciAhPSBuaWwgeworCQlqc29uTXNnKGMsIEkxOG5XZWIoYywgInBh
Z2VzLmluZGV4LmltcG9ydERhdGFiYXNlRXJyb3IiKSwgZXJyKQorCQlyZXR1cm4KKwl9CisJcmVw
b3J0LCBlcnIgOj0gKCZzZXJ2aWNlLlJlbGF5U2VydmljZXt9KS5SZXBhaXJBZnRlckltcG9ydCgp
CisJaWYgZXJyICE9IG5pbCB7CisJCWxvZ2dlci5XYXJuaW5nZigibGVnYWN5IGltcG9ydDogcmVw
YWlyIGZhaWxlZDogJXYiLCBlcnIpCisJCXJlcG9ydCA9ICZzZXJ2aWNlLkxlZ2FjeUltcG9ydFJl
cG9ydHt9CisJfQorCV8gPSBhLnBhbmVsU2VydmljZS5SZXN0YXJ0UGFuZWwoMyAqIHRpbWUuU2Vj
b25kKQorCWpzb25PYmooYywgcmVwb3J0LCBuaWwpCit9CmRpZmYgLS1naXQgYS9pbnRlcm5hbC93
ZWIvY29udHJvbGxlci9yZWxheS5nbyBiL2ludGVybmFsL3dlYi9jb250cm9sbGVyL3JlbGF5Lmdv
Cm5ldyBmaWxlIG1vZGUgMTAwNjQ0CmluZGV4IDAwMDAwMDAuLjJlNzZiYjcKLS0tIC9kZXYvbnVs
bAorKysgYi9pbnRlcm5hbC93ZWIvY29udHJvbGxlci9yZWxheS5nbwpAQCAtMCwwICsxLDU2IEBA
CitwYWNrYWdlIGNvbnRyb2xsZXIKKworaW1wb3J0ICgKKwkic3RyY29udiIKKwkic3RyaW5ncyIK
KworCSJnaXRodWIuY29tL2dpbi1nb25pYy9naW4iCispCisKKy8vIGluaXRSZWxheVJvdXRlcyBy
ZWdpc3RlcnMgdGhlIG9uZS1jbGljayByZWxheSAvIHByb3RvY29sLXRlbXBsYXRlIGhlbHBlcnMK
Ky8vIHVuZGVyIC9wYW5lbC9hcGkveHJheS9yZWxheS4KK2Z1bmMgKGEgKlhyYXlTZXR0aW5nQ29u
dHJvbGxlcikgaW5pdFJlbGF5Um91dGVzKGcgKmdpbi5Sb3V0ZXJHcm91cCkgeworCXIgOj0gZy5H
cm91cCgiL3JlbGF5IikKKwlyLlBPU1QoIi9wZWVyQ2VydCIsIGEucmVsYXlQZWVyQ2VydCkKKwly
LlBPU1QoIi9zZWxmU2lnbmVkQ2VydCIsIGEucmVsYXlTZWxmU2lnbmVkQ2VydCkKKwlyLlBPU1Qo
Ii9mcmVlUG9ydHMiLCBhLnJlbGF5RnJlZVBvcnRzKQorfQorCisvLyByZWxheVBlZXJDZXJ0IHJl
cG9ydHMgdGhlIHJlbW90ZSBjZXJ0aWZpY2F0ZSBoYXNoIGFuZCB0cnVzdCBmb3IgYW4gU05JLCB1
c2VkIHRvCisvLyByZXBsYWNlIGEgbGluaydzIHJlbW92ZWQgYWxsb3dJbnNlY3VyZSB3aXRoIHBp
bm5lZFBlZXJDZXJ0U2hhMjU2IHdoZW4gbmVlZGVkLgorZnVuYyAoYSAqWHJheVNldHRpbmdDb250
cm9sbGVyKSByZWxheVBlZXJDZXJ0KGMgKmdpbi5Db250ZXh0KSB7CisJcG9ydCwgXyA6PSBzdHJj
b252LkF0b2koYy5Qb3N0Rm9ybSgicG9ydCIpKQorCXZhciBhbHBuIFtdc3RyaW5nCisJaWYgdiA6
PSBjLlBvc3RGb3JtKCJhbHBuIik7IHYgIT0gIiIgeworCQlhbHBuID0gc3RyaW5ncy5TcGxpdCh2
LCAiLCIpCisJfQorCWluZm8sIGVyciA6PSBhLlJlbGF5U2VydmljZS5GZXRjaFBlZXJDZXJ0KGMu
UG9zdEZvcm0oImFkZHJlc3MiKSwgcG9ydCwgYy5Qb3N0Rm9ybSgic25pIiksIGFscG4pCisJaWYg
ZXJyICE9IG5pbCB7CisJCWpzb25Nc2coYywgInBlZXIgY2VydCIsIGVycikKKwkJcmV0dXJuCisJ
fQorCWpzb25PYmooYywgaW5mbywgbmlsKQorfQorCisvLyByZWxheVNlbGZTaWduZWRDZXJ0IGNy
ZWF0ZXMgYSBzZWxmLXNpZ25lZCBjZXJ0aWZpY2F0ZSAoaW5saW5lIFBFTSBwbHVzIGZpbGVzKS4K
K2Z1bmMgKGEgKlhyYXlTZXR0aW5nQ29udHJvbGxlcikgcmVsYXlTZWxmU2lnbmVkQ2VydChjICpn
aW4uQ29udGV4dCkgeworCWNlcnQsIGVyciA6PSBhLlJlbGF5U2VydmljZS5HZW5TZWxmU2lnbmVk
Q2VydChjLlBvc3RGb3JtKCJzbmkiKSkKKwlpZiBlcnIgIT0gbmlsIHsKKwkJanNvbk1zZyhjLCAi
c2VsZi1zaWduZWQgY2VydCIsIGVycikKKwkJcmV0dXJuCisJfQorCWpzb25PYmooYywgY2VydCwg
bmlsKQorfQorCisvLyByZWxheUZyZWVQb3J0cyByZXR1cm5zIHJhbmRvbSBwb3J0cyB0aGF0IGFy
ZSBmcmVlIG9uIHRoaXMgc2VydmVyOyAiZXhjbHVkZSIKKy8vIGlzIGEgY29tbWEgc2VwYXJhdGVk
IGxpc3Qgb2YgcG9ydHMgYWxyZWFkeSB0YWtlbiBieSBpbmJvdW5kcy4KK2Z1bmMgKGEgKlhyYXlT
ZXR0aW5nQ29udHJvbGxlcikgcmVsYXlGcmVlUG9ydHMoYyAqZ2luLkNvbnRleHQpIHsKKwluLCBf
IDo9IHN0cmNvbnYuQXRvaShjLlBvc3RGb3JtKCJjb3VudCIpKQorCWV4Y2x1ZGUgOj0gbWFwW2lu
dF1ib29se30KKwlmb3IgXywgdiA6PSByYW5nZSBzdHJpbmdzLlNwbGl0KGMuUG9zdEZvcm0oImV4
Y2x1ZGUiKSwgIiwiKSB7CisJCWlmIHAsIGVyciA6PSBzdHJjb252LkF0b2koc3RyaW5ncy5Ucmlt
U3BhY2UodikpOyBlcnIgPT0gbmlsIHsKKwkJCWV4Y2x1ZGVbcF0gPSB0cnVlCisJCX0KKwl9CisJ
anNvbk9iaihjLCBhLlJlbGF5U2VydmljZS5GcmVlUG9ydHMobiwgZXhjbHVkZSksIG5pbCkKK30K
ZGlmZiAtLWdpdCBhL2ludGVybmFsL3dlYi9jb250cm9sbGVyL3NlcnZlci5nbyBiL2ludGVybmFs
L3dlYi9jb250cm9sbGVyL3NlcnZlci5nbwppbmRleCBhN2ExMzg0Li4xNjhjNzY3IDEwMDY0NAot
LS0gYS9pbnRlcm5hbC93ZWIvY29udHJvbGxlci9zZXJ2ZXIuZ28KKysrIGIvaW50ZXJuYWwvd2Vi
L2NvbnRyb2xsZXIvc2VydmVyLmdvCkBAIC03OCw2ICs3OCwxMCBAQCBmdW5jIChhICpTZXJ2ZXJD
b250cm9sbGVyKSBpbml0Um91dGVyKGcgKmdpbi5Sb3V0ZXJHcm91cCkgewogCWcuUE9TVCgiL3hy
YXlsb2dzLzpjb3VudCIsIGEuZ2V0WHJheUxvZ3MpCiAJZy5QT1NUKCIvYW1uZXppYXdnbG9ncy86
Y291bnQiLCBhLmdldEFtbmV6aWFXR0xvZ3MpCiAJZy5QT1NUKCIvaW1wb3J0REIiLCBhLmltcG9y
dERCKQorCWcuUE9TVCgiL2ltcG9ydExlZ2FjeURCIiwgYS5pbXBvcnRMZWdhY3lEQikKKwlnLkdF
VCgiL2tpdERvbWFpbiIsIGEuZ2V0S2l0RG9tYWluKQorCWcuUE9TVCgiL2tpdERvbWFpbkNoZWNr
IiwgYS5jaGVja0tpdERvbWFpbikKKwlnLlBPU1QoIi9raXREb21haW4iLCBhLnNldEtpdERvbWFp
bikKIAlnLlBPU1QoIi9nZXROZXdFY2hDZXJ0IiwgYS5nZXROZXdFY2hDZXJ0KQogCWcuUE9TVCgi
L2dldENlcnRIYXNoIiwgYS5nZXRDZXJ0SGFzaCkKIAlnLlBPU1QoIi9nZXRSZW1vdGVDZXJ0SGFz
aCIsIGEuZ2V0UmVtb3RlQ2VydEhhc2gpCmRpZmYgLS1naXQgYS9pbnRlcm5hbC93ZWIvY29udHJv
bGxlci94cmF5X3NldHRpbmcuZ28gYi9pbnRlcm5hbC93ZWIvY29udHJvbGxlci94cmF5X3NldHRp
bmcuZ28KaW5kZXggMTZlYTVmYi4uMmRiNzk0YiAxMDA2NDQKLS0tIGEvaW50ZXJuYWwvd2ViL2Nv
bnRyb2xsZXIveHJheV9zZXR0aW5nLmdvCisrKyBiL2ludGVybmFsL3dlYi9jb250cm9sbGVyL3hy
YXlfc2V0dGluZy5nbwpAQCAtMzAsNiArMzAsNyBAQCB0eXBlIFhyYXlTZXR0aW5nQ29udHJvbGxl
ciBzdHJ1Y3QgewogCVBpYVNlcnZpY2UgICAgICAgICAgICAgICAgICBpbnRlZ3JhdGlvbi5QaWFT
ZXJ2aWNlCiAJT3V0Ym91bmRTdWJzY3JpcHRpb25TZXJ2aWNlIHNlcnZpY2UuT3V0Ym91bmRTdWJz
Y3JpcHRpb25TZXJ2aWNlCiAJR2VvZGF0YVNlcnZpY2UgICAgICAgICAgICAgIHNlcnZpY2UuR2Vv
ZGF0YVNlcnZpY2UKKwlSZWxheVNlcnZpY2UgICAgICAgICAgICAgICAgc2VydmljZS5SZWxheVNl
cnZpY2UKIH0KIAogLy8gTmV3WHJheVNldHRpbmdDb250cm9sbGVyIGNyZWF0ZXMgYSBuZXcgWHJh
eVNldHRpbmdDb250cm9sbGVyIGFuZCBpbml0aWFsaXplcyBpdHMgcm91dGVzLgpAQCAtNTMsNiAr
NTQsNyBAQCBmdW5jIChhICpYcmF5U2V0dGluZ0NvbnRyb2xsZXIpIGluaXRSb3V0ZXIoZyAqZ2lu
LlJvdXRlckdyb3VwKSB7CiAJZy5QT1NUKCIvdXBkYXRlIiwgYS51cGRhdGVTZXR0aW5nKQogCWcu
UE9TVCgiL3Jlc2V0T3V0Ym91bmRzVHJhZmZpYyIsIGEucmVzZXRPdXRib3VuZHNUcmFmZmljKQog
CWcuUE9TVCgiL3Rlc3RPdXRib3VuZCIsIGEudGVzdE91dGJvdW5kKQorCWEuaW5pdFJlbGF5Um91
dGVzKGcpCiAJZy5QT1NUKCIvdGVzdE91dGJvdW5kcyIsIGEudGVzdE91dGJvdW5kcykKIAlnLlBP
U1QoIi9iYWxhbmNlclN0YXR1cyIsIGEuYmFsYW5jZXJTdGF0dXMpCiAJZy5QT1NUKCIvYmFsYW5j
ZXJPdmVycmlkZSIsIGEuYmFsYW5jZXJPdmVycmlkZSkKZGlmZiAtLWdpdCBhL2ludGVybmFsL3dl
Yi9zZXJ2aWNlL2tpdF9kb21haW4uZ28gYi9pbnRlcm5hbC93ZWIvc2VydmljZS9raXRfZG9tYWlu
LmdvCm5ldyBmaWxlIG1vZGUgMTAwNjQ0CmluZGV4IDAwMDAwMDAuLjY5ODQzNjMKLS0tIC9kZXYv
bnVsbAorKysgYi9pbnRlcm5hbC93ZWIvc2VydmljZS9raXRfZG9tYWluLmdvCkBAIC0wLDAgKzEs
MTUyIEBACitwYWNrYWdlIHNlcnZpY2UKKworaW1wb3J0ICgKKwkiY29udGV4dCIKKwkiY3J5cHRv
L3g1MDkiCisJImVuY29kaW5nL2pzb24iCisJImVuY29kaW5nL3BlbSIKKwkiZXJyb3JzIgorCSJu
ZXQiCisJIm9zIgorCSJwYXRoL2ZpbGVwYXRoIgorCSJyZWdleHAiCisJInN0cmluZ3MiCisJInRp
bWUiCisKKwkiZ2l0aHViLmNvbS9taHNhbmFlaS8zeC11aS92My9pbnRlcm5hbC9jb25maWciCisp
CisKKy8vIFRoZSBwYW5lbCBydW5zIHNhbmRib3hlZCAocmVhZC1vbmx5IC9yb290LCBubyBwb3J0
IDgwKSwgc28gaXQgY2Fubm90IGlzc3VlIGEKKy8vIGNlcnRpZmljYXRlIGl0c2VsZi4gSXQgaGFu
ZHMgdGhlIGRvbWFpbiB0byB0aGUgeC11aS1raXQgcm9vdCBoZWxwZXIgaW5zdGVhZDoKKy8vIGl0
IHdyaXRlcyA8ZGIgZm9sZGVyPi9raXQvcmVxdWVzdCwgYSBzeXN0ZW1kIHBhdGggdW5pdCBzdGFy
dHMKKy8vIGB4LXVpLWtpdCB3ZWItZG9tYWluYCwgYW5kIHRoYXQgd3JpdGVzIDxkYiBmb2xkZXI+
L2tpdC9zdGF0dXMuanNvbi4KKworLy8gS2l0Q2VydERpciBpcyB3aGVyZSB4LXVpLWtpdCBrZWVw
cyB0aGUgcGFuZWwvZG9tYWluIGNlcnRpZmljYXRlLgorY29uc3QgS2l0Q2VydERpciA9ICIvcm9v
dC95Z2tra2NhIgorCit2YXIgZG9tYWluUmUgPSByZWdleHAuTXVzdENvbXBpbGUoYF4oP2kpW2Et
ejAtOV0oW2EtejAtOS1dezAsNjF9W2EtejAtOV0pPyhcLlthLXowLTldKFthLXowLTktXXswLDYx
fVthLXowLTldKT8pKyRgKQorCisvLyBLaXRKb2IgaXMgdGhlIHN0YXRlIG9mIHRoZSBsYXN0IGRv
bWFpbiBjaGFuZ2UsIGFzIHdyaXR0ZW4gYnkgdGhlIHJvb3QgaGVscGVyLgordHlwZSBLaXRKb2Ig
c3RydWN0IHsKKwlTdGF0ZSAgIHN0cmluZyBganNvbjoic3RhdGUiYCAvLyAiIiwgcXVldWVkLCBy
dW5uaW5nLCBvaywgZmFpbAorCURvbWFpbiAgc3RyaW5nIGBqc29uOiJkb21haW4iYAorCU1lc3Nh
Z2Ugc3RyaW5nIGBqc29uOiJtZXNzYWdlImAKKwlMb2cgICAgIHN0cmluZyBganNvbjoibG9nImAK
KwlUaW1lICAgIGludDY0ICBganNvbjoidGltZSJgCit9CisKKy8vIEtpdERvbWFpbkluZm8gZGVz
Y3JpYmVzIHRoZSBwYW5lbCBkb21haW4gYW5kIGl0cyBjZXJ0aWZpY2F0ZS4KK3R5cGUgS2l0RG9t
YWluSW5mbyBzdHJ1Y3QgeworCUF2YWlsYWJsZSAgICBib29sICAgICBganNvbjoiYXZhaWxhYmxl
ImAKKwlEb21haW4gICAgICAgc3RyaW5nICAgYGpzb246ImRvbWFpbiJgCisJQ2VydFN1YmplY3Qg
IHN0cmluZyAgIGBqc29uOiJjZXJ0U3ViamVjdCJgCisJQ2VydElzc3VlciAgIHN0cmluZyAgIGBq
c29uOiJjZXJ0SXNzdWVyImAKKwlDZXJ0TmFtZXMgICAgW11zdHJpbmcgYGpzb246ImNlcnROYW1l
cyJgCisJQ2VydE5vdEFmdGVyIGludDY0ICAgIGBqc29uOiJjZXJ0Tm90QWZ0ZXIiYAorCVRydXN0
ZWQgICAgICBib29sICAgICBganNvbjoidHJ1c3RlZCJgCisJU2VydmVySVAgICAgIHN0cmluZyAg
IGBqc29uOiJzZXJ2ZXJJcCJgCisJSm9iICAgICAgICAgIEtpdEpvYiAgIGBqc29uOiJqb2IiYAor
fQorCisvLyBLaXREb21haW5DaGVjayBpcyB0aGUgRE5TIGNoZWNrIGZvciBhIGRvbWFpbiBiZWZv
cmUgaXQgaXMgc3VibWl0dGVkLgordHlwZSBLaXREb21haW5DaGVjayBzdHJ1Y3QgeworCURvbWFp
biAgIHN0cmluZyAgIGBqc29uOiJkb21haW4iYAorCVJlc29sdmVkIFtdc3RyaW5nIGBqc29uOiJy
ZXNvbHZlZCJgCisJU2VydmVySVAgc3RyaW5nICAgYGpzb246InNlcnZlcklwImAKKwlNYXRjaCAg
ICBib29sICAgICBganNvbjoibWF0Y2giYAorfQorCit0eXBlIEtpdERvbWFpblNlcnZpY2Ugc3Ry
dWN0e30KKworZnVuYyBraXREaXIoKSBzdHJpbmcgeyByZXR1cm4gZmlsZXBhdGguSm9pbihjb25m
aWcuR2V0REJGb2xkZXJQYXRoKCksICJraXQiKSB9CisKKy8vIE5vcm1hbGl6ZURvbWFpbiBsb3dl
ci1jYXNlcyBhbmQgdmFsaWRhdGVzIGEgZG9tYWluIG5hbWUuCitmdW5jIE5vcm1hbGl6ZURvbWFp
bihkIHN0cmluZykgKHN0cmluZywgZXJyb3IpIHsKKwlkID0gc3RyaW5ncy5Ub0xvd2VyKHN0cmlu
Z3MuVHJpbVNwYWNlKGQpKQorCWQgPSBzdHJpbmdzLlRyaW1TdWZmaXgoc3RyaW5ncy5UcmltUHJl
Zml4KHN0cmluZ3MuVHJpbVByZWZpeChkLCAiaHR0cHM6Ly8iKSwgImh0dHA6Ly8iKSwgIi8iKQor
CWlmIGxlbihkKSA+IDI1MyB8fCAhZG9tYWluUmUuTWF0Y2hTdHJpbmcoZCkgeworCQlyZXR1cm4g
IiIsIGVycm9ycy5OZXcoIuWfn+WQjeagvOW8j+S4jeato+ehru+8jOS+i+WmgiBwYW5lbC5leGFt
cGxlLmNvbSIpCisJfQorCXJldHVybiBkLCBuaWwKK30KKworZnVuYyByZWFkS2l0Sm9iKCkgS2l0
Sm9iIHsKKwl2YXIgam9iIEtpdEpvYgorCWlmIGIsIGVyciA6PSBvcy5SZWFkRmlsZShmaWxlcGF0
aC5Kb2luKGtpdERpcigpLCAic3RhdHVzLmpzb24iKSk7IGVyciA9PSBuaWwgeworCQlfID0ganNv
bi5Vbm1hcnNoYWwoYiwgJmpvYikKKwl9CisJLy8gQSByZXF1ZXN0IHRoZSBoZWxwZXIgaGFzIG5v
dCBwaWNrZWQgdXAgeWV0LgorCWlmIGIsIGVyciA6PSBvcy5SZWFkRmlsZShmaWxlcGF0aC5Kb2lu
KGtpdERpcigpLCAicmVxdWVzdCIpKTsgZXJyID09IG5pbCB7CisJCWlmIGQgOj0gc3RyaW5ncy5U
cmltU3BhY2Uoc3RyaW5nKGIpKTsgZCAhPSAiIiAmJiBqb2IuU3RhdGUgIT0gInJ1bm5pbmciIHsK
KwkJCWpvYiA9IEtpdEpvYntTdGF0ZTogInF1ZXVlZCIsIERvbWFpbjogZH0KKwkJfQorCX0KKwly
ZXR1cm4gam9iCit9CisKKy8vIEluZm8gcmVwb3J0cyB0aGUgY3VycmVudCBkb21haW4sIGNlcnRp
ZmljYXRlIGFuZCB0aGUgbGFzdCBqb2IuCitmdW5jIChzICpLaXREb21haW5TZXJ2aWNlKSBJbmZv
KHNlcnZlcklQIHN0cmluZykgKktpdERvbWFpbkluZm8geworCWluZm8gOj0gJktpdERvbWFpbklu
Zm97U2VydmVySVA6IHNlcnZlcklQLCBKb2I6IHJlYWRLaXRKb2IoKX0KKwlpZiBzdCwgZXJyIDo9
IG9zLlN0YXQoZmlsZXBhdGguSm9pbihraXREaXIoKSwgImVuYWJsZWQiKSk7IGVyciA9PSBuaWwg
JiYgIXN0LklzRGlyKCkgeworCQlpbmZvLkF2YWlsYWJsZSA9IHRydWUKKwl9CisJaWYgYiwgZXJy
IDo9IG9zLlJlYWRGaWxlKGZpbGVwYXRoLkpvaW4oS2l0Q2VydERpciwgImNhLmxvZyIpKTsgZXJy
ID09IG5pbCB7CisJCWluZm8uRG9tYWluID0gc3RyaW5ncy5UcmltU3BhY2Uoc3RyaW5ncy5TcGxp
dE4oc3RyaW5nKGIpLCAiXG4iLCAyKVswXSkKKwl9CisJaWYgYiwgZXJyIDo9IG9zLlJlYWRGaWxl
KGZpbGVwYXRoLkpvaW4oS2l0Q2VydERpciwgImNlcnQuY3J0IikpOyBlcnIgPT0gbmlsIHsKKwkJ
aWYgYmxrLCBfIDo9IHBlbS5EZWNvZGUoYik7IGJsayAhPSBuaWwgeworCQkJaWYgYywgZXJyIDo9
IHg1MDkuUGFyc2VDZXJ0aWZpY2F0ZShibGsuQnl0ZXMpOyBlcnIgPT0gbmlsIHsKKwkJCQlpbmZv
LkNlcnRTdWJqZWN0ID0gYy5TdWJqZWN0LkNvbW1vbk5hbWUKKwkJCQlpbmZvLkNlcnRJc3N1ZXIg
PSBjLklzc3Vlci5Db21tb25OYW1lCisJCQkJaWYgaW5mby5DZXJ0SXNzdWVyID09ICIiICYmIGxl
bihjLklzc3Vlci5Pcmdhbml6YXRpb24pID4gMCB7CisJCQkJCWluZm8uQ2VydElzc3VlciA9IGMu
SXNzdWVyLk9yZ2FuaXphdGlvblswXQorCQkJCX0KKwkJCQlpbmZvLkNlcnROYW1lcyA9IGMuRE5T
TmFtZXMKKwkJCQlpbmZvLkNlcnROb3RBZnRlciA9IGMuTm90QWZ0ZXIuVW5peCgpCisJCQkJc2Vs
ZlNpZ25lZCA6PSBjLlN1YmplY3QuU3RyaW5nKCkgPT0gYy5Jc3N1ZXIuU3RyaW5nKCkKKwkJCQlp
bmZvLlRydXN0ZWQgPSAhc2VsZlNpZ25lZCAmJiB0aW1lLk5vdygpLkJlZm9yZShjLk5vdEFmdGVy
KSAmJgorCQkJCQlpbmZvLkRvbWFpbiAhPSAiIiAmJiBjLlZlcmlmeUhvc3RuYW1lKGluZm8uRG9t
YWluKSA9PSBuaWwKKwkJCX0KKwkJfQorCX0KKwlyZXR1cm4gaW5mbworfQorCisvLyBDaGVjayBy
ZXNvbHZlcyBhIGRvbWFpbiBhbmQgY29tcGFyZXMgaXQgd2l0aCB0aGUgc2VydmVyJ3MgcHVibGlj
IElQdjQuCitmdW5jIChzICpLaXREb21haW5TZXJ2aWNlKSBDaGVjayhkb21haW4sIHNlcnZlcklQ
IHN0cmluZykgKCpLaXREb21haW5DaGVjaywgZXJyb3IpIHsKKwlkLCBlcnIgOj0gTm9ybWFsaXpl
RG9tYWluKGRvbWFpbikKKwlpZiBlcnIgIT0gbmlsIHsKKwkJcmV0dXJuIG5pbCwgZXJyCisJfQor
CW91dCA6PSAmS2l0RG9tYWluQ2hlY2t7RG9tYWluOiBkLCBTZXJ2ZXJJUDogc2VydmVySVAsIFJl
c29sdmVkOiBbXXN0cmluZ3t9fQorCWN0eCwgY2FuY2VsIDo9IGNvbnRleHQuV2l0aFRpbWVvdXQo
Y29udGV4dC5CYWNrZ3JvdW5kKCksIDUqdGltZS5TZWNvbmQpCisJZGVmZXIgY2FuY2VsKCkKKwlp
cHMsIF8gOj0gbmV0LkRlZmF1bHRSZXNvbHZlci5Mb29rdXBJUChjdHgsICJpcDQiLCBkKQorCWZv
ciBfLCBpcCA6PSByYW5nZSBpcHMgeworCQlvdXQuUmVzb2x2ZWQgPSBhcHBlbmQob3V0LlJlc29s
dmVkLCBpcC5TdHJpbmcoKSkKKwkJaWYgc2VydmVySVAgIT0gIiIgJiYgaXAuU3RyaW5nKCkgPT0g
c2VydmVySVAgeworCQkJb3V0Lk1hdGNoID0gdHJ1ZQorCQl9CisJfQorCXJldHVybiBvdXQsIG5p
bAorfQorCisvLyBTdWJtaXQgYXNrcyB0aGUgcm9vdCBoZWxwZXIgdG8gc3dpdGNoIHRoZSBwYW5l
bCB0byBhIGRvbWFpbi4KK2Z1bmMgKHMgKktpdERvbWFpblNlcnZpY2UpIFN1Ym1pdChkb21haW4g
c3RyaW5nKSBlcnJvciB7CisJZCwgZXJyIDo9IE5vcm1hbGl6ZURvbWFpbihkb21haW4pCisJaWYg
ZXJyICE9IG5pbCB7CisJCXJldHVybiBlcnIKKwl9CisJaWYgXywgZXJyIDo9IG9zLlN0YXQoZmls
ZXBhdGguSm9pbihraXREaXIoKSwgImVuYWJsZWQiKSk7IGVyciAhPSBuaWwgeworCQlyZXR1cm4g
ZXJyb3JzLk5ldygi5rKh5pyJ5qOA5rWL5YiwIHgtdWkta2l0IOeahOWfn+WQjeacjeWKoe+8jOiv
t+WFiOWcqOacjeWKoeWZqOS4iui/kOihjOS4gOasoe+8mngtdWkta2l0IGVuYWJsZS13ZWItZG9t
YWluIikKKwl9CisJaWYgam9iIDo9IHJlYWRLaXRKb2IoKTsgam9iLlN0YXRlID09ICJydW5uaW5n
IiAmJiB0aW1lLk5vdygpLlVuaXgoKS1qb2IuVGltZSA8IDYwMCB7CisJCXJldHVybiBlcnJvcnMu
TmV3KCLkuIrkuIDmrKHnmoTln5/lkI3kv67mlLnov5jlnKjov5vooYzkuK3vvIzor7fnqI3nrYki
KQorCX0KKwlfID0gb3MuUmVtb3ZlKGZpbGVwYXRoLkpvaW4oa2l0RGlyKCksICJzdGF0dXMuanNv
biIpKQorCXRtcCA6PSBmaWxlcGF0aC5Kb2luKGtpdERpcigpLCAiLnJlcXVlc3QudG1wIikKKwlp
ZiBlcnIgOj0gb3MuV3JpdGVGaWxlKHRtcCwgW11ieXRlKGQrIlxuIiksIDBvNjAwKTsgZXJyICE9
IG5pbCB7CisJCXJldHVybiBlcnIKKwl9CisJcmV0dXJuIG9zLlJlbmFtZSh0bXAsIGZpbGVwYXRo
LkpvaW4oa2l0RGlyKCksICJyZXF1ZXN0IikpCit9CmRpZmYgLS1naXQgYS9pbnRlcm5hbC93ZWIv
c2VydmljZS9sZWdhY3lfaW1wb3J0LmdvIGIvaW50ZXJuYWwvd2ViL3NlcnZpY2UvbGVnYWN5X2lt
cG9ydC5nbwpuZXcgZmlsZSBtb2RlIDEwMDY0NAppbmRleCAwMDAwMDAwLi4xZjZiNTkwCi0tLSAv
ZGV2L251bGwKKysrIGIvaW50ZXJuYWwvd2ViL3NlcnZpY2UvbGVnYWN5X2ltcG9ydC5nbwpAQCAt
MCwwICsxLDIwNyBAQAorcGFja2FnZSBzZXJ2aWNlCisKK2ltcG9ydCAoCisJImNyeXB0by9zaGEy
NTYiCisJImVuY29kaW5nL2hleCIKKwkiZW5jb2RpbmcvanNvbiIKKwkibmV0IgorCSJvcyIKKwki
cGF0aC9maWxlcGF0aCIKKwkic3RyY29udiIKKwkic3RyaW5ncyIKKworCSJnaXRodWIuY29tL21o
c2FuYWVpLzN4LXVpL3YzL2ludGVybmFsL2NvbmZpZyIKKwkiZ2l0aHViLmNvbS9taHNhbmFlaS8z
eC11aS92My9pbnRlcm5hbC9kYXRhYmFzZSIKKwkiZ2l0aHViLmNvbS9taHNhbmFlaS8zeC11aS92
My9pbnRlcm5hbC9kYXRhYmFzZS9tb2RlbCIKKwkiZ2l0aHViLmNvbS9taHNhbmFlaS8zeC11aS92
My9pbnRlcm5hbC9sb2dnZXIiCispCisKKy8vIExlZ2FjeUltcG9ydFJlcG9ydCBzdW1tYXJpemVz
IHdoYXQgUmVwYWlyQWZ0ZXJJbXBvcnQgY2hhbmdlZC4KK3R5cGUgTGVnYWN5SW1wb3J0UmVwb3J0
IHN0cnVjdCB7CisJSW5ib3VuZHMgICAgIGludCAgICAgIGBqc29uOiJpbmJvdW5kcyJgCisJQ2Vy
dHNDcmVhdGVkIFtdc3RyaW5nIGBqc29uOiJjZXJ0c0NyZWF0ZWQiYAorCVBvcnRzT3BlbmVkICBb
XXN0cmluZyBganNvbjoicG9ydHNPcGVuZWQiYAorCVBhbmVsUG9ydCAgICBpbnQgICAgICBganNv
bjoicGFuZWxQb3J0ImAKKwlQYW5lbFBhdGggICAgc3RyaW5nICAgYGpzb246InBhbmVsUGF0aCJg
CisJUGFuZWxUTFMgICAgIGJvb2wgICAgIGBqc29uOiJwYW5lbFRscyJgCit9CisKK2NvbnN0IGxl
Z2FjeURlZmF1bHRDTiA9ICJ3d3cuYmluZy5jb20iCisKK2Z1bmMgZmlsZUV4aXN0cyhwIHN0cmlu
ZykgYm9vbCB7CisJc3QsIGVyciA6PSBvcy5TdGF0KHApCisJcmV0dXJuIGVyciA9PSBuaWwgJiYg
IXN0LklzRGlyKCkKK30KKworLy8gcmVwbGFjZW1lbnRQYWlyIHJldHVybnMgYSBmcmVzaCBjZXJ0
aWZpY2F0ZSB1bmRlciA8ZGIgZm9sZGVyPi9jZXJ0cy9pbXBvcnRlZC0qCisvLyBmb3IgYSByZWZl
cmVuY2VkIHBhaXIgdGhhdCBpcyBtaXNzaW5nIG9uIGRpc2suIFRoZSBwYW5lbCBjYW5ub3Qgd3Jp
dGUgb3V0c2lkZQorLy8gaXRzIG93biBmb2xkZXJzIChzeXN0ZW1kIHNhbmRib3gpLCBzbyB0aGUg
aW5ib3VuZCBpcyByZXBvaW50ZWQgaW5zdGVhZCBvZiB0aGUKKy8vIG9sZCBwYXRoIChlLmcuIC9y
b290L3lna2trY2EpIGJlaW5nIHJlY3JlYXRlZC4gUGFpcnMgYXJlIGdlbmVyYXRlZCBvbmNlLgor
ZnVuYyByZXBsYWNlbWVudFBhaXIoY2FjaGUgbWFwW3N0cmluZ11bMl1zdHJpbmcsIHJlcG9ydCAq
TGVnYWN5SW1wb3J0UmVwb3J0LCBjZiwga2YsIGNuIHN0cmluZykgKHN0cmluZywgc3RyaW5nLCBi
b29sKSB7CisJa2V5IDo9IGNmICsgIlx4MDAiICsga2YKKwlpZiBnb3QsIG9rIDo9IGNhY2hlW2tl
eV07IG9rIHsKKwkJcmV0dXJuIGdvdFswXSwgZ290WzFdLCB0cnVlCisJfQorCWlmIGNuID09ICIi
IHsKKwkJY24gPSBsZWdhY3lEZWZhdWx0Q04KKwl9CisJb3V0LCBlcnIgOj0gbmV3U2VsZlNpZ25l
ZChjbikKKwlpZiBlcnIgIT0gbmlsIHsKKwkJbG9nZ2VyLldhcm5pbmdmKCJsZWdhY3kgaW1wb3J0
OiBjZXJ0aWZpY2F0ZSBmb3IgJXMgZmFpbGVkOiAldiIsIGNmLCBlcnIpCisJCXJldHVybiAiIiwg
IiIsIGZhbHNlCisJfQorCXN1bSA6PSBzaGEyNTYuU3VtMjU2KFtdYnl0ZShrZXkpKQorCWRpciA6
PSBmaWxlcGF0aC5Kb2luKGNvbmZpZy5HZXREQkZvbGRlclBhdGgoKSwgImNlcnRzIiwgImltcG9y
dGVkLSIraGV4LkVuY29kZVRvU3RyaW5nKHN1bVs6XSlbOjEyXSkKKwlvdXQuQ2VydEZpbGUgPSBm
aWxlcGF0aC5Kb2luKGRpciwgImZ1bGxjaGFpbi5wZW0iKQorCW91dC5LZXlGaWxlID0gZmlsZXBh
dGguSm9pbihkaXIsICJwcml2a2V5LnBlbSIpCisJaWYgZXJyIDo9IHdyaXRlQ2VydFBhaXIob3V0
KTsgZXJyICE9IG5pbCB7CisJCWxvZ2dlci5XYXJuaW5nZigibGVnYWN5IGltcG9ydDogd3JpdGlu
ZyBjZXJ0aWZpY2F0ZSBmb3IgJXMgZmFpbGVkOiAldiIsIGNmLCBlcnIpCisJCXJldHVybiAiIiwg
IiIsIGZhbHNlCisJfQorCWNhY2hlW2tleV0gPSBbMl1zdHJpbmd7b3V0LkNlcnRGaWxlLCBvdXQu
S2V5RmlsZX0KKwlyZXBvcnQuQ2VydHNDcmVhdGVkID0gYXBwZW5kKHJlcG9ydC5DZXJ0c0NyZWF0
ZWQsIGNmKyIgLT4gIitvdXQuQ2VydEZpbGUrIiAoQ049IitjbisiKSIpCisJcmV0dXJuIG91dC5D
ZXJ0RmlsZSwgb3V0LktleUZpbGUsIHRydWUKK30KKworZnVuYyBhc01hcCh2IGFueSkgbWFwW3N0
cmluZ11hbnkgeworCW0sIF8gOj0gdi4obWFwW3N0cmluZ11hbnkpCisJcmV0dXJuIG0KK30KKwor
ZnVuYyBzZXR0aW5nVmFsdWUoa2V5IHN0cmluZykgc3RyaW5nIHsKKwl2YXIgcm93IG1vZGVsLlNl
dHRpbmcKKwlpZiBlcnIgOj0gZGF0YWJhc2UuR2V0REIoKS5Nb2RlbCgmbW9kZWwuU2V0dGluZ3t9
KS5XaGVyZSgia2V5ID0gPyIsIGtleSkuRmlyc3QoJnJvdykuRXJyb3I7IGVyciAhPSBuaWwgewor
CQlyZXR1cm4gIiIKKwl9CisJcmV0dXJuIHJvdy5WYWx1ZQorfQorCitmdW5jIHNldFNldHRpbmdW
YWx1ZShrZXksIHZhbHVlIHN0cmluZykgeworCWRiIDo9IGRhdGFiYXNlLkdldERCKCkKKwlyZXMg
Oj0gZGIuTW9kZWwoJm1vZGVsLlNldHRpbmd7fSkuV2hlcmUoImtleSA9ID8iLCBrZXkpLlVwZGF0
ZSgidmFsdWUiLCB2YWx1ZSkKKwlpZiByZXMuRXJyb3IgPT0gbmlsICYmIHJlcy5Sb3dzQWZmZWN0
ZWQgPT0gMCB7CisJCWRiLkNyZWF0ZSgmbW9kZWwuU2V0dGluZ3tLZXk6IGtleSwgVmFsdWU6IHZh
bHVlfSkKKwl9Cit9CisKKy8vIFJlcGFpckFmdGVySW1wb3J0IG1ha2VzIGFuIGltcG9ydGVkICh0
eXBpY2FsbHkgMi54KSBkYXRhYmFzZSB1c2FibGUgb24gdGhpcworLy8gbWFjaGluZTogY2VydGlm
aWNhdGUgZmlsZXMgdGhlIGluYm91bmRzIG9yIHRoZSBwYW5lbCByZWZlcmVuY2UgYnV0IHRoYXQg
ZG8gbm90CisvLyBleGlzdCBoZXJlIGFyZSByZXBsYWNlZCB3aXRoIHNlbGYtc2lnbmVkIG9uZXMg
KENOID0gdGhlIGluYm91bmQncyBTTkkpLCBhbmQgdGhlCisvLyBpbmJvdW5kLCBwYW5lbCBhbmQg
c3Vic2NyaXB0aW9uIHBvcnRzIGFyZSBhbGxvd2VkIGluIHRoZSBob3N0IGZpcmV3YWxsLgorZnVu
YyAocyAqUmVsYXlTZXJ2aWNlKSBSZXBhaXJBZnRlckltcG9ydCgpICgqTGVnYWN5SW1wb3J0UmVw
b3J0LCBlcnJvcikgeworCWRiIDo9IGRhdGFiYXNlLkdldERCKCkKKwlyZXBvcnQgOj0gJkxlZ2Fj
eUltcG9ydFJlcG9ydHtDZXJ0c0NyZWF0ZWQ6IFtdc3RyaW5ne30sIFBvcnRzT3BlbmVkOiBbXXN0
cmluZ3t9fQorCWNhY2hlIDo9IG1hcFtzdHJpbmddWzJdc3RyaW5ne30KKworCXZhciBpbmJvdW5k
cyBbXW1vZGVsLkluYm91bmQKKwlpZiBlcnIgOj0gZGIuTW9kZWwoJm1vZGVsLkluYm91bmR7fSku
RmluZCgmaW5ib3VuZHMpLkVycm9yOyBlcnIgIT0gbmlsIHsKKwkJcmV0dXJuIG5pbCwgZXJyCisJ
fQorCXJlcG9ydC5JbmJvdW5kcyA9IGxlbihpbmJvdW5kcykKKworCWZvciBfLCBpYiA6PSByYW5n
ZSBpbmJvdW5kcyB7CisJCXVwZGF0ZXMgOj0gbWFwW3N0cmluZ11hbnl7fQorCisJCXZhciBzdHJl
YW0gbWFwW3N0cmluZ11hbnkKKwkJaWYganNvbi5Vbm1hcnNoYWwoW11ieXRlKGliLlN0cmVhbVNl
dHRpbmdzKSwgJnN0cmVhbSkgPT0gbmlsICYmIHN0cmVhbSAhPSBuaWwgeworCQkJdGxzIDo9IGFz
TWFwKHN0cmVhbVsidGxzU2V0dGluZ3MiXSkKKwkJCXNuaSwgXyA6PSB0bHNbInNlcnZlck5hbWUi
XS4oc3RyaW5nKQorCQkJY2hhbmdlZCA6PSBmYWxzZQorCQkJY2VydHMsIF8gOj0gdGxzWyJjZXJ0
aWZpY2F0ZXMiXS4oW11hbnkpCisJCQlmb3IgXywgaXRlbSA6PSByYW5nZSBjZXJ0cyB7CisJCQkJ
YyA6PSBhc01hcChpdGVtKQorCQkJCWlmIGMgPT0gbmlsIHsKKwkJCQkJY29udGludWUKKwkJCQl9
CisJCQkJY2YsIF8gOj0gY1siY2VydGlmaWNhdGVGaWxlIl0uKHN0cmluZykKKwkJCQlrZiwgXyA6
PSBjWyJrZXlGaWxlIl0uKHN0cmluZykKKwkJCQlpZiBjZiA9PSAiIiB8fCBrZiA9PSAiIiB8fCAo
ZmlsZUV4aXN0cyhjZikgJiYgZmlsZUV4aXN0cyhrZikpIHsKKwkJCQkJY29udGludWUKKwkJCQl9
CisJCQkJaWYgaW5saW5lLCBfIDo9IGNbImNlcnRpZmljYXRlIl0uKFtdYW55KTsgbGVuKGlubGlu
ZSkgPiAwICYmIGNbInVzZUZpbGUiXSA9PSBmYWxzZSB7CisJCQkJCWNvbnRpbnVlCisJCQkJfQor
CQkJCWlmIG5jZiwgbmtmLCBvayA6PSByZXBsYWNlbWVudFBhaXIoY2FjaGUsIHJlcG9ydCwgY2Ys
IGtmLCBzbmkpOyBvayB7CisJCQkJCWNbImNlcnRpZmljYXRlRmlsZSJdLCBjWyJrZXlGaWxlIl0g
PSBuY2YsIG5rZgorCQkJCQljaGFuZ2VkID0gdHJ1ZQorCQkJCX0KKwkJCX0KKwkJCWlmIGNoYW5n
ZWQgeworCQkJCWlmIGIsIGVyciA6PSBqc29uLk1hcnNoYWxJbmRlbnQoc3RyZWFtLCAiIiwgIiAg
Iik7IGVyciA9PSBuaWwgeworCQkJCQl1cGRhdGVzWyJzdHJlYW1fc2V0dGluZ3MiXSA9IHN0cmlu
ZyhiKQorCQkJCX0KKwkJCX0KKwkJfQorCisJCWlmIGliLlByb3RvY29sID09IG1vZGVsLlRVSUMg
eworCQkJdmFyIHNldHRpbmdzIG1hcFtzdHJpbmddYW55CisJCQlpZiBqc29uLlVubWFyc2hhbChb
XWJ5dGUoaWIuU2V0dGluZ3MpLCAmc2V0dGluZ3MpID09IG5pbCAmJiBzZXR0aW5ncyAhPSBuaWwg
eworCQkJCXNydiA6PSBhc01hcChzZXR0aW5nc1sic2VydmVyIl0pCisJCQkJaWYgc3J2ID09IG5p
bCB7CisJCQkJCXNydiA9IHNldHRpbmdzCisJCQkJfQorCQkJCWNmLCBfIDo9IHNydlsiY2VydGlm
aWNhdGUiXS4oc3RyaW5nKQorCQkJCWtmLCBfIDo9IHNydlsicHJpdmF0ZV9rZXkiXS4oc3RyaW5n
KQorCQkJCXNuaSwgXyA6PSBzcnZbInNuaSJdLihzdHJpbmcpCisJCQkJaWYgY2YgIT0gIiIgJiYg
a2YgIT0gIiIgJiYgIShmaWxlRXhpc3RzKGNmKSAmJiBmaWxlRXhpc3RzKGtmKSkgeworCQkJCQlp
ZiBuY2YsIG5rZiwgb2sgOj0gcmVwbGFjZW1lbnRQYWlyKGNhY2hlLCByZXBvcnQsIGNmLCBrZiwg
c25pKTsgb2sgeworCQkJCQkJc3J2WyJjZXJ0aWZpY2F0ZSJdLCBzcnZbInByaXZhdGVfa2V5Il0g
PSBuY2YsIG5rZgorCQkJCQkJaWYgYiwgZXJyIDo9IGpzb24uTWFyc2hhbEluZGVudChzZXR0aW5n
cywgIiIsICIgICIpOyBlcnIgPT0gbmlsIHsKKwkJCQkJCQl1cGRhdGVzWyJzZXR0aW5ncyJdID0g
c3RyaW5nKGIpCisJCQkJCQl9CisJCQkJCX0KKwkJCQl9CisJCQl9CisJCX0KKworCQlpZiBsZW4o
dXBkYXRlcykgPiAwIHsKKwkJCWlmIGVyciA6PSBkYi5Nb2RlbCgmbW9kZWwuSW5ib3VuZHt9KS5X
aGVyZSgiaWQgPSA/IiwgaWIuSWQpLlVwZGF0ZXModXBkYXRlcykuRXJyb3I7IGVyciAhPSBuaWwg
eworCQkJCWxvZ2dlci5XYXJuaW5nZigibGVnYWN5IGltcG9ydDogdXBkYXRpbmcgaW5ib3VuZCAl
ZCBmYWlsZWQ6ICV2IiwgaWIuSWQsIGVycikKKwkJCX0KKwkJfQorCQlpZiBpYi5FbmFibGUgJiYg
aWIuTm9kZUlEID09IG5pbCB7CisJCQlyZXBvcnQuUG9ydHNPcGVuZWQgPSBhcHBlbmQocmVwb3J0
LlBvcnRzT3BlbmVkLCBPcGVuRmlyZXdhbGxQb3J0KGliLkxpc3RlbiwgaWIuUG9ydCwgc3RyaW5n
KGliLlByb3RvY29sKSkuLi4pCisJCX0KKwl9CisKKwkvLyBQYW5lbCBhbmQgc3Vic2NyaXB0aW9u
IGNlcnRpZmljYXRlcyB0aGF0IHBvaW50IGF0IGZpbGVzIHRoaXMgbWFjaGluZSBsYWNrcy4KKwlm
b3IgXywgcGFpciA6PSByYW5nZSBbXVsyXXN0cmluZ3t7IndlYkNlcnRGaWxlIiwgIndlYktleUZp
bGUifSwgeyJzdWJDZXJ0RmlsZSIsICJzdWJLZXlGaWxlIn19IHsKKwkJY2YsIGtmIDo9IHNldHRp
bmdWYWx1ZShwYWlyWzBdKSwgc2V0dGluZ1ZhbHVlKHBhaXJbMV0pCisJCWlmIGNmID09ICIiIHx8
IGtmID09ICIiIHx8IChmaWxlRXhpc3RzKGNmKSAmJiBmaWxlRXhpc3RzKGtmKSkgeworCQkJY29u
dGludWUKKwkJfQorCQljbiA6PSBzZXR0aW5nVmFsdWUoIndlYkRvbWFpbiIpCisJCWlmIG5ldC5Q
YXJzZUlQKGNuKSAhPSBuaWwgeworCQkJY24gPSAiIgorCQl9CisJCWlmIG5jZiwgbmtmLCBvayA6
PSByZXBsYWNlbWVudFBhaXIoY2FjaGUsIHJlcG9ydCwgY2YsIGtmLCBjbik7IG9rIHsKKwkJCXNl
dFNldHRpbmdWYWx1ZShwYWlyWzBdLCBuY2YpCisJCQlzZXRTZXR0aW5nVmFsdWUocGFpclsxXSwg
bmtmKQorCQl9CisJfQorCisJcmVwb3J0LlBhbmVsUG9ydCwgXyA9IHN0cmNvbnYuQXRvaShzZXR0
aW5nVmFsdWUoIndlYlBvcnQiKSkKKwlpZiByZXBvcnQuUGFuZWxQb3J0ID09IDAgeworCQlyZXBv
cnQuUGFuZWxQb3J0ID0gMjA1MworCX0KKwlyZXBvcnQuUGFuZWxQYXRoID0gc2V0dGluZ1ZhbHVl
KCJ3ZWJCYXNlUGF0aCIpCisJaWYgcmVwb3J0LlBhbmVsUGF0aCA9PSAiIiB7CisJCXJlcG9ydC5Q
YW5lbFBhdGggPSAiLyIKKwl9CisJaWYgIXN0cmluZ3MuSGFzUHJlZml4KHJlcG9ydC5QYW5lbFBh
dGgsICIvIikgeworCQlyZXBvcnQuUGFuZWxQYXRoID0gIi8iICsgcmVwb3J0LlBhbmVsUGF0aAor
CX0KKwlpZiAhc3RyaW5ncy5IYXNTdWZmaXgocmVwb3J0LlBhbmVsUGF0aCwgIi8iKSB7CisJCXJl
cG9ydC5QYW5lbFBhdGggKz0gIi8iCisJfQorCXJlcG9ydC5QYW5lbFRMUyA9IHNldHRpbmdWYWx1
ZSgid2ViQ2VydEZpbGUiKSAhPSAiIiAmJiBmaWxlRXhpc3RzKHNldHRpbmdWYWx1ZSgid2ViQ2Vy
dEZpbGUiKSkKKwlyZXBvcnQuUG9ydHNPcGVuZWQgPSBhcHBlbmQocmVwb3J0LlBvcnRzT3BlbmVk
LCBPcGVuRmlyZXdhbGxQb3J0KCIiLCByZXBvcnQuUGFuZWxQb3J0LCAidGNwIikuLi4pCisJaWYg
c2V0dGluZ1ZhbHVlKCJzdWJFbmFibGUiKSAhPSAiZmFsc2UiIHsKKwkJaWYgcCwgZXJyIDo9IHN0
cmNvbnYuQXRvaShzZXR0aW5nVmFsdWUoInN1YlBvcnQiKSk7IGVyciA9PSBuaWwgeworCQkJcmVw
b3J0LlBvcnRzT3BlbmVkID0gYXBwZW5kKHJlcG9ydC5Qb3J0c09wZW5lZCwgT3BlbkZpcmV3YWxs
UG9ydCgiIiwgcCwgInRjcCIpLi4uKQorCQl9CisJfQorCWxvZ2dlci5JbmZvZigibGVnYWN5IGlt
cG9ydDogJWQgaW5ib3VuZHMsICVkIGNlcnRpZmljYXRlcyBjcmVhdGVkLCAlZCBmaXJld2FsbCBy
dWxlcyIsCisJCXJlcG9ydC5JbmJvdW5kcywgbGVuKHJlcG9ydC5DZXJ0c0NyZWF0ZWQpLCBsZW4o
cmVwb3J0LlBvcnRzT3BlbmVkKSkKKwlyZXR1cm4gcmVwb3J0LCBuaWwKK30KZGlmZiAtLWdpdCBh
L2ludGVybmFsL3dlYi9zZXJ2aWNlL3BhbmVsL3Nwb25zb3IuZ28gYi9pbnRlcm5hbC93ZWIvc2Vy
dmljZS9wYW5lbC9zcG9uc29yLmdvCmluZGV4IDBkZjFkNDYuLjhlNzk3MjkgMTAwNjQ0Ci0tLSBh
L2ludGVybmFsL3dlYi9zZXJ2aWNlL3BhbmVsL3Nwb25zb3IuZ28KKysrIGIvaW50ZXJuYWwvd2Vi
L3NlcnZpY2UvcGFuZWwvc3BvbnNvci5nbwpAQCAtNTksNiArNTksOSBAQCB0eXBlIHNwb25zb3JM
b2dvIHN0cnVjdCB7CiAJcmV0cnlBdCAgICAgdGltZS5UaW1lCiB9CiAKKy8vIHNwb25zb3JzRGlz
YWJsZWQgdHVybnMgb2ZmIHRoZSByZW1vdGUgc3BvbnNvciBhZHMgKHgtdWkta2l0IGJ1aWxkKS4K
K3ZhciBzcG9uc29yc0Rpc2FibGVkID0gdHJ1ZQorCiB2YXIgKAogCXNwb25zb3JzVVJMICAgICA9
ICJodHRwczovL3Jhdy5naXRodWJ1c2VyY29udGVudC5jb20vTUhTYW5hZWkvc3BvbnNvcnMvcmVm
cy9oZWFkcy9tYWluLzNYL3Nwb25zb3JzLmpzb24iCiAJc3BvbnNvckxvZ29CYXNlID0gImh0dHBz
Oi8vcmF3LmdpdGh1YnVzZXJjb250ZW50LmNvbS9NSFNhbmFlaS9zcG9uc29ycy9yZWZzL2hlYWRz
L21haW4vM1gvbG9nb3MvIgpAQCAtODAsNiArODMsMTAgQEAgdmFyICgKIC8vIEdldFNwb25zb3Jz
IHJldHVybnMgdGhlIGN1cnJlbnRseSBhY3RpdmUgc3BvbnNvcnMuIFRoZSByZW1vdGUgZmlsZSBp
cyBjYWNoZWQsIGJ1dCB0aGUKIC8vIHdpbmRvdyBpcyByZS1jaGVja2VkIG9uIGV2ZXJ5IGNhbGwg
c28gYSBzbG90IHN0YXJ0cyBleGFjdGx5IGF0IEZyb20gYW5kIGVuZHMgYXQgVW50aWwuCiBmdW5j
IChzICpQYW5lbFNlcnZpY2UpIEdldFNwb25zb3JzKCkgKCpTcG9uc29yTGlzdCwgZXJyb3IpIHsK
KwkvLyB4LXVpLWtpdDogc3BvbnNvciBhZHMgYXJlIGRpc2FibGVkOyBub3RoaW5nIGlzIGZldGNo
ZWQgb3Igc2hvd24uCisJaWYgc3BvbnNvcnNEaXNhYmxlZCB7CisJCXJldHVybiAmU3BvbnNvckxp
c3R7U3BvbnNvcnM6IFtdU3BvbnNvcnt9fSwgbmlsCisJfQogCXJhdywgZXJyIDo9IGNhY2hlZFNw
b25zb3JzKCkKIAlpZiBlcnIgIT0gbmlsIHsKIAkJcmV0dXJuIG5pbCwgZXJyCkBAIC0xMTAsNiAr
MTE3LDkgQEAgZnVuYyBjYWNoZWRTcG9uc29ycygpICgqU3BvbnNvckxpc3QsIGVycm9yKSB7CiAK
IC8vIEdldFNwb25zb3JMb2dvIHJldHVybnMgdGhlIGltYWdlIGJ5dGVzIGZvciBhIGxvZ28gb2Yg
YSBjdXJyZW50bHkgYWN0aXZlIHNwb25zb3IuCiBmdW5jIChzICpQYW5lbFNlcnZpY2UpIEdldFNw
b25zb3JMb2dvKG5hbWUgc3RyaW5nKSAoW11ieXRlLCBzdHJpbmcsIGVycm9yKSB7CisJaWYgc3Bv
bnNvcnNEaXNhYmxlZCB7CisJCXJldHVybiBuaWwsICIiLCBFcnJTcG9uc29yTG9nb1Vua25vd24K
Kwl9CiAJLy8gVmFsaWRhdGVkIGhlcmUsIG5vdCBvbmx5IHZpYSBsaXN0IG1lbWJlcnNoaXAsIHNv
IG5hbWUgY2FuIG5ldmVyIGNhcnJ5IGEgcGF0aCBvciBVUkwuCiAJaWYgIXNwb25zb3JMb2dvUmUu
TWF0Y2hTdHJpbmcobmFtZSkgewogCQlyZXR1cm4gbmlsLCAiIiwgRXJyU3BvbnNvckxvZ29Vbmtu
b3duCmRpZmYgLS1naXQgYS9pbnRlcm5hbC93ZWIvc2VydmljZS9wYW5lbC9zcG9uc29yX2tpdF90
ZXN0LmdvIGIvaW50ZXJuYWwvd2ViL3NlcnZpY2UvcGFuZWwvc3BvbnNvcl9raXRfdGVzdC5nbwpu
ZXcgZmlsZSBtb2RlIDEwMDY0NAppbmRleCAwMDAwMDAwLi4zOGIzNmRiCi0tLSAvZGV2L251bGwK
KysrIGIvaW50ZXJuYWwvd2ViL3NlcnZpY2UvcGFuZWwvc3BvbnNvcl9raXRfdGVzdC5nbwpAQCAt
MCwwICsxLDQgQEAKK3BhY2thZ2UgcGFuZWwKKworLy8gVGhlIHVwc3RyZWFtIHNwb25zb3IgdGVz
dHMgZXhlcmNpc2UgdGhlIGZldGNoIHBhdGgsIHdoaWNoIHgtdWkta2l0IGRpc2FibGVzLgorZnVu
YyBpbml0KCkgeyBzcG9uc29yc0Rpc2FibGVkID0gZmFsc2UgfQpkaWZmIC0tZ2l0IGEvaW50ZXJu
YWwvd2ViL3NlcnZpY2UvcmVsYXkuZ28gYi9pbnRlcm5hbC93ZWIvc2VydmljZS9yZWxheS5nbwpu
ZXcgZmlsZSBtb2RlIDEwMDY0NAppbmRleCAwMDAwMDAwLi45MDEwNjZiCi0tLSAvZGV2L251bGwK
KysrIGIvaW50ZXJuYWwvd2ViL3NlcnZpY2UvcmVsYXkuZ28KQEAgLTAsMCArMSwyNjYgQEAKK3Bh
Y2thZ2Ugc2VydmljZQorCitpbXBvcnQgKAorCSJjb250ZXh0IgorCSJjcnlwdG8vZWNkc2EiCisJ
ImNyeXB0by9lbGxpcHRpYyIKKwkiY3J5cHRvL3JhbmQiCisJImNyeXB0by9zaGEyNTYiCisJImNy
eXB0by90bHMiCisJImNyeXB0by94NTA5IgorCSJjcnlwdG8veDUwOS9wa2l4IgorCSJlbmNvZGlu
Zy9oZXgiCisJImVuY29kaW5nL3BlbSIKKwkiZXJyb3JzIgorCSJmbXQiCisJIm1hdGgvYmlnIgor
CW1yYW5kICJtYXRoL3JhbmQvdjIiCisJIm5ldCIKKwkib3MiCisJIm9zL2V4ZWMiCisJInBhdGgv
ZmlsZXBhdGgiCisJInN0cmNvbnYiCisJInN0cmluZ3MiCisJInRpbWUiCisKKwkiZ2l0aHViLmNv
bS9taHNhbmFlaS8zeC11aS92My9pbnRlcm5hbC9jb25maWciCisJImdpdGh1Yi5jb20vbWhzYW5h
ZWkvM3gtdWkvdjMvaW50ZXJuYWwvbG9nZ2VyIgorCSJnaXRodWIuY29tL21oc2FuYWVpLzN4LXVp
L3YzL2ludGVybmFsL3V0aWwvbmV0c2FmZSIKKykKKworLy8gUmVsYXlTZXJ2aWNlIGJhY2tzIHRo
ZSBvbmUtY2xpY2sgcmVsYXkgYW5kIHByb3RvY29sLXRlbXBsYXRlIHRvb2xzOiByZW1vdGUKKy8v
IGNlcnRpZmljYXRlIGNoZWNrcywgc2VsZi1zaWduZWQgY2VydGlmaWNhdGVzLCBmcmVlIHBvcnRz
IGFuZCBmaXJld2FsbCBydWxlcy4KK3R5cGUgUmVsYXlTZXJ2aWNlIHN0cnVjdHt9CisKKy8vIFBl
ZXJDZXJ0SW5mbyBkZXNjcmliZXMgdGhlIFRMUyBjZXJ0aWZpY2F0ZSBhIHJlbW90ZSBzZXJ2ZXIg
cHJlc2VudHMgZm9yIGFuIFNOSS4KK3R5cGUgUGVlckNlcnRJbmZvIHN0cnVjdCB7CisJU2hhMjU2
ICAgIHN0cmluZyBganNvbjoic2hhMjU2ImAKKwlTdWJqZWN0ICAgc3RyaW5nIGBqc29uOiJzdWJq
ZWN0ImAKKwlJc3N1ZXIgICAgc3RyaW5nIGBqc29uOiJpc3N1ZXIiYAorCUROU05hbWVzICBzdHJp
bmcgYGpzb246ImRuc05hbWVzImAKKwlOb3RBZnRlciAgaW50NjQgIGBqc29uOiJub3RBZnRlciJg
CisJVmFsaWQgICAgIGJvb2wgICBganNvbjoidmFsaWQiYAorCVZlcmlmeUVyciBzdHJpbmcgYGpz
b246InZlcmlmeUVyciJgCit9CisKKy8vIEZldGNoUGVlckNlcnQgaGFuZHNoYWtlcyAod2l0aG91
dCB2ZXJpZmljYXRpb24pIHdpdGggYWRkcmVzczpwb3J0IHVzaW5nCisvLyBzZXJ2ZXJOYW1lIGFz
IFNOSSwgYW5kIHJlcG9ydHMgdGhlIGxlYWYgaGFzaCBwbHVzIHdoZXRoZXIgdGhlIGNoYWluIGlz
IHRydXN0ZWQKKy8vIGZvciB0aGF0IG5hbWUuIEEgdHJ1c3RlZCBjZXJ0aWZpY2F0ZSBuZWVkcyBu
byBwaW4sIHNvIGl0IHN1cnZpdmVzIHJlbmV3YWxzLgorZnVuYyAocyAqUmVsYXlTZXJ2aWNlKSBG
ZXRjaFBlZXJDZXJ0KGFkZHJlc3Mgc3RyaW5nLCBwb3J0IGludCwgc2VydmVyTmFtZSBzdHJpbmcs
IGFscG4gW11zdHJpbmcpICgqUGVlckNlcnRJbmZvLCBlcnJvcikgeworCWFkZHJlc3MgPSBzdHJp
bmdzLlRyaW1TcGFjZShhZGRyZXNzKQorCWlmIGFkZHJlc3MgPT0gIiIgfHwgcG9ydCA8PSAwIHx8
IHBvcnQgPiA2NTUzNSB7CisJCXJldHVybiBuaWwsIGVycm9ycy5OZXcoImludmFsaWQgYWRkcmVz
cyBvciBwb3J0IikKKwl9CisJc25pIDo9IHN0cmluZ3MuVHJpbVNwYWNlKHNlcnZlck5hbWUpCisJ
aWYgc25pID09ICIiICYmIG5ldC5QYXJzZUlQKGFkZHJlc3MpID09IG5pbCB7CisJCXNuaSA9IGFk
ZHJlc3MKKwl9CisJdmFyIHByb3RvcyBbXXN0cmluZworCWZvciBfLCBwIDo9IHJhbmdlIGFscG4g
eworCQlwID0gc3RyaW5ncy5UcmltU3BhY2UocCkKKwkJaWYgcCAhPSAiIiAmJiBwICE9ICJoMyIg
eworCQkJcHJvdG9zID0gYXBwZW5kKHByb3RvcywgcCkKKwkJfQorCX0KKwljdHgsIGNhbmNlbCA6
PSBjb250ZXh0LldpdGhUaW1lb3V0KG5ldHNhZmUuQ29udGV4dFdpdGhBbGxvd1ByaXZhdGUoY29u
dGV4dC5CYWNrZ3JvdW5kKCksIGZhbHNlKSwgMTAqdGltZS5TZWNvbmQpCisJZGVmZXIgY2FuY2Vs
KCkKKwlyYXcsIGVyciA6PSBuZXRzYWZlLlNTUkZHdWFyZGVkRGlhbENvbnRleHQoY3R4LCAidGNw
IiwgbmV0LkpvaW5Ib3N0UG9ydChhZGRyZXNzLCBzdHJjb252Lkl0b2EocG9ydCkpKQorCWlmIGVy
ciAhPSBuaWwgeworCQlyZXR1cm4gbmlsLCBmbXQuRXJyb3JmKCJkaWFsICVzOiVkIGZhaWxlZDog
JXciLCBhZGRyZXNzLCBwb3J0LCBlcnIpCisJfQorCWRlZmVyIHJhdy5DbG9zZSgpCisJXyA9IHJh
dy5TZXREZWFkbGluZSh0aW1lLk5vdygpLkFkZCgxMCAqIHRpbWUuU2Vjb25kKSkKKwljb25uIDo9
IHRscy5DbGllbnQocmF3LCAmdGxzLkNvbmZpZ3tTZXJ2ZXJOYW1lOiBzbmksIEluc2VjdXJlU2tp
cFZlcmlmeTogdHJ1ZSwgTmV4dFByb3RvczogcHJvdG9zfSkKKwlpZiBlcnIgOj0gY29ubi5IYW5k
c2hha2VDb250ZXh0KGN0eCk7IGVyciAhPSBuaWwgeworCQlyZXR1cm4gbmlsLCBmbXQuRXJyb3Jm
KCJ0bHMgaGFuZHNoYWtlIHdpdGggJXM6JWQgZmFpbGVkOiAldyIsIGFkZHJlc3MsIHBvcnQsIGVy
cikKKwl9CisJY2VydHMgOj0gY29ubi5Db25uZWN0aW9uU3RhdGUoKS5QZWVyQ2VydGlmaWNhdGVz
CisJaWYgbGVuKGNlcnRzKSA9PSAwIHsKKwkJcmV0dXJuIG5pbCwgZXJyb3JzLk5ldygic2VydmVy
IHNlbnQgbm8gY2VydGlmaWNhdGUiKQorCX0KKwlsZWFmIDo9IGNlcnRzWzBdCisJc3VtIDo9IHNo
YTI1Ni5TdW0yNTYobGVhZi5SYXcpCisJaW5mbyA6PSAmUGVlckNlcnRJbmZveworCQlTaGEyNTY6
ICAgaGV4LkVuY29kZVRvU3RyaW5nKHN1bVs6XSksCisJCVN1YmplY3Q6ICBsZWFmLlN1YmplY3Qu
Q29tbW9uTmFtZSwKKwkJSXNzdWVyOiAgIGxlYWYuSXNzdWVyLkNvbW1vbk5hbWUsCisJCUROU05h
bWVzOiBzdHJpbmdzLkpvaW4obGVhZi5ETlNOYW1lcywgIiwiKSwKKwkJTm90QWZ0ZXI6IGxlYWYu
Tm90QWZ0ZXIuVW5peE1pbGxpKCksCisJfQorCW9wdHMgOj0geDUwOS5WZXJpZnlPcHRpb25ze0RO
U05hbWU6IHNuaSwgSW50ZXJtZWRpYXRlczogeDUwOS5OZXdDZXJ0UG9vbCgpfQorCWZvciBfLCBj
IDo9IHJhbmdlIGNlcnRzWzE6XSB7CisJCW9wdHMuSW50ZXJtZWRpYXRlcy5BZGRDZXJ0KGMpCisJ
fQorCWlmIF8sIGVyciA6PSBsZWFmLlZlcmlmeShvcHRzKTsgZXJyID09IG5pbCB7CisJCWluZm8u
VmFsaWQgPSB0cnVlCisJfSBlbHNlIHsKKwkJaW5mby5WZXJpZnlFcnIgPSBlcnIuRXJyb3IoKQor
CX0KKwlyZXR1cm4gaW5mbywgbmlsCit9CisKKy8vIFNlbGZTaWduZWRDZXJ0IGlzIGEgZ2VuZXJh
dGVkIGNlcnRpZmljYXRlIGZvciBUTFMgaW5ib3VuZHMgd2l0aG91dCBhIHJlYWwgZG9tYWluLgor
Ly8gQ2VydEZpbGUvS2V5RmlsZSBob2xkIHRoZSBzYW1lIG1hdGVyaWFsIG9uIGRpc2sgZm9yIGZp
bGUtb25seSBjb25zdW1lcnMgKFRVSUMpLgordHlwZSBTZWxmU2lnbmVkQ2VydCBzdHJ1Y3Qgewor
CUNlcnQgICAgIHN0cmluZyBganNvbjoiY2VydCJgCisJS2V5ICAgICAgc3RyaW5nIGBqc29uOiJr
ZXkiYAorCVNoYTI1NiAgIHN0cmluZyBganNvbjoic2hhMjU2ImAKKwlDZXJ0RmlsZSBzdHJpbmcg
YGpzb246ImNlcnRGaWxlImAKKwlLZXlGaWxlICBzdHJpbmcgYGpzb246ImtleUZpbGUiYAorfQor
CisvLyBHZW5TZWxmU2lnbmVkQ2VydCBjcmVhdGVzIGEgMTAteWVhciBFQ0RTQSBQLTI1NiBjZXJ0
aWZpY2F0ZSBmb3Igc2VydmVyTmFtZQorLy8gYW5kIGFsc28gd3JpdGVzIGl0IHVuZGVyIDxkYiBm
b2xkZXI+L2NlcnRzL3NlbGZzaWduZWQtPGlkPi8uCitmdW5jIChzICpSZWxheVNlcnZpY2UpIEdl
blNlbGZTaWduZWRDZXJ0KHNlcnZlck5hbWUgc3RyaW5nKSAoKlNlbGZTaWduZWRDZXJ0LCBlcnJv
cikgeworCXNlcnZlck5hbWUgPSBzdHJpbmdzLlRyaW1TcGFjZShzZXJ2ZXJOYW1lKQorCWlmIHNl
cnZlck5hbWUgPT0gIiIgfHwgc3RyaW5ncy5Db250YWluc0FueShzZXJ2ZXJOYW1lLCAiL1xcIFx0
IikgeworCQlyZXR1cm4gbmlsLCBlcnJvcnMuTmV3KCJpbnZhbGlkIHNlcnZlciBuYW1lIikKKwl9
CisJb3V0LCBlcnIgOj0gbmV3U2VsZlNpZ25lZChzZXJ2ZXJOYW1lKQorCWlmIGVyciAhPSBuaWwg
eworCQlyZXR1cm4gbmlsLCBlcnIKKwl9CisJZGlyIDo9IGZpbGVwYXRoLkpvaW4oY29uZmlnLkdl
dERCRm9sZGVyUGF0aCgpLCAiY2VydHMiLCAic2VsZnNpZ25lZC0iK291dC5TaGEyNTZbOjEyXSkK
KwlvdXQuQ2VydEZpbGUgPSBmaWxlcGF0aC5Kb2luKGRpciwgImZ1bGxjaGFpbi5wZW0iKQorCW91
dC5LZXlGaWxlID0gZmlsZXBhdGguSm9pbihkaXIsICJwcml2a2V5LnBlbSIpCisJaWYgZXJyIDo9
IHdyaXRlQ2VydFBhaXIob3V0KTsgZXJyICE9IG5pbCB7CisJCXJldHVybiBuaWwsIGVycgorCX0K
KwlyZXR1cm4gb3V0LCBuaWwKK30KKworLy8gd3JpdGVDZXJ0UGFpciBzdG9yZXMgdGhlIFBFTXMg
YXQgb3V0LkNlcnRGaWxlIC8gb3V0LktleUZpbGUgKGtleSAwNjAwKS4KK2Z1bmMgd3JpdGVDZXJ0
UGFpcihvdXQgKlNlbGZTaWduZWRDZXJ0KSBlcnJvciB7CisJZm9yIF8sIGRpciA6PSByYW5nZSBb
XXN0cmluZ3tmaWxlcGF0aC5EaXIob3V0LkNlcnRGaWxlKSwgZmlsZXBhdGguRGlyKG91dC5LZXlG
aWxlKX0geworCQlpZiBlcnIgOj0gb3MuTWtkaXJBbGwoZGlyLCAwbzcwMCk7IGVyciAhPSBuaWwg
eworCQkJcmV0dXJuIGZtdC5FcnJvcmYoImNyZWF0ZSBjZXJ0IGRpcjogJXciLCBlcnIpCisJCX0K
Kwl9CisJaWYgZXJyIDo9IG9zLldyaXRlRmlsZShvdXQuQ2VydEZpbGUsIFtdYnl0ZShvdXQuQ2Vy
dCsiXG4iKSwgMG82NDQpOyBlcnIgIT0gbmlsIHsKKwkJcmV0dXJuIGVycgorCX0KKwlyZXR1cm4g
b3MuV3JpdGVGaWxlKG91dC5LZXlGaWxlLCBbXWJ5dGUob3V0LktleSsiXG4iKSwgMG82MDApCit9
CisKKy8vIG5ld1NlbGZTaWduZWQgYnVpbGRzIHRoZSBjZXJ0aWZpY2F0ZSBpbiBtZW1vcnk7IGZp
bGUgcGF0aHMgYXJlIGxlZnQgZW1wdHkuCitmdW5jIG5ld1NlbGZTaWduZWQoc2VydmVyTmFtZSBz
dHJpbmcpICgqU2VsZlNpZ25lZENlcnQsIGVycm9yKSB7CisJcHJpdiwgZXJyIDo9IGVjZHNhLkdl
bmVyYXRlS2V5KGVsbGlwdGljLlAyNTYoKSwgcmFuZC5SZWFkZXIpCisJaWYgZXJyICE9IG5pbCB7
CisJCXJldHVybiBuaWwsIGVycgorCX0KKwlzZXJpYWwsIGVyciA6PSByYW5kLkludChyYW5kLlJl
YWRlciwgbmV3KGJpZy5JbnQpLkxzaChiaWcuTmV3SW50KDEpLCAxMjApKQorCWlmIGVyciAhPSBu
aWwgeworCQlyZXR1cm4gbmlsLCBlcnIKKwl9CisJbm93IDo9IHRpbWUuTm93KCkKKwl0bXBsIDo9
ICZ4NTA5LkNlcnRpZmljYXRleworCQlTZXJpYWxOdW1iZXI6ICAgICAgICAgIHNlcmlhbCwKKwkJ
U3ViamVjdDogICAgICAgICAgICAgICBwa2l4Lk5hbWV7Q29tbW9uTmFtZTogc2VydmVyTmFtZX0s
CisJCU5vdEJlZm9yZTogICAgICAgICAgICAgbm93LkFkZCgtMjQgKiB0aW1lLkhvdXIpLAorCQlO
b3RBZnRlcjogICAgICAgICAgICAgIG5vdy5BZGREYXRlKDEwLCAwLCAwKSwKKwkJS2V5VXNhZ2U6
ICAgICAgICAgICAgICB4NTA5LktleVVzYWdlRGlnaXRhbFNpZ25hdHVyZSwKKwkJRXh0S2V5VXNh
Z2U6ICAgICAgICAgICBbXXg1MDkuRXh0S2V5VXNhZ2V7eDUwOS5FeHRLZXlVc2FnZVNlcnZlckF1
dGh9LAorCQlCYXNpY0NvbnN0cmFpbnRzVmFsaWQ6IHRydWUsCisJfQorCWlmIGlwIDo9IG5ldC5Q
YXJzZUlQKHNlcnZlck5hbWUpOyBpcCAhPSBuaWwgeworCQl0bXBsLklQQWRkcmVzc2VzID0gW11u
ZXQuSVB7aXB9CisJfSBlbHNlIHsKKwkJdG1wbC5ETlNOYW1lcyA9IFtdc3RyaW5ne3NlcnZlck5h
bWV9CisJfQorCWRlciwgZXJyIDo9IHg1MDkuQ3JlYXRlQ2VydGlmaWNhdGUocmFuZC5SZWFkZXIs
IHRtcGwsIHRtcGwsICZwcml2LlB1YmxpY0tleSwgcHJpdikKKwlpZiBlcnIgIT0gbmlsIHsKKwkJ
cmV0dXJuIG5pbCwgZXJyCisJfQorCWtleURlciwgZXJyIDo9IHg1MDkuTWFyc2hhbEVDUHJpdmF0
ZUtleShwcml2KQorCWlmIGVyciAhPSBuaWwgeworCQlyZXR1cm4gbmlsLCBlcnIKKwl9CisJc3Vt
IDo9IHNoYTI1Ni5TdW0yNTYoZGVyKQorCXJldHVybiAmU2VsZlNpZ25lZENlcnR7CisJCUNlcnQ6
ICAgc3RyaW5ncy5UcmltU3BhY2Uoc3RyaW5nKHBlbS5FbmNvZGVUb01lbW9yeSgmcGVtLkJsb2Nr
e1R5cGU6ICJDRVJUSUZJQ0FURSIsIEJ5dGVzOiBkZXJ9KSkpLAorCQlLZXk6ICAgIHN0cmluZ3Mu
VHJpbVNwYWNlKHN0cmluZyhwZW0uRW5jb2RlVG9NZW1vcnkoJnBlbS5CbG9ja3tUeXBlOiAiRUMg
UFJJVkFURSBLRVkiLCBCeXRlczoga2V5RGVyfSkpKSwKKwkJU2hhMjU2OiBoZXguRW5jb2RlVG9T
dHJpbmcoc3VtWzpdKSwKKwl9LCBuaWwKK30KKworLy8gRnJlZVBvcnRzIHJldHVybnMgdXAgdG8g
biByYW5kb20gcG9ydHMgaW4gWzIwMDAwLCA2MDAwMF0gdGhhdCBhcmUgZnJlZSBmb3IKKy8vIGJv
dGggVENQIGFuZCBVRFAgcmlnaHQgbm93IGFuZCBub3QgbGlzdGVkIGluIGV4Y2x1ZGUuCitmdW5j
IChzICpSZWxheVNlcnZpY2UpIEZyZWVQb3J0cyhuIGludCwgZXhjbHVkZSBtYXBbaW50XWJvb2wp
IFtdaW50IHsKKwlpZiBuIDwgMSB7CisJCW4gPSAxCisJfQorCWlmIG4gPiAxMCB7CisJCW4gPSAx
MAorCX0KKwlwb3J0cyA6PSBtYWtlKFtdaW50LCAwLCBuKQorCXRyaWVkIDo9IG1hcFtpbnRdYm9v
bHt9CisJZm9yIGF0dGVtcHRzIDo9IDA7IGxlbihwb3J0cykgPCBuICYmIGF0dGVtcHRzIDwgNTAw
OyBhdHRlbXB0cysrIHsKKwkJcCA6PSAyMDAwMCArIG1yYW5kLkludE4oNDAwMDEpCisJCWlmIHRy
aWVkW3BdIHx8IGV4Y2x1ZGVbcF0geworCQkJY29udGludWUKKwkJfQorCQl0cmllZFtwXSA9IHRy
dWUKKwkJbCwgZXJyIDo9IG5ldC5MaXN0ZW4oInRjcCIsICI6IitzdHJjb252Lkl0b2EocCkpCisJ
CWlmIGVyciAhPSBuaWwgeworCQkJY29udGludWUKKwkJfQorCQlsLkNsb3NlKCkKKwkJdSwgZXJy
IDo9IG5ldC5MaXN0ZW5QYWNrZXQoInVkcCIsICI6IitzdHJjb252Lkl0b2EocCkpCisJCWlmIGVy
ciAhPSBuaWwgeworCQkJY29udGludWUKKwkJfQorCQl1LkNsb3NlKCkKKwkJcG9ydHMgPSBhcHBl
bmQocG9ydHMsIHApCisJfQorCXJldHVybiBwb3J0cworfQorCisvLyBPcGVuRmlyZXdhbGxQb3J0
IGFsbG93cyBhbiBpbmJvdW5kIHBvcnQgaW4gdGhlIGhvc3QgZmlyZXdhbGwgKHVmdywgd2hpY2gg
dGhlCisvLyBCVC9hYVBhbmVsIGZpcmV3YWxsIGRyaXZlcyBvbiBEZWJpYW4vVWJ1bnR1LCBvciBm
aXJld2FsbGQpLiBCZXN0IGVmZm9ydDogaXQKKy8vIGRvZXMgbm90aGluZyB3aXRob3V0IGFuIGFj
dGl2ZSBmaXJld2FsbCBvciBmb3IgbG9vcGJhY2stb25seSBpbmJvdW5kcy4KKy8vIFVEUC1iYXNl
ZCBwcm90b2NvbHMgKEh5c3RlcmlhMiwgVFVJQywgV2lyZUd1YXJkLi4uKSBhbHNvIGdldCB0aGUg
VURQIHJ1bGUuCitmdW5jIE9wZW5GaXJld2FsbFBvcnQobGlzdGVuIHN0cmluZywgcG9ydCBpbnQs
IHByb3RvY29sIHN0cmluZykgW11zdHJpbmcgeworCXZhciBvcGVuZWQgW11zdHJpbmcKKwlpZiBw
b3J0IDw9IDAgfHwgcG9ydCA+IDY1NTM1IHsKKwkJcmV0dXJuIG5pbAorCX0KKwlpZiBpcCA6PSBu
ZXQuUGFyc2VJUChzdHJpbmdzLlRyaW1TcGFjZShsaXN0ZW4pKTsgaXAgIT0gbmlsICYmIGlwLklz
TG9vcGJhY2soKSB7CisJCXJldHVybiBuaWwKKwl9CisJcHJvdG9zIDo9IFtdc3RyaW5neyJ0Y3Ai
fQorCXN3aXRjaCBzdHJpbmdzLlRvTG93ZXIocHJvdG9jb2wpIHsKKwljYXNlICJoeXN0ZXJpYSIs
ICJ0dWljIiwgIndpcmVndWFyZCIsICJhbW5lemlhd2ciLCAibWFzcXVlIjoKKwkJcHJvdG9zID0g
W11zdHJpbmd7InVkcCJ9CisJY2FzZSAic2hhZG93c29ja3MiLCAibWl4ZWQiLCAidHVubmVsIjoK
KwkJcHJvdG9zID0gW11zdHJpbmd7InRjcCIsICJ1ZHAifQorCX0KKwlwIDo9IHN0cmNvbnYuSXRv
YShwb3J0KQorCWlmIHVmdywgZXJyIDo9IGV4ZWMuTG9va1BhdGgoInVmdyIpOyBlcnIgPT0gbmls
IHsKKwkJaWYgb3V0LCBlcnIgOj0gZXhlYy5Db21tYW5kKHVmdywgInN0YXR1cyIpLk91dHB1dCgp
OyBlcnIgPT0gbmlsICYmIHN0cmluZ3MuQ29udGFpbnMoc3RyaW5nKG91dCksICJTdGF0dXM6IGFj
dGl2ZSIpIHsKKwkJCWZvciBfLCBwcm90byA6PSByYW5nZSBwcm90b3MgeworCQkJCWlmIG91dCwg
ZXJyIDo9IGV4ZWMuQ29tbWFuZCh1ZncsICJhbGxvdyIsIHArIi8iK3Byb3RvKS5Db21iaW5lZE91
dHB1dCgpOyBlcnIgIT0gbmlsIHsKKwkJCQkJbG9nZ2VyLldhcm5pbmdmKCJmaXJld2FsbDogdWZ3
IGFsbG93ICVzLyVzIGZhaWxlZDogJXYgJXMiLCBwLCBwcm90bywgZXJyLCBzdHJpbmdzLlRyaW1T
cGFjZShzdHJpbmcob3V0KSkpCisJCQkJfSBlbHNlIHsKKwkJCQkJb3BlbmVkID0gYXBwZW5kKG9w
ZW5lZCwgcCsiLyIrcHJvdG8pCisJCQkJCWxvZ2dlci5JbmZvZigiZmlyZXdhbGw6IHVmdyBhbGxv
d2VkICVzLyVzIiwgcCwgcHJvdG8pCisJCQkJfQorCQkJfQorCQl9CisJfQorCWlmIGZ3LCBlcnIg
Oj0gZXhlYy5Mb29rUGF0aCgiZmlyZXdhbGwtY21kIik7IGVyciA9PSBuaWwgJiYgZXhlYy5Db21t
YW5kKGZ3LCAiLS1zdGF0ZSIpLlJ1bigpID09IG5pbCB7CisJCWNoYW5nZWQgOj0gZmFsc2UKKwkJ
Zm9yIF8sIHByb3RvIDo9IHJhbmdlIHByb3RvcyB7CisJCQlpZiBvdXQsIGVyciA6PSBleGVjLkNv
bW1hbmQoZncsICItLXBlcm1hbmVudCIsICItLWFkZC1wb3J0PSIrcCsiLyIrcHJvdG8pLkNvbWJp
bmVkT3V0cHV0KCk7IGVyciAhPSBuaWwgeworCQkJCWxvZ2dlci5XYXJuaW5nZigiZmlyZXdhbGw6
IGZpcmV3YWxsZCBhZGQtcG9ydCAlcy8lcyBmYWlsZWQ6ICV2ICVzIiwgcCwgcHJvdG8sIGVyciwg
c3RyaW5ncy5UcmltU3BhY2Uoc3RyaW5nKG91dCkpKQorCQkJfSBlbHNlIHsKKwkJCQljaGFuZ2Vk
ID0gdHJ1ZQorCQkJCW9wZW5lZCA9IGFwcGVuZChvcGVuZWQsIHArIi8iK3Byb3RvKQorCQkJCWxv
Z2dlci5JbmZvZigiZmlyZXdhbGw6IGZpcmV3YWxsZCBhbGxvd2VkICVzLyVzIiwgcCwgcHJvdG8p
CisJCQl9CisJCX0KKwkJaWYgY2hhbmdlZCB7CisJCQlfID0gZXhlYy5Db21tYW5kKGZ3LCAiLS1y
ZWxvYWQiKS5SdW4oKQorCQl9CisJfQorCXJldHVybiBvcGVuZWQKK30KZGlmZiAtLWdpdCBhL2lu
dGVybmFsL3dlYi90cmFuc2xhdGlvbi9lbi1VUy5qc29uIGIvaW50ZXJuYWwvd2ViL3RyYW5zbGF0
aW9uL2VuLVVTLmpzb24KaW5kZXggMzhhM2M2Ny4uODlmMWI0NyAxMDA2NDQKLS0tIGEvaW50ZXJu
YWwvd2ViL3RyYW5zbGF0aW9uL2VuLVVTLmpzb24KKysrIGIvaW50ZXJuYWwvd2ViL3RyYW5zbGF0
aW9uL2VuLVVTLmpzb24KQEAgLTI5Miw3ICsyOTIsMzggQEAKICAgICAgICJpbXBvcnRLZWVwSG9z
dFNldHRpbmdzIjogIktlZXAgdGhpcyBtYWNoaW5lJ3Mgc2V0dGluZ3MiLAogICAgICAgImltcG9y
dEtlZXBIb3N0U2V0dGluZ3NEZXNjIjogIktlZXBzIHRoaXMgcGFuZWwncyBsaXN0ZW4gYWRkcmVz
c2VzLCBwb3J0cywgYmFzZSBwYXRoLCBjZXJ0aWZpY2F0ZXMgYW5kIG5vZGUgaWRlbnRpdHkgaW5z
dGVhZCBvZiB0YWtpbmcgdGhlbSBmcm9tIHRoZSB1cGxvYWRlZCBmaWxlLiIsCiAgICAgICAibG9n
TGluZXMiOiAiTnVtYmVyIG9mIGxpbmVzIiwKLSAgICAgICJ0aW1lUmFuZ2UiOiAiVGltZSByYW5n
ZSIKKyAgICAgICJ0aW1lUmFuZ2UiOiAiVGltZSByYW5nZSIsCisgICAgICAibGVnYWN5SW1wb3J0
IjogIkltcG9ydCBmcm9tIG9sZGVyIHBhbmVsICgyLngpIiwKKyAgICAgICJsZWdhY3lJbXBvcnRE
ZXNjIjogIlVwbG9hZCB4LXVpLmRiIGZyb20gYW4gb2xkZXIgM3gtdWkveC11aSBwYW5lbC4gRGF0
YSBpcyBtaWdyYXRlZCwgdGhlIG9sZCBwYW5lbCBwb3J0LCBwYXRoIGFuZCBsb2dpbnMgYXJlIHVz
ZWQsIG1pc3NpbmcgY2VydGlmaWNhdGUgZmlsZXMgYXJlIHJlY3JlYXRlZCAobmFtZWQgYWZ0ZXIg
ZWFjaCBub2RlJ3MgU05JKSBhbmQgYWxsIG5vZGUgcG9ydHMgYXJlIG9wZW5lZC4gQWZ0ZXJ3YXJk
cyB5b3UgYXJlIHRha2VuIHRvIHRoZSBvbGQgcGFuZWwgYWRkcmVzcy4iLAorICAgICAgImxlZ2Fj
eUltcG9ydERvbmUiOiAiSW1wb3J0ZWQge2luYm91bmRzfSBpbmJvdW5kcywgcmVjcmVhdGVkIHtj
ZXJ0c30gY2VydGlmaWNhdGVzLCBvcGVuZWQge3BvcnRzfSBwb3J0cy4gUmVzdGFydGluZywgdGhl
biBvcGVuaW5nIHt1cmx9IOKApiIsCisgICAgICAia2l0RG9tYWluIjogeworICAgICAgICAidGl0
bGUiOiAiUGFuZWwgZG9tYWluIC8gY2VydGlmaWNhdGUiLAorICAgICAgICAiY3VycmVudCI6ICJD
dXJyZW50IGRvbWFpbiIsCisgICAgICAgICJub25lIjogIk5vdCBzZXQiLAorICAgICAgICAiY2Vy
dCI6ICJDZXJ0aWZpY2F0ZSIsCisgICAgICAgICJjZXJ0VHJ1c3RlZCI6ICJUcnVzdGVkICh7aXNz
dWVyfSkiLAorICAgICAgICAiY2VydFNlbGYiOiAiU2VsZi1zaWduZWQiLAorICAgICAgICAiY2Vy
dE1pc3NpbmciOiAiTm9uZSIsCisgICAgICAgICJleHBpcmVzIjogImV4cGlyZXMge2RhdGV9IiwK
KyAgICAgICAgInNlcnZlcklwIjogIlNlcnZlciBJUCIsCisgICAgICAgICJ1bmF2YWlsYWJsZSI6
ICJUaGUgeC11aS1raXQgZG9tYWluIHNlcnZpY2UgaXMgbm90IGluc3RhbGxlZC4gUnVuIG9uY2Ug
b24gdGhlIHNlcnZlcjogeC11aS1raXQgZW5hYmxlLXdlYi1kb21haW4iLAorICAgICAgICAibmV3
RG9tYWluIjogIk5ldyBkb21haW4iLAorICAgICAgICAicGxhY2Vob2xkZXIiOiAiZS5nLiBwYW5l
bC5leGFtcGxlLmNvbSIsCisgICAgICAgICJjaGVjayI6ICJDaGVjayBETlMiLAorICAgICAgICAi
bWF0Y2giOiAie2RvbWFpbn0gcG9pbnRzIHRvIHRoaXMgc2VydmVyICh7aXB9KS4gUmVhZHkgdG8g
aXNzdWUgYSBjZXJ0aWZpY2F0ZS4iLAorICAgICAgICAibWlzbWF0Y2giOiAie2RvbWFpbn0gcG9p
bnRzIHRvIHtyZXNvbHZlZH0sIG5vdCB0aGlzIHNlcnZlciAoe2lwfSkuIEFkZCBhbiBBIHJlY29y
ZCB3aXRoIHZhbHVlIHtpcH0gYW5kIGNoZWNrIGFnYWluIGluIGEgZmV3IG1pbnV0ZXMuIiwKKyAg
ICAgICAgInVucmVzb2x2ZWQiOiAie2RvbWFpbn0gZG9lcyBub3QgcmVzb2x2ZSB5ZXQuIEFkZCBh
biBBIHJlY29yZCB3aXRoIHZhbHVlIHtpcH0gYW5kIGNoZWNrIGFnYWluIGluIGEgZmV3IG1pbnV0
ZXMuIiwKKyAgICAgICAgImFwcGx5IjogIklzc3VlIGNlcnRpZmljYXRlIGFuZCBzd2l0Y2giLAor
ICAgICAgICAiYXBwbHlIaW50IjogIklzc3VlcyBhIExldCdzIEVuY3J5cHQgY2VydGlmaWNhdGUg
KGF1dG8tcmVuZXdlZCkgZm9yIHRoZSBuZXcgZG9tYWluLCB0aGVuIHJlc3RhcnRzIHRoZSBwYW5l
bCAofjEwIHMpLiBQb3J0IDgwIG11c3QgYmUgb3BlbiBpbiB0aGUgcHJvdmlkZXIgZmlyZXdhbGwu
IiwKKyAgICAgICAgInF1ZXVlZCI6ICJTdWJtaXR0ZWQsIHdhaXRpbmcgZm9yIHRoZSBzZXJ2ZXLi
gKYiLAorICAgICAgICAicnVubmluZyI6ICJJc3N1aW5nIGEgY2VydGlmaWNhdGUgZm9yIHtkb21h
aW59ICgzMCBzIOKAkyAyIG1pbinigKYiLAorICAgICAgICAib2siOiAiU3dpdGNoZWQgdG8ge2Rv
bWFpbn0uIE5ldyBwYW5lbCBhZGRyZXNzOiIsCisgICAgICAgICJmYWlsIjogIkZhaWxlZDoge21z
Z30iLAorICAgICAgICAibG9nIjogIkxvZyIsCisgICAgICAgICJvcGVuIjogIk9wZW4gbmV3IGFk
ZHJlc3MiLAorICAgICAgICAibm90ZSI6ICJOb2RlcyB0aGF0IHVzZSB0aGlzIGNlcnRpZmljYXRl
IHN3aXRjaCB0byB0aGUgbmV3IG9uZSB0b287IGNsaWVudHMgdGhhdCBza2lwIGNlcnRpZmljYXRl
IHZlcmlmaWNhdGlvbiBrZWVwIHdvcmtpbmcuIFVwZGF0ZSB0aGUgc2VydmVyIGFkZHJlc3MgaW4g
Y2xpZW50cyB0byB0aGUgbmV3IGRvbWFpbiB5b3Vyc2VsZi4iCisgICAgICB9LAorICAgICAgImtp
dERvbWFpbkJ0biI6ICJEb21haW4iCiAgICAgfSwKICAgICAiaW5ib3VuZHMiOiB7CiAgICAgICAi
dG90YWxEb3duVXAiOiAiVG90YWwgU2VudC9SZWNlaXZlZCIsCkBAIC03ODUsNyArODE2LDI3IEBA
CiAgICAgICAgICJwZWVyTnVtYmVyIjogIlBlZXIge259IiwKICAgICAgICAgInBlZXJOdW1iZXJD
b25maWciOiAiUGVlciB7bn0gY29uZmlnIgogICAgICAgfSwKLSAgICAgICJzbmlmZmluZ0Rlc3RP
dmVycmlkZSI6ICJEZXN0aW5hdGlvbiBvdmVycmlkZSIKKyAgICAgICJzbmlmZmluZ0Rlc3RPdmVy
cmlkZSI6ICJEZXN0aW5hdGlvbiBvdmVycmlkZSIsCisgICAgICAidHBsIjogeworICAgICAgICAi
dGl0bGUiOiAiUHJvdG9jb2wgVGVtcGxhdGVzIiwKKyAgICAgICAgInRlbXBsYXRlIjogIlRlbXBs
YXRlIiwKKyAgICAgICAgImFsbCI6ICJBbGwgcHJvdG9jb2xzIiwKKyAgICAgICAgInNlbGZTaWdu
ZWQiOiAic2VsZi1zaWduZWQiLAorICAgICAgICAidW5zdXBwb3J0ZWQiOiAibm90IHN1cHBvcnRl
ZCBieSB0aGlzIHBhbmVsIiwKKyAgICAgICAgInJlbWFyayI6ICJSZW1hcmsgcHJlZml4IiwKKyAg
ICAgICAgInJhbmRvbVBvcnQiOiAiUGljayBuZXcgZnJlZSBwb3J0cyIsCisgICAgICAgICJwb3J0
VXNlZCI6ICJQb3J0IGFscmVhZHkgaW4gdXNlIiwKKyAgICAgICAgInJlYWxpdHlUYXJnZXQiOiAi
UmVhbGl0eSB0YXJnZXQiLAorICAgICAgICAic2NhbiI6ICJTY2FuIiwKKyAgICAgICAgInNjYW5C
ZXN0IjogIkJlc3QgcmVhY2hhYmxlIHRhcmdldCIsCisgICAgICAgICJzY2FuRmFpbGVkIjogIk5v
IHJlYWNoYWJsZSBSZWFsaXR5IHRhcmdldCBmb3VuZCBhdXRvbWF0aWNhbGx5OyBlbnRlciBvbmUg
YXMgaG9zdDo0NDMuIiwKKyAgICAgICAgImNlcnRTbmkiOiAiQ2VydGlmaWNhdGUgZG9tYWluIChT
TkkpIiwKKyAgICAgICAgImFueXRsc0hpbnQiOiAiQW55VExTIGlzIGEgc2luZy1ib3ggcHJvdG9j
b2w7IHRoaXMgcGFuZWwncyBjb3JlcyBjYW5ub3Qgc2VydmUgaXQgYXMgYW4gaW5ib3VuZC4iLAor
ICAgICAgICAiZmlyZXdhbGwiOiAiUG9ydHMgYXJlIG9wZW5lZCBpbiB1ZncvZmlyZXdhbGxkIGF1
dG9tYXRpY2FsbHkuIEFsc28gYWxsb3cgdGhlbSBpbiB0aGUgY2xvdWQgc2VjdXJpdHkgZ3JvdXA6
IiwKKyAgICAgICAgInNlbGZTaWduZWRIaW50IjogIlNlbGYtc2lnbmVkIGNlcnRpZmljYXRlczog
VHJvamFuL0h5c3RlcmlhMiBsaW5rcyBjYXJyeSB0aGUgY2VydGlmaWNhdGUgZmluZ2VycHJpbnQg
KHBjcy9waW5TSEEyNTYpIGZvciBjdXJyZW50IGNsaWVudHM7IFRVSUMgbGlua3Mgc2tpcCB2ZXJp
ZmljYXRpb24uIE9sZGVyIGNsaWVudHMgbWF5IG5lZWQgY2VydGlmaWNhdGUgdmVyaWZpY2F0aW9u
IHR1cm5lZCBvZmYgbWFudWFsbHkuIiwKKyAgICAgICAgImNyZWF0ZSI6ICJDcmVhdGUiLAorICAg
ICAgICAiZG9uZSI6ICJJbmJvdW5kcyBjcmVhdGVkOiB7Y291bnR9IgorICAgICAgfQogICAgIH0s
CiAgICAgImNsaWVudHMiOiB7CiAgICAgICAidGFiQmFzaWNzIjogIkJhc2ljcyIsCkBAIC0yNDky
LDcgKzI1NDMsMzIgQEAKICAgICAgICJkZWZhdWx0T3V0Ym91bmREZXNjIjogIlRyYWZmaWMgdGhh
dCBkb2VzIG5vdCBtYXRjaCBhbnkgcm91dGluZyBydWxlIHVzZXMgdGhpcyBvdXRib3VuZCAoWHJh
eSB1c2VzIHRoZSBmaXJzdCBvdXRib3VuZCBpbiB0aGUgbGlzdCkuIiwKICAgICAgICJyb3V0aW5n
U2NyaXB0IjogIlJvdXRpbmcgU2NyaXB0IiwKICAgICAgICJyb3V0aW5nU2NyaXB0RGVzYyI6ICJQ
YXRoIHRvIGEgLmx1YSBmaWxlIGRlZmluaW5nIEhhbmRsZVJvdXRlLCBhYnNvbHV0ZSBvciByZWxh
dGl2ZSB0byB0aGUgWHJheSBiaW4gZm9sZGVyLiBUaGUgc2NyaXB0IHRoZW4gcGlja3MgZXZlcnkg
cm91dGUgYW5kIFhyYXkgaWdub3JlcyBhbGwgcm91dGluZyBydWxlcywgdGhlIHBhbmVsJ3MgYXBp
IHJ1bGUgaW5jbHVkZWQ6IHNlbmQgdGhlIGFwaSBpbmJvdW5kIHRvIHRoZSBhcGkgb3V0Ym91bmQg
b3IgdHJhZmZpYyBzdGF0cyBhbmQgbGl2ZSBjbGllbnQgY2hhbmdlcyBzdG9wLiBYcmF5IHdpbGwg
bm90IHN0YXJ0IGlmIHRoZSBmaWxlIGlzIG1pc3Npbmcgb3IgaW52YWxpZC4iLAotICAgICAgInJv
dXRpbmdTY3JpcHRBY3RpdmUiOiAiQSByb3V0aW5nIHNjcmlwdCBpcyBzZXQgdW5kZXIge3NlY3Rp
b259LCBzbyBYcmF5IGlnbm9yZXMgdGhlc2UgcnVsZXMuIgorICAgICAgInJvdXRpbmdTY3JpcHRB
Y3RpdmUiOiAiQSByb3V0aW5nIHNjcmlwdCBpcyBzZXQgdW5kZXIge3NlY3Rpb259LCBzbyBYcmF5
IGlnbm9yZXMgdGhlc2UgcnVsZXMuIiwKKyAgICAgICJyZWxheSI6IHsKKyAgICAgICAgInRpdGxl
IjogIk9uZS1jbGljayBSZWxheSIsCisgICAgICAgICJhZGQiOiAiQWRkIFJlbGF5IiwKKyAgICAg
ICAgImRlc2MiOiAiUGFzdGUgdGhlIGxhbmRpbmcgbm9kZSdzIHNoYXJlIGxpbmsgYW5kIGNob29z
ZSB3aGljaCBpbmJvdW5kcyBvbiB0aGlzIHNlcnZlciBmb3J3YXJkIHRvIGl0LiBBbiBvdXRib3Vu
ZCBhbmQgYSByb3V0aW5nIHJ1bGUgYXJlIGNyZWF0ZWQsIHNhdmVkLCBhbmQgWHJheSByZXN0YXJ0
cy4iLAorICAgICAgICAibGluayI6ICJMYW5kaW5nIGxpbmsiLAorICAgICAgICAiYmFkTGluayI6
ICJVbnJlY29nbml6ZWQgbGluayIsCisgICAgICAgICJjZXJ0IjogIkNlcnRpZmljYXRlIiwKKyAg
ICAgICAgImluc2VjdXJlSGludCI6ICJUaGlzIGxpbmsgc2tpcHMgY2VydGlmaWNhdGUgdmVyaWZp
Y2F0aW9uIChhbGxvd0luc2VjdXJlKSwgd2hpY2ggWHJheSBubyBsb25nZXIgc3VwcG9ydHMuIFRo
ZSBjZXJ0aWZpY2F0ZSB3YXMgY2hlY2tlZDogYSB0cnVzdGVkIG9uZSBpcyB2ZXJpZmllZCBub3Jt
YWxseSwgb3RoZXJ3aXNlIGl0cyBTSEEyNTYgZmluZ2VycHJpbnQgaXMgcGlubmVkLiIsCisgICAg
ICAgICJpbnNlY3VyZVVkcEhpbnQiOiAiVGhpcyBVRFAgbGluayBza2lwcyBjZXJ0aWZpY2F0ZSB2
ZXJpZmljYXRpb24sIHdoaWNoIFhyYXkgbm8gbG9uZ2VyIHN1cHBvcnRzLCBhbmQgaXRzIGNlcnRp
ZmljYXRlIGNhbm5vdCBiZSBmZXRjaGVkIG92ZXIgVENQLiBQYXN0ZSB0aGUgc2VydmVyIGNlcnRp
ZmljYXRlJ3MgU0hBMjU2IGZpbmdlcnByaW50IGJlbG93LiIsCisgICAgICAgICJmZXRjaENlcnQi
OiAiQ2hlY2sgY2VydGlmaWNhdGUiLAorICAgICAgICAiY2VydFZhbGlkIjogIlRydXN0ZWQgY2Vy
dGlmaWNhdGUiLAorICAgICAgICAiY2VydFBpbm5lZCI6ICJGaW5nZXJwcmludCBwaW5uZWQiLAor
ICAgICAgICAiY2VydEV4cGlyZSI6ICJleHBpcmVzIiwKKyAgICAgICAgInBpblBsYWNlaG9sZGVy
IjogIkNlcnRpZmljYXRlIFNIQTI1NiBmaW5nZXJwcmludCAoZW1wdHkgPSBub3JtYWwgdmVyaWZp
Y2F0aW9uKSIsCisgICAgICAgICJkdXBUYWciOiAiVGhpcyB0YWcgYWxyZWFkeSBleGlzdHMiLAor
ICAgICAgICAiaW5ib3VuZHMiOiAiUmVsYXkgaW5ib3VuZHMiLAorICAgICAgICAiaW5ib3VuZHNI
aW50IjogIkluYm91bmRzIHRoYXQgZm9yd2FyZCB0byB0aGUgbGFuZGluZyBub2RlIiwKKyAgICAg
ICAgInJlcGxhY2VIaW50IjogIk1vdmVkIGZyb206IiwKKyAgICAgICAgInRlc3QiOiAiVGVzdCIs
CisgICAgICAgICJ0ZXN0Tm93IjogIlRlc3Qgbm93IiwKKyAgICAgICAgImZhaWwiOiAiRmFpbGVk
IiwKKyAgICAgICAgImNvbmZpZ1JlamVjdGVkIjogIlhyYXkgcmVqZWN0cyB0aGlzIG91dGJvdW5k
LCBzbyBub3RoaW5nIHdhcyBzYXZlZCAoc2F2aW5nIGl0IHdvdWxkIHN0b3AgWHJheSkuIFNlZSB0
aGUgZXJyb3IgYmVsb3cuIiwKKyAgICAgICAgImFkZGVkQnV0RmFpbGVkIjogIlJlbGF5IGFkZGVk
LCBidXQgdGhlIGxhbmRpbmcgbm9kZSBpcyBub3QgcmVhY2hhYmxlIHlldC4gQ2hlY2sgdGhlIHRl
c3QgcmVzdWx0LiIsCisgICAgICAgICJhZGRlZCI6ICJSZWxheSBhZGRlZCIKKyAgICAgIH0KICAg
ICB9LAogICAgICJzcG9uc29ycyI6IHsKICAgICAgICJ0aXRsZSI6ICJTcG9uc29ycyIsCmRpZmYg
LS1naXQgYS9pbnRlcm5hbC93ZWIvdHJhbnNsYXRpb24vemgtQ04uanNvbiBiL2ludGVybmFsL3dl
Yi90cmFuc2xhdGlvbi96aC1DTi5qc29uCmluZGV4IDBlZjYwMjguLjRhYTg5ZmIgMTAwNjQ0Ci0t
LSBhL2ludGVybmFsL3dlYi90cmFuc2xhdGlvbi96aC1DTi5qc29uCisrKyBiL2ludGVybmFsL3dl
Yi90cmFuc2xhdGlvbi96aC1DTi5qc29uCkBAIC0yOTIsNyArMjkyLDM4IEBACiAgICAgICAiaW1w
b3J0S2VlcEhvc3RTZXR0aW5ncyI6ICLkv53nlZnmnKzmnLrorr7nva4iLAogICAgICAgImltcG9y
dEtlZXBIb3N0U2V0dGluZ3NEZXNjIjogIuS/neeVmeacrOmdouadv+eahOebkeWQrOWcsOWdgOOA
geerr+WPo+OAgeWfuuehgOi3r+W+hOOAgeivgeS5puWSjOiKgueCuei6q+S7ve+8jOiAjOS4jeaY
r+S9v+eUqOS4iuS8oOaWh+S7tuS4reeahOWAvOOAgiIsCiAgICAgICAibG9nTGluZXMiOiAi6KGM
5pWwIiwKLSAgICAgICJ0aW1lUmFuZ2UiOiAi5pe26Ze06IyD5Zu0IgorICAgICAgInRpbWVSYW5n
ZSI6ICLml7bpl7TojIPlm7QiLAorICAgICAgImxlZ2FjeUltcG9ydCI6ICLogIHniYjmnKzlr7zl
haXvvIgyLngg6Z2i5p2/55qEIHgtdWkuZGLvvIkiLAorICAgICAgImxlZ2FjeUltcG9ydERlc2Mi
OiAi5LiK5Lyg6ICB54mIIDN4LXVpIC8geC11aSDpnaLmnb/nmoQgeC11aS5kYu+8muiHquWKqOi/
geenu+aVsOaNru+8jOS9v+eUqOiAgemdouadv+eahOerr+WPo+OAgei3r+W+hOWSjOi0puWPt+Wv
huegge+8jOihpem9kOe8uuWkseeahOivgeS5pu+8iOWQjeensOeUqOiKgueCueeahCBTTknvvInv
vIzlubbmlL7ooYzmiYDmnInoioLngrnnq6/lj6PjgILlrozmiJDlkI7oh6rliqjot7PovazliLDo
gIHpnaLmnb/lnLDlnYDjgIIiLAorICAgICAgImxlZ2FjeUltcG9ydERvbmUiOiAi5bey5a+85YWl
IHtpbmJvdW5kc30g5Liq5YWl56uZ77yM6KGl6b2QIHtjZXJ0c30g5byg6K+B5Lmm77yM5pS+6KGM
IHtwb3J0c30g5Liq56uv5Y+j44CC6Z2i5p2/6YeN5ZCv5Lit77yM56iN5ZCO6Lez6L2s5YiwIHt1
cmx9IOKApiIsCisgICAgICAia2l0RG9tYWluIjogeworICAgICAgICAidGl0bGUiOiAi6Z2i5p2/
5Z+f5ZCNIC8g6K+B5LmmIiwKKyAgICAgICAgImN1cnJlbnQiOiAi5b2T5YmN5Z+f5ZCNIiwKKyAg
ICAgICAgIm5vbmUiOiAi5pyq6K6+572uIiwKKyAgICAgICAgImNlcnQiOiAi6K+B5LmmIiwKKyAg
ICAgICAgImNlcnRUcnVzdGVkIjogIuato+W8j+ivgeS5pu+8iHtpc3N1ZXJ977yJIiwKKyAgICAg
ICAgImNlcnRTZWxmIjogIuiHquetvuivgeS5piIsCisgICAgICAgICJjZXJ0TWlzc2luZyI6ICLm
sqHmnInor4HkuaYiLAorICAgICAgICAiZXhwaXJlcyI6ICLliLDmnJ8ge2RhdGV9IiwKKyAgICAg
ICAgInNlcnZlcklwIjogIuacrOacuiBJUCIsCisgICAgICAgICJ1bmF2YWlsYWJsZSI6ICLmsqHm
nInmo4DmtYvliLAgeC11aS1raXQg55qE5Z+f5ZCN5pyN5Yqh44CC6K+35Zyo5pyN5Yqh5Zmo5LiK
6L+Q6KGM5LiA5qyh77yaeC11aS1raXQgZW5hYmxlLXdlYi1kb21haW4iLAorICAgICAgICAibmV3
RG9tYWluIjogIuaWsOWfn+WQjSIsCisgICAgICAgICJwbGFjZWhvbGRlciI6ICLkvovlpoIgcGFu
ZWwuZXhhbXBsZS5jb20iLAorICAgICAgICAiY2hlY2siOiAi5qOA5p+l6Kej5p6QIiwKKyAgICAg
ICAgIm1hdGNoIjogIntkb21haW59IOW3suino+aekOWIsOacrOacuiB7aXB977yM5Y+v5Lul55Sz
6K+36K+B5Lmm44CCIiwKKyAgICAgICAgIm1pc21hdGNoIjogIntkb21haW59IOino+aekOWIsCB7
cmVzb2x2ZWR977yM5LiN5piv5pys5py6IHtpcH3jgILor7flhYjliLDln5/lkI3lkI7lj7Dmt7vl
iqAgQSDorrDlvZXvvJrkuLvmnLrorrDlvZXloavln5/lkI3liY3nvIDvvIzorrDlvZXlgLzloasg
e2lwfe+8jOetieWHoOWIhumSn+WGjeajgOafpeOAgiIsCisgICAgICAgICJ1bnJlc29sdmVkIjog
Intkb21haW59IOi/mOayoeacieino+aekOOAguivt+WFiOWIsOWfn+WQjeWQjuWPsOa3u+WKoCBB
IOiusOW9le+8jOiusOW9leWAvOWhq+acrOacuiBJUCB7aXB977yM562J5Yeg5YiG6ZKf5YaN5qOA
5p+l44CCIiwKKyAgICAgICAgImFwcGx5IjogIueUs+ivt+ivgeS5puW5tuWIh+aNoiIsCisgICAg
ICAgICJhcHBseUhpbnQiOiAi5Lya55SoIExldCdzIEVuY3J5cHQg5Li65paw5Z+f5ZCN55Sz6K+3
5q2j5byP6K+B5Lmm77yI6Ieq5Yqo57ut5pyf77yJ77yM6Z2i5p2/6ZqP5ZCO6YeN5ZCv57qmIDEw
IOenkuOAgumcgOimgeS6keacjeWKoeWVhuWuieWFqOe7hOaUvuihjCA4MCDnq6/lj6PjgIIiLAor
ICAgICAgICAicXVldWVkIjogIuW3suaPkOS6pO+8jOetieW+heacjeWKoeWZqOWkhOeQhuKApiIs
CisgICAgICAgICJydW5uaW5nIjogIuato+WcqOS4uiB7ZG9tYWlufSDnlLPor7for4HkuabvvIjn
uqYgMzAg56eSfjIg5YiG6ZKf77yJ4oCmIiwKKyAgICAgICAgIm9rIjogIuW3suWIh+aNouWIsCB7
ZG9tYWlufeOAguaWsOeahOeuoeeQhuWcsOWdgO+8miIsCisgICAgICAgICJmYWlsIjogIuayoeac
ieaIkOWKn++8mnttc2d9IiwKKyAgICAgICAgImxvZyI6ICLor6bnu4bml6Xlv5ciLAorICAgICAg
ICAib3BlbiI6ICLmiZPlvIDmlrDlnLDlnYAiLAorICAgICAgICAibm90ZSI6ICLkvb/nlKjov5nl
vKDor4HkuabnmoToioLngrnkuZ/kvJrkuIDotbfmjaLmiJDmlrDor4HkuabvvIzlrqLmiLfnq6/l
vIDkuobjgIzlhYHorrjkuI3lronlhajjgI3nmoTkuI3lj5flvbHlk43vvJvlrqLmiLfnq6/ph4zl
oavnmoTmnI3liqHlmajlnLDlnYDpnIDopoHkvaDoh6rlt7HmlLnmiJDmlrDln5/lkI3jgIIiCisg
ICAgICB9LAorICAgICAgImtpdERvbWFpbkJ0biI6ICLln5/lkI3or4HkuaYiCiAgICAgfSwKICAg
ICAiaW5ib3VuZHMiOiB7CiAgICAgICAidG90YWxEb3duVXAiOiAi5oC75LiK5LygIC8g5LiL6L29
IiwKQEAgLTc4NSw3ICs4MTYsMjcgQEAKICAgICAgICAgInBlZXJOdW1iZXJDb25maWciOiAiUGVl
ciB7bn0g6YWN572uIgogICAgICAgfSwKICAgICAgICJzbmlmZmluZ0Rlc3RPdmVycmlkZSI6ICLn
m67moIfopobnm5YiLAotICAgICAgImFkdmFuY2VkVGl0bGUiOiAi6auY57qn6K6+572uIgorICAg
ICAgImFkdmFuY2VkVGl0bGUiOiAi6auY57qn6K6+572uIiwKKyAgICAgICJ0cGwiOiB7CisgICAg
ICAgICJ0aXRsZSI6ICLkuIDplK7ljY/orq7mqKHmnb8iLAorICAgICAgICAidGVtcGxhdGUiOiAi
5qih5p2/IiwKKyAgICAgICAgImFsbCI6ICLlhajpg6jljY/orq4iLAorICAgICAgICAic2VsZlNp
Z25lZCI6ICLoh6rnrb7or4HkuaYiLAorICAgICAgICAidW5zdXBwb3J0ZWQiOiAi5pys6Z2i5p2/
5LiN5pSv5oyBIiwKKyAgICAgICAgInJlbWFyayI6ICLlpIfms6jliY3nvIAiLAorICAgICAgICAi
cmFuZG9tUG9ydCI6ICLph43mlrDpmo/mnLrnqbrpl7Lnq6/lj6MiLAorICAgICAgICAicG9ydFVz
ZWQiOiAi56uv5Y+j5bey6KKr5Y2g55SoIiwKKyAgICAgICAgInJlYWxpdHlUYXJnZXQiOiAiUmVh
bGl0eSDnm67moIfnvZHnq5kiLAorICAgICAgICAic2NhbiI6ICLmiavmj48iLAorICAgICAgICAi
c2NhbkJlc3QiOiAi5pyA5L2z5Y+v55So55uu5qCHIiwKKyAgICAgICAgInNjYW5GYWlsZWQiOiAi
5rKh5pyJ6Ieq5Yqo5om+5Yiw5Y+v55So55qEIFJlYWxpdHkg55uu5qCH77yM6K+35omL5Yqo5aGr
5YaZ77yM5qC85byPIOWfn+WQjTo0NDPjgIIiLAorICAgICAgICAiY2VydFNuaSI6ICLor4Hkuabl
n5/lkI3vvIhTTknvvIkiLAorICAgICAgICAiYW55dGxzSGludCI6ICJBbnlUTFMg5pivIHNpbmct
Ym94IOeahOWNj+iuru+8jOacrOmdouadv+eahOWGheaguOS4jeiDveaKiuWug+W9k+WFpeermeS9
v+eUqOOAgiIsCisgICAgICAgICJmaXJld2FsbCI6ICLkvJroh6rliqjlnKggdWZ3L2ZpcmV3YWxs
ZCDmlL7ooYznq6/lj6PjgILkupHmnI3liqHllYblronlhajnu4Tov5jpnIDmiYvliqjmlL7ooYzv
vJoiLAorICAgICAgICAic2VsZlNpZ25lZEhpbnQiOiAi6Ieq562+6K+B5Lmm77yaVHJvamFuIC8g
SHlzdGVyaWEyIOeahOWIhuS6q+mTvuaOpeW4puacieivgeS5puaMh+e6ue+8iHBjcyAvIHBpblNI
QTI1Nu+8ie+8jOaWsOeJiOWuouaIt+err+WPr+ebtOaOpeS9v+eUqO+8m1RVSUMg6ZO+5o6l5Lya
6Lez6L+H6K+B5Lmm6aqM6K+B44CC5pen5a6i5oi356uv5Y+v6IO96ZyA6KaB5omL5Yqo5byA5ZCv
44CM6Lez6L+H6K+B5Lmm6aqM6K+B44CN44CCIiwKKyAgICAgICAgImNyZWF0ZSI6ICLkuIDplK7l
iJvlu7oiLAorICAgICAgICAiZG9uZSI6ICLlt7LliJvlu7oge2NvdW50fSDkuKrlhaXnq5kiCisg
ICAgICB9CiAgICAgfSwKICAgICAiY2xpZW50cyI6IHsKICAgICAgICJ0YWJCYXNpY3MiOiAi5Z+6
5pysIiwKQEAgLTIzNzEsNyArMjQyMiwzMiBAQAogICAgICAgImRlZmF1bHRPdXRib3VuZERlc2Mi
OiAi5pyq5Yy56YWN5Lu75L2V6Lev55Sx6KeE5YiZ55qE5rWB6YeP6LWw5q2k5Ye656uZ77yI5YiX
6KGo5Lit55qE56ys5LiA5Liq5Ye656uZ77yJ44CCIiwKICAgICAgICJyb3V0aW5nU2NyaXB0Ijog
Iui3r+eUseiEmuacrCIsCiAgICAgICAicm91dGluZ1NjcmlwdERlc2MiOiAi5a6a5LmJ5LqGIEhh
bmRsZVJvdXRlIOeahCAubHVhIOaWh+S7tui3r+W+hO+8jOWPr+S4uue7neWvuei3r+W+hOaIlueb
uOWvueS6jiBYcmF5IGJpbiDnm67lvZXnmoTot6/lvoTjgILorr7nva7lkI7nlLHohJrmnKzpgInm
i6nmiYDmnInot6/nlLHvvIxYcmF5IOS8muW/veeVpeWFqOmDqOi3r+eUseinhOWIme+8jOWMheaL
rOmdouadv+eahCBhcGkg6KeE5YiZ77ya6K+35oqKIGFwaSDlhaXnq5not6/nlLHliLAgYXBpIOWH
uuerme+8jOWQpuWImea1gemHj+e7n+iuoeWSjOWuouaIt+err+WPmOabtOeahOWunuaXtueUn+aV
iOmDveS8muWBnOatouOAguaWh+S7tuS4jeWtmOWcqOaIluaXoOaViOaXtiBYcmF5IOaXoOazleWQ
r+WKqOOAgiIsCi0gICAgICAicm91dGluZ1NjcmlwdEFjdGl2ZSI6ICLlt7LlnKjigJx7c2VjdGlv
bn3igJ3kuK3orr7nva7ot6/nlLHohJrmnKzvvIzlm6DmraQgWHJheSDkvJrlv73nlaXov5nkupvo
p4TliJnjgIIiCisgICAgICAicm91dGluZ1NjcmlwdEFjdGl2ZSI6ICLlt7LlnKjigJx7c2VjdGlv
bn3igJ3kuK3orr7nva7ot6/nlLHohJrmnKzvvIzlm6DmraQgWHJheSDkvJrlv73nlaXov5nkupvo
p4TliJnjgIIiLAorICAgICAgInJlbGF5IjogeworICAgICAgICAidGl0bGUiOiAi5LiA6ZSu5Lit
6L2sIiwKKyAgICAgICAgImFkZCI6ICLmt7vliqDkuK3ovawiLAorICAgICAgICAiZGVzYyI6ICLn
spjotLTokL3lnLDmnLrnmoTliIbkuqvpk77mjqXvvIzpgInmi6nmnKzmnLrlk6rkupvlhaXnq5no
vazlj5Hov4fljrvjgILkvJroh6rliqjliJvlu7rlh7rnq5nlkozot6/nlLHop4TliJnvvIzkv53l
rZjlubbph43lkK8gWHJheeOAgiIsCisgICAgICAgICJsaW5rIjogIuiQveWcsOacuumTvuaOpSIs
CisgICAgICAgICJiYWRMaW5rIjogIuaXoOazleivhuWIq+eahOmTvuaOpSIsCisgICAgICAgICJj
ZXJ0IjogIuivgeS5piIsCisgICAgICAgICJpbnNlY3VyZUhpbnQiOiAi6L+Z5Liq6ZO+5o6l6KaB
5rGC6Lez6L+H6K+B5Lmm6aqM6K+B77yIYWxsb3dJbnNlY3VyZe+8ie+8jOaWsOeJiCBYcmF5IOW3
suS4jeaUr+aMgeOAguW3suiHquWKqOajgOafpeivgeS5pu+8muivgeS5puacieaViOWwseato+W4
uOmqjOivge+8jOaXoOaViOWImeaUueeUqOivgeS5puaMh+e6ueWbuuWumuOAgiIsCisgICAgICAg
ICJpbnNlY3VyZVVkcEhpbnQiOiAi6L+Z5LiqIFVEUCDpk77mjqXopoHmsYLot7Pov4for4Hkuabp
qozor4HvvIzmlrDniYggWHJheSDlt7LkuI3mlK/mjIHvvIzogIzkuJQgVURQIOWNj+iuruaXoOaz
leiHquWKqOivu+WPluivgeS5puOAguivt+WcqOS4i+aWueeymOi0tOiQveWcsOacuuivgeS5puea
hCBTSEEyNTYg5oyH57q544CCIiwKKyAgICAgICAgImZldGNoQ2VydCI6ICLmo4Dmn6Xor4HkuaYi
LAorICAgICAgICAiY2VydFZhbGlkIjogIuivgeS5puacieaViCIsCisgICAgICAgICJjZXJ0UGlu
bmVkIjogIuW3suWbuuWumuaMh+e6uSIsCisgICAgICAgICJjZXJ0RXhwaXJlIjogIuWIsOacnyIs
CisgICAgICAgICJwaW5QbGFjZWhvbGRlciI6ICLor4HkuaYgU0hBMjU2IOaMh+e6ue+8iOeVmeep
uiA9IOato+W4uOmqjOivgeivgeS5pu+8iSIsCisgICAgICAgICJkdXBUYWciOiAi6K+l5qCH562+
5bey5a2Y5ZyoIiwKKyAgICAgICAgImluYm91bmRzIjogIuS4rei9rOWFpeermSIsCisgICAgICAg
ICJpbmJvdW5kc0hpbnQiOiAi6YCJ5oup6KaB6L2s5Y+R5Yiw6JC95Zyw5py655qE5YWl56uZIiwK
KyAgICAgICAgInJlcGxhY2VIaW50IjogIuWwhuS7juWOn+S4rei9rOaUuei1sOaWsOiQveWcsO+8
miIsCisgICAgICAgICJ0ZXN0IjogIua1i+ivlSIsCisgICAgICAgICJ0ZXN0Tm93IjogIueri+WN
s+a1i+ivlSIsCisgICAgICAgICJmYWlsIjogIuWksei0pSIsCisgICAgICAgICJjb25maWdSZWpl
Y3RlZCI6ICJYcmF5IOS4jeaOpeWPl+i/meS4quWHuuermemFjee9ru+8jOW3sumYu+atouS/neWt
mO+8iOWQpuWImeS8muWvvOiHtCBYcmF5IOaXoOazleWQr+WKqO+8ieOAgumUmeivr+ingeS4i+aW
ueOAgiIsCisgICAgICAgICJhZGRlZEJ1dEZhaWxlZCI6ICLkuK3ovazlt7Lmt7vliqDvvIzkvYbm
moLml7bov57kuI3pgJrokL3lnLDmnLrvvIzor7fmn6XnnIvmtYvor5Xnu5PmnpzjgIIiLAorICAg
ICAgICAiYWRkZWQiOiAi5Lit6L2s5bey5re75YqgIgorICAgICAgfQogICAgIH0sCiAgICAgImhv
c3RzIjogewogICAgICAgImFkZEhvc3QiOiAi5re75Yqg5Li75py6IiwKZGlmZiAtLWdpdCBhL2lu
dGVybmFsL3dlYi90cmFuc2xhdGlvbi96aC1UVy5qc29uIGIvaW50ZXJuYWwvd2ViL3RyYW5zbGF0
aW9uL3poLVRXLmpzb24KaW5kZXggZTc3YjM3YS4uOGNiODVkNSAxMDA2NDQKLS0tIGEvaW50ZXJu
YWwvd2ViL3RyYW5zbGF0aW9uL3poLVRXLmpzb24KKysrIGIvaW50ZXJuYWwvd2ViL3RyYW5zbGF0
aW9uL3poLVRXLmpzb24KQEAgLTI5Miw3ICsyOTIsMzggQEAKICAgICAgICJpbXBvcnRLZWVwSG9z
dFNldHRpbmdzIjogIuS/neeVmeacrOapn+ioreWumiIsCiAgICAgICAiaW1wb3J0S2VlcEhvc3RT
ZXR0aW5nc0Rlc2MiOiAi5L+d55WZ5pys6Z2i5p2/55qE55uj6IG95L2N5Z2A44CB6YCj5o6l5Z+g
44CB5Z+656SO6Lev5b6R44CB5oaR6K2J6IiH56+A6bue6Lqr5YiG77yM6ICM5LiN5piv5L2/55So
5LiK5YKz5qqU5qGI5Lit55qE5YC844CCIiwKICAgICAgICJsb2dMaW5lcyI6ICLooYzmlbgiLAot
ICAgICAgInRpbWVSYW5nZSI6ICLmmYLplpPnr4TlnI0iCisgICAgICAidGltZVJhbmdlIjogIuaZ
gumWk+evhOWcjSIsCisgICAgICAibGVnYWN5SW1wb3J0IjogIuiIiueJiOacrOWMr+WFpe+8iDIu
eCDpnaLmnb/nmoQgeC11aS5kYu+8iSIsCisgICAgICAibGVnYWN5SW1wb3J0RGVzYyI6ICLkuIrl
grPoiIrniYggM3gtdWkgLyB4LXVpIOmdouadv+eahCB4LXVpLmRi77ya6Ieq5YuV6YG356e76LOH
5paZ77yM5L2/55So6IiK6Z2i5p2/55qE5Z+g44CB6Lev5b6R5ZKM5biz6Jmf5a+G56K877yM6KOc
6b2K57y65aSx55qE5oaR6K2J77yI5ZCN56ix55So56+A6bue55qEIFNOSe+8ie+8jOS4puaUvuih
jOaJgOacieevgOm7nuWfoOOAguWujOaIkOW+jOiHquWLlei3s+i9ieWIsOiIiumdouadv+S9jeWd
gOOAgiIsCisgICAgICAibGVnYWN5SW1wb3J0RG9uZSI6ICLlt7LljK/lhaUge2luYm91bmRzfSDl
gIvlhaXnq5nvvIzoo5zpvYoge2NlcnRzfSDlvLXmhpHorYnvvIzmlL7ooYwge3BvcnRzfSDlgIvl
n6DjgILpnaLmnb/ph43llZ/kuK3vvIznqI3lvozot7PovYnliLAge3VybH0g4oCmIiwKKyAgICAg
ICJraXREb21haW4iOiB7CisgICAgICAgICJ0aXRsZSI6ICLpnaLmnb/ln5/lkI0gLyDorYnmm7gi
LAorICAgICAgICAiY3VycmVudCI6ICLlvZPliY3ln5/lkI0iLAorICAgICAgICAibm9uZSI6ICLm
nKroqK3nva4iLAorICAgICAgICAiY2VydCI6ICLorYnmm7giLAorICAgICAgICAiY2VydFRydXN0
ZWQiOiAi5q2j5byP6K2J5pu477yIe2lzc3Vlcn3vvIkiLAorICAgICAgICAiY2VydFNlbGYiOiAi
6Ieq57C96K2J5pu4IiwKKyAgICAgICAgImNlcnRNaXNzaW5nIjogIuaykuacieitieabuCIsCisg
ICAgICAgICJleHBpcmVzIjogIuWIsOacnyB7ZGF0ZX0iLAorICAgICAgICAic2VydmVySXAiOiAi
5pys5qmfIElQIiwKKyAgICAgICAgInVuYXZhaWxhYmxlIjogIuaykuacieaqoua4rOWIsCB4LXVp
LWtpdCDnmoTln5/lkI3mnI3li5njgILoq4vlnKjmnI3li5nlmajkuIrpgYvooYzkuIDmrKHvvJp4
LXVpLWtpdCBlbmFibGUtd2ViLWRvbWFpbiIsCisgICAgICAgICJuZXdEb21haW4iOiAi5paw5Z+f
5ZCNIiwKKyAgICAgICAgInBsYWNlaG9sZGVyIjogIuS+i+WmgiBwYW5lbC5leGFtcGxlLmNvbSIs
CisgICAgICAgICJjaGVjayI6ICLmqqLmn6Xop6PmnpAiLAorICAgICAgICAibWF0Y2giOiAie2Rv
bWFpbn0g5bey6Kej5p6Q5Yiw5pys5qmfIHtpcH3vvIzlj6/ku6XnlLPoq4vorYnmm7jjgIIiLAor
ICAgICAgICAibWlzbWF0Y2giOiAie2RvbWFpbn0g6Kej5p6Q5YiwIHtyZXNvbHZlZH3vvIzkuI3m
mK/mnKzmqZ8ge2lwfeOAguiri+WFiOWIsOWfn+WQjeW+jOWPsOa3u+WKoCBBIOiomOmMhO+8muS4
u+apn+iomOmMhOWhq+Wfn+WQjeWJjee2tO+8jOiomOmMhOWAvOWhqyB7aXB977yM562J5bm+5YiG
6ZCY5YaN5qqi5p+l44CCIiwKKyAgICAgICAgInVucmVzb2x2ZWQiOiAie2RvbWFpbn0g6YKE5rKS
5pyJ6Kej5p6Q44CC6KuL5YWI5Yiw5Z+f5ZCN5b6M5Y+w5re75YqgIEEg6KiY6YyE77yM6KiY6YyE
5YC85aGr5pys5qmfIElQIHtpcH3vvIznrYnlub7liIbpkJjlho3mqqLmn6XjgIIiLAorICAgICAg
ICAiYXBwbHkiOiAi55Sz6KuL6K2J5pu45bm25YiH5o+bIiwKKyAgICAgICAgImFwcGx5SGludCI6
ICLkvJrnlKggTGV0J3MgRW5jcnlwdCDngrrmlrDln5/lkI3nlLPoq4vmraPlvI/orYnmm7jvvIjo
h6rli5XnuozmnJ/vvInvvIzpnaLmnb/pmo/lvozph43llZ/ntIQgMTAg56eS44CC6ZyA6KaB6Zuy
5pyN5YuZ5ZWG5a6J5YWo57WE5pS+6KGMIDgwIOerr+WPo+OAgiIsCisgICAgICAgICJxdWV1ZWQi
OiAi5bey5o+Q5Lqk77yM562J5b6F5pyN5YuZ5Zmo6JmV55CG4oCmIiwKKyAgICAgICAgInJ1bm5p
bmciOiAi5q2j5Zyo54K6IHtkb21haW59IOeUs+iri+itieabuO+8iOe0hCAzMCDnp5J+MiDliIbp
kJjvvInigKYiLAorICAgICAgICAib2siOiAi5bey5YiH5o+b5YiwIHtkb21haW5944CC5paw55qE
566h55CG5Zyw5Z2A77yaIiwKKyAgICAgICAgImZhaWwiOiAi5rKS5pyJ5oiQ5Yqf77yae21zZ30i
LAorICAgICAgICAibG9nIjogIuips+e0sOaXpeiqjCIsCisgICAgICAgICJvcGVuIjogIuaJk+mW
i+aWsOWcsOWdgCIsCisgICAgICAgICJub3RlIjogIuS9v+eUqOmAmeW8teitieabuOeahOevgOm7
nuS5n+acg+S4gOi1t+aPm+aIkOaWsOitieabuO+8jOWuouaItuerr+mWi+S6huOAjOWFgeioseS4
jeWuieWFqOOAjeeahOS4jeWPl+W9semfv++8m+WuouaItuerr+ijoeWhq+eahOS8uuacjeWZqOWc
sOWdgOmcgOimgeS9oOiHquW3seaUueaIkOaWsOWfn+WQjeOAgiIKKyAgICAgIH0sCisgICAgICAi
a2l0RG9tYWluQnRuIjogIuWfn+WQjeitieabuCIKICAgICB9LAogICAgICJpbmJvdW5kcyI6IHsK
ICAgICAgICJ0b3RhbERvd25VcCI6ICLnuL3kuIrlgrMgLyDkuIvovIkiLApAQCAtNzg1LDcgKzgx
NiwyNyBAQAogICAgICAgICAicGVlck51bWJlckNvbmZpZyI6ICJQZWVyIHtufSDoqK3lrpoiCiAg
ICAgICB9LAogICAgICAgInNuaWZmaW5nRGVzdE92ZXJyaWRlIjogIuebruaomeimhuWvqyIsCi0g
ICAgICAiYWR2YW5jZWRUaXRsZSI6ICLpgLLpmo7oqK3lrpoiCisgICAgICAiYWR2YW5jZWRUaXRs
ZSI6ICLpgLLpmo7oqK3lrpoiLAorICAgICAgInRwbCI6IHsKKyAgICAgICAgInRpdGxlIjogIuS4
gOmNteWNlOitsOaooeadvyIsCisgICAgICAgICJ0ZW1wbGF0ZSI6ICLmqKHmnb8iLAorICAgICAg
ICAiYWxsIjogIuWFqOmDqOWNlOitsCIsCisgICAgICAgICJzZWxmU2lnbmVkIjogIuiHquewveaG
keitiSIsCisgICAgICAgICJ1bnN1cHBvcnRlZCI6ICLmnKzpnaLmnb/kuI3mlK/mj7QiLAorICAg
ICAgICAicmVtYXJrIjogIuWCmeiou+WJjee2tCIsCisgICAgICAgICJyYW5kb21Qb3J0IjogIumH
jeaWsOmaqOapn+epuumWkuWfoCIsCisgICAgICAgICJwb3J0VXNlZCI6ICLln6Dlt7LooqvkvZTn
lKgiLAorICAgICAgICAicmVhbGl0eVRhcmdldCI6ICJSZWFsaXR5IOebruaomee2suermSIsCisg
ICAgICAgICJzY2FuIjogIuaOg+aPjyIsCisgICAgICAgICJzY2FuQmVzdCI6ICLmnIDkvbPlj6/n
lKjnm67mqJkiLAorICAgICAgICAic2NhbkZhaWxlZCI6ICLmspLmnInoh6rli5Xmib7liLDlj6/n
lKjnmoQgUmVhbGl0eSDnm67mqJnvvIzoq4vmiYvli5Xloavlr6vvvIzmoLzlvI8g57ay5Z+fOjQ0
M+OAgiIsCisgICAgICAgICJjZXJ0U25pIjogIuaGkeitiee2suWfn++8iFNOSe+8iSIsCisgICAg
ICAgICJhbnl0bHNIaW50IjogIkFueVRMUyDmmK8gc2luZy1ib3gg55qE5Y2U6K2w77yM5pys6Z2i
5p2/55qE5qC45b+D5LiN6IO95oqK5a6D55W25YWl56uZ5L2/55So44CCIiwKKyAgICAgICAgImZp
cmV3YWxsIjogIuacg+iHquWLleWcqCB1ZncvZmlyZXdhbGxkIOaUvuihjOWfoOOAgumbsuerr+ac
jeWLmeWVhuWuieWFqOe1hOmChOmcgOaJi+WLleaUvuihjO+8miIsCisgICAgICAgICJzZWxmU2ln
bmVkSGludCI6ICLoh6rnsL3mhpHorYnvvJpUcm9qYW4gLyBIeXN0ZXJpYTIg55qE5YiG5Lqr6YCj
57WQ5bi25pyJ5oaR6K2J5oyH57SL77yIcGNzIC8gcGluU0hBMjU277yJ77yM5paw54mI5a6i5oi2
56uv5Y+v55u05o6l5L2/55So77ybVFVJQyDpgKPntZDmnIPot7PpgY7mhpHorYnpqZforYnjgILo
iIrlrqLmiLbnq6/lj6/og73pnIDopoHmiYvli5XplovllZ/jgIzot7PpgY7mhpHorYnpqZforYnj
gI3jgIIiLAorICAgICAgICAiY3JlYXRlIjogIuS4gOmNteW7uueriyIsCisgICAgICAgICJkb25l
IjogIuW3suW7uueriyB7Y291bnR9IOWAi+WFpeermSIKKyAgICAgIH0KICAgICB9LAogICAgICJj
bGllbnRzIjogewogICAgICAgInRhYkJhc2ljcyI6ICLln7rmnKwiLApAQCAtMjM3MSw3ICsyNDIy
LDMyIEBACiAgICAgICAiZGVmYXVsdE91dGJvdW5kRGVzYyI6ICLmnKrnrKblkIjku7vkvZXot6/n
lLHopo/liYfnmoTmtYHph4/otbDmraTlh7rnq5nvvIjmuIXllq7kuK3nmoTnrKzkuIDlgIvlh7rn
q5nvvInjgIIiLAogICAgICAgInJvdXRpbmdTY3JpcHQiOiAi6Lev55Sx6IWz5pysIiwKICAgICAg
ICJyb3V0aW5nU2NyaXB0RGVzYyI6ICLlrprnvqnkuoYgSGFuZGxlUm91dGUg55qEIC5sdWEg5qqU
5qGI6Lev5b6R77yM5Y+v54K657WV5bCN6Lev5b6R5oiW55u45bCN5pa8IFhyYXkgYmluIOizh+aW
meWkvueahOi3r+W+keOAguioreWumuW+jOeUseiFs+acrOmBuOaTh+aJgOaciei3r+eUse+8jFhy
YXkg5pyD5b+955Wl5YWo6YOo6Lev55Sx6KaP5YmH77yM5YyF5ous6Z2i5p2/55qEIGFwaSDopo/l
iYfvvJroq4vlsIcgYXBpIOWFpeermei3r+eUseWIsCBhcGkg5Ye656uZ77yM5ZCm5YmH5rWB6YeP
57Wx6KiI6IiH55So5oi256uv6K6K5pu055qE5Y2z5pmC5aWX55So6YO95pyD5YGc5q2i44CC5qqU
5qGI5LiN5a2Y5Zyo5oiW54Sh5pWI5pmCIFhyYXkg54Sh5rOV5ZWf5YuV44CCIiwKLSAgICAgICJy
b3V0aW5nU2NyaXB0QWN0aXZlIjogIuW3suWcqOOAjHtzZWN0aW9ufeOAjeS4reioreWumui3r+eU
seiFs+acrO+8jOWboOatpCBYcmF5IOacg+W/veeVpemAmeS6m+imj+WJh+OAgiIKKyAgICAgICJy
b3V0aW5nU2NyaXB0QWN0aXZlIjogIuW3suWcqOOAjHtzZWN0aW9ufeOAjeS4reioreWumui3r+eU
seiFs+acrO+8jOWboOatpCBYcmF5IOacg+W/veeVpemAmeS6m+imj+WJh+OAgiIsCisgICAgICAi
cmVsYXkiOiB7CisgICAgICAgICJ0aXRsZSI6ICLkuIDpjbXkuK3ovYkiLAorICAgICAgICAiYWRk
IjogIuaWsOWinuS4rei9iSIsCisgICAgICAgICJkZXNjIjogIuiyvOS4iuiQveWcsOapn+eahOWI
huS6q+mAo+e1kO+8jOmBuOaTh+acrOapn+WTquS6m+WFpeermei9ieeZvOmBjuWOu+OAguacg+iH
quWLleW7uueri+WHuuermeWSjOi3r+eUseimj+WJh++8jOWEsuWtmOS4pumHjeWVnyBYcmF544CC
IiwKKyAgICAgICAgImxpbmsiOiAi6JC95Zyw5qmf6YCj57WQIiwKKyAgICAgICAgImJhZExpbmsi
OiAi54Sh5rOV6K2Y5Yil55qE6YCj57WQIiwKKyAgICAgICAgImNlcnQiOiAi5oaR6K2JIiwKKyAg
ICAgICAgImluc2VjdXJlSGludCI6ICLpgJnlgIvpgKPntZDopoHmsYLot7PpgY7mhpHorYnpqZfo
rYnvvIhhbGxvd0luc2VjdXJl77yJ77yM5paw54mIIFhyYXkg5bey5LiN5pSv5o+044CC5bey6Ieq
5YuV5qqi5p+l5oaR6K2J77ya5oaR6K2J5pyJ5pWI5bCx5q2j5bi46amX6K2J77yM54Sh5pWI5YmH
5pS555So5oaR6K2J5oyH57SL5Zu65a6a44CCIiwKKyAgICAgICAgImluc2VjdXJlVWRwSGludCI6
ICLpgJnlgIsgVURQIOmAo+e1kOimgeaxgui3s+mBjuaGkeitiempl+itie+8jOaWsOeJiCBYcmF5
IOW3suS4jeaUr+aPtO+8jOiAjOS4lCBVRFAg5Y2U6K2w54Sh5rOV6Ieq5YuV6K6A5Y+W5oaR6K2J
44CC6KuL5Zyo5LiL5pa56LK85LiK6JC95Zyw5qmf5oaR6K2J55qEIFNIQTI1NiDmjIfntIvjgIIi
LAorICAgICAgICAiZmV0Y2hDZXJ0IjogIuaqouafpeaGkeitiSIsCisgICAgICAgICJjZXJ0VmFs
aWQiOiAi5oaR6K2J5pyJ5pWIIiwKKyAgICAgICAgImNlcnRQaW5uZWQiOiAi5bey5Zu65a6a5oyH
57SLIiwKKyAgICAgICAgImNlcnRFeHBpcmUiOiAi5Yiw5pyfIiwKKyAgICAgICAgInBpblBsYWNl
aG9sZGVyIjogIuaGkeitiSBTSEEyNTYg5oyH57SL77yI55WZ56m6ID0g5q2j5bi46amX6K2J5oaR
6K2J77yJIiwKKyAgICAgICAgImR1cFRhZyI6ICLoqbLmqJnnsaTlt7LlrZjlnKgiLAorICAgICAg
ICAiaW5ib3VuZHMiOiAi5Lit6L2J5YWl56uZIiwKKyAgICAgICAgImluYm91bmRzSGludCI6ICLp
gbjmk4fopoHovYnnmbzliLDokL3lnLDmqZ/nmoTlhaXnq5kiLAorICAgICAgICAicmVwbGFjZUhp
bnQiOiAi5bCH5b6e5Y6f5Lit6L2J5pS56LWw5paw6JC95Zyw77yaIiwKKyAgICAgICAgInRlc3Qi
OiAi5ris6KmmIiwKKyAgICAgICAgInRlc3ROb3ciOiAi56uL5Y2z5ris6KmmIiwKKyAgICAgICAg
ImZhaWwiOiAi5aSx5pWXIiwKKyAgICAgICAgImNvbmZpZ1JlamVjdGVkIjogIlhyYXkg5LiN5o6l
5Y+X6YCZ5YCL5Ye656uZ6Kit5a6a77yM5bey6Zi75q2i5YSy5a2Y77yI5ZCm5YmH5pyD5bCO6Ie0
IFhyYXkg54Sh5rOV5ZWf5YuV77yJ44CC6Yyv6Kqk6KaL5LiL5pa544CCIiwKKyAgICAgICAgImFk
ZGVkQnV0RmFpbGVkIjogIuS4rei9ieW3suaWsOWinu+8jOS9huaaq+aZgumAo+S4jemAmuiQveWc
sOapn++8jOiri+afpeeci+a4rOippue1kOaenOOAgiIsCisgICAgICAgICJhZGRlZCI6ICLkuK3o
vYnlt7LmlrDlop4iCisgICAgICB9CiAgICAgfSwKICAgICAiaG9zdHMiOiB7CiAgICAgICAiYWRk
SG9zdCI6ICLmlrDlop4gSG9zdCIsCmRpZmYgLS1naXQgYS9tYWluLmdvIGIvbWFpbi5nbwppbmRl
eCBhMmZiZGNlLi5jNzE4NTExIDEwMDY0NAotLS0gYS9tYWluLmdvCisrKyBiL21haW4uZ28KQEAg
LTEzNiw3ICsxMzYsOSBAQCBmdW5jIHJ1bldlYlNlcnZlcigpIHsKIAlnbG9iYWwuU2V0U3ViU2Vy
dmVyKHN1YlNlcnZlcikKIAllcnIgPSBzdWJTZXJ2ZXIuU3RhcnQoKQogCWlmIGVyciAhPSBuaWwg
ewotCQlsb2cuRmF0YWxmKCJFcnJvciBzdGFydGluZyBzdWIgc2VydmVyOiAldiIsIGVycikKKwkJ
Ly8gQSBidXN5IHN1YnNjcmlwdGlvbiBwb3J0IChlLmcuIHRha2VuIGJ5IGFub3RoZXIgcGFuZWwp
IG11c3Qgbm90IHRha2UgdGhlCisJCS8vIHdob2xlIHBhbmVsIGRvd247IHN1YnNjcmlwdGlvbnMg
c3RheSBvZmYgdW50aWwgdGhlIHBvcnQgaXMgY2hhbmdlZC4KKwkJbG9nLlByaW50ZigiRXJyb3Ig
c3RhcnRpbmcgc3ViIHNlcnZlciAocGFuZWwga2VlcHMgcnVubmluZyk6ICV2IiwgZXJyKQogCX0K
IAogCXNpZ0NoIDo9IG1ha2UoY2hhbiBvcy5TaWduYWwsIDgpCkBAIC0xOTgsOSArMjAwLDEwIEBA
IGZ1bmMgcnVuV2ViU2VydmVyKCkgewogCQkJZ2xvYmFsLlNldFN1YlNlcnZlcihzdWJTZXJ2ZXIp
CiAJCQllcnIgPSBzdWJTZXJ2ZXIuU3RhcnQoKQogCQkJaWYgZXJyICE9IG5pbCB7Ci0JCQkJbG9n
LkZhdGFsZigiRXJyb3IgcmVzdGFydGluZyBzdWIgc2VydmVyOiAldiIsIGVycikKKwkJCQlsb2cu
UHJpbnRmKCJFcnJvciByZXN0YXJ0aW5nIHN1YiBzZXJ2ZXIgKHBhbmVsIGtlZXBzIHJ1bm5pbmcp
OiAldiIsIGVycikKKwkJCX0gZWxzZSB7CisJCQkJbG9nLlByaW50bG4oIlN1YiBzZXJ2ZXIgcmVz
dGFydGVkIHN1Y2Nlc3NmdWxseS4iKQogCQkJfQotCQkJbG9nLlByaW50bG4oIlN1YiBzZXJ2ZXIg
cmVzdGFydGVkIHN1Y2Nlc3NmdWxseS4iKQogCQljYXNlIHN5cy5TSUdVU1IxOgogCQkJbG9nZ2Vy
LkluZm8oIlJlY2VpdmVkIFVTUjEgc2lnbmFsLCByZXN0YXJ0aW5nIHhyYXktY29yZS4uLiIpCiAJ
CQllcnIgOj0gc2VydmVyLlJlc3RhcnRYcmF5KCkK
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
