# Linux 7.3.11 + BBRv3 · Debian amd64

为通用 x86-64 虚拟机编译 Debian 格式的自定义内核。使用 GCC 13，关闭默认 BMI、BMI2、AVX、AVX2 代码生成。版本固定，升级时须同时更新源码校验值并审核补丁。

## 在 VPS 上更新

适用于 Debian amd64、GRUB、VirtIO 块设备和 ext4 根分区。以 root 执行，需安装 curl、python3、initramfs-tools、kmod、util-linux 和 grub2-common。

```bash
curl -fsSL https://raw.githubusercontent.com/hoho9043/linux-bbr3-generic/main/update.sh -o /usr/local/sbin/bbr3-update && chmod 755 /usr/local/sbin/bbr3-update && bbr3-update
```

后续运行 `bbr3-update --check` 查询，`bbr3-update` 安装。脚本跟随 main 最新成功构建，经 nightly.link 下载，按 GitHub API 提供的 SHA-256 验证。构建过期需重新运行 Actions。脚本本身更新时重跑上面的命令。

如下载中转服务不可用，可在 GitHub Actions 下载 main 最近一次成功构建的原始 ZIP，将它传至服务器后运行 `bbr3-update --archive /path/to/kernel.zip`。保留原始压缩包格式，脚本仍需联网从 GitHub API 核对版本及 SHA-256。

按当前硬件生成 gzip 精简镜像，禁用该镜像的休眠恢复，检查驱动和 64 MiB 解压上限。保留当前内核，按现有 GRUB 规则启动。安装后手动重启并运行 `uname -r` 确认。系统另行重建 initramfs 时可能覆盖精简镜像。

## 构建与下载

打开 [Actions](https://github.com/hoho9043/linux-bbr3-generic/actions/workflows/ivy.yml)，选择 Run workflow，或从成功记录的 Artifacts 下载压缩包。解压后在包目录执行 `sha256sum -c SHA256SUMS`。安装前应与构建日志中的散列值交叉核对。

- [Linux stable 源码](https://cdn.kernel.org/pub/linux/kernel/v7.x/linux-7.3.11.tar.xz)
- [BBRv3 补丁](https://github.com/byJoey/Actions-bbr-v3/blob/59ba3f093e7e68e4d0afeb31a41f2e9a7330f8fe/patches/bbrv3-linux-7.3.patch)
- [基础配置](https://github.com/Naochen2799/Latest-Kernel-BBR3/blob/df80dff3abc067231cf2176abea33793e12610d6/.config)
- [构建流程](.github/workflows/ivy.yml) 保留上游 TCP 重置逻辑，检查版本、BBR 配置和启动段的部分 BMI2 指令。

## 小内存 VPS

保留已验证的旧内核和控制台访问。安装前检查根盘、文件系统和网卡驱动。256 MB KVM 建议用 initramfs-tools 的 MODULES=dep 和 COMPRESS=gzip 生成精简镜像，核对驱动和解压体积后再单次试启动。构建成功不代表已通过实机启动测试。
