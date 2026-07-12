# 软路由管理脚本

## 介绍

这是一个用于 OpenWrt/软路由 的管理脚本，简化常用功能的安装、卸载和更新操作。

## 安装

在路由器上执行以下命令安装并运行：

```sh
(wget -qO- https://raw.githubusercontent.com/feiyang1128/sh-manage/main/openwrt.sh 2>/dev/null||curl -sL https://raw.githubusercontent.com/feiyang1128/sh-manage/main/openwrt.sh)|sh
```

如果确认 `wget` 可用，也可以使用极简命令：

```sh
wget -qO- https://raw.githubusercontent.com/feiyang1128/sh-manage/main/openwrt.sh|sh
```

如果执行后没有任何输出，可以先保存再运行，方便确认文件是否下载成功：

```sh
curl -fsL -o /root/opt.sh https://raw.githubusercontent.com/feiyang1128/sh-manage/main/openwrt.sh && sh /root/opt.sh
```

安装后再次运行：

```sh
sh /root/opt.sh
```

如果系统里同时存在 `opkg` 和 `apk`，可以手动指定包管理器：

```sh
PKG_MANAGER=opkg sh /root/opt.sh
```
