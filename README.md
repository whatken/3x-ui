# x-ui-kit（3x-ui v3.11.0 增强版）

带：一键中转、一键协议模板（含 Trojan + 正式证书 + 伪装网站、VLESS + XHTTP + Cloudflare CDN）、老版本导入、自动放行防火墙、面板里一键换域名证书；去掉了登录页和面板里的广告；安装 / 升级时自动开启 BBR 加速，并把服务器上的 x-ui 管理菜单换成中文版。

## 一键安装（新机器）

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/whatken/3x-ui/x-ui-kit/x-ui-kit.sh) install
```

安装时会询问域名：直接回车 = 先不用域名（用 IP 访问），以后可在面板首页「域名证书」里一键添加。也可以直接指定：

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/whatken/3x-ui/x-ui-kit/x-ui-kit.sh) install --domain panel.example.com
```

## 已装好的机器升级（数据、端口、账号不变）

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/whatken/3x-ui/x-ui-kit/x-ui-kit.sh) upgrade
```

## 恢复备份

先把备份文件上传到 /root，然后：

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/whatken/3x-ui/x-ui-kit/x-ui-kit.sh) install /root/x-ui-kit-backup-日期.tar.gz
```

编译好的程序在 bin 目录里，脚本会自动下载并校验。装好后可直接使用 `x-ui-kit info / backup / cert / upgrade` 等命令，详见「使用说明.txt」。
