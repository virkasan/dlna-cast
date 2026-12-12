# 无 Mac 操作指南（已越狱 + TrollStore Lite）

你有越狱 + TrollStore Lite，**不需要 Mac、不需要 Apple ID、不需要重签**。下面两条路任选，推荐路线 A。

先决条件：手机和电视在同一 Wi‑Fi；已从「设置‑无线局域网」记下手机的 IP（路线 A 可跳过）。

---

## 路线 A：越狱 deb 注入（推荐，最省事）

原理：越狱的注入框架（ElleKit/Substitute）会把 deb 里的 dylib 自动注入到「大师兄影视」进程。我们的 dylib 是纯 runtime swizzling，不依赖任何注入框架符号，两种越狱都能用。

### 步骤 1 — 拿到编译好的 deb（二选一）

**方式 1（无需电脑）**：用手机浏览器打开 GitHub → 把本工程文件上传到自己的公开仓库 → 进入 Actions 页面触发 `Build DLNACast dylib` → 跑完后下载 `DLNACast-DEB` 里的 `.deb`。

**方式 2（用这台 Windows 电脑）**：把 `dlna_tweak` 文件夹压缩 → 上传到你的 GitHub 仓库 → Actions 编译 → 下载 `.deb` 到电脑 → 用 AirDrop/网盘/文件管理器传到手机。

> 没有 GitHub 账号？注册一个免费账号即可；公开仓库的 Actions 分钟数免费够用。

### 步骤 2 — 安装 deb

手机上安装 Filza 文件管理器（越狱必装），找到下载好的 `.deb`：

- **Filza**：点 `.deb` → 用「Cydia/包管理器」打开 → 确认安装。
- 或者用 Sileo/Zebra：切换到「文件/本地」安装该 deb。
- 或者 SSH：`dpkg -i /path/to/DLNACast.deb`

deb 的 filter 已设为 `Executables = Runner`（即大师兄影视主程序），只会注入该 App。

### 步骤 3 — 生效

完全后台关闭「大师兄影视」再重新打开 → 屏幕右侧出现蓝色 **DLNA** 悬浮按钮。点它 → 搜索设备 → 选电视 → 播放任意视频即可投屏。

如果没出现按钮，用 Filza 看日志确认加载：
```
/var/mobile/Library/Logs/... 或 syslog：搜索 "[DLNA]"
```
应看到 `[DLNA] DLNACast loaded into process`。

---

## 路线 B：TrollStore Lite 静态注入（不依赖越狱注入）

原理：把 dylib 直接写进 App 的 Mach‑O（`LC_LOAD_DYLIB`），TrollStore Lite 永久签名安装。App 更新后需重注。

### 步骤 1 — 准备 IPA

用我生成的 `9.0.1-patched.ipa`（已加本地网络/ATS 权限）作为源包。传到手机。

### 步骤 2 — 用 TrollFools 注入

1. 越狱环境下从 Sileo/Havoc 安装 **TrollFools**（`com.lesica.trollfools`）。
2. 按路线 A 步骤 1 拿到 **DLNACast-DYLIB** 里的 `DLNACast.dylib`，保存到手机「文件」App。
3. 打开 TrollFools → 选择已安装的「大师兄影视」（若尚未安装，先用 TrollStore Lite 装 `9.0.1-patched.ipa`）→ 「Inject / 注入」→ 选择 `DLNACast.dylib`。
4. 完成后重启 App。

### 步骤 3 — 生效

同路线 A 步骤 3。

---

## 常见问题

**Q：悬浮按钮没出现？**
A：① 确认是 9.0.1 版本且 bundle id 为 `com.dsxys.app`；② 完全杀掉后台重开；③ 看日志有没有 `[DLNA] loaded`；④ deb 路线确认注入框架（ElleKit/Substitute）已启用且 filter 命中 Runner。

**Q：能搜到设备但点投屏失败？**
A：① 电视开启 DLNA/UPnP；② 同 Wi‑Fi；③ 家里路由器没开 AP 隔离；④ 先看视频能否在手机播（需要先播一次让 Hook 抓到 URL）。

**Q：能投屏但电视黑屏/没声音？**
A：部分站点是 m3u8/加密流，电视端可能不支持。可先在手机播放确认来源，再换不同线路/格式。

**Q：TrollStore Lite 装的应用能用 deb 注入吗？**
A：**不能**依赖越狱框架的全局注入（TrollStore 应用签名特殊）。如果你是用 TrollStore Lite 装的这个 App，请走**路线 B**。如果是从 App Store 装的，走**路线 A**。

---

## 需要我继续做的话

- 把工程打包成可直接上传 GitHub 的 zip（告诉我，我生成）。
- 你告诉我系统版本/越狱工具（Dopamine / palera1n / unc0ver），我给精确的依赖安装命令。
