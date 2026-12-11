# x-ui-kit（3x-ui v3.11.0 增强版）

带：一键中转、一键协议模板、老版本导入、自动放行防火墙、面板里一键换域名证书。

## 一键安装（新机器）

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/whatken/3x-ui/x-ui-kit/x-ui-kit.sh) install
```

安装时会询问域名；也可以直接指定：

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/whatken/3x-ui/x-ui-kit/x-ui-kit.sh) install --domain sz.vizar.cn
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

编译好的程序在 Releases 里，脚本会自动下载并校验。装好后可直接使用 `x-ui-kit info / backup / cert / upgrade` 等命令，详见「使用说明.txt」。
