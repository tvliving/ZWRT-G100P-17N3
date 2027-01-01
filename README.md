# ZWRT-G100P-17N3 — 中兴 G100P-17N3（512 MiB 闪存）ZWRT 固件

> **[2027 年 1 月 1 日 22:11 NNP 测试版](https://github.com/vhu231/ZWRT-G100P-17N3/releases/tag/nnp-2027.01.01-2211-1d9b943bf1)** **G100S 勿刷。** 回补 CVE-2026-162448，跟进上游多楼层户型图和信号覆盖图，修复分频设置误改其他网络、设备拖动错位和千兆空闲口启动时短暂进入转发状态的问题。G100P 组 5 GHz 从到主的手动引导仍被拒绝，有线本机收包结果有波动。仅适用于 G100P-17N3 512 MiB 单系统 UBI 464 MiB（兼容版本 2.0）的 Full。256 MiB、NoWiFi 和 G100S 均不适用。详见[实测、校验和与限制](changelog/nnp-2027.01.01-2211-1d9b943bf1.md)。仓库 `firmware/` 和下方旧版安装、互刷说明仅适用于 ZFP，勿跨架构直接 OTA。 [上版 92d6f6c8a7](https://github.com/vhu231/ZWRT-G100P-17N3/releases/tag/nnp-2027.01.01-1750-92d6f6c8a7)。

基于 [fxfall/ZWRT](https://github.com/fxfall/ZWRT)（ImmortalWrt `25.12-SNAPSHOT` + Linux 7.3 + ZFP V4.0 硬件加速）的修改版 [vhu231/ZWRT-Mod](https://github.com/vhu231/ZWRT-Mod)，面向 **中兴 G100P-17N3（512 MiB SPI-NAND 版）** 构建的 ZWRT 固件，分 **Full（FTTR 主光猫）** 和 **Lite（从节点）** 两个版本。本仓库放构建脚本、首次开机默认设置、预编译固件和说明。`firmware/` 里现在是 [`v2026.12.29-2d7fe85ee1`](https://github.com/vhu231/ZWRT-G100P-17N3/releases/tag/v2026.12.29-2d7fe85ee1)，和 Release 里是同一份文件；更新内容和升级步骤见[更新日志](changelog/v2026.12.29-2d7fe85ee1.md)，所有版本的日志在 [`changelog/`](changelog)。

> **12 月 30 日 ZFP 测试版**　[v2026.12.30-b7d4bcac3d](https://github.com/vhu231/ZWRT-G100P-17N3/releases/tag/v2026.12.30-b7d4bcac3d) 修复了 FT-SAE 切换后自定义设置丢失、Wi-Fi 覆盖图空白等问题。默认仍走有线回程。仅限已安装 ZWRT 的 512 MiB 机型，需使用 464 MiB 单系统 UBI（兼容版本 2.0）。请勿用于 256 MiB 机型。G100P Full 通过验包，G100P Lite 和 G100S 未上机。本次未刷写，详见[本版验包和复测步骤](https://github.com/vhu231/ZWRT-Mod/blob/next/changelog/v2026.12.30-b7d4bcac3d.md)及[上一版升级实测](https://github.com/vhu231/ZWRT-Mod/blob/next/changelog/v2026.12.30-a104c1a9a0.md)。使用外接硬盘时，升级前请先查看[中文文件名兼容说明](https://github.com/vhu231/ZWRT-Mod/blob/next/changelog/v2026.12.30-be86e0b9d7.md)。

> **当前状态：Full 版已在一台 G100P-17N3 上实机验证。** 从 Heroicus 固件刷入、Wi-Fi、FTTR 主光猫带 G7615AV5 从光猫（测距、OMCI 下发、业务数据走光纤）和激光关断保护都已实测通过。本仓库现在提供**免拆刷机套件 zttl**（原厂 → ZWRT，以及从完整备份刷回原厂），但套件和过渡镜像都**还没有在实机上跑过**；Lite 版、上行 XG-PON 也未实机验证，逐项见[第七节](#七实机验证情况)。首次刷机请接好 TTL 串口、保存完整原厂备份。

> **只适用于 512 MiB 闪存的 G100P-17N3（以及同布局的 G100S-17N3）。** 256 MiB 闪存的 G100P-17N3、G100P-17N6 以及其他 ZX279133 光猫**不能**刷。判断方法见[第五节](#五安装)。

固件的设备名是 `zte_g100s-17n3`，和 Heroicus 的 G100S-17N3 固件相同：设备树 compatible（`zte,g100s-17n3`）、`compat_version 2.0` 和 464 MiB 分区布局都一致，所以本固件和 Heroicus 的 464 MiB 固件可以互相 `sysupgrade`（跨固件一律不保留配置；从 Heroicus v1.2.3 刷入已实测，刷回 Heroicus 尚未实测）。

---

## 一、硬件

数据来自原厂系统的 `/proc/capability`、原厂内核模块和 Heroicus 的设备树；标“未核对”的项目在本机（vid=10）上还没有实测。

| 项目 | G100P-17N3（512 MiB 版） | 说明 |
| :--- | :--- | :--- |
| SoC | 中兴微 ZX279133，双核 Cortex-A53 | 原厂运行在 1.0 GHz；固件 DTS 的调频上限为 1.2 GHz |
| 内存 / 闪存 | 512 MiB DDR / 512 MiB SPI-NAND（擦除块 256 KiB） | 原厂 `vid=10`，U-Boot 环境变量只有**一份** |
| 上行 PON | Semtech **GN28L95** XG-PON 非对称 BoB（1270 nm 发 / 1577 nm 收） | 只有这一颗上行 BoB，没有 G7615AV5 那样的第二颗 GPON BoB（GN25L95） |
| FTTR 下行 | **ZX279201** 伴随芯片内置 mini-OLT + **UX3326S** BoB（GPON，1490 nm 发 / 1310 nm 收） | 校准文件在 `parameter tags` 分区的 `bob_ux3326s.bin`（G7615AV5 是 UX3326 / `bob_ux3326.bin`，格式不同） |
| Wi-Fi | MediaTek **MT7993** Wi-Fi 7（BE3600，2.4 GHz + 5 GHz，PCIe x2），`mt7996e` 驱动 | 校准数据取自只读的 `wlan` 分区 |
| 有线网口 | 1 个 2.5G（Realtek 2.5G PHY，经 ZX279201，系统内名 `lan1`）+ 4 个千兆（`lan2`–`lan5`） | 机壳标签与 `lan1`–`lan5` 的对应关系未核对 |
| USB | 原厂报告 1 个 USB 口；DTS 启用 USB 3.0 与 USB 2.0 两个 xHCI 控制器 | 未核对 |
| LED / 按键 | LED 挂在 PCA9535 I/O 扩展芯片上 | 映射来自 Heroicus 在 vid=14 G100S 上的实测；vid=10 上 LED 名称一致，各灯实际指示未逐个核对，按键未测 |
| 语音口 | 4 个 RJ11 | **不支持** |

ZWRT 默认管理地址 `http://192.168.1.1/`，用户名 `root`，默认无密码。

---

## 二、Full 与 Lite

| 版本 | 用途 | 内容 |
| :--- | :--- | :--- |
| **Full** | 主光猫 / 日常主路由 | 软件包与 ZWRT-G7615AV5 的 Full 版基本相同，多了 CPU 调频：ZFP 硬件加速、Wi-Fi 7、PON、FTTR mini-OLT（`zte-fttrd`）、Mesh 组网（`zmesh`）、`Design` / `Argon` / `WinBox`（不设为默认）主题、IPTV、Prism、FlowProxy、Diskman、Samba4、CIFS、VSFTPD、FileTransfer、TTYD、DDNS、UPnP、WOL、usteer、CPU 调频、内存释放、Vlmcsd、OpenVPN Server、NPU 行为审计、Lumen、USB 存储自动挂载与共享、ZRAM 和常用命令行工具；不含 iStore |
| **Lite** | 从节点（接在 ZWRT 主光猫下） | ZWRT 默认软件集 + TTYD、usteer、iperf3、htop、curl、ZRAM；不含存储、共享、VPN 等应用 |

两版只在首次开机的默认设置上有区别：

- **Full**（`files-full/etc/uci-defaults/98-zwrt-fttr-master`）：
  - 打开 FTTR 口的 mini-OLT（`zte_fttr.global.enabled=1`）；
  - 默认作为 Mesh 主路由（`80-zwrt-zmesh-edition` 标记版本，`zmesh` 包据此设为 controller、有线回程、不开双频合一）。第一次启动时把本机现有的 Wi-Fi 名称和密码导入 Mesh 配置，不改动它们；2.4G 和 5G 名称不同时，从节点也按频段拿到各自的名称和密码；
  - 两项都只做一次：以后在 LuCI 里关掉会一直保持，之后的升级不会再打开。
- **Lite**（`files-lite/etc/uci-defaults/98-zwrt-fttr-slave`）：
  - 作为 Mesh 子节点：`zmesh-agent` 常驻，本机不运行 `zmeshd` 主控，也不开无线回程。用网线接入时，要先在主路由上打开配对窗口（LuCI「Mesh 组网」里的配对按钮或 WPS 键，120 秒）；`v2026.12.21-86eb748cca` 及更早版本的“插网线即入网”已经取消；
  - 打开本机 FTTR 口的 mini-OLT，下面可以再挂 G7615AV5 从光猫；
  - 不改 PON 口的设置（原因见下一节）。`v2026.12.22` 起 PON 发光总开关默认是开的，Full 和 Lite 都一样；保留配置升级时沿用原来的设置。**接运营商光纤前请先核对 SN 和 PON 模式**；
  - 主机名设为 `ZWRT-Slave-<lan1 MAC 后 4 位>`，便于在主节点的 DHCP 列表里区分。

两版共用的 `files/`：`95-zwrt-g100p-tuning`（ZRAM 用 `lzo-rle`、国内 NTP、LAN 的 NTP 重定向、VSFTPD 默认关闭）和 `br-lan` 组播发现报文（SSDP/WSD/mDNS）的 `raw_prerouting notrack` 规则，内容与 G7615AV5 相同。`95-zwrt-g100p-tuning` 只在全新首次启动时设置一次，保留配置升级不会改动已有的 NTP、防火墙、ZRAM 和 VSFTPD 设置。

---

## 三、FTTR 组网中的角色

| 组网方式 | 预期 | 说明 |
| :--- | :--- | :--- |
| **G100P（Full）做主光猫，G7615AV5（ZWRT 从光猫模式）做光纤从光猫** | **已实测可用**（2026-12-19） | G100P 的 UX3326S 下行发 1490 nm、收 1310 nm，与 G7615AV5 从光猫的 GPON BoB（GN25L95）波长匹配。`zte-fttrd` 启动后约 3 秒从光猫测距上线（O5）、OMCI 下发，业务数据经光纤转发；开机后约 40 秒内 BIP 误码反复出现，`zte-fttrd` 两次重新开光，之后稳定 |
| **G100P（Lite）通过网线接 ZWRT 主路由** | 应可工作，**未实测** | 先在主路由上打开配对窗口，再插网线，与 G7615AV5 Lite 的网线接入方式相同 |
| **G100P（Lite）下挂 G7615AV5 从光猫（菊花链）** | 未实测 | Lite 默认打开本机 mini-OLT |
| **G100P 做光纤从光猫（PON 口接 ZWRT 主光猫的 FTTR 口）** | **光学上预计不可行** | 见下文 |

**为什么 G100P 不能做光纤从光猫：** ZWRT 的 mini-OLT 是 GPON，下行用 1490 nm。G100P 只有一颗上行 BoB（GN28L95），是 XG-PON 非对称器件，接收端只收 1577 nm，收不到 1490 nm。G7615AV5 能做从光猫，是因为它另有一颗 GPON BoB（GN25L95）。这个结论来自原厂的模块加载脚本和 BoB 校准文件，还没有用光功率计实测。

另外，`zte-pond` 会按光模块把 PON 模式限制在它支持的范围内：单颗 GN28L95 只报 `xgpon` 和 `10gepon_asym`，设成 `gpon` 也会被改回 `xgpon`。所以 Lite 版不去改 PON 模式，从节点默认走网线。

**想在实机上确认：** 用光纤把 G100P 的 PON 口接到主光猫的 FTTR 口，确认 PON 已打开（`uci get pon.main.enabled` 应为 `1`；不是的话执行 `uci set pon.main.enabled=1; uci commit pon; /etc/init.d/zte-pond restart`），再看 `pondctl status --json` 里的接收光功率 `rx_power_dbm`。如果是约 `-40 dBm` 或 LOS，就证实收不到。

**光衰：** G7615AV5 之间用短光纤直连时，从光猫收光约 `-6 dBm`，超过 GPON B+ 的过载上限 `-8 dBm`，建议每跳主从之间加 13～15 dB 衰减（1:8 分光器或 10 dB 衰减器）。G100P 做主光猫时实测：UX3326S 发光约 `+3.5 dBm`，短光纤直连时从光猫处用光功率计测得 1490 nm 约 `-10 dBm`；主光猫收到从光猫的上行光约 `-16.6 dBm`。

**上行接收与板级 GPIO：** 原厂系统开机时把 ZX279201 的 GPIO3、GPIO4 设成输出高电平，之后才初始化 UX3326S。GPIO3 不设时，mini-OLT 能检测到从光猫的突发光，但解出的比特近乎随机，从光猫一直停在 O3；GPIO4 让 UX3326S 的收光功率读数有效。ZWRT-Mod 的补丁 `744-mfd-zx279201-board-gpio-init` 按设备树的 `zte,gpio-init` 在驱动加载时设置这两个引脚，只在 G100 的设备树里打开，G7615AV5 不受影响。

### LOID 认证（主光猫侧，可选）

主光猫的 `zte-fttrd` 支持可选的 LOID 认证。从光猫测距上线后，主光猫先在 OLT-G 里表明自己是 `ZWRT-FTTR`，再通过 OMCI 读取从光猫上报的 LOID（可选再读密码）。对上之后才放通业务数据；没通过的从光猫只开管理通道（OMCC），并按 30 秒起、最长 600 秒退避重试。

- 设置位置：LuCI「FTTR 全光组网」→ 配置页的「LOID 认证」卡片，对应 `/etc/config/zte_fttr` 的 `global` 段：
  - `loid_auth`：`legacy`（默认，按 SN 自动准入或白名单，与以前完全一样）、`loid`、`loid_pw`、`accept_any`；
  - `loid`、`loid_password`、`loid_profile`（默认 `ct_fttr`）、`loid_me`（`auto` 先试 CTC ME 65530，再试 ITU ONU-G）、`loid_dup_check`、`loid_retry_sec`。
- ZWRT 从光猫默认上报 LOID `subGateway`、密码 `0000000000`，可在从光猫上用 `pon.main.fttr_loid` / `pon.main.fttr_loid_password` 修改。只有 `pon.main.fttr_slave=1`（自动入网时由系统设置），并且上级在 OLT-G 里表明是 ZWRT 主光猫时才上报这组值，其他情况仍上报运营商 LOID。原厂从光猫没有配置 LOID 时上报的是空值，`loid` 和 `loid_pw` 会拒绝它。
- `ct_fttr` 预设下所有从光猫 LOID 相同，所以不做重复检查。
- 修改认证策略并保存后，已在线的从光猫会掉线重新注册。

默认的 `legacy` 模式已在本机实测（G7615AV5 从光猫按 SN 自动准入）。另外三种模式、LOID 或密码错误、LOID 重复的情况也在本机测过（`v2026.12.22-9b4cc0b9ba`，一台 G7615AV5 Lite 从光猫），结果都符合预期。两台从光猫同时认证、原厂从光猫接在 G100P 下面没有测过。

### 激光关断保护

主光猫的 FTTR 激光由 `zte-fttrd` 打开。ZWRT-Mod 为此加了一个内核补丁（`743-mfd-zx279201-laser-failsafe`）：

- 正常停止服务、`SIGTERM` 和关机时，守护进程先关光，内核再把两处发射控制位（`0x004400` 和 `0x030400` 的 bit0）一起关断；
- `zte-fttrd` 被 `kill -9` 或崩溃时，内核在关闭设备文件的那一刻立即关断两处控制位（毫秒级）；
- 进程卡死时，`zte-fttrd` 每秒向内核续一次 5 秒的租约，超过 5 秒没续约，内核就强制关光；进程恢复后会让所有从光猫下线、重新开光。
- 状态可以在 `ubus call zte.fttr status` 的 `laser_guard` 字段和 `/sys/bus/spi/devices/*/laser_guard` 中查看。

在 G100P 的 UX3326S 上已实测：`kill -9` 后内核立即关光（日志 `laser owner closed the device, 1490nm laser forced off`），procd 约 4 秒后重启 `zte-fttrd`，从光猫随后重新上线；`SIGSTOP` 卡住进程后约 5 秒租约到期关光。不要直视 FTTR 口或未接光纤的跳线端面，Full 和 Lite 首次开机都会点亮 FTTR 口的 1490 nm 激光。

---

## 四、固件文件

| 文件 | 用途 |
| :--- | :--- |
| `firmware/zwrt-zte-zx279133-zte_g100s-17n3-squashfs-sysupgrade.bin` | Full 版，`sysupgrade` / LuCI 刷写 |
| `firmware/zwrt-zte-zx279133-zte_g100s-17n3.manifest` | Full 版软件包清单 |
| `firmware/lite/zwrt-zte-zx279133-zte_g100s-17n3-lite-squashfs-sysupgrade.bin` | Lite 版 |
| `firmware/lite/zwrt-zte-zx279133-zte_g100s-17n3-lite.manifest` | Lite 版软件包清单 |
| `firmware/zwrt-zte-zx279133-zte_g100s-17n3-migrate-initramfs.itb` | 内存过渡镜像（设备 `zte_g100s-17n3-migrate`），只从内存启动，**不能**在 LuCI 里刷写。内含安装器 `zwrt-g100-install`、恢复脚本 `zwrt-g100-restore` 和 `zwrt-nandblk`，大小必须 ≤ `0xf00000` 字节 |
| `firmware/zwrt-g100p-zttl.tar.gz`（Release 中为 `zwrt-g100p-zttl-<tag>.tar.gz`） | 免拆刷机套件 zttl：电脑端工具、原厂侧脚本、`zwrt-nandblk`、过渡镜像、Full 固件和 `SHA256SUMS`，用法见第五节第 2、4 种 |
| `zwrt-nandblk`（在套件里） | 静态 aarch64 程序，原厂系统、过渡系统和 ZWRT 用同一个文件：按分区名和绝对地址白名单读写 NAND，逐块回读校验，从不写 U-Boot 本体、`parameter tags`、`wlan` 和 BBT |
| `firmware/sha256sums`、`firmware/lite/sha256sums` | SHA-256 校验 |

Releases 中的文件名为 `zwrt-g100p-full-squashfs-sysupgrade-<tag>.bin`、`zwrt-g100p-lite-squashfs-sysupgrade-<tag>.bin` 等，并附 `SHA256SUMS.txt`。

---

## 五、安装

先用 `cat /proc/mtd` 判断机器现在的分区布局：

| 情况 | `/proc/mtd` 特征 | 怎么做 |
| :--- | :--- | :--- |
| 已是 464 MiB 布局（Heroicus 固件或本固件） | 有 `kernel`（大小 `01000000`）和 `ubi`（大小 `1d000000`） | 第 1 种 |
| 原厂系统，512 MiB 闪存 | `whole flash` 大小 `20000000`，有 `kernel1`、`kernel2`、`framework`、`plugin_data` 等 | 第 2 种 |
| 原厂系统，256 MiB 闪存 | `whole flash` 大小 `10000000` | **不适用**，不要刷 |
| 有 `rescue` 分区或其他布局 | — | **不适用**，不要刷 |

刷写前先核对固件的 SHA-256。从 Windows 用 `scp` 传到 Dropbear 时加 `-O`。

### 1. 从 Heroicus 的 464 MiB 固件刷入

- **Heroicus v1.x**（iStoreOS 底座，FerroOS 的前身，文件名 `istoreos-zte-zx279133-zte_g100s-17n3-*`）：
  ```sh
  sysupgrade -n /tmp/zwrt-g100p-full-squashfs-sysupgrade-<tag>.bin
  ```
  或在 LuCI 刷写页面上传并**取消勾选“保留配置”**。已在 Heroicus v1.2.3 上实测（`sysupgrade -n`，Full）；其他 v1.x 版本依据对其升级检查脚本的阅读（不要求签名，接受本固件的格式），未逐版验证。
- **FerroOS 3.x**：它要求固件带签名，本固件没有签名，需要强制刷写：
  ```sh
  sysupgrade -F -n /tmp/zwrt-g100p-full-squashfs-sysupgrade-<tag>.bin
  ```
  如果报错码 74（布局或设备身份不符），`-F` 也无效，说明分区布局或设备不对，**停止**。
- **Heroicus v2.x**：没有逐版核对。先试 `-n`，只有在提示缺少签名时才用 `-F -n`。
- 刷完后管理地址从 Heroicus 的 `192.168.100.1` 变为 ZWRT 的 `192.168.1.1`。
- 464 MiB 布局下 U-Boot 的启动命令正常是 `run zwrt_load_k zwrt_boot`（可用 `fw_printenv bootcmd` 查看）。如果是 `run zwrt_arm1` 一类，属于 Heroicus 的两次失败自动救援方案：此时再看 `/proc/mtd`，有 `rescue` 分区或 `ubi` 大小不是 `1d000000` 时本固件会拒绝刷写，不要强刷。

### 2. 从原厂系统刷入

本固件**不能**直接在原厂系统上刷写，要先把机器转到 464 MiB 布局（把原厂的 `kernel1`、`kernel2`、`framework`、`framework1`、`plugin_data` 合并为 16 MiB 内核分区 + 464 MiB UBI）。下面的方式 A 是本仓库的免拆套件 **zttl**（Zero-TTL），方式 B 是 Heroicus v1.2.3 的手工流程。两种都有一段断电即无法开机、只能靠串口救的窗口，**强烈建议接 TTL 串口**（3.3 V USB-TTL，`115200 8N1`，只接 TX/RX/GND，不接 VCC）。

> **zttl 套件尚未实机验证。** 设计上每一步写入前都先做只读检查、检查不过就不动闪存，写入后逐块回读；但套件和本仓库的过渡镜像都还没在 G100P 上跑过，第一次使用请全程接串口。

**动手前必须知道的事：**

1. **完整备份原厂闪存。** 方式 A 的 `backup` 会自动做（按物理位置，坏块处补 0xFF）。备份含有 SN、MAC、LOID、网页密码和 `parameter tags` / `wlan` 校准数据，**不要上传到任何地方**，另存一份。刷回原厂只能靠它。
2. **过渡镜像只写进空闲槽。** `/proc/cmdline` 中 `root=/dev/mtdblock12` 表示正在运行 `kernel1`，空闲槽是 `kernel2`（`0x5c00000`）；`mtdblock13` 则相反。套件自动判断，并用 `others` 分区里的 `BootImageNum` 交叉核对，对不上就停止。
3. **U-Boot 环境变量只有一份**（闪存 `0x300000`）。写它的那几毫秒内断电，CRC 会失效，U-Boot 退回内置默认值，可能要串口。
4. **拔掉光纤**，防止 OLT 的 OMCI / TR-069 升级在写入期间改动槽位。网线接 LAN 口，电脑设静态 IP `192.168.1.100/24`。不要结束原厂的 `cspd` 进程（它有软件看门狗）。
5. **原厂 Telnet 要先打开**，方法不在本套件范围内（可参考 Heroicus 的 G100S-17N3-Telnet-Persistence 或 zteOnu 的工厂模式，在 G100P 上均未验证）。

#### 方式 A：本仓库的免拆套件 zttl

把 Release 中的 `zwrt-g100p-zttl-<tag>.tar.gz` 解压（压缩包顶层就是 `zttl/` 目录），在解压的位置执行下面的命令。电脑端需要 Python 3.8 或更新版本（只用标准库）。

**第 0 步，电脑上启动文件服务**（同时接收机器上传的文件，存到 `from-device/<id>/`；启动前会校验全部文件的 SHA-256，不符就不启动）：

```sh
# Git Bash / WSL / macOS
cd zttl && sh zttl.sh serve
```
```powershell
# PowerShell
cd zttl; python .\zwrt_g100_kit.py serve --bind 192.168.1.100 --port 8000
```

Windows 防火墙弹窗时允许 Python 访问专用网络。下面的命令里 `192.168.1.100:8000` 就是这台电脑。

**A1：检查（只读，原厂 Telnet 里运行）**

```sh
cd /tmp && wget -O zwrt-g100-stock.sh http://192.168.1.100:8000/zwrt-g100-stock.sh && sh zwrt-g100-stock.sh check 192.168.1.100:8000
```

下载并校验 `zwrt-nandblk`，逐项核对 `/proc/mtd` 和 sysfs 偏移（只认 512 MiB 原厂布局）、选出空闲槽、确认 `u-boot` 分区无坏块、环境变量 CRC 正确且 `bootcmd=zxboot`、空闲槽前 16 MiB 至少有 15 MiB 好块、`/tmp` 空间足够，然后把 `proof.txt`（布局、坏块、所选槽、环境变量的名字、SHA-256 和全部原值，含 MAC 地址 `ethaddr`）和当前环境变量 `env_cur.bin` 上传到电脑，逐个核对电脑算出的 SHA-256。最后显示设备 id（形如 `g100-20261219-153000`）。`from-device/`、`stage1/`、`restore/` 里的文件都含有本机信息，不要公开贴出。

**A2：完整备份（强烈建议）**

```sh
sh zwrt-g100-stock.sh backup 192.168.1.100:8000
```

`mtd1`–`mtd11` 按物理位置读出（坏块处补 0xFF，不可纠正的 ECC 错误记入 `ecc.txt`），每 16 MiB 一片：写到 `/tmp`、算 SHA-256、上传、核对、删除，再读下一片（原厂 `/tmp` 只有 60 MiB）。另外上传 `env_stock.bin`、`badblocks.txt`、`ecc.txt`。传完后在电脑上合并并生成 `SHA256SUMS.backup`：

```sh
sh zttl.sh backup-check from-device/<id>
```

文件名与常见备份一致（`mtd1_u-boot.bin`、`mtd3_parameter_tags.bin`……`mtd11_plugin_data.bin`、`env_stock.bin`）。已有同样格式的完整物理备份时可以跳过，install 时设 `ZTTL_HAVE_PHYSICAL_BACKUP=yes`。

`ecc.txt` 也计入 `SHA256SUMS.backup`，受影响的分区以 `# ecc_error` 注释行列出。**备份时出现过不可纠正的 ECC 错误**，读到的数据原样保存，写回后会带上新的 ECC、读起来“正常”，损坏就看不出来了。因此这种情况下 `install` 默认拒绝（确认能接受才设 `ZTTL_ACCEPT_ECC=yes`），`restore-prep` 在要写回的区域（`0x1c00000`–`0x1fc00000`）里有这种块时也拒绝（要加 `--accept-ecc`）。

**A3：在电脑上生成一次性环境变量**

```sh
sh zttl.sh stage1 from-device/<id>
```
```powershell
python .\zwrt_g100_kit.py stage1 .\from-device\<id>
```

用机器上传的 `env_cur.bin` 加 5 个变量生成 `stage1/env_stage1-<id>.bin`，与 Heroicus 套件的做法逐字相同，只有槽地址按机器而定：

```text
zwrt_disarm=setenv bootcmd zxboot
zwrt_save=saveenv
zwrt_load_k=nand read 0x88000000 <0x5c00000 或 0x1c00000> 0xf00000
zwrt_boot=bootm 0x88000000#config-1
bootcmd=run zwrt_disarm zwrt_save zwrt_load_k zwrt_boot; zxboot
```

生成后自检：只有这 5 个键与原环境变量不同。

**A4：写入（原厂 Telnet）**

```sh
sh zwrt-g100-stock.sh install 192.168.1.100:8000
```

1. 重新做一遍 A1 的全部检查，要求本次已做过 backup（或设了 `ZTTL_HAVE_PHYSICAL_BACKUP=yes`），且备份没有 ECC 错误（或设了 `ZTTL_ACCEPT_ECC=yes`）；
2. 下载过渡镜像和一次性环境变量并校验；`zwrt-nandblk fit-check` 确认镜像 ≤ `0xf00000`、有 `initrd-1` 和 `config-1`、设备树是 `zte,g100s-17n3` 且没有 `linux,ubi`；
3. 再读一次闪存上的环境变量，SHA-256 必须等于电脑生成时用的那份（同一台机、期间没变过）；
4. 输入 `YES` 后：把过渡镜像写进空闲槽（逐块擦、写、回读，坏块按 U-Boot `nand read` 的规则跳过），再用 `nanddump` 独立复核；然后写环境变量（整块读出、只换前 128 KiB、擦写后整块回读），再用 `nanddump` 独立复核。到第 4 步之前任何失败都不会改动闪存。
5. 出现 `ZTTL_STAGE1_OK` 后输入 `REBOOT` 重启。

断电后果：写槽时断电，原厂完好；写环境变量的几毫秒内断电，可能要串口；环境变量写完后，下一次开机进**一次**过渡系统（一次性环境变量在 U-Boot 里自动解除），之后再开机回原厂。

**B：过渡系统 → ZWRT（SSH）**

过渡系统在 `192.168.1.1`，SSH 用 `root`、无密码。**网线要接千兆口**（`lan2`–`lan5`）：过渡系统不带 ZX279201 驱动，2.5G 口（`lan1`）不能用。

```sh
ssh root@192.168.1.1
zwrt-g100-install -s 192.168.1.100:8000
```

文件已用 `scp -O` 放进 `/tmp`（连同 `SHA256SUMS`）时用 `zwrt-g100-install --dir /tmp`；只做检查用 `--check`。安装器依次：

1. 只读检查：RAM 根、没有挂接 UBI、分区按名字核对（`u-boot-env` `0x80000@0x300000`、`kernel` `0x1000000@0x1c00000`、`ubi` `0x1d000000@0x2c00000`，`parameter tags` 和 `wlan` 只读）、环境变量 CRC 和状态、槽里的过渡镜像与套件一致、`sysupgrade -T` 通过、内核分区好块够用；输入 `YES`；
2. 写 `bootcmd=run zwrt_load_k zwrt_boot`，删掉 `zwrt_disarm`、`zwrt_save` 等遗留变量——从此每次开机都进过渡系统。`fw_setenv` 只改 `/tmp/zttl` 里的副本（并核对除这几个变量外其余变量名和值都没变），再由 `zwrt-nandblk env-write` 写进闪存：要求闪存上仍是刚读出的那份、整块回读、失败重试一次、两次都失败就把原来的块写回；
3. 槽不在 `0x1c00000` 时，把过渡镜像复制进内核分区并回读，再把 `zwrt_load_k` 改成读 `0x1c00000`；
4. `ubiformat` ubi 分区（原厂从这里起被清除），确认挂接后卷数为 0；
5. `sysupgrade -n` 刷 Full 固件：先写 UBI、最后写内核分区，完成后自动重启，2–3 分钟后 ZWRT 在 `192.168.1.1`。

第 2–4 步和第 5 步的 UBI 部分断电，重启后仍进过渡系统，重跑同一条命令即可。**两处例外不能续做：**

- 第 2 步和第 3 步**写环境变量**的那几毫秒（唯一一份环境变量所在的擦除块被擦掉再写）：断电后 CRC 失效，U-Boot 改用内置默认值，不会进过渡系统。第 2 步时原厂系统还完整，可能直接回到原厂（之后从 A 阶段重来），最坏要串口；第 3 步（过渡镜像原来在 `0x5c00000` 槽时才有）原厂 `kernel1` 已被覆盖，只能靠串口。
- 第 5 步擦写内核分区的几秒钟。

写环境变量失败时安装器会说明闪存上的状态：仍是原来那份就可以直接重跑；否则**不要重启、不要断电**，保持这个 SSH 会话，按提示的命令把新环境变量再写一次（读那一块时若报 ECC 错误，就只能准备串口求助）。`ubiformat` 之前想放弃，可以用 `zwrt-g100-install --abort` 把 `bootcmd` 改回 `zxboot`（只在原厂另一个槽和原厂数据都还在时允许）。

最终环境变量：`bootcmd=run zwrt_load_k zwrt_boot`、`zwrt_load_k=nand read 0x88000000 0x1c00000 0xf00000`、`zwrt_boot=bootm 0x88000000#config-1`，其余原厂变量保留（内核强制使用自己的命令行，原厂 `bootargs` 不起作用）。

#### 方式 B：Heroicus v1.2.3 的手工流程（参考）

按套件对应版本的[安装指南](https://github.com/Heroicus/ZWRT-G100S-17N3/blob/v1.2.3/docs/INSTALL_GUIDE_ZH.md)中「场景 A：原厂中兴系统免拆机直刷」操作。已知要注意的地方：

- 套件中的 `g100s-migrate-464m.sh` 的 `--stage1` 是给“已经是 48 MiB 双系统 OpenWrt”的机器用的，**不适用于从原厂开始**；从原厂开始要按指南里的手工步骤做，到过渡系统里才用 `--stage2`。
- 指南的示例命令把过渡镜像写到 `mtd9`（`kernel1`），并生成读取 `0x1c00000` 的一次性环境变量。在运行 `kernel1` 的机器上，`mtd9` 就是**正在运行的槽**，要改成 `mtd10`、读取地址改成 `0x5c00000`（`kernel2`），不要照抄。生成 `env_stage1.bin` 后先用 `g100s_mk_env.py show` 核对读取地址。
- 指南的备份命令用 `--bb skipbad`，这种备份遇到坏块会顺移，**不能**用来按物理位置刷回原厂（第 4 种要求物理位置备份）。
- v1.2.3 过渡镜像里的 `/usr/sbin/zwrt-env-init-cfg` 等脚本没有执行权限，迁移在 `ubiformat` **之后**执行它时会报 `Permission denied`。此时原厂系统已被格式化，不要断电，改用 `sh /usr/sbin/zwrt-env-init-cfg` 继续。
- 如果空闲槽里有坏块，只擦除一部分再用 `nandwrite -p` 写入，数据会顺移到没擦除的块上；要擦满整个写入窗口。
- 最后一步 `sysupgrade -n` 可以直接用本仓库的 Full `.bin`，也可以先刷 Heroicus 固件，再按第 1 种方式刷本固件。

#### 串口救砖（未验证）

接好串口，开机时在 U-Boot 提示符下（电脑 `192.168.1.100` 上开 TFTP 服务，放好过渡镜像）：

```text
setenv ipaddr 192.168.1.1
setenv serverip 192.168.1.100
tftpboot 0x88000000 zwrt-zte-zx279133-zte_g100s-17n3-migrate-initramfs.itb
bootm 0x88000000#config-1
```

本机 U-Boot 是否支持 `tftpboot` **未确认**；过渡镜像已在内核分区或空闲槽里时，也可以用 `nand read 0x88000000 <0x1c00000 或 0x5c00000> 0xf00000` 代替 `tftpboot`。进入过渡系统后按需运行 `zwrt-g100-install` 或 `zwrt-g100-restore`。注意：从 TFTP 启动时槽里不一定是同一个过渡镜像，`zwrt-g100-install` 会因此拒绝，要先让槽里是套件里的那份。恢复原厂时在第 0 片的窗口里断了电：内核区已经不是过渡镜像，`zwrt-g100-restore` 的首次检查会拒绝；经串口进入过渡系统后先执行 `mkdir -p /tmp/zttl && echo <restore/restore.manifest 的 SHA-256> > /tmp/zttl/restore.started`（SHA-256 在电脑上算），再运行 `zwrt-g100-restore`，它按续做处理。

### 3. 刷回 Heroicus 固件

在本固件上用 Heroicus 的 464 MiB `sysupgrade.bin` 刷写，不保留配置：

```sh
sysupgrade -n /tmp/<Heroicus 的 G100S/P-17N3 512M sysupgrade.bin>
```

本固件在设备上记录的 `compat_version` 必须是 `2.0`，否则会提示版本不兼容。未实机验证。

### 4. 刷回原厂系统（未实机验证）

需要一份**按物理位置**的完整原厂备份（第 2 种方式 A 的 `backup` 做的就是；文件大小等于分区大小、坏块处是 0xFF 的备份也可以）。恢复时把闪存 `0x1c00000`–`0x1fc00000`（原厂 `kernel1`、`kernel2`、`framework`、`framework1`、`plugin_data`，共 480 MiB）每个擦除块写回原位置，遇到坏块跳过但**不顺移**，最后写回原厂环境变量。U-Boot 本体、`others`、`parameter tags`、`wlan`、`usercfg`、`dbus` 和 BBT 都不写（464 MiB 布局下它们本来就没动过）。**整个流程还没有在实机上跑过**，请全程接串口。

**C0：电脑上准备**（需要约 480 MiB 磁盘空间）

```sh
sh zttl.sh restore-prep <备份目录>
```
```powershell
python .\zwrt_g100_kit.py restore-prep --backup <备份目录>
```

检查 `mtd9_kernel1.bin`、`mtd10_kernel2.bin`（各 64 MiB）、`mtd6_framework.bin`、`mtd7_framework1.bin`（各 32 MiB）、`mtd11_plugin_data.bin`（288 MiB）、`mtd3_parameter_tags.bin`、`mtd1_u-boot.bin`、`env_stock.bin` 齐全且大小精确，有 `SHA256SUMS.backup` 就先核对；`env_stock.bin` 的 CRC 正确、`bootcmd=zxboot`、与 `mtd1_u-boot.bin` 的 `0x300000` 处一致；两个内核槽开头是中兴镜像头；`plugin_data` 的非空块都以 `UBI#` 开头。然后切出 30 个 16 MiB 的 `restore/blk-NN.bin`，生成 `restore/restore.manifest`（每片的地址、SHA-256 和“全 0xFF 块”位图，以及用来确认是同一台机的 `parameter tags` 哈希、U-Boot 本体哈希和 `ethaddr` 原值；另附 `ethaddr` 的哈希，供旧固件里的恢复脚本使用），打印 `ethaddr` 和统计数字，其中“0xFF holes”应正好是这台机的坏块位置。想先看统计不写文件，加 `--dry-run`。备份目录里有 `ecc.txt` 时会读它（列入 `SHA256SUMS.backup` 却缺失、或内容格式不对都会停止）：要写回的区域里有读出时 ECC 不可纠正的块就拒绝，除非加 `--accept-ecc`；没有 `ecc.txt` 的第三方备份只提示 ECC 状态未知。

**C1：在 ZWRT（或 Heroicus 464 MiB）上把过渡镜像写进内核分区**

```sh
cd /tmp && wget -O zwrt-g100-to-transit.sh http://192.168.1.100:8000/zwrt-g100-to-transit.sh && sh zwrt-g100-to-transit.sh 192.168.1.100:8000
```

检查布局（不支持带 `rescue` 分区的 Heroicus 救援布局）、环境变量是 `run zwrt_load_k zwrt_boot` 且读 `0x1c00000`、没有 `zwrt_perm`；校验 `zwrt-nandblk` 和过渡镜像，输入 `YES` 后写进内核分区并双重回读，再输入 `REBOOT` 重启。Heroicus 固件的地址是 `192.168.100.1`，电脑要先在那个网段；重启后过渡系统在 `192.168.1.1`。写内核分区时断电，或过渡镜像起不来，都要串口。

**C2：在过渡系统里写回**

```sh
zwrt-g100-restore -s 192.168.1.100:8000
```

写之前检查：RAM 根、布局、没有挂接 UBI；环境变量必须是 `run zwrt_load_k zwrt_boot` 且从内核分区（`0x1c00000`）读取，内核分区里确实是过渡镜像（这样写 ubi 区时断电还能回到过渡系统）；下载清单和 `env_stock.bin` 并校验；确认是同一台机（`parameter tags`、U-Boot 本体比哈希；`ethaddr` 比原值并显示出来，不一致时显示双方的值，旧版清单只有哈希时比哈希）；内核和 ubi 分区**现在的每个坏块**在备份里都必须是全 0xFF 块，否则一块都不写就停止（这也会拦下跳坏块顺移的备份）。输入 `RESTORE` 后：

1. 先写第 1–29 片（ubi 区）：每片先比对，已一致就跳过（可以续做）；否则下载、校验、按物理位置写入、整片回读比对；
2. 第 1–29 片全部再复核一遍（这时内核区还没动；464 MiB 读一遍，估计要几分钟，未实测）；
3. 下载并校验第 0 片，在 `/tmp/zttl/restore.started` 记下清单的 SHA-256，然后写第 0 片（内核区）并回读两次；
4. 紧接着写回原厂环境变量（`zwrt-nandblk env-write`：要求闪存上的当前环境变量就是刚读出的那份、回读、失败重试、仍失败就写回原来那块），回读核对 `bootcmd=zxboot`；
5. 输入 `REBOOT` 重启进原厂。

断电后果：第 1、2 步断电，重启仍进过渡系统，重跑即可；从擦第 0 片开始到原厂环境变量写完（一次 16 MiB 写入加回读、再读一次 16 MiB、写环境变量；实际耗时还没在这颗 SPI-NAND 上测过），断电只能靠串口。

这段时间里出错，脚本会提示**不要重启、不要断电**：排除原因（网络、电脑上的文件服务）后在同一个 SSH 会话里再运行 `zwrt-g100-restore -s 192.168.1.100:8000`。有 `restore.started` 标记（只在本次开机的内存里）时，它不再要求内核分区是过渡镜像，而是要求清单与标记一致，然后跳过已一致的片、全部复核、写第 0 片和环境变量。出现 `RESTORE_OK` 后没有重启、又运行了一次，它只做检查。`others` 分区（启动槽标志 `BootImageNum`）从迁移起就没被改过，所以不写。已知未验证的地方：原厂 JFFS2 的空块没有恢复 OOB 里的 cleanmarker，原厂首次挂载时会重新擦除这些块，启动可能稍慢。

---

## 六、升级

- **本固件 → 本固件（Full → Full 或 Lite → Lite）**：LuCI「系统 → 备份与升级」或 `sysupgrade`。**建议不保留配置**，从 `v2026.12.21-86eb748cca` 或更早的版本升级时尤其如此（Mesh 从 `zte-meshd` 换成了 `zmesh`）。升级前先备份配置，并记下 PON 的 SN、LOID 和密码、宽带账号和 Wi-Fi 设置；升级后先拔着光纤，填好 SN 和 PON 模式再插上。
- **有从光猫时，先升级全部从光猫（Lite），最后升级主光猫。**
- **Full ↔ Lite 互换**：不要保留配置，`sysupgrade -n <固件>`。
- ⚠️ **`v2026.12.19-047f5394c7` 及更早的 Lite 版升级到新版时必须不保留配置**（LuCI 取消勾选「保留配置」，或 `sysupgrade -n`），即升级并恢复出厂设置。新版去掉了轮询式的 `zte-fttr-slave` 守护进程和 `fttr_slave` / `fttr_hw_bridge` / `fttr_auto_mesh` 选项，也不迁移这些旧版 Lite 的配置。
- **本固件 ↔ Heroicus 固件**：一律不保留配置，见第五节。
- 过渡镜像 `.itb` 只用于内存启动，**不要**在 LuCI 里上传或用 `sysupgrade` 刷写：通用的 NAND 升级流程会把裸 FIT 写进 UBI 并删除根文件系统。本固件在 G100 上会拒绝这种文件，但其他固件不一定拒绝。
- G7615AV5 等其他机型的固件设备名不同，会被 `sysupgrade` 拒绝，不要用 `-F` 强刷。

---

## 七、实机验证情况

截至 2026-12-23，在一台 G100P-17N3（512 MiB，vid=10）上的结果。没有注明版本的项目是 `v2026.12.19` 前后的固件测的，之后的版本没有逐项重测：

| 项目 | 状态 |
| :--- | :--- |
| 旧版 ZFP `v2026.12.29-2d7fe85ee1`（Full） | **已抽查**（2026-12-29，只测改动过的部分）：保留配置升级成功，从光猫重新上线，自检没有失败项；重启后手机第一次切换 5G / 2.4G 就能连上；手机 5G（80 MHz）下行 801 Mbit/s，上行 660 Mbit/s；从光猫射频设置、拉黑和解除手机有效。其余项目没有重测 |
| 更早的 `v2026.12.24-77b61fe908`（Full） | **已抽查**（2026-12-24）：保留配置升级成功，从光猫重新上线，误码 0，自检没有失败项；手机 5G（80 MHz）下行 785、上行 613 Mbit/s；下载途中 Wi-Fi 芯片复位约 1 秒恢复，整机复位和重载驱动后手机自动重连。其余项目没有重测 |
| 更早的 `v2026.12.23-289535d904`（Full） | **已抽查**（2026-12-23）：从上一版保留配置升级成功，配置不变，从光猫重新上线，自检没有失败项；硬件转发 IPv6 UDP 不再丢校验和为 `0xFFFF` 的包。其余项目没有重测 |
| 更早的 `v2026.12.23-facb2be91b`（Full） | **已验证**（2026-12-23）：保留配置升级（从本轮测试版）和不保留配置升级各一次成功，不保留配置时约 131 秒后能登录；从光猫自动入网；自检没有失败项。电脑到从光猫 1372–1419 Mbit/s；路由转发下行 1420、上行 949 Mbit/s；5G 手机下行 755、上行 489 Mbit/s，都走硬件。完整结果和已知风险见[更新日志](changelog/v2026.12.23-facb2be91b.md) |
| 固件构建（Full / Lite / 过渡镜像） | 已构建；过渡镜像小于上限 `0xf00000`（15,728,640 字节），`scripts/check_transit_itb.py` 检查通过 |
| 从 Heroicus v1.2.3（464 MiB）刷入（`sysupgrade -n`） | **已验证**；`-F -n`（FerroOS 3.x）未验证 |
| 本固件 → 本固件保留配置升级（Full） | **已验证**，最近一次是 `v2026.12.22-689ef5ed57` → `v2026.12.22-9b4cc0b9ba` |
| 不保留配置升级（Full） | 截至 `v2026.12.22-9b4cc0b9ba` 未验证，之后的见第一行 |
| 从原厂经 Heroicus v1.2.3 套件迁移 | 测试机当初就是这样从原厂迁移的（写 `kernel2` 槽；套件本身的问题见第五节）；本仓库未复测 |
| zttl 免拆套件：原厂侧 check / backup / install（A1–A4） | 未验证 |
| zttl：过渡系统 → ZWRT（`zwrt-g100-install`） | 未验证 |
| zttl：刷回原厂（`zwrt-g100-to-transit.sh` + `zwrt-g100-restore`） | 未验证 |
| zttl 离线检查 | `zwrt-nandblk` 的假 MTD 测试（`package/zte/zte-g100-migrate/test/run.sh`）59 项全部通过 |
| 过渡镜像串口 / `nand read` 启动 | 未验证 |
| 刷回 Heroicus | 未验证 |
| 网口 | `lan4`、`lan5` 收发正常；`lan2`、`lan3` 未接线未测；2.5G 口（`lan1`）和机壳标签对应未核对 |
| LED、按键（vid=10） | LED 名称与 Heroicus 一致；按键未验证 |
| MT7993 Wi-Fi 7（2.4G / 5G） | **已验证**：校准数据加载，两个频段的 AP 正常启动 |
| Wi-Fi 固件复位、重载驱动（`v2026.12.22-689ef5ed57`） | **已验证**：2.4G 和 5G 空闲时手动触发 L1 复位和整机重置，都自己恢复；5G 打流时复位也能恢复，之后下行 577–668、上行 384–451 Mbit/s；重载 `mt7996e` 后下行 638、上行 450 Mbit/s。2.4G 打流时的复位没有测 |
| `zwrt-ppu-selftest --all`（`v2026.12.22-689ef5ed57`） | 8 项通过，0 项失败，2 项跳过 |
| 上行 XG-PON（GN28L95）注册运营商 OLT | 未验证 |
| FTTR mini-OLT（UX3326S 校准加载、开光） | **已验证**：校准写入后回读 0 字节不同 |
| FTTR 主光猫下挂 G7615AV5 从光猫（ZWRT 从光猫模式） | **已验证**（`v2026.12.19-ea4b77b506`）：从光猫恢复出厂后零接触上线并加入 Mesh；关闭 Mesh、手机连从光猫 5G 与有线接主光猫的电脑双向 `iperf3`：本版固件 10 分钟平均 423 / 450 Mbit/s，上一个中间构建 35 分钟 411 / 431 Mbit/s，BIP 无新增、relock 0、漂移 0、不掉线；主光猫重启 3 次，OLT 初始化后 4–9 秒从光猫首次回到 O5；关光约 20 秒模拟断纤，开光后 5 秒内恢复；偶发问题见下方「已知问题」 |
| LOID 认证 | **已验证**（`v2026.12.22-9b4cc0b9ba`）：四种模式、LOID 或密码错误时拒绝、重启后自动重新认证；只有一台从光猫 |
| 激光关断保护（`kill -9`、进程卡死） | **已验证**，见第三节 |
| Lite 版 | **未实机验证**（未在 G100P 上启动过） |
| Mesh 主路由带 G7615AV5 从光猫（`v2026.12.22-689ef5ed57`，`zmesh`） | **已验证**：2.4G / 5G 的名称和密码按频段同步；从光猫重启后 802.11r 恢复；从光猫解绑后点“恢复自动接入”，约 25 秒重新入网 |
| 从光猫重启后，它下面手机的下行（`v2026.12.22-9b4cc0b9ba`） | **已验证**：重启 6 次都自动恢复，主光猫走硬件。其中 3 次人为挡住了手机的上行，只看从光猫的发送计数判断 |
| 隔离 SSID（`isolate 1`） | `v2026.12.22-9b4cc0b9ba` 上**不可靠**，见下方「已知问题」；之后的版本见第一行 |
| Lite 用网线加入 Mesh | 未验证 |
| G100P 做光纤从光猫 | 预计不可行，未实测 |
| USB 存储 | 未验证 |

**已知问题**
- **已修复**（`v2026.12.21-86eb748cca` 起）：主光猫重启或 `zte-fttrd` 重启后，偶尔解不出从光猫的上行 PLOAM（日志 `garbled PLOAMu`），从光猫要 50 秒到 8 分钟才重新上线。原因是开光后锁在了不好的相位，现在发现阶段遇到这种情况会自动重新开光。
- 开机或从光猫恢复出厂后首次上线的十几秒内，常因 BIP 误码重启激光 1–2 次，之后稳定。
- 关闭对称 GPON 发现（`zte_fttr.global.gpon_sym=0`）时，`urx_profile` 的自动值会回到 `legacy`，在本机上从光猫上线慢（实测 66 秒）且有 BIP 误码；请同时把 `urx_profile` 设为 `stock`。
- **隔离 SSID 在 `v2026.12.22-9b4cc0b9ba` 及更早的版本里不可靠**：设了 `isolate 1` 的 SSID 在重载 Wi-Fi、`wifi down/up` 或重启后，同一 SSID 的客户端可能仍能经硬件互通（ARP 仍被挡住，要先知道对方的 MAC，但不能因此当作隔离有效）。之后的版本已改（ZWRT-Mod 补丁 797-30）。`isolate 1` 只管同一个 SSID，2.4G 和 5G 之间、和从光猫上的客户端之间仍能互通。
- 关闭 Wi-Fi 硬件转发（WOE）的设置写在 `/etc/modules.d/mt7996e`，这个文件不在保留配置的范围内（从升级脚本看出来的，没有实测），升级后 WOE 会恢复为开启，要重新关闭并重启。
- `zte-fttrd` 一小时内崩溃超过 5 次时 procd 不再拉起它，激光保持关闭（安全状态），需要 `/etc/init.d/zte-fttrd restart` 或重启主光猫恢复。

---

## 八、从源码构建

构建脚本与 ZWRT-G7615AV5 相同的流程，在 WSL 或 Linux 上运行（以 root 启动只用于安装依赖，编译用普通用户）：

```powershell
wsl -u root -- bash scripts/wsl_build_g100p_full.sh      # Full    -> firmware\
wsl -u root -- bash scripts/wsl_build_g100p_lite.sh      # Lite    -> firmware\lite\
wsl -u root -- bash scripts/wsl_build_g100p_transit.sh   # 过渡镜像 -> firmware\
```

- 默认从 `vhu231/ZWRT-Mod` 的 `next` 分支构建（G100 支持已合入）。也可以用 `ZWRT_BRANCH=<分支>` 或 `ZWRT_SRC=<本地源码树>` 指定源码；源码里没有 `zte_g100s-17n3` 设备时脚本会报错退出，不会构建成别的机型。
- 其他选项（`BUILD_DIR`、`JOBS`、`SKIP_DEPS` 等）见 `scripts/wsl_build_common.sh` 开头的说明。
- `scripts/remote/run_build_g100p.sh` 是维护者在自己的构建服务器上使用的脚本；同一次构建了 `full` 和 `transit` 时，它会接着运行 `scripts/make_zttl_kit.sh`。
- **过渡镜像的硬性要求**（`wsl_build_g100p_transit.sh` 不满足就失败）：独立的 xz initrd（`CONFIG_TARGET_ROOTFS_INITRAMFS_SEPARATE`、`CONFIG_TARGET_INITRAMFS_COMPRESSION_XZ`）、选中 `zte-g100-migrate`、`uboot-envtools`、`ubi-utils`、`nand-utils`，不含 LuCI、WireGuard、`zx-sec-ctl` 等；`.itb` 不超过 `0xf00000` 字节（超过就删掉产物并报错）；`scripts/check_transit_itb.py` 检查 FIT 结构、设备树、initrd 里工具齐全且权限 0755、`zwrt-nandblk` 是静态 aarch64 程序。
- **组装套件**：`bash scripts/make_zttl_kit.sh`（需要 `firmware/` 里已有过渡镜像和 Full `.bin`）。它把 `tools/zttl/` 的脚本、从过渡镜像 initrd 里取出的 `zwrt-nandblk`（保证与过渡系统里的是同一个文件）、过渡镜像和 Full 固件放进 `firmware/zttl/`，生成 `SHA256SUMS`，再按清单打包成 `firmware/zwrt-g100p-zttl.tar.gz`。`firmware/zttl/` 不进 git：刷机时它还会收到机器上传的私密文件（`from-device/`、`stage1/`、`restore/`）。
- `.github/workflows/build-zwrt-g100p.yml` 只能手动触发，只上传构建产物；发布用 `publish-release-from-repo.yml`，从仓库里已提交的 `firmware/` 发布，Release 页的简短说明取自 `.github/release-notes/<tag>.md`，完整更新日志放在 [`changelog/`](changelog)。

---

## 致谢与许可证

- [fxfall/ZWRT](https://github.com/fxfall/ZWRT)：ZX279133 平台、ZFP V4.0 硬件加速、PON 与 FTTR 的上游。
- [Heroicus/ZWRT-G100S-17N3](https://github.com/Heroicus/ZWRT-G100S-17N3)：G100 系列的板级研究，包括设备树、464 MiB 分区布局与迁移流程、Wi-Fi 校准数据读取和 UX3326S 校准格式。ZWRT-Mod 中 G100 支持里来自 Heroicus 的代码（GPL-2.0-only）保留了出处说明。本仓库不包含 Heroicus 的二进制文件。
- [LianZiZhou/luci-theme-winbox](https://github.com/LianZiZhou/luci-theme-winbox)：WinBox 主题。

**许可证：**

- 本仓库原创的构建脚本、首次开机设置和文档采用 [MIT License](LICENSE)。
- 例外：`tools/zttl/` 下的 `zwrt_g100_kit.py`、`zwrt-g100-stock.sh`、`zwrt-g100-to-transit.sh`、`zttl.sh` 移植或参考了 Heroicus/ZWRT-G100S-17N3 的迁移工具（`g100s_mk_env.py`、`mtd_*_strict.c`、安装指南），采用 **GPL-2.0-only**，文件头有 SPDX 标识和出处说明。套件里的 `zwrt-nandblk` 和过渡镜像里的 `zte-g100-migrate` 包源码在 ZWRT-Mod 的 `package/zte/zte-g100-migrate/`，同为 GPL-2.0-only。
- 发布的固件镜像及其中的组件遵循各自上游的许可证：OpenWrt / ImmortalWrt / fxfall/ZWRT / ZWRT-Mod 的内核与平台代码为 **GPL-2.0-only**，其余软件包遵循各自的许可证。
