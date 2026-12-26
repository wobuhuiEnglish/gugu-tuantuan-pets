/*
  赛博儿的 · 官网下载配置

  - version 记录已核对的版本；files[].url 只填该版本真实可下载的 GitHub 资产直链。
  - mirrors 中填写国内网盘的公开分享链接及提取码，留空不显示；分享内容须与对应平台 version 一致。
  - 没有当前版本的公开入口时，显示「安装包暂未开放下载」。legacy 是独立标注的历史版本。
  - 页面不会在加载时请求 GitHub API，避免限流或旧 Release 覆盖当前版本。
*/
window.SBD_DOWNLOAD = {
  releasesUrl: 'https://github.com/wobuhuiEnglish/gugu-tuantuan-pets/releases',

  platforms: {
    macos: {
      version: '0.1.26',
      note: 'Apple Silicon 与 Intel 通用，macOS 13 及以上',
      files: [
        { label: 'GitHub · 安装包 .pkg', asset: 'GuguTuantuan-Installer.pkg', url: 'https://github.com/wobuhuiEnglish/gugu-tuantuan-pets/releases/download/v0.1.26/GuguTuantuan-Installer.pkg' },
        { label: 'GitHub · 免安装版 .zip', asset: 'GuguTuantuan-Pets.zip', url: 'https://github.com/wobuhuiEnglish/gugu-tuantuan-pets/releases/download/v0.1.26/GuguTuantuan-Pets.zip' }
      ],
      legacy: {
        label: 'GitHub · 旧版 v0.1.10 .pkg',
        url: 'https://github.com/wobuhuiEnglish/gugu-tuantuan-pets/releases/download/v0.1.10/GuguTuantuan-Installer.pkg'
      }
    },
    android: {
      version: '0.1.0',
      edition: 'V1',
      note: 'Android 8.0 及以上，优先适配小米 HyperOS / MIUI',
      files: [
        { label: 'GitHub · 安装包 .apk', asset: 'GuguTuantuan-Android-v0.1.0.apk', url: 'https://github.com/wobuhuiEnglish/gugu-tuantuan-pets/releases/download/v0.1.26/GuguTuantuan-Android-v0.1.0.apk' }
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
