# ZWRT-G100P-17N3 — 中兴 G100P-17N3（512 MiB 闪存）ZWRT 固件

基于 [fxfall/ZWRT](https://github.com/fxfall/ZWRT)（ImmortalWrt `25.12-SNAPSHOT` + Linux 7.3 + ZFP V4.0 硬件加速）的修改版 [vhu231/ZWRT-Mod](https://github.com/vhu231/ZWRT-Mod)，面向 **中兴 G100P-17N3（512 MiB SPI-NAND 版）** 构建的 ZWRT 固件，分 **Full（FTTR 主光猫）** 和 **Lite（从节点）** 两个版本。本仓库放构建脚本、首次开机默认设置、预编译固件和说明。

> **当前状态：Full 版已在一台 G100P-17N3 上实机验证。** 从 Heroicus 固件刷入、Wi-Fi、FTTR 主光猫带 G7615AV5 从光猫（测距、OMCI 下发、业务数据走光纤）和激光关断保护都已实测通过；Lite 版、上行 XG-PON、原厂迁移和刷回等**仍未实机验证**，逐项见[第七节](#七实机验证情况)。首次刷机请接好 TTL 串口、保存完整原厂备份。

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
| **Full** | 主光猫 / 日常主路由 | 软件包与 ZWRT-G7615AV5 的 Full 版相同：ZFP 硬件加速、Wi-Fi 7、PON、FTTR mini-OLT（`zte-fttrd`）、EasyMesh（`zte-meshd`）、`Design` / `Argon` / `WinBox`（不设为默认）主题、IPTV、Prism、FlowProxy、Diskman、Samba4、CIFS、VSFTPD、FileTransfer、TTYD、DDNS、UPnP、WOL、usteer、CPU 调频、内存释放、Vlmcsd、OpenVPN Server、NPU 行为审计、Lumen、USB 存储自动挂载与共享、ZRAM 和常用命令行工具；不含 iStore |
| **Lite** | 从节点（接在 ZWRT 主光猫下） | ZWRT 默认软件集 + TTYD、usteer、iperf3、htop、curl、ZRAM；不含存储、共享、VPN 等应用 |

两版只在首次开机的默认设置上有区别：

- **Full**（`files-full/etc/uci-defaults/98-zwrt-fttr-master`）：打开 FTTR 口的 mini-OLT（`zte_fttr.global.enabled=1`），只做一次，以后在 LuCI 里关掉会一直保持。
- **Lite**（`files-lite/etc/uci-defaults/98-zwrt-fttr-slave`）：
  - `zte_mesh` 设为有线回程的 agent（`role=agent`、`onboard_state=unconfigured`、`backhaul_mode=wired`、`smart_connect=0`），网线接到 ZWRT 主路由后自动加入 Mesh；
  - 打开本机 FTTR 口的 mini-OLT，下面可以再挂 G7615AV5 从光猫；
  - PON 口保持出厂设置（`pon.main.enabled=0`），既不打开 `fttr_slave`，也不改 PON 模式（原因见下一节）；
  - 主机名设为 `ZWRT-Slave-<lan1 MAC 后 4 位>`，便于在主节点的 DHCP 列表里区分。

两版共用的 `files/`：`95-zwrt-g100p-tuning`（ZRAM 用 `lzo-rle`、国内 NTP、LAN 的 NTP 重定向、VSFTPD 默认关闭）和 `br-lan` 组播发现报文（SSDP/WSD/mDNS）的 `raw_prerouting notrack` 规则，内容与 G7615AV5 相同。

---

## 三、FTTR 组网中的角色

| 组网方式 | 预期 | 说明 |
| :--- | :--- | :--- |
| **G100P（Full）做主光猫，G7615AV5（ZWRT 从光猫模式）做光纤从光猫** | **已实测可用**（2026-12-19） | G100P 的 UX3326S 下行发 1490 nm、收 1310 nm，与 G7615AV5 从光猫的 GPON BoB（GN25L95）波长匹配。`zte-fttrd` 启动后约 3 秒从光猫测距上线（O5）、OMCI 下发，业务数据经光纤转发；开机后约 40 秒内 BIP 误码反复出现，`zte-fttrd` 两次重新开光，之后稳定 |
| **G100P（Lite）通过网线接 ZWRT 主路由** | 应可工作，**未实测** | 走 `zte-meshd` 的有线自动入网，与 G7615AV5 Lite 的网线接入方式相同 |
| **G100P（Lite）下挂 G7615AV5 从光猫（菊花链）** | 未实测 | Lite 默认打开本机 mini-OLT |
| **G100P 做光纤从光猫（PON 口接 ZWRT 主光猫的 FTTR 口）** | **光学上预计不可行** | 见下文 |

**为什么 G100P 不能做光纤从光猫：** ZWRT 的 mini-OLT 是 GPON，下行用 1490 nm。G100P 只有一颗上行 BoB（GN28L95），是 XG-PON 非对称器件，接收端只收 1577 nm，收不到 1490 nm。G7615AV5 能做从光猫，是因为它另有一颗 GPON BoB（GN25L95）。这个结论来自原厂的模块加载脚本和 BoB 校准文件，还没有用光功率计实测。

另外，`zte-pond` 会按光模块把 PON 模式限制在它支持的范围内：单颗 GN28L95 只报 `xgpon` 和 `10gepon_asym`，设成 `gpon` 也会被改回 `xgpon`。所以 Lite 版不去改 PON 模式，从节点默认走网线。

**想在实机上确认：** 用光纤把 G100P 的 PON 口接到主光猫的 FTTR 口，先打开 PON（`uci set pon.main.enabled=1; uci commit pon; /etc/init.d/zte-pond restart`，Full 和 Lite 默认都关着），再看 `pondctl status --json` 里的接收光功率 `rx_power_dbm`。如果是约 `-40 dBm` 或 LOS，就证实收不到。看完可以把 `enabled` 改回 0。

**光衰：** G7615AV5 之间用短光纤直连时，从光猫收光约 `-6 dBm`，超过 GPON B+ 的过载上限 `-8 dBm`，建议每跳主从之间加 13～15 dB 衰减（1:8 分光器或 10 dB 衰减器）。G100P 做主光猫时实测：UX3326S 发光约 `+3.5 dBm`，短光纤直连时从光猫处用光功率计测得 1490 nm 约 `-10 dBm`；主光猫收到从光猫的上行光约 `-16.6 dBm`。

**上行接收与板级 GPIO：** 原厂系统开机时把 ZX279201 的 GPIO3、GPIO4 设成输出高电平，之后才初始化 UX3326S。GPIO3 不设时，mini-OLT 能检测到从光猫的突发光，但解出的比特近乎随机，从光猫一直停在 O3；GPIO4 让 UX3326S 的收光功率读数有效。ZWRT-Mod 的补丁 `744-mfd-zx279201-board-gpio-init` 按设备树的 `zte,gpio-init` 在驱动加载时设置这两个引脚，只在 G100 的设备树里打开，G7615AV5 不受影响。

### LOID 认证（主光猫侧，可选）

主光猫的 `zte-fttrd` 支持可选的 LOID 认证。从光猫测距上线后，主光猫先在 OLT-G 里表明自己是 `ZWRT-FTTR`，再通过 OMCI 读取从光猫上报的 LOID（可选再读密码）。对上之后才放通业务数据；没通过的从光猫只开管理通道（OMCC），并按 30 秒起、最长 600 秒退避重试。

- 设置位置：LuCI「FTTR 全光组网」→ 配置页的「LOID 认证」卡片，对应 `/etc/config/zte_fttr` 的 `global` 段：
  - `loid_auth`：`legacy`（默认，按 SN 自动准入或白名单，与以前完全一样）、`loid`、`loid_pw`、`accept_any`；
  - `loid`、`loid_password`、`loid_profile`（默认 `ct_fttr`）、`loid_me`（`auto` 先试 CTC ME 65530，再试 ITU ONU-G）、`loid_dup_check`、`loid_retry_sec`。
- ZWRT 从光猫默认上报 LOID `subGateway`、密码 `0000000000`，可在从光猫上用 `pon.main.fttr_loid` / `pon.main.fttr_loid_password` 修改。只有上级在 OLT-G 里表明是 ZWRT 主光猫时才上报这组值，接运营商 OLT 时仍上报运营商 LOID。
- `ct_fttr` 预设下所有从光猫 LOID 相同，所以不做重复检查。
- 修改认证策略并保存后，已在线的从光猫会掉线重新注册。

默认的 `legacy` 模式已实测（G7615AV5 从光猫按 SN 自动准入）；`loid` / `loid_pw` 认证**未经实机验证**。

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
| `firmware/zwrt-zte-zx279133-zte_g100s-17n3-migrate-initramfs.itb` | 内存过渡镜像（设备 `zte_g100s-17n3-migrate`），只从内存启动，**不能**在 LuCI 里刷写。**目前的版本没有提供**，需要时用 `wsl_build_g100p_transit.sh` 自行构建 |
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

本固件**不能**直接在原厂系统上刷写，要先把机器转到 464 MiB 布局（把原厂的 `kernel1`、`kernel2`、`framework`、`framework1`、`plugin_data` 合并为 16 MiB 内核分区 + 464 MiB UBI）。目前有两条路，都**强烈建议接 TTL 串口**（3.3 V USB-TTL，`115200 8N1`，只接 TX/RX/GND，不接 VCC）：中间有一段断电即无法开机、只能靠串口救的窗口。

**动手前必须做的事：**

1. **完整备份原厂闪存**（`mtd1`–`mtd11` 以及 U-Boot 环境变量），记下 `/proc/mtd`、`/proc/cmdline` 和各分区的坏块数，把备份文件和 SHA-256 存到电脑上并另存一份。备份含有 SN、MAC、LOID 和密钥，**不要上传到任何地方**。备份按物理位置保存（坏块处是占位数据），恢复原厂时也必须按物理位置写回。
2. **确认当前运行的是哪个槽。** `/proc/cmdline` 中 `root=/dev/mtdblock12` 表示正在运行 `kernel1`，空闲槽是 `kernel2`（`0x5c00000`）。过渡镜像只能写进**空闲槽**，绝不能写正在运行的槽。
3. **U-Boot 环境变量只有一份**（`mtd1` 偏移 `0x300000`）。写环境变量时断电会让它的 CRC 失效，U-Boot 退回内置默认值，此时原厂系统可能已被覆盖，只能靠串口救。不要随意写环境变量。
4. 拔掉光纤，网线直连电脑，电脑设静态 IP `192.168.1.100/24`。

**方式 A：使用 Heroicus 的 v1.2.3 迁移流程**（按套件对应版本的[安装指南](https://github.com/Heroicus/ZWRT-G100S-17N3/blob/v1.2.3/docs/INSTALL_GUIDE_ZH.md)中「场景 A：原厂中兴系统免拆机直刷」操作）。已知要注意的地方：

- 套件中的 `g100s-migrate-464m.sh` 是给“已经是 48 MiB 双系统 OpenWrt”的机器用的，**不适用于从原厂开始**；从原厂开始要按指南里的手工步骤做。
- 指南的示例命令把过渡镜像写到 `mtd9`（`kernel1`），并用 `g100s_mk_env.py` 生成读取 `0x1c00000` 的一次性环境变量 `env_stage1.bin`。在运行 `kernel1` 的机器上，`mtd9` 就是**正在运行的槽**，要按指南的提示把写入目标改成 `mtd10`、读取地址改成 `0x5c00000`（`kernel2`），不要照抄。生成 `env_stage1.bin` 后先用 `g100s_mk_env.py show` 核对读取地址。
- v1.2.3 过渡镜像里的 `/usr/sbin/zwrt-env-init-cfg` 等脚本没有执行权限，迁移在 `ubiformat` **之后**执行它时会报 `Permission denied`。此时原厂系统已被格式化，不要断电，改用 `sh /usr/sbin/zwrt-env-init-cfg` 继续。
- 先核对拿到的每个工具和镜像的 SHA-256，缺文件或校验不符就停止。
- 如果空闲槽里有坏块，只擦除一部分再用 `nandwrite -p` 写入，数据会顺移到没擦除的块上；要擦满整个写入窗口，或者另找一段没有坏块的区域。
- 迁移的最后一步 `sysupgrade -n` 可以直接用本仓库的 Full `.bin`（依据是对其过渡镜像检查脚本的阅读，未实机验证），也可以先刷 Heroicus 固件，再按第 1 种方式刷本固件。

**方式 B：本仓库的过渡镜像**（`zwrt-zte-zx279133-zte_g100s-17n3-migrate-initramfs.itb`，目前的版本**没有提供**，也从未构建、启动过，需要自行构建）。按设计，它的设备树不让内核自动挂载 UBI，启动脚本在内存系统中也不格式化闪存，所以从内存启动时不应改动闪存；这一点**还没有在实机上确认**。按 Heroicus 指南的串口救砖方法，可以这样加载（本机 U-Boot 是否支持 `tftpboot` 和带独立 initrd 的 FIT 也**未确认**）：

```text
tftpboot 0x88000000 zwrt-zte-zx279133-zte_g100s-17n3-migrate-initramfs.itb
bootm 0x88000000#config-1
```

目前它只用于从内存启动检查硬件和串口救砖。**用它完成迁移的自动化工具还没有提供**；在工具发布并经实机验证之前，请走方式 A。

### 3. 刷回 Heroicus 固件

在本固件上用 Heroicus 的 464 MiB `sysupgrade.bin` 刷写，不保留配置：

```sh
sysupgrade -n /tmp/<Heroicus 的 G100S/P-17N3 512M sysupgrade.bin>
```

本固件在设备上记录的 `compat_version` 必须是 `2.0`，否则会提示版本不兼容。未实机验证。

### 4. 刷回原厂系统

需要从内存系统把备份的 `kernel1`、`kernel2`、`framework`、`framework1`、`plugin_data`（从 `0x1c00000` 到 `0x1fc00000`，共 480 MiB）**按物理位置**写回：每个擦除块写回原位置，遇到坏块跳过但不顺移，然后把原厂环境变量写回。**做这件事的工具还没有提供。** 在此之前请保存好原厂备份，不要用跳坏块顺移的方式（如 `nandwrite -p`）整段写回。

---

## 六、升级

- **本固件 → 本固件（同一版本，Full → Full 或 Lite → Lite）**：LuCI「系统 → 备份与升级」或 `sysupgrade`，可以保留配置。
- **Full ↔ Lite 互换**：不要保留配置，`sysupgrade -n <固件>`。
- **本固件 ↔ Heroicus 固件**：一律不保留配置，见第五节。
- 过渡镜像 `.itb` 只用于内存启动，**不要**在 LuCI 里上传或用 `sysupgrade` 刷写：通用的 NAND 升级流程会把裸 FIT 写进 UBI 并删除根文件系统。本固件在 G100 上会拒绝这种文件，但其他固件不一定拒绝。
- G7615AV5 等其他机型的固件设备名不同，会被 `sysupgrade` 拒绝，不要用 `-F` 强刷。

---

## 七、实机验证情况

截至 2026-12-19，在一台 G100P-17N3（512 MiB，vid=10）上的结果：

| 项目 | 状态 |
| :--- | :--- |
| 固件构建（Full / Lite） | 已构建；过渡镜像未构建 |
| 从 Heroicus v1.2.3（464 MiB）刷入（`sysupgrade -n`） | **已验证**；`-F -n`（FerroOS 3.x）未验证 |
| 本固件 → 本固件保留配置升级（Full） | **已验证** |
| 从原厂经 Heroicus v1.2.3 套件迁移 | 未验证（本仓库未测；套件本身的问题见第五节） |
| 过渡镜像串口启动 | 未验证 |
| 刷回 Heroicus / 刷回原厂 | 未验证 / 工具未提供 |
| 网口 | `lan4`、`lan5` 收发正常；`lan2`、`lan3` 未接线未测；2.5G 口（`lan1`）和机壳标签对应未核对 |
| LED、按键（vid=10） | LED 名称与 Heroicus 一致；按键未验证 |
| MT7993 Wi-Fi 7（2.4G / 5G） | **已验证**：校准数据加载，两个频段的 AP 正常启动 |
| 上行 XG-PON（GN28L95）注册运营商 OLT | 未验证 |
| FTTR mini-OLT（UX3326S 校准加载、开光） | **已验证**：校准写入后回读 0 字节不同 |
| FTTR 主光猫下挂 G7615AV5 从光猫（ZWRT 从光猫模式） | **已验证**：`zte-fttrd` 启动后约 3 秒测距上线（O5）、OMCI 下发，从光猫 MAC 经 `fttr0` 学习，ping 0% 丢包；开机后约 40 秒内 BIP 误码反复出现，`zte-fttrd` 两次重新开光（relock），之后稳定（9 分钟以上 BIP 无新增、relock 0） |
| LOID 认证 | `legacy`（默认）已验证；`loid` / `loid_pw` 未验证 |
| 激光关断保护（`kill -9`、进程卡死） | **已验证**，见第三节 |
| Lite 版 | **未实机验证**（未在 G100P 上启动过） |
| Lite 有线自动加入 Mesh | 未验证 |
| G100P 做光纤从光猫 | 预计不可行，未实测 |
| USB 存储 | 未验证 |

---

## 八、从源码构建

构建脚本与 ZWRT-G7615AV5 相同的流程，在 WSL 或 Linux 上运行（以 root 启动只用于安装依赖，编译用普通用户）：

```powershell
wsl -u root -- bash scripts/wsl_build_g100p_full.sh      # Full    -> firmware\
wsl -u root -- bash scripts/wsl_build_g100p_lite.sh      # Lite    -> firmware\lite\
wsl -u root -- bash scripts/wsl_build_g100p_transit.sh   # 过渡镜像 -> firmware\
```

- 默认从 `vhu231/ZWRT-Mod` 的 `next` 分支构建（G100 支持已合入，`047f5394c7` 起）。也可以用 `ZWRT_BRANCH=<分支>` 或 `ZWRT_SRC=<本地源码树>` 指定源码；源码里没有 `zte_g100s-17n3` 设备时脚本会报错退出，不会构建成别的机型。
- 其他选项（`BUILD_DIR`、`JOBS`、`SKIP_DEPS` 等）见 `scripts/wsl_build_common.sh` 开头的说明。
- `scripts/remote/run_build_g100p.sh` 是维护者在自己的构建服务器上使用的脚本。
- `.github/workflows/build-zwrt-g100p.yml` 只能手动触发，只上传构建产物；发布用 `publish-release-from-repo.yml`，从仓库里已提交的 `firmware/` 发布，说明文字取自 `.github/release-notes/<tag>.md`。

---

## 致谢与许可证

- [fxfall/ZWRT](https://github.com/fxfall/ZWRT)：ZX279133 平台、ZFP V4.0 硬件加速、PON 与 FTTR 的上游。
- [Heroicus/ZWRT-G100S-17N3](https://github.com/Heroicus/ZWRT-G100S-17N3)：G100 系列的板级研究，包括设备树、464 MiB 分区布局与迁移流程、Wi-Fi 校准数据读取和 UX3326S 校准格式。ZWRT-Mod 中 G100 支持里来自 Heroicus 的代码（GPL-2.0-only）保留了出处说明。本仓库不包含 Heroicus 的二进制文件。
- [LianZiZhou/luci-theme-winbox](https://github.com/LianZiZhou/luci-theme-winbox)：WinBox 主题。

**许可证：**

- 本仓库原创的构建脚本、首次开机设置和文档采用 [MIT License](LICENSE)。
- 发布的固件镜像及其中的组件遵循各自上游的许可证：OpenWrt / ImmortalWrt / fxfall/ZWRT / ZWRT-Mod 的内核与平台代码为 **GPL-2.0-only**，其余软件包遵循各自的许可证。
