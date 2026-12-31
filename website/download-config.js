/*
  赛博儿的 · 官网下载配置

  - version 记录已核对的版本；files[].url 只填该版本真实可下载的 GitHub 资产直链。
  - mirrors 中填写国内网盘的公开分享链接及提取码，留空不显示；分享内容须与对应平台 version 一致。
  - Android 二维码优先使用第一个有效网盘链接，未配置则使用 APK 直链；直接下载按钮保留 APK 直链。
  - 页面不会在加载时请求 GitHub API，避免限流或旧 Release 覆盖当前版本。
*/
window.SBD_DOWNLOAD = {
  releasesUrl: 'https://github.com/wobuhuiEnglish/gugu-tuantuan-pets/releases',

  platforms: {
    macos: {
      version: '0.1.26',
      note: '适配 Apple M 系列与 Intel 芯片，macOS 13 及以上',
      files: [
        { kind: 'pkg', asset: 'GuguTuantuan-Installer.pkg', url: 'https://github.com/wobuhuiEnglish/gugu-tuantuan-pets/releases/download/v0.1.26/GuguTuantuan-Installer.pkg' },
        { kind: 'zip', asset: 'GuguTuantuan-Pets.zip', url: 'https://github.com/wobuhuiEnglish/gugu-tuantuan-pets/releases/download/v0.1.26/GuguTuantuan-Pets.zip' }
      ]
    },
    android: {
      version: '0.1.0',
      edition: 'V1',
      note: '适配 Android 8.0+，优先适配小米',
      files: [
        { kind: 'apk', asset: 'GuguTuantuan-Android-v0.1.0.apk', url: 'https://github.com/wobuhuiEnglish/gugu-tuantuan-pets/releases/download/v0.1.26/GuguTuantuan-Android-v0.1.0.apk' }
      ]
    }
  },

  // 国内网盘分享（填了才显示）。platform 对应上面的 macos / android
  mirrors: [
    { id: 'quark', label: '夸克网盘', platform: 'macos', url: '', code: '' },
    { id: 'lanzou', label: '蓝奏云', platform: 'macos', url: '', code: '' },
    { id: 'quark-apk', label: '夸克网盘', platform: 'android', url: '', code: '' },
    { id: 'lanzou-apk', label: '蓝奏云', platform: 'android', url: '', code: '' }
  ]
};
