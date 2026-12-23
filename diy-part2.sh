#!/bin/bash
#
# 基于 P3TERX/Actions-OpenWrt 模板改造
# File name: diy-part2.sh
# Description: RTL9617C OpenWrt DIY script part 2（在 .config 加载之后运行，cwd = openwrt 根目录）
#
#   1) 时区 Asia/Shanghai (CST-8)
#   2) 校验 files/www/iptv.m3u8 是否被带入（只校验，不生成）
#   3) 修补 honk control.sh：识别 modules.builtin 中无路径前缀的 sch_ingress
#   4) 补齐 dae 源码树：feeds/daeuniverse/dae/src（src-git 不带，dae prepare 会秒挂）
#   5) pon-control Rust musl target 修复（v2）：~/.cargo 装 rustup+cargo+musl target，
#      Makefile 的 CARGO 优先级改 ~/.cargo/bin/cargo 置顶（缓存 staging rustc 缺 musl sysroot → E0463）
#
# 本仓库原则：**除下面这几项，其余全部保持 ponwrt 上游默认**。

set -euo pipefail

echo "=========================================="
echo "默认值定制：时区 (diy-part2.sh)"
echo "=========================================="

CFG="package/base-files/files/bin/config_generate"
if [ -f "$CFG" ]; then
  sed -i "s/option timezone.*/option timezone 'CST-8'/" "$CFG"
  sed -i "s/option zonename.*/option zonename 'Asia\/Shanghai'/" "$CFG"
  echo "✅ config_generate 默认时区 -> CST-8 / Asia/Shanghai"
else
  echo "::warning::未找到 $CFG，跳过默认值修改"
fi

IPTV="files/www/iptv.m3u8"
if [ -f "$IPTV" ]; then
  if head -n 1 "$IPTV" | grep -q '^#EXTM3U'; then
    echo "✅ IPTV 列表已带入: /www/iptv.m3u8 ($(grep -c '^#EXTINF' "$IPTV") 个频道, $(wc -c < "$IPTV") 字节)"
  else
    echo "::error::$IPTV 首行不是 #EXTM3U，文件可能损坏"
    exit 1
  fi
else
  echo "::warning::files/www/iptv.m3u8 不存在，固件将不含 IPTV 列表"
fi

HONK_CTL="package/feeds/honk/honk/files/control.sh"
[ -f "$HONK_CTL" ] || HONK_CTL="feeds/honk/honk/files/control.sh"
if [ -f "$HONK_CTL" ]; then
  OLD_RE_GREP='grep -Eq "/${1}\.ko$|/${module_path}\.ko$"'
  NEW_RE_GREP='grep -Eq "(^|/)${1}\.ko$|(^|/)${module_path}\.ko$"'
  if grep -Fq "$OLD_RE_GREP" "$HONK_CTL"; then
    OLD="$OLD_RE_GREP" NEW="$NEW_RE_GREP" awk '
      BEGIN { old = ENVIRON["OLD"]; new = ENVIRON["NEW"] }
      { p = index($0, old); if (p > 0) $0 = substr($0, 1, p - 1) new substr($0, p + length(old)); print }
    ' "$HONK_CTL" > "$HONK_CTL.tmp" && mv "$HONK_CTL.tmp" "$HONK_CTL"
    echo "✅ 已修补 honk control.sh：modules.builtin 无路径前缀也能识别（sch_ingress 内置）"
  elif grep -Fq "$NEW_RE_GREP" "$HONK_CTL"; then
    echo "✅ honk control.sh 已包含 modules.builtin 修补"
  else
    echo "::warning::honk control.sh 未找到预期的 modules.builtin 检测行（上游可能已改动），请人工确认"
  fi
  if grep -Fq "$OLD_RE_GREP" "$HONK_CTL"; then
    echo "::error::honk control.sh 修补失败：旧检测逻辑仍存在"
    exit 1
  fi
else
  echo "::warning::未找到 honk control.sh，跳过 sch_ingress 内置检测修补"
fi

if [ -d feeds/daeuniverse/dae ] && [ ! -d feeds/daeuniverse/dae/src ]; then
  git clone --recurse-submodules --depth 1 -b v2.1.3 https://github.com/daeuniverse/dae feeds/daeuniverse/dae/src
  echo "✅ dae 源码树已就位: feeds/daeuniverse/dae/src"
fi

# ---------------------------------------------------------
# 5. pon-control Rust musl target 修复（v2）
#    Makefile: RTL9617C_CARGO?=$(firstword $(wildcard staging_hostpkg/cargo staging_host/cargo ~/.cargo/bin/cargo PATH/cargo))
#    缓存里 staging 的 cargo 排第一 → RUSTC 由 cargo 目录推导 = staging rustc，
#    其 sysroot 无 aarch64-unknown-linux-musl → E0463 can't find crate for core。
#    对策：diy 阶段装好 ~/.cargo（rustup shim + musl target），并把优先级置顶。
# ---------------------------------------------------------
if [ ! -x "$HOME/.cargo/bin/rustup" ]; then
  curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs | sh -s -- -y --default-toolchain stable --profile minimal >/dev/null 2>&1 || true
fi
"$HOME/.cargo/bin/rustup" target add aarch64-unknown-linux-musl >/dev/null 2>&1 || true
PON_MK="feeds/rtl9617c/rtl9617c-pon-control/Makefile"
if [ -f "$PON_MK" ]; then
  sed -i 's|$(STAGING_DIR_HOSTPKG)/bin/cargo $(STAGING_DIR_HOST)/bin/cargo $(HOME)/.cargo/bin/cargo|$(HOME)/.cargo/bin/cargo $(STAGING_DIR_HOSTPKG)/bin/cargo $(STAGING_DIR_HOST)/bin/cargo|' "$PON_MK"
  echo "✅ pon-control CARGO 优先级 -> ~/.cargo/bin/cargo（rustup musl sysroot）"
fi

echo "=========================================="
echo "diy-part2.sh 完成"
echo "=========================================="
