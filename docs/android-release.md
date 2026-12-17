# Android 正式签名与发布

本项目保持 applicationId net.hythzx.printer。PR 和非 main 手动构建使用临时 debug 签名；main push 或 main 手动构建必须使用正式密钥，缺少密钥时明确失败，不回退 debug。

## 生成密钥（仅一次）

```sh
keytool -genkeypair -v -storetype JKS -keystore printer-release.jks -alias printer -keyalg RSA -keysize 4096 -validity 36500
keytool -list -v -keystore printer-release.jks -alias printer
base64 < printer-release.jks | tr -d '\n' > printer-release.jks.base64
```

离线备份 keystore、密码、alias 和 SHA-256 指纹。不要提交密钥库或 Base64 文件。

在仓库 Settings → Secrets and variables → Actions → New repository secret 添加：

- ANDROID_KEYSTORE_BASE64：Base64 文件完整内容
- ANDROID_KEYSTORE_PASSWORD：密钥库密码
- ANDROID_KEY_ALIAS：printer
- ANDROID_KEY_PASSWORD：私钥密码

完成后合并 PR，或在 main 手动执行 Android APK。脚本对 release APK 重新签名并验证签名指纹与指定密钥一致，版本号随工作流运行编号增长。下载 Printer-Android 产物内的 Printer-Android.apk。

首次从 debug 切换正式签名需卸载旧包，连接配置会丢失。以后使用同一正式密钥且版本号递增即可覆盖安装。测试包不能覆盖正式版。不要将密钥上传到聊天或代码仓库。
