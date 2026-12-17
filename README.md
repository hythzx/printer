# Printer

基于 CUPS Web 的自托管 Android 打印客户端。Flutter 实现，提供文件分享、PDF 预览、打印预置与自定义参数。

## 开发

使用 Flutter 3.38.5 / JDK 17，运行 `bash tool/setup.sh`、`flutter analyze --no-fatal-infos`、`flutter test`、`flutter run`。GitHub Actions 生成测试 APK。首次启动填写 HTTPS 地址和个人 API Key，密钥仅保存于设备安全存储。

[验收清单](docs/acceptance.md)
