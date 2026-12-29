#!/usr/bin/env bash
set -Eeuo pipefail
export LC_ALL=C
repo=hoho9043/linux-bbr3-generic
api=https://api.github.com/repos/$repo
fail() { echo "$*" >&2; exit 1; }
[[ $EUID == 0 && $(dpkg --print-architecture) == amd64 ]] || fail "需要 Debian amd64 root"
archive=
case ${1:-} in
  ''|--check) ;;
  --archive) archive=$(realpath -e "${2:?请指定本地 zip 文件}") ;;
  *) fail "用法: bbr3-update [--check | --archive 文件.zip]" ;;
esac
for tool in curl python3 mkinitramfs lsinitramfs modprobe grub-script-check update-grub flock; do
  command -v "$tool" >/dev/null || fail "缺少 $tool"
done
exec 9>/run/lock/bbr3-update.lock
flock -n 9 || fail "另一个更新正在运行"
work=$(mktemp -d /var/tmp/bbr3-update.XXXXXXXX)
trap 'rm -rf -- "$work"' EXIT
cd "$work"
get() { curl -fLsS --proto '=https' --proto-redir '=https' --retry 3 --connect-timeout 20 --max-time 900 "$1" -o "$2"; }
get "$api/actions/workflows/ivy.yml/runs?branch=main&status=success&per_page=1" runs
run=$(python3 - <<'PY'
import json
runs=json.load(open("runs"))["workflow_runs"]
if not runs: raise SystemExit("尚无成功构建，请稍后再试")
print(runs[0]["id"])
PY
)
get "$api/actions/runs/$run/artifacts" artifacts
python3 - <<'PY' > metadata
import json,re
for a in json.load(open("artifacts"))["artifacts"]:
    match=re.fullmatch(r"linux-([0-9]+\.[0-9]+(?:\.[0-9]+)?-bbr3-generic)-amd64",a["name"])
    if match and not a["expired"] and re.fullmatch("sha256:[a-f0-9]{64}",a.get("digest") or ""):
        print(match[1],int(a["id"]),a["digest"][7:])
        break
else: raise SystemExit("缺少有效构建包或 GitHub 校验值")
PY
read -r k id hash < metadata
running=$(uname -r)
echo "运行中 $running，仓库版本 $k"
[[ ${1:-} != --check ]] || exit 0
pkg=linux-image-$k
img=/boot/initrd.img-$k
if [[ -s $img && -s /boot/vmlinuz-$k && $(dpkg-query -W -f='${Status}' "$pkg" 2>/dev/null) == 'install ok installed' ]] && grep -Fq "/vmlinuz-$k " /boot/grub/grub.cfg; then
  echo "已安装 $k"; exit 0
fi
[[ $running != "$k" ]] || fail "当前内核安装状态异常"
dpkg --compare-versions "${k%%-*}" gt "${running%%[-+]*}" || fail "跳过同版本或降级"
[[ -s /boot/vmlinuz-$running && -s /boot/initrd.img-$running ]] || fail "缺少备用启动文件"
[[ $(findmnt -no FSTYPE /) == ext4 && $(findmnt -no SOURCE /) == /dev/vd* ]] || fail "当前仅适配 VirtIO 块设备和 ext4 根分区"
[[ $(df -Pk /boot | awk 'END{print $4}') -gt 120000 && $(df -Pk / | awk 'END{print $4}') -gt 950000 ]] || fail "空间不足"
if [[ -n $archive ]]; then
  cp -- "$archive" kernel.zip
else
  get "https://nightly.link/$repo/actions/artifacts/$id.zip" kernel.zip || fail "下载失败，请从 GitHub Actions 下载最新构建并使用 --archive 文件.zip"
fi
echo "$hash  kernel.zip" | sha256sum -c -
python3 -m zipfile -e kernel.zip .
sha256sum -c SHA256SUMS
deb=${pkg}_*amd64.deb
set -- $deb
[[ $# == 1 && $(dpkg-deb -f "$1" Package) == "$pkg" && $(dpkg-deb -f "$1" Architecture) == amd64 ]] || fail "包名或架构不符"
cp -a /etc/initramfs-tools conf
printf 'MODULES=dep\nCOMPRESS=gzip\nRESUME=none\n' > conf/conf.d/zz-small
printf '\nvirtio_blk\nvirtio_net\next4\n' >> conf/modules
[[ ! -e /boot/vmlinuz-$k && ! -e $img ]] || fail "目标文件已存在，请检查上次安装状态"
rollback() {
  echo "安装未完成，正在撤销本次新增内核" >&2
  dpkg --remove "$pkg" || echo "请检查 dpkg 状态" >&2
  update-grub || echo "请检查 GRUB" >&2
}
trap 'rc=$?; if ((rc)); then rollback; fi; rm -rf -- "$work"' EXIT
dpkg --unpack "$1"
depmod "$k"
mkinitramfs -d "$work/conf" -o "$work/small" "$k"
size=$(gzip -dc small | wc -c)
echo "解压后 $size 字节"
((size < 67108864)) || fail "镜像超出小内存限制，暂停配置，请勿重启"
lsinitramfs small > files
grep -Fxq init files
for m in virtio_blk virtio_net ext4; do
  modprobe --show-depends -S "$k" "$m" > deps
  while read -r action path rest; do
    if [[ $action == insmod ]]; then grep -Fq "${path#/usr}" files || fail "缺少 $path"; fi
  done < deps
done
put_image() {
  install -m 0600 small "$img.small"
  mv -f "$img.small" "$img"
}
put_image
trap put_image ERR
dpkg --configure "$pkg"
trap - ERR
put_image
update-grub
grub-script-check /boot/grub/grub.cfg
cmp small "$img"
for v in "$running" "$k"; do
  grep -Fq "/vmlinuz-$v " /boot/grub/grub.cfg
  grep -Fq "/initrd.img-$v" /boot/grub/grub.cfg
done
trap 'rm -rf -- "$work"' EXIT
echo "已安装 $k，保留 $running，请在具备控制台访问时手动重启验证"
