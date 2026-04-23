# Ubuntu 一键装 ibus-rime + rime-ice

把 Ubuntu 22.04（GNOME / Wayland）的输入法替换成 **ibus + rime + rime-ice 雾凇拼音**，并配好 **Ctrl + Space** 切换、横排候选词、拼音外联预览。

## 适用环境

- Ubuntu **22.04 jammy**（x86_64 / arm64 都行）
- GNOME 桌面（Wayland 或 X11 都可）
- 有 sudo 权限的普通用户

> 其他 Ubuntu 版本可能需要改 `LIBRIME_TAG`（22.04 的 Boost 1.74 不兼容更新版 librime）。

## 安装

```bash
git clone https://github.com/<你的账号>/ubuntu-rime-ice-setup.git
cd ubuntu-rime-ice-setup
./install.sh
```

脚本会做这些事：

1. 装编译依赖和运行依赖（apt）
2. 拉 librime 1.9.0 + librime-lua + librime-octagram（锁定到与 1.9.0 兼容的 commit）
3. 编译并装到 `/usr` 覆盖系统旧版本（Ubuntu 22.04 自带的 1.7.3 跑不动 rime-ice 的 Lua 脚本）
4. 拉 rime-ice 配置到 `~/.config/ibus/rime/`
5. 应用自定义 patch（横排候选词、拼音外联预览）
6. 设 GNOME 输入源 + 快捷键
7. 写 IM 环境变量到 `~/.xprofile`（让 GTK/Qt/X 应用走 ibus）
8. 重启 ibus 并切到 rime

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

## 卸载 / 回滚

脚本会把已存在的非-git 的 `~/.config/ibus/rime/` 备份成 `~/.config/ibus/rime.bak.<时间戳>/`，可以自己挪回去。librime 想还原到系统包：

```bash
sudo apt install --reinstall librime1 librime-bin librime-plugin-lua librime-plugin-octagram
```

## 已知坑

- **Ctrl+Space 不生效**：99% 是 `org.freedesktop.ibus.general.hotkey triggers` 没设 —— ibus 会吃掉这个键不放给 GNOME。脚本已自动设。
- **librime 1.13+ 编译失败**：22.04 的 Boost 1.74 不支持 `BOOST_DLL_USE_STD_FS`。坚持用 1.9.0。
- **macOS 宿主下 Ctrl+Space 被抢**：去 macOS「系统设置 → 键盘 → 键盘快捷键 → 输入法」关掉那个绑定。
- **链接报错 `undefined reference to ... @GLIBCXX_3.4.30`**：cmake 找到了 anaconda/miniconda 里的 Boost，连带把 conda 的旧 libstdc++ 拖进来。脚本会自动屏蔽常见 conda 路径；如果你 conda 装在别处，手动加到 `CMAKE_IGNORE_PATH`。
- **能切到 rime 但打字没拼音**：99% 是 `GTK_IM_MODULE` / `QT_IM_MODULE` / `XMODIFIERS` 这几个 IM 环境变量没设，X 应用根本没接 ibus。脚本写到 `~/.xprofile` 自动生效，老应用要重启或注销重登才会读到。
