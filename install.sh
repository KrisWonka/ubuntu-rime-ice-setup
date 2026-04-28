#!/usr/bin/env bash
# 一键安装 ibus-rime + rime-ice + Ctrl+Space 切换
# 目标：Ubuntu 22.04 (jammy)，x86_64 / arm64 通用
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

LIBRIME_TAG="1.9.0"
LIBRIME_LUA_COMMIT="0f69bfa"      # fix: build with librime 1.9.0
LIBRIME_OCTAGRAM_COMMIT="a6ced5a" # 1.9.0 兼容
RIME_ICE_COMMIT="2bd2983c6c74ea49b3a013f150ade7f3b8a27515"
BUILD_DIR="${HOME}/.cache/rime-ice-setup-build"
RIME_USER_DIR="${HOME}/.config/ibus/rime"

step() { printf '\n\033[1;36m[%s]\033[0m %s\n' "$(date +%H:%M:%S)" "$*"; }
die()  { printf '\033[1;31mERROR:\033[0m %s\n' "$*" >&2; exit 1; }

[[ "$(id -u)" -eq 0 ]] && die "请用普通用户运行（脚本会在需要时调 sudo）"
. /etc/os-release
[[ "${ID:-}" == "ubuntu" ]] || die "仅支持 Ubuntu，当前: ${ID:-unknown}"
[[ "${VERSION_ID:-}" == "22.04" ]] || echo "警告: 非 22.04 (${VERSION_ID})，librime 1.9.0 与新版 Boost 可能不兼容，必要时改 LIBRIME_TAG"

step "0/9 取 sudo"
sudo -v
( while true; do sudo -n true; sleep 60; kill -0 $$ 2>/dev/null || exit; done ) &
SUDO_KEEPALIVE_PID=$!
trap 'kill ${SUDO_KEEPALIVE_PID} 2>/dev/null || true' EXIT

step "1/9 安装编译依赖与运行依赖"
sudo DEBIAN_FRONTEND=noninteractive apt-get update -qq
sudo DEBIAN_FRONTEND=noninteractive apt-get install -y \
  build-essential cmake git pkg-config \
  libboost-all-dev libgoogle-glog-dev libleveldb-dev libmarisa-dev \
  libopencc-dev libyaml-cpp-dev liblua5.4-dev libgtest-dev libgmock-dev \
  capnproto libcapnp-dev \
  ibus ibus-rime librime-data dconf-cli

step "2/9 拉取 librime ${LIBRIME_TAG} 与插件"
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

step "3/9 编译 librime（用全部 CPU 核心，约 2–15 分钟）"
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

step "4/9 安装 librime 到 /usr 并清理旧版本"
sudo cmake --install build >/dev/null
sudo rm -f /usr/lib/*/librime.so.1.7.* /usr/lib/*/librime.so.1.8.*
sudo ldconfig

step "5/9 部署 rime-ice 配置"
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

step "6/9 写入自定义配置（横排候选词、外联拼音预览）"
install -m644 "${REPO_ROOT}/config/ibus_rime.custom.yaml" "${RIME_USER_DIR}/ibus_rime.custom.yaml"

step "7/9 配置 GNOME 输入源 + Ctrl+Space 切换"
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

step "8/9 写入 IM 环境变量（让 GTK/Qt/X 应用走 ibus）"
# ~/.xprofile 给下次登录用；systemctl --user set-environment 给当前会话立即生效
XPROFILE="${HOME}/.xprofile"
touch "${XPROFILE}"
for kv in "GTK_IM_MODULE=ibus" "QT_IM_MODULE=ibus" "XMODIFIERS=@im=ibus" "CLUTTER_IM_MODULE=ibus"; do
  k="${kv%%=*}"
  if ! grep -qE "^export\\s+${k}=" "${XPROFILE}"; then
    echo "export ${kv}" >> "${XPROFILE}"
  fi
done
systemctl --user set-environment \
  GTK_IM_MODULE=ibus QT_IM_MODULE=ibus XMODIFIERS=@im=ibus CLUTTER_IM_MODULE=ibus 2>/dev/null || true

step "9/9 重启 ibus 让配置生效"
ibus exit 2>/dev/null || true
sleep 1
# 用当前会话的 DISPLAY/XAUTHORITY 启动；X11 会话需要 -x 让 ibus-x11 起来
nohup ibus-daemon -drxR >/tmp/ibus-daemon.log 2>&1 &
disown
sleep 3
ibus engine rime >/dev/null 2>&1 || true

cat <<EOF

\033[1;32m✓ 完成\033[0m
现在按 Ctrl+Space 在英文 / rime 中文之间切换。
若顶栏没显示输入法图标或快捷键不生效，注销重新登录一次即可。
EOF
