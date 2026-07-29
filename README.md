# Ubuntu 一键装 ibus-rime + rime-ice

把 Ubuntu（GNOME / Wayland）的输入法替换成 **ibus + rime + rime-ice 雾凇拼音**，并配好 **Ctrl + Space** 切换、横排候选词、拼音外联预览。

## 适用环境

- Ubuntu **22.04 jammy** 与 **24.04 noble 及以后**（x86_64 / arm64 都行）
- GNOME 桌面（Wayland 或 X11 都可）
- 有 sudo 权限的普通用户

## 两条安装路径

脚本按 `VERSION_ID` 自动分叉，你不用管：

| | Ubuntu 22.04 | Ubuntu 24.04+ |
|---|---|---|
| 系统自带 `librime` | **1.7.3** —— 跑不动 rime-ice 的 Lua | **1.10.0**（25.04/25.10 是 1.13.1，26.04 是 1.16.1）|
| `librime-plugin-lua` | 1.7.3（太老）| **1.10.0** ✅ |
| `librime-plugin-octagram` | 1.7.3 | **1.10.0** ✅ |
| 做法 | 源码编译 librime 1.9.0 覆盖 `/usr` | **apt 直装，不编译** |
| 耗时 | 约 2–15 分钟编译 + ~1 GB 编译依赖 | 约 1 分钟 |
| 步骤数 | 10 | 7 |

rime-ice 官方 README 也写了「librime 1.10 已修复，新版本不再需要折腾了」—— 24.04 的 apt 版本正好跨过那道坎，比 22.04 路径编出来的 1.9.0 还新。

低于 22.04 的版本脚本会直接报错退出（自带 librime 过老）。22.10 / 23.x 已 EOL，会走源码路径并给出警告。

## 安装

```bash
git clone https://github.com/KrisWonka/ubuntu-rime-ice-setup.git
cd ubuntu-rime-ice-setup
./install.sh
```

**24.04+ 路径**做这些事：

1. 取 sudo
2. `apt install ibus ibus-rime librime-plugin-lua librime-plugin-octagram dconf-cli git`，并校验插件 `.so` 确实落在 `rime-plugins/` 下
3. 拉 rime-ice 配置到 `~/.config/ibus/rime/`
4. 应用自定义 patch（横排候选词、拼音外联预览）
5. 设 GNOME 输入源 + 快捷键
6. 写 IM 环境变量（`~/.config/environment.d/` + `~/.xprofile`）
7. 重启 ibus 并切到 rime

**22.04 路径**在第 2 步换成：装编译依赖 → 拉 librime 1.9.0 + librime-lua + librime-octagram（锁定到与 1.9.0 兼容的 commit）→ 编译 → 装到 `/usr` 覆盖系统旧版本。其余相同。

## 自定义内容

`config/ibus_rime.custom.yaml`：

```yaml
patch:
  style/horizontal: true       # 候选词横排
  style/inline_preedit: false  # 拼音不内联到光标处
  style/preedit_style: composition  # 候选窗顶部显示拼音
```

快捷键（GNOME + ibus 必须同时设三处才生效）：

| 键 | 值 |
|---|---|
| `org.gnome.desktop.wm.keybindings switch-input-source` | `['<Control>space']` |
| `org.gnome.desktop.wm.keybindings switch-input-source-backward` | `['<Shift><Control>space']` |
| `org.freedesktop.ibus.general.hotkey triggers` | `['<Control>space']` |

这三个 key 在 ibus 1.5.29（24.04 自带）里依然存在，24.04 上照样有效。

## 卸载 / 回滚

脚本会把已存在的非-git 的 `~/.config/ibus/rime/` 备份成 `~/.config/ibus/rime.bak.<时间戳>/`，可以自己挪回去。

librime 想还原到系统包：

```bash
# 22.04
sudo apt install --reinstall librime1 librime-bin librime-plugin-lua librime-plugin-octagram

# 24.04+（本来就是 apt 装的，一般不用还原；包名带 t64）
sudo apt install --reinstall librime1t64 librime-plugin-lua librime-plugin-octagram
```

IM 环境变量在 `~/.config/environment.d/im-ibus.conf` 和 `~/.xprofile`，删掉即可。

## 已知坑

- **Ctrl+Space 不生效**：99% 是 `org.freedesktop.ibus.general.hotkey triggers` 没设 —— ibus 会吃掉这个键不放给 GNOME。脚本已自动设。

- **能切到 rime 但打字没拼音**：IM 环境变量（`GTK_IM_MODULE` / `QT_IM_MODULE` / `XMODIFIERS`）没生效，X 应用没接上 ibus。注意 **`~/.xprofile` 只有 X11 会话会读**（由 `/etc/gdm3/Xsession` source），**Wayland 会话根本不读它** —— 而 22.04 / 24.04 的 GNOME 默认都是 Wayland。所以脚本主要写 `~/.config/environment.d/im-ibus.conf`（systemd 用户会话读，两种会话都覆盖），`~/.xprofile` 仅作兼容保留。改完要注销重登才会被会话读到。

- **能打字但中英混输 / 日期 / 计算器 / 简繁切换全没反应**：rime-ice 这些功能全靠 Lua。librime 只扫描一个**写死的绝对路径**（如 `/usr/lib/x86_64-linux-gnu/rime-plugins/`）找插件，插件不在那儿的话 `lua_translator` / `lua_filter` 会**静默创建失败**——普通打字看着完全正常，只有这些高级功能是哑的。排查：

  ```bash
  # 插件在不在
  dpkg -L librime-plugin-lua | grep rime-plugins
  # 看有没有 "error creating translator: 'lua_translator'"
  grep -c "error creating.*lua" ~/.config/ibus/rime/*.log 2>/dev/null
  ```

  快速自检：切到 rime 后输入 `R123`，应出「一百二十三 / 壹佰贰拾叁 / 一百二十三元整 / 壹佰贰拾叁元整」四个候选。出得来 = Lua 正常。

- **22.04 上 librime 1.13+ 编译失败**：22.04 的 Boost 1.74 不支持 `BOOST_DLL_USE_STD_FS`。22.04 请坚持用 1.9.0。（24.04+ 不编译，无此问题。）

- **链接报错 `undefined reference to ... @GLIBCXX_3.4.30`**（仅 22.04 源码路径）：cmake 找到了 anaconda/miniconda 里的 Boost，连带把 conda 的旧 libstdc++ 拖进来。脚本会自动屏蔽常见 conda 路径；如果你 conda 装在别处，手动加到 `CMAKE_IGNORE_PATH`。

- **从 22.04 升级到 24.04 后输入法出问题**：早先在 22.04 上源码装的 `/usr/lib/*/librime.so.1.9.*` 是 apt 管不到的野文件，会盖过 apt 的 1.10。脚本在 24.04 路径下会检测并提示清理命令。

- **macOS 宿主下 Ctrl+Space 被抢**：去 macOS「系统设置 → 键盘 → 键盘快捷键 → 输入法」关掉那个绑定。
