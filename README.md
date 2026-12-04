# PonWrt H3C HM2004-DU 定制固件构建

基于 [pbs05/ponwrt](https://github.com/pbs05/ponwrt) 的独立构建仓库（**不是 fork**）。上游源码在 GitHub Actions 中按固定 commit 拉取，所有定制以脚本和补丁形式保存在本仓库；构建成功后自动创建 Release。

## 出厂默认

| 项目 | 值 |
| --- | --- |
| 设备 | H3C HM2004-DU (`h3c_hm2004-du`)，仅生成该机型镜像 |
| LAN IP | `10.1.1.1` |
| DHCP | 顺序分配开启，起始 `.2`，地址池 `.2`–`.254` |
| WiFi | SSID `hanzi`，WPA2-PSK 密码 `hanziwawa` |
| LuCI 主题 | `luci-theme-vantage`（含 `luci-app-vantage` 仪表盘），中文 |
| 附加应用 | `luci-app-run`、`openwrt-fttr`、`luci-app-fttr`、`luci-app-airoha-npu`（达发 NPU/CPU 管理器，中文改进版）、`pon-onu-backup`（PON/ONU 一键管理与备份恢复 + LuCI 页面） |
| eBPF | 内核 BPF/BTF 全开；dae v2.1.3 + DaeStudio v2.0.9 已打包 |
| 代理状态 | dae 开机默认关闭；DaeStudio 默认关闭。LuCI「服务 → DaeStudio」页提供状态卡、启动/停止/重启、版本更新检查、面板/核心日志、系统自检和独立打开面板链接，不内嵌 iframe；`state.json` 不可用时启动前改名为 `state.json.invalid-<时间戳>` 保存，再由 `/etc/dae/config.dae` 重建，不再整面板 503 |
| 中文界面 | 达发 NPU 管理器侧栏已汉化为「达发芯片状态」；内置 geoip/geosite 分流库软链，面板无需联网下载即可识别 |

## 固定版本

- PonWrt: `f6977f2947eb355b106470354feae3d14868fbdd`
- DaeStudio: `1769fbc835026c75ba6ed38a0d424357f93cdbce`（v2.0.9）
- luci-theme-vantage: `ad03ef833f2b2c9c449d4aee4c108980fd33bed0`（v1.3.1）
- luci-app-run: `a114f683c19bcac4b8c378048e94408bed183b2f`
- openwrt-fttr: `53aac9993bac37be4058202e4990b88855f1c3f9`
- luci-app-fttr: `d4d547f0b556b4ef2847ae90aac194df7e73f9c5`
- luci-app-airoha-npu: `b83f1f512cac695c8c74d2d31ec6549c611217ed`（v1.3.1）
- dae: v2.1.3 官方 arm64 静态包，SHA256 `6580029b78c7c07a9b3cff5f893701a3a3e46b99a7df68306a93b47a5c976e74`
- pon-onu-backup: v1.0.13 官方 aarch64_cortex-a53 包，SHA256 `2fea6425887a2da9c35954ad47c2eaca9c45e1073a0ffb1ed1fad1f7da326c03`（CLI）与 `397de14a4c13ea6e45ceca215cffe53068b5a10089f607ca3ab4ddd8dccd4eee`（LuCI）

## 构建

在 Actions 页面手动触发 `build-ponwrt-2004du`。`UPLOAD_RELEASE` 默认开启，构建成功即发版。工作流会在以下任一检查失败时中止，避免发布不可刷的镜像：

- 上游 commit 无法拉取（拒绝使用移动 HEAD）
- 设备选择不是且仅是 `h3c_hm2004-du`
- eBPF/BTF 内核选项或 dae 数据通道内核模块被 `defconfig` 丢弃
- 任一指定软件包被 `defconfig` 丢弃
- 输出目录中没有 `h3c-hm2004-du` 镜像

## 刷机注意

1. 先按 PonWrt 官方文档备份原厂固件与 `factory` 校准/身份数据；刷机后必须恢复对应数据，否则 PON 无法注册。
2. 本固件仅适用于 H3C HM2004-DU，不要刷到其它 AN7581 机型。
3. 不要跨机型保留配置；首次启动后核对 LAN IP 与 WiFi。
4. 第三方源的 kmod 与本固件内核不保证匹配，建议只安装纯用户态插件，勿执行整包升级。
