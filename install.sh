#!/usr/bin/env bash
# 一键安装 ibus-rime + rime-ice + Ctrl+Space 切换
# 目标：Ubuntu 22.04 (jammy) 与 24.04+ (noble 及以后)，x86_64 / arm64 通用
#
# 两条路径：
#   22.04  自带 librime 1.7.3，跑不动 rime-ice 的 Lua 脚本 → 源码编译 1.9.0 覆盖
#   24.04+ 自带 librime 1.10+ 及 lua/octagram 插件         → apt 直装，不编译
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

LIBRIME_TAG="1.9.0"               # 仅 22.04 源码路径使用
LIBRIME_LUA_COMMIT="0f69bfa"      # fix: build with librime 1.9.0
LIBRIME_OCTAGRAM_COMMIT="a6ced5a" # 1.9.0 兼容
RIME_ICE_COMMIT="2bd2983c6c74ea49b3a013f150ade7f3b8a27515"
BUILD_DIR="${HOME}/.cache/rime-ice-setup-build"
RIME_USER_DIR="${HOME}/.config/ibus/rime"

STEP_NO=0
TOTAL_STEPS=0
step() {
  STEP_NO=$((STEP_NO + 1))
  printf '\n\033[1;36m[%s] %d/%d\033[0m %s\n' "$(date +%H:%M:%S)" "${STEP_NO}" "${TOTAL_STEPS}" "$*"
}
die() { printf '\033[1;31mERROR:\033[0m %s\n' "$*" >&2; exit 1; }

[[ "$(id -u)" -eq 0 ]] && die "请用普通用户运行（脚本会在需要时调 sudo）"
. /etc/os-release
[[ "${ID:-}" == "ubuntu" ]] || die "仅支持 Ubuntu，当前: ${ID:-unknown}"

# ── 按发行版版本选择安装模式 ─────────────────────────────────────────────
# 24.04 起 apt 自带 librime 1.10.0 + librime-plugin-lua + librime-plugin-octagram，
# 已实测可完整驱动 rime-ice（15 个 lua_* 组件全部创建成功），编译纯属多余。
# 25.04/25.10 是 1.13.1，26.04 是 1.16.1，一并走 apt。
if dpkg --compare-versions "${VERSION_ID:-0}" ge 24.04; then
  MODE="apt"
  TOTAL_STEPS=7
elif dpkg --compare-versions "${VERSION_ID:-0}" ge 22.04; then
  MODE="source"
  TOTAL_STEPS=10
  [[ "${VERSION_ID}" == "22.04" ]] || \
    echo "警告: Ubuntu ${VERSION_ID} 未经测试（非 LTS 且已 EOL），按 22.04 源码编译路径处理"
else
  die "不支持 Ubuntu ${VERSION_ID:-unknown}（低于 22.04），自带 librime 过老，请先升级系统"
fi

printf '\033[1;33m安装模式: %s\033[0m (Ubuntu %s)\n' "${MODE}" "${VERSION_ID}"
if [[ "${MODE}" == "apt" ]]; then
  echo "  → 系统自带 librime 已够新，跳过源码编译（省约 15 分钟 + 1 GB 编译依赖）"
else
  echo "  → 系统自带 librime 1.7.3 跑不动 rime-ice 的 Lua，需源码编译 ${LIBRIME_TAG}"
fi

step "取 sudo"
sudo -v
( while true; do sudo -n true; sleep 60; kill -0 $$ 2>/dev/null || exit; done ) &
SUDO_KEEPALIVE_PID=$!
trap 'kill ${SUDO_KEEPALIVE_PID} 2>/dev/null || true' EXIT

if [[ "${MODE}" == "apt" ]]; then
  # ══ 24.04+ 路径：apt 直装 ════════════════════════════════════════════
  step "apt 安装 ibus-rime 与 rime 插件（不编译）"
  sudo DEBIAN_FRONTEND=noninteractive apt-get update -qq
  # libglib2.0-bin 提供 gsettings，procps 提供 pgrep —— 后面两步硬依赖它俩。
  # 桌面版 Ubuntu 上本来就有，但显式声明，免得在精简系统上炸出一句 "command not found"。
  sudo DEBIAN_FRONTEND=noninteractive apt-get install -y \
    ibus ibus-rime librime-plugin-lua librime-plugin-octagram \
    dconf-cli libglib2.0-bin procps git

  # librime 只扫描一个写死的绝对路径（如 /usr/lib/x86_64-linux-gnu/rime-plugins），
  # 插件不在那儿的话 lua_translator / lua_filter 会静默创建失败，rime-ice 的
  # 中英混输、日期、计算器、简繁切换等功能全哑，但打字看着还“正常”。这里显式校验。
  for p in librime-plugin-lua librime-plugin-octagram; do
    so="$(dpkg-query -L "${p}" 2>/dev/null | grep -m1 '/rime-plugins/.*\.so$' || true)"
    [[ -n "${so}" && -f "${so}" ]] || die "${p} 未正确安装：rime-plugins 下找不到 .so"
    echo "  ✓ ${so}"
  done
  echo "  librime: $(dpkg-query -W -f='${Version}' librime1t64 2>/dev/null || echo '?')"

  # 从 22.04 do-release-upgrade 上来的机器，可能残留本脚本早期源码装的 librime，
  # 它是 apt 管不到的野文件，会盖过 apt 版本。
  STRAY="$(ls /usr/lib/*/librime.so.1.9.* /usr/lib/*/librime.so.1.8.* 2>/dev/null || true)"
  if [[ -n "${STRAY}" ]]; then
    printf '\033[1;33m  警告:\033[0m 检测到源码编译残留:\n%s\n' "${STRAY}"
    echo "        它会盖过 apt 的 librime。若输入法异常，执行:"
    echo "        sudo rm -f ${STRAY//$'\n'/ } && sudo ldconfig && sudo apt-get install --reinstall librime1t64"
  fi
else
  # ══ 22.04 路径：源码编译 librime ═════════════════════════════════════
  step "安装编译依赖与运行依赖"
  sudo DEBIAN_FRONTEND=noninteractive apt-get update -qq
  sudo DEBIAN_FRONTEND=noninteractive apt-get install -y \
    build-essential cmake git pkg-config \
    libboost-all-dev libgoogle-glog-dev libleveldb-dev libmarisa-dev \
    libopencc-dev libyaml-cpp-dev liblua5.4-dev libgtest-dev libgmock-dev \
    capnproto libcapnp-dev \
    ibus ibus-rime librime-data \
    dconf-cli libglib2.0-bin procps

  step "拉取 librime ${LIBRIME_TAG} 与插件"
  mkdir -p "${BUILD_DIR}"
  cd "${BUILD_DIR}"
  if [[ ! -d librime/.git ]]; then
    git clone --depth 1 --branch "${LIBRIME_TAG}" https://github.com/rime/librime.git
  fi
  cd librime
  git fetch --depth 1 origin "tag" "${LIBRIME_TAG}" 2>/dev/null || true
  git checkout "${LIBRIME_TAG}"
  bash install-plugins.sh hchunhui/librime-lua lotem/librime-octagram >/dev/null
  ( cd plugins/lua && git fetch --depth 100 origin master >/dev/null 2>&1 && git checkout "${LIBRIME_LUA_COMMIT}" )
  ( cd plugins/octagram && git fetch --depth 100 origin master >/dev/null 2>&1 && git checkout "${LIBRIME_OCTAGRAM_COMMIT}" )

  step "编译 librime（用全部 CPU 核心，约 2–15 分钟）"
  # 屏蔽 conda/anaconda 路径：避免 cmake 找到非系统的 Boost 拖入异版本 libstdc++
  EXCLUDE=""
  for d in "${HOME}/anaconda3" "${HOME}/miniconda3" "${HOME}/miniforge3" "/opt/anaconda3" "/opt/miniconda3" "${CONDA_PREFIX:-}"; do
    if [[ -n "$d" && -d "$d" ]]; then
      EXCLUDE+="${d};${d}/lib;${d}/include;"
      echo "  屏蔽: $d"
    fi
  done
  rm -rf build
  cmake . -Bbuild \
    -DCMAKE_INSTALL_PREFIX=/usr \
    -DCMAKE_BUILD_TYPE=Release \
    -DBUILD_MERGED_PLUGINS=OFF \
    -DENABLE_EXTERNAL_PLUGINS=ON \
    -DBOOST_ROOT=/usr \
    -DBoost_NO_BOOST_CMAKE=ON \
    ${EXCLUDE:+-DCMAKE_IGNORE_PATH="${EXCLUDE%;}"}
  cmake --build build -j"$(nproc)"

  step "安装 librime 到 /usr 并清理旧版本"
  sudo cmake --install build >/dev/null
  sudo rm -f /usr/lib/*/librime.so.1.7.* /usr/lib/*/librime.so.1.8.*
  sudo ldconfig
fi

# ══ 以下两条路径共用 ═══════════════════════════════════════════════════
step "部署 rime-ice 配置"
if [[ -d "${RIME_USER_DIR}" && ! -d "${RIME_USER_DIR}/.git" ]]; then
  BACKUP="${RIME_USER_DIR}.bak.$(date +%Y%m%d-%H%M%S)"
  echo "  已有非-git 配置，备份到 ${BACKUP}"
  mv "${RIME_USER_DIR}" "${BACKUP}"
fi
mkdir -p "$(dirname "${RIME_USER_DIR}")"
if [[ ! -d "${RIME_USER_DIR}/.git" ]]; then
  git clone https://github.com/iDvel/rime-ice.git "${RIME_USER_DIR}"
fi
cd "${RIME_USER_DIR}"
git fetch --depth 100 origin >/dev/null 2>&1 || git fetch origin >/dev/null
git checkout "${RIME_ICE_COMMIT}"

step "写入自定义配置（横排候选词、外联拼音预览）"
install -m644 "${REPO_ROOT}/config/ibus_rime.custom.yaml" "${RIME_USER_DIR}/ibus_rime.custom.yaml"

step "配置 GNOME 输入源 + Ctrl+Space 切换"
command -v gsettings >/dev/null 2>&1 || \
  die "找不到 gsettings（由 libglib2.0-bin 提供），无法配置 GNOME 输入源与快捷键"
# 如果脚本经 SSH 跑（没绑到 GUI 会话的 dbus），gsettings 会写到 ssh 自己的临时 bus，GUI 完全不可见。
# 抓 gnome-shell 的 dbus 地址用上。
GS_PID="$(pgrep -u "$(id -u)" -f '^/usr/bin/gnome-shell' | head -1 || true)"
if [[ -n "${GS_PID}" && -z "${DBUS_SESSION_BUS_ADDRESS:-}" ]]; then
  GUI_DBUS="$(tr '\0' '\n' </proc/${GS_PID}/environ 2>/dev/null | grep '^DBUS_SESSION_BUS_ADDRESS=' | cut -d= -f2-)"
  [[ -n "${GUI_DBUS}" ]] && export DBUS_SESSION_BUS_ADDRESS="${GUI_DBUS}"
fi
[[ -z "${XDG_RUNTIME_DIR:-}" ]] && export XDG_RUNTIME_DIR="/run/user/$(id -u)"
[[ -z "${DBUS_SESSION_BUS_ADDRESS:-}" ]] && export DBUS_SESSION_BUS_ADDRESS="unix:path=${XDG_RUNTIME_DIR}/bus"

gsettings set org.gnome.desktop.input-sources sources \
  "[('xkb', 'us'), ('ibus', 'rime')]"
gsettings set org.gnome.desktop.wm.keybindings switch-input-source \
  "['<Control>space']"
gsettings set org.gnome.desktop.wm.keybindings switch-input-source-backward \
  "['<Shift><Control>space']"
gsettings set org.freedesktop.ibus.general.hotkey triggers \
  "['<Control>space']"

step "写入 IM 环境变量（让 GTK/Qt/X 应用走 ibus）"
# ~/.xprofile 只有 X11 会话（/etc/gdm3/Xsession）会 source —— Wayland 会话根本不读它，
# 而 22.04 / 24.04 的 GNOME 默认都是 Wayland。所以主用 systemd 用户会话的
# environment.d（Wayland + X11 都覆盖），.xprofile 仅作向后兼容保留。
ENVD_FILE="${HOME}/.config/environment.d/im-ibus.conf"
mkdir -p "$(dirname "${ENVD_FILE}")"
cat >"${ENVD_FILE}" <<'EOF'
# 由 ubuntu-rime-ice-setup 写入
GTK_IM_MODULE=ibus
QT_IM_MODULE=ibus
XMODIFIERS=@im=ibus
CLUTTER_IM_MODULE=ibus
EOF
echo "  ✓ ${ENVD_FILE}"

XPROFILE="${HOME}/.xprofile"
touch "${XPROFILE}"
for kv in "GTK_IM_MODULE=ibus" "QT_IM_MODULE=ibus" "XMODIFIERS=@im=ibus" "CLUTTER_IM_MODULE=ibus"; do
  k="${kv%%=*}"
  if ! grep -qE "^export\\s+${k}=" "${XPROFILE}"; then
    echo "export ${kv}" >> "${XPROFILE}"
  fi
done
echo "  ✓ ${XPROFILE}"

# 让当前会话立即生效，不用等注销重登
systemctl --user set-environment \
  GTK_IM_MODULE=ibus QT_IM_MODULE=ibus XMODIFIERS=@im=ibus CLUTTER_IM_MODULE=ibus 2>/dev/null || true

step "重启 ibus 让配置生效"
ibus exit 2>/dev/null || true
sleep 1
# 用当前会话的 DISPLAY/XAUTHORITY 启动；X11 会话需要 -x 让 ibus-x11 起来
nohup ibus-daemon -drxR >/tmp/ibus-daemon.log 2>&1 &
disown
sleep 3
ibus engine rime >/dev/null 2>&1 || true

printf '\n\033[1;32m✓ 完成\033[0m (模式: %s, Ubuntu %s)\n' "${MODE}" "${VERSION_ID}"
cat <<'EOF'
现在按 Ctrl+Space 在英文 / rime 中文之间切换。
若顶栏没显示输入法图标或快捷键不生效，注销重新登录一次即可。
EOF
