# LogicMouse

罗技 G502 X（有线版）的轻量 macOS 配置工具，用来替代 G HUB。

按键、宏、DPI 和回报率直接写进鼠标的板载内存，由鼠标自己执行。设置好以后，退出软件或换一台电脑都照样有效。

> **English:** A lightweight, native macOS configurator for the wired Logitech G502 X. It writes button mappings, macros, DPI and report rate straight to the mouse's onboard memory, so they keep working without the app running. The interface is in Chinese only for now.

![按键设置](docs/buttons.png)

## 支持的鼠标

| 型号 | 支持情况 |
| --- | --- |
| G502 X 有线版（USB `046d:c099`） | ✅ 支持 |
| G502 X LIGHTSPEED、G502 X PLUS、老款 G502 及其他型号 | ❌ 不支持 |

软件只识别上面这一个 USB 编号。连接后还会核对板载内存格式，不符就拒绝写入。

## 功能

- **按键**：普通层和 G-Shift 层都能设置。可以搜索动作、把动作拖到鼠标图上，或直接录制快捷键。
- **宏**：录制按键、插入等待、输入文字，按一下执行一遍，或按住时重复。最多 10 个。
- **按应用切换**：切换到指定应用时，自动换成对应的配置。
- **DPI 与回报率**：五个 DPI 档位；切换 DPI 或配置时在屏幕上提示。
- **打开或运行**：用鼠标按键打开应用或网址，运行快捷指令或终端命令。
- **备份与还原**：首次连接时自动备份，也可以手动导出和导入。

## 安装

需要 macOS 15 或更高版本，支持 Apple 芯片和 Intel。

1. 从 [Releases](https://github.com/zhengsk/LogicMouse/releases/latest) 下载 `LogicMouse-<版本>.dmg`。
2. 打开后，把 LogicMouse 拖到“应用程序”。
3. 打开 LogicMouse，按提示在“系统设置 → 隐私与安全性 → 输入监控”中打开它。软件需要这个权限才能与鼠标通信。

安装包已通过苹果公证。

使用前请先退出 G HUB，避免两个软件同时改写鼠标。

## 使用说明

LogicMouse 常驻菜单栏。点菜单栏的鼠标图标，选择“打开配置窗口…”。

### 设置按键

1. 在左侧选一套配置。带蓝色对勾的是鼠标正在使用的，点圆圈可以换用另一套。
2. 在鼠标图上点选按键，或直接按一下鼠标上的那个键（左右键除外）。
3. 在“动作”里选择要执行的操作，也可以把动作拖到图上的按键。

改动约 1 秒后自动写入，右上角显示“已写入鼠标”即为完成。

想用动作库里没有的快捷键，到“自定义”里点“录制快捷键…”。

**G-Shift** 相当于鼠标上的 Shift 键：先把一个按键设为“G-Shift（按住）”，再切到“按住 G-Shift”，给其他按键设置第二种功能。

### 宏

![编辑宏](docs/macro.png)

1. 选中按键，打开“宏”，从模板或“空白宏”新建。
2. 点“录制按键”后依次按键，或用“添加步骤”插入等待、文字和动作。拖动步骤可以调整顺序。
3. 选择“按一下执行一遍”或“按住时重复，松开停止”。
4. 点“保存并设到 …”，写入鼠标并设到选中的按键。

“输入文字”只支持英文、数字和符号。鼠标是在模拟键盘，执行时请切换到英文输入法。

### 按应用切换

点左下角的“为应用添加配置…”，或在某套配置里点“用于应用…”，然后选择应用。切换到该应用时自动启用这套配置，其他应用使用默认配置。

鼠标最多存 5 套配置，多个应用可以共用一套。

### DPI 与回报率

![DPI 与回报率](docs/dpi.png)

拖动滑块设置五个档位，点左侧圆点立即换档。窗口顶部始终显示当前 DPI。

### 备份与还原

点右上角的硬盘图标，可以备份鼠标配置、从备份还原，或还原到这只鼠标首次连接时的状态。

[`Examples/mac-layout.json`](Examples/mac-layout.json) 是一份 Mac 键位示例，可以用“从备份还原…”导入，再换用“配置 2”。导入会覆盖鼠标里的全部配置，请先备份。

如果提示“鼠标里的设置和这台 Mac 上保存的不一样”，说明换了一只鼠标，或鼠标被其他软件改过。可以写入这台 Mac 上保存的设置，也可以保留鼠标现有的。

### 哪些功能需要软件一直运行

| 退出软件后仍有效 | 需要软件留在菜单栏 |
| --- | --- |
| 按键、快捷键、G-Shift | 按应用切换 |
| 宏 | 打开应用或网址、运行快捷指令或终端命令 |
| DPI、回报率 | 切换 DPI 或配置时的屏幕提示 |

## 已知问题

- 目前只在 Apple 芯片的 Mac、macOS 26 和两只有线版 G502 X 上测试过，Intel 版本未经实机测试。
- 宏写入后会回读核对，但按下实体按键执行的效果还缺少充分测试。
- 编辑宏时出现过一次闪退，尚未找到原因。如果遇到，欢迎提交 issue 并附上崩溃报告（位于 `~/Library/Logs/DiagnosticReports/`）。
- 锁屏或输入密码时，macOS 不允许程序访问鼠标，改动会等系统放行后自动写入。

## 数据安全

- 每次写入都会回读比对。不认识的内容（例如 G HUB 的宏）原样保留。
- 普通层没有“左键点击”时拒绝写入，避免鼠标无法点击。
- 数据只保存在本机的 `~/Library/Application Support/LogicMouse/`，软件不联网。其中 `original-backup-<序列号>.json` 是每只鼠标首次连接时的内容，`backups/` 是覆盖鼠标前自动做的备份。

## 命令行工具

安装包不含命令行工具，需要自行构建，产物是 `build/lmctl`。它和 LogicMouse 不能同时与鼠标通信，运行前请先退出 LogicMouse。

| 命令 | 作用 |
| --- | --- |
| `lmctl info` | 显示全部板载配置 |
| `lmctl sectors` | 列出各扇区状态 |
| `lmctl dump <扇区>` | 以十六进制显示一个扇区 |
| `lmctl backup <文件>` | 备份 |
| `lmctl restore <文件>` | 还原 |
| `lmctl selftest` | 在未启用的配置上测试写入，结束后还原 |

## 开发

- `Sources/LogicMouseCore`：HID++ 2.0 通信、板载配置与宏的编解码、动作目录
- `Sources/LogicMouse`：菜单栏程序与配置窗口（SwiftUI）
- `Sources/lmctl`：命令行工具

自行构建需要带 Swift 6 的 Xcode：

```bash
git clone https://github.com/zhengsk/LogicMouse.git
cd LogicMouse
scripts/build-app.sh   # 生成 build/LogicMouse.app 和 build/lmctl
swift test
```

构建脚本会使用钥匙串里的开发者证书签名，也可以用 `SIGN_ID` 指定。没有证书时使用临时签名，这时每次重新构建后可能需要重新授权“输入监控”。

`scripts/make-dmg.sh` 用来制作签名并公证的安装包，需要 Developer ID 证书和公证凭据，用法见脚本开头。

没有鼠标也可以查看界面，下面的命令会用示例数据打开窗口（仅调试版）：

```bash
swift build && .build/debug/LogicMouse --demo Examples/mac-layout.json
```

## 许可证

[MIT](LICENSE)

本项目是独立开发的第三方软件，与罗技（Logitech）没有关联，也未获其认可。Logitech、G HUB 和 G502 是其各自所有者的商标。软件会改写鼠标的板载内存，请自行承担使用风险。
