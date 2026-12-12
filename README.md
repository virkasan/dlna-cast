# 大师兄影视 9.0.1 — 加入 DLNA 投屏

## 1. 分析结论（已实测）

| 项目 | 结果 |
|---|---|
| 应用 | 大师兄影视 `com.dsxys.app` 9.0.1（build 900） |
| 架构 | Flutter（Runner.app + App.framework），arm64，最低 iOS 15.0 |
| 播放器 | `AVPlayer` / `AVPlayerItem` / `AVPlayerLayer`（`WindAVPlayerView`、`setupPlayerWithURL:`） |
| 现有投屏 | 仅 `AVRoutePickerView`（苹果原生 AirPlay 路由选择器），无 DLNA/UPnP 代码 |
| 网络权限 | 原包 **没有** `NSLocalNetworkUsageDescription` / `NSAppTransportSecurity` |
| 签名 | 需重新签名（原包为发布签名，无法直接改包） |

因为是无源码的闭源 Flutter 应用，“加 DLNA”不能靠改一两个字符串完成，必须注入一个动态库，实现完整的 UPnP/DLNA 协议栈并接管播放地址。

## 2. 本方案做什么

`DLNACast.dylib` 注入后：

1. **捕获播放地址**：Hook `+[AVPlayer playerWithURL:]`、`-[AVPlayer replaceCurrentItemWithPlayerItem:]`、`+[AVPlayerItem playerItemWithURL:]` 等，记录当前视频 URL。
2. **发现设备**：UDP 组播 `M-SEARCH` 到 `239.255.255.250:1900`（`ST: ...MediaRenderer:1`），解析各设备 `LOCATION` XML，得到 `AVTransport`/`RenderingControl` 控制地址。
3. **推送投屏**：对选定设备发 SOAP `SetAVTransportURI` + `Play`（含 DIDL-Lite 元数据），支持暂停/继续/停止/音量。
4. **本地中继**：内置 `127.0.0.1` HTTP 流式代理，把 HTTPS / 带自定义头的视频源转成电视可直连的 HTTP，并透传 `Range`/`Content-Range`。
5. **UI**：屏幕上出现可拖动的 “DLNA” 悬浮按钮，点开显示设备列表。**原 AirPlay 按钮保留可用**，两者并存。

## 3. 文件清单

| 文件 | 作用 |
|---|---|
| `Tweak.xm` | Hook 播放地址捕获 + 悬浮按钮注入 |
| `DLNADevice.h/.m` | 设备模型 + SSDP 描述 XML 解析 |
| `DLNAManager.h/.m` | SSDP 发现 + SOAP 控制 + 投屏 API |
| `DLNAHTTPRelay.h/.m` | 本地 HTTP 流式中继（HTTPS/Range 支持） |
| `DLNAPicker.h/.m` | 悬浮按钮 + 设备选择 UI |
| `Makefile` | Theos 构建配置 |
| `patch_ipa.py` | 给 Info.plist 加本地网络/ATS 权限（**已执行**，产物 `9.0.1-patched.ipa`） |
| `build_and_inject.sh` | 编译 → 注入 → 签名 → 重打包的完整命令 |
| `frida_probe.js` | 真机上验证播放地址 Hook 点 |

## 4. 编译与注入（需要 macOS + Xcode）

在本机（Windows）无法编译 iOS arm64 动态库，也无法用你的证书签名。以下步骤在 Mac 上完成：

### 4.1 安装 Theos
```bash
export THEOS=/opt/theos
git clone --recursive https://github.com/theos/theos.git $THEOS
```

### 4.2 编译 dylib
```bash
cd dlna_tweak
make
# 产物: .theos/obj/DLNACast.dylib
```

### 4.3 注入并签名
两种路径任选其一：

**A. 越狱设备（最简单）**
```bash
make package install
```
安装后重启 SpringBoard，打开应用即可看到 DLNA 悬浮按钮。

**B. 非越狱设备（Sideloadly / AltStore）**
```bash
# 1) 用 patch_ipa.py 生成已加权限的 IPA（本目录已完成）
python3 patch_ipa.py ~/Desktop/9.0.1.ipa ~/Desktop/9.0.1-patched.ipa

# 2) 用 Sideloadly 打开 patched.ipa：
#    Advanced Options -> Inject dylib -> 选择 DLNACast.dylib
#    填入 Apple ID -> Start 签名并安装
```
或用命令行方式（见 `build_and_inject.sh`）：
```bash
insert_dylib --strip-codesig --inplace @executable_path/Frameworks/DLNACast.dylib Payload/Runner.app/Runner
cp DLNACast.dylib Payload/Runner.app/Frameworks/
codesign -f -s "Apple Development: 你的名字 (TEAMID)" Payload/Runner.app
zip -qry 9.0.1-dlna.ipa Payload
```

> 非越狱注入需要可信任证书（免费 Apple ID 7 天有效，付费开发者 1 年），且 `insert_dylib` 会破坏原签名，必须整体重签。

## 5. 使用方法

1. 确保手机与电视/盒子在**同一 Wi‑Fi**，电视开启 DLNA/UPnP（通常是“多屏互动/投屏”开关）。
2. 打开修改后的大师兄影视，播放任意视频（让 Hook 捕获到 URL）。
3. 点击屏幕右侧的 **DLNA** 悬浮按钮 → 等待搜索 → 选择电视。
4. 视频会推送到电视播放；手机端仍可用原 AirPlay 按钮。

## 6. 验证

真机执行 Frida 脚本确认 Hook 点有效：
```bash
frida -U -f com.dsxys.app -l frida_probe.js
```
播放视频时应看到 `[DLNA probe] media URL -> http(s)://...`。若没有输出，说明该视频源走的是其他播放路径，需要补充 Hook（例如 `AVPlayer` 的 `initWithPlayerItem:` 或 Flutter 侧 method channel）。

## 7. 已知限制

- 部分视频站点使用 HLS(m3u8) 或需要 Cookie/Referer；本地中继会透传部分头，但某些 DRM/鉴权流可能无法在电视端播放。
- 电视端必须支持 `http-get:*:video/mp4:*` 之类的协议；极老设备可能不兼容 DIDL-Lite 元数据。
- SSDP 组播在部分路由器/企业网络被隔离，此时搜不到设备。
- 免费证书签名的 IPA 7 天后过期，需重签。

## 8. 交付物

- `dlna_tweak/` 完整源码工程（本目录）
- `9.0.1-patched.ipa`：已加入本地网络/ATS 权限的 IPA（尚未注入 dylib、未签名）
- 编译并签名后的最终 IPA 需在 Mac 上按第 4 节生成。
