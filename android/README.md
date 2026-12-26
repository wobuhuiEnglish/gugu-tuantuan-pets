# 赛博儿的 · Android 0.1.0

小米 HyperOS / MIUI 优先的本地桌宠。Java 17、Android 原生 Material 控件，最低支持 Android 8.0，目标 Android 16。无联网、无障碍或使用记录权限。

## 首次使用

1. 点「开启桌宠」并允许悬浮窗。如果系统先显示应用列表，选择「赛博儿的」，开启「允许显示在其他应用的上层」，再返回。
2. 「通知栏控制」点「去允许」。通知提供「隐藏 / 显示」「一起贴贴」「关闭桌宠」。拒绝通知后仍可从主页控制。
3. 点「自启动管理」允许本应用，再点「放宽电池限制」。小米省电策略选「无限制」，打开最近任务，下拉卡片加锁。小米私有页面不可用时回退至系统应用详情。系统可读取电池优化豁免状态，自启动状态需在手机上手动核对。

轻点逗猫，长按换动作、双猫互动、放大缩小、隐藏或打开设置。横移走路，提起后松手轻落。关掉重力可悬停。贴到左右边缘松手可半藏，再点一次滑出。轻点合体的双猫可分开。关掉「自动轮播与双猫互动」仍可手动试播。

## 构建和签名

用 JDK 17、Android SDK Platform 36 和 Build Tools 35.0.0。设置 ANDROID_HOME 后，在本目录执行以下命令。

```sh
./gradlew testDebugUnitTest
./gradlew assembleRelease lintDebug
./verify-release.sh
```

Gradle Wrapper 使用 8.13 和官方分发包 SHA-256 校验。正式 APK 在 `app/build/outputs/apk/release/app-release.apk`。包名 `io.github.wobuhuienglish.gugutuantuanpets`，versionCode 1。

签名配置位于 `~/.config/catpets-android/`，目录 700，`release.jks` 与 `release.pass` 文件均为 600。请离线安全备份这两个文件。首次建钥用 `./init-signing.sh`，有密钥时只核对，缺少配对文件会中止。升级换机构建应先恢复原备份，沿用同一签名、包名并递增 versionCode。切勿提交或随 APK 分发签名材料。

## 素材和运行逻辑

- `./sync-assets.sh` 在 macOS 上只读已安装应用的 Resources。会用源目录镜像替换本工程受管的 assets/cats，计算 `app/src/test/assets.sha256`，从 AppIcon.icns 转换五档图标。也可传入另一个 Resources 目录。构建已含全部素材，无需预先同步。
- 基准为 Mac 0.1.24 实有的 233 张 PNG 和 49 个 JSON，已含 manifest.json。33 个单猫动作和 7 个双猫动作实际引用 135 个不同的 PNG。未引用的素材也完整保留。源版本变化时请复核数量和动作后更新测试基准。
- 播放器按绝对时间定位序列，用 f.json 的原始宽高协调同一动作各帧的比例，宽中心和脚底对齐。100% 时谷谷待机高度 84 dp。后台串行解码当前帧和下一帧，缓存上限取堆内存的 1/12 和 12 MiB 的较小值。
- 自动单猫每 1 至 2 分钟，双猫每 3 至 5 分钟。自动合睡 30 秒，手动合睡持续到点击分开。其他组合遵循 seconds。两个缺省 group 的垫子与圆窝动作归入「瘫着」。
- 每只猫独立小窗口，合体时只保留组合窗口。Android 13 起按透明轮廓裁剪触区，较早系统使用单帧外接矩形。Android 12 起遵守系统对跨应用触摸的最大遮挡透明度，窗口重叠时共同分配。系统安全页可强制隐藏悬浮窗。横屏避让适用于所有支持版本，竖屏沉浸模式通过 Android 11 起的系统栏可见性检测。

## 回归检查

用 `./verify-release.sh APK路径` 检查签名、对齐、版本、权限、前台服务类型和每份资源的字节。Mac 版存在时额外逐文件对照安装版。

`./gradlew assembleDebugAndroidTest` 可构建仅供模拟器验证的独立全屏测试页。安装测试 APK 后执行 `adb shell am start -n io.github.wobuhuienglish.gugutuantuanpets.test/.FullscreenProbe`。检查全屏躲开时原猫位置仍能点击，退出后恢复。该测试页不进正式包。

真机重点验收小米自启动入口、锁屏后恢复、后台留存、通知按钮和跨应用触摸。系统限制及厂商省电策略可能影响后台常驻。
