<p align="center"><img src="assets/logo.svg" width="80" alt="轻印"></p>

<h1 align="center">轻印 · Printer</h1>
<p align="center">基于 CUPS Web 的自托管移动打印客户端</p>

支持 Android 系统文件分享、PDF 预览、Office 文档转换、远程打印、服务端打印预置、文字速印及自定义参数。手机与折叠屏采用自适应布局。不包含独立服务端或打印机驱动。

## 安装与连接

在 Actions 下载 APK。首次启动填写 HTTPS 地址和个人 API Key；凭据仅保存于设备安全存储。

## 开发

Flutter 3.44.7、JDK 17、Android SDK、Python 3（fonttools）、Bash、rsvg-convert。

```sh
bash tool/setup.sh
flutter analyze --no-fatal-infos
flutter test
flutter run
```

PR 构建测试包；main 构建正式签名包。详见[签名与发布](docs/android-release.md)及[验收清单](docs/acceptance.md)。

## 本地文档排版

文字速印支持纯文字和 GFM Markdown，在设备上嵌入 Noto Serif SC / Noto Sans SC 字体生成 PDF；无需连接服务器即可预览和导出。排版模板保存在本机，打印方案仍由 CUPS Web 管理。图片通过本地附件插入，不自动访问外部 URL。构建时从固定上游版本生成静态字体并附带 OFL 许可。
